defmodule Poolex.PromEx.TestPromEx do
  @moduledoc false
  # A PromEx instance for the tests. With no application config it starts
  # only the metrics collector: the metrics server and Grafana are disabled
  # by default (see `PromEx.Config.build/1`).
  use PromEx, otp_app: :poolex_prom_ex

  @impl PromEx
  def plugins, do: [Poolex.PromEx]
end
