defmodule Poolex.PromExTest do
  # Not async: PromEx attaches global telemetry handlers, and every test
  # starts its own instance of the same named PromEx supervisor.
  use ExUnit.Case, async: false

  alias PromEx.MetricTypes.Event
  alias Telemetry.Metrics.LastValue

  @prom_ex Poolex.PromEx.TestPromEx
  @event [:poolex, :metrics, :pool_size]
  @metrics ~w(poolex_idle_workers_count poolex_busy_workers_count poolex_is_max_overflowed)

  # Poolex emits the event from a poller once a second, so a new value can
  # take up to a second (plus scheduling jitter) to show up in the scrape.
  @await_timeout 5_000
  @poll_interval 50

  describe "event_metrics/1" do
    test "returns the :poolex group with three last_value metrics on the pool size event" do
      assert %Event{group_name: :poolex, metrics: metrics} = Poolex.PromEx.event_metrics([])

      assert [
               %LastValue{
                 name: [:poolex_idle_workers_count],
                 event_name: @event,
                 measurement: :idle_workers_count,
                 tags: [:pool_id]
               },
               %LastValue{
                 name: [:poolex_busy_workers_count],
                 event_name: @event,
                 measurement: :busy_workers_count,
                 tags: [:pool_id]
               },
               %LastValue{
                 name: [:poolex_is_max_overflowed],
                 event_name: @event,
                 measurement: :overflowed,
                 tags: [:pool_id]
               }
             ] = metrics
    end
  end

  describe "metrics scraped from PromEx" do
    setup do
      start_supervised!(@prom_ex)
      :ok
    end

    test "reflect busy and idle workers of a running pool" do
      pool_id = start_pool!(:e2e_pool, workers_count: 2)

      await_metrics!(pool_id,
        poolex_idle_workers_count: 2,
        poolex_busy_workers_count: 0,
        poolex_is_max_overflowed: 0
      )

      worker = checkout!(pool_id)

      scrape =
        await_metrics!(pool_id,
          poolex_idle_workers_count: 1,
          poolex_busy_workers_count: 1,
          poolex_is_max_overflowed: 0
        )

      # Pin down the exposition format: the metric name is used as is
      # (no otp_app prefix) and the atom pool_id becomes a plain label value.
      assert scrape =~ ~s(# TYPE poolex_busy_workers_count gauge\n)
      assert scrape =~ ~s(\npoolex_busy_workers_count{pool_id="e2e_pool"} 1\n)

      checkin!(worker)

      await_metrics!(pool_id, poolex_idle_workers_count: 2, poolex_busy_workers_count: 0)
    end

    test "poolex_is_max_overflowed is 1 while overflow workers are busy and 0 after they are released" do
      pool_id = start_pool!(:overflow_pool, workers_count: 1, max_overflow: 1)

      await_metrics!(pool_id, poolex_is_max_overflowed: 0)

      worker = checkout!(pool_id)
      overflow_worker = checkout!(pool_id)

      await_metrics!(pool_id,
        poolex_idle_workers_count: 0,
        poolex_busy_workers_count: 2,
        poolex_is_max_overflowed: 1
      )

      checkin!(worker)
      checkin!(overflow_worker)

      await_metrics!(pool_id,
        poolex_idle_workers_count: 1,
        poolex_busy_workers_count: 0,
        poolex_is_max_overflowed: 0
      )
    end

    test "poolex_is_max_overflowed is 1 as soon as one overflow worker is busy, not only at max_overflow" do
      # Despite its name, poolex_is_max_overflowed does not mean "max_overflow
      # is reached". Poolex reports `overflowed: 1` whenever the pool has at
      # least one overflow worker (overflow > 0) and 0 otherwise. The metric
      # name is kept as is for compatibility with existing dashboards.
      pool_id = start_pool!(:overflow_2_pool, workers_count: 1, max_overflow: 2)

      await_metrics!(pool_id, poolex_is_max_overflowed: 0)

      # One base worker and one of two allowed overflow workers.
      worker = checkout!(pool_id)
      overflow_worker = checkout!(pool_id)

      await_metrics!(pool_id,
        poolex_idle_workers_count: 0,
        poolex_busy_workers_count: 2,
        poolex_is_max_overflowed: 1
      )

      # max_overflow is reached now, and the value stays the same.
      second_overflow_worker = checkout!(pool_id)

      await_metrics!(pool_id,
        poolex_idle_workers_count: 0,
        poolex_busy_workers_count: 3,
        poolex_is_max_overflowed: 1
      )

      Enum.each([worker, overflow_worker, second_overflow_worker], &checkin!/1)
    end

    test "keeps separate series for different pools" do
      small_pool = start_pool!(:small_pool, workers_count: 1)
      big_pool = start_pool!(:big_pool, workers_count: 3)

      worker = checkout!(big_pool)

      await_metrics!(small_pool, poolex_idle_workers_count: 1, poolex_busy_workers_count: 0)
      scrape = await_metrics!(big_pool, poolex_idle_workers_count: 2, poolex_busy_workers_count: 1)

      # Each metric has exactly one series per pool and nothing else. Compare
      # lists, not map keys, so a duplicated pool_id series is not collapsed,
      # and count every sample line of the metric, whatever its labels.
      for metric <- @metrics do
        assert scrape |> series(metric) |> Enum.map(&elem(&1, 0)) |> Enum.sort() == ["big_pool", "small_pool"]
        assert scrape |> sample_lines(metric) |> length() == 2
      end

      checkin!(worker)
    end
  end

  defp start_pool!(pool_id, opts) do
    start_supervised!(
      {Poolex, [pool_id: pool_id, worker_module: Agent, worker_args: [fn -> 0 end], pool_size_metrics: true] ++ opts}
    )

    pool_id
  end

  # Holds a worker of `pool_id` busy until checkin!/1. Uses Poolex.run/3
  # rather than Poolex.acquire/2, because acquire/release appeared only in
  # poolex 1.5.0 and CI also runs these tests on the minimum, poolex 1.4.0.
  # run/3 keeps the worker busy while the function runs, so the function
  # reports the checkout and then waits for :release.
  defp checkout!(pool_id) do
    test_pid = self()

    task =
      Task.async(fn ->
        Poolex.run(pool_id, fn worker ->
          send(test_pid, {:checked_out, self(), worker})

          receive do
            :release -> :ok
          end
        end)
      end)

    task_pid = task.pid
    assert_receive {:checked_out, ^task_pid, _worker}, @await_timeout
    task
  end

  # Ends the Poolex.run/3 call started by checkout!/1, which returns the
  # worker to the pool.
  defp checkin!(%Task{} = task) do
    send(task.pid, :release)
    assert {:ok, :ok} = Task.await(task, @await_timeout)
  end

  # Scrapes PromEx until every metric in `expected` has the given value for
  # `pool_id`, and returns that scrape. Fails with the last scrape on timeout.
  defp await_metrics!(pool_id, expected) do
    deadline = System.monotonic_time(:millisecond) + @await_timeout
    do_await_metrics!(to_string(pool_id), Map.new(expected, fn {k, v} -> {to_string(k), v} end), deadline)
  end

  defp do_await_metrics!(pool_label, expected, deadline) do
    scrape = PromEx.get_metrics(@prom_ex)

    actual =
      Map.new(expected, fn {metric, _value} ->
        {metric, scrape |> series(metric) |> List.keyfind(pool_label, 0, {nil, nil}) |> elem(1)}
      end)

    cond do
      actual == expected ->
        scrape

      System.monotonic_time(:millisecond) > deadline ->
        flunk("""
        Metrics for pool_id="#{pool_label}" did not reach the expected values in #{@await_timeout} ms.
        Expected: #{inspect(expected)}
        Actual:   #{inspect(actual)}
        Last scrape:
        #{scrape}
        """)

      true ->
        Process.sleep(@poll_interval)
        do_await_metrics!(pool_label, expected, deadline)
    end
  end

  # Parses the Prometheus text output into [{pool_id_label, integer_value}]
  # for one metric, in scrape order. A list rather than a map, so duplicated
  # series stay visible.
  defp series(scrape, metric) when is_binary(scrape) do
    ~r/^#{metric}\{pool_id="([^"]*)"\} (\S+)$/m
    |> Regex.scan(scrape, capture: :all_but_first)
    |> Enum.map(fn [pool_label, value] -> {pool_label, String.to_integer(value)} end)
  end

  # All sample lines of one metric, with any labels or none (comments excluded).
  defp sample_lines(scrape, metric) when is_binary(scrape) do
    scrape
    |> String.split("\n")
    |> Enum.filter(&String.match?(&1, ~r/^#{metric}[{ ]/))
  end
end
