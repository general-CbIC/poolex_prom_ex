# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A small Hex library: a [PromEx](https://github.com/akoutmos/prom_ex) plugin that exports [Poolex](https://github.com/general-CbIC/poolex) pool metrics to Prometheus. The entire implementation is one module in `lib/poolex_prom_ex.ex`.

## Commands

```bash
mix deps.get
mix compile                  # warnings_as_errors: true — any warning fails the build
mix format                   # uses the Styler plugin, so it rewrites code beyond whitespace
mix test                     # a few seconds: the end-to-end tests wait for Poolex's 1 s metrics poller
mix test path/to/file_test.exs:LINE   # run a single test
mix check                    # ex_check: compiler, format, credo, dialyzer, doctor, ex_doc, ex_unit
mix credo --strict
mix dialyzer
```

The dev tools (credo, dialyxir, doctor, ex_check, ex_doc, styler) are `only: [:dev]`. Run them in the default dev env, not under `MIX_ENV=test`. `.check.exs` turns off sobelow, mix_audit and gettext.

CI (`.github/workflows/ci-build.yml`) runs three jobs:
- `MIX_ENV=prod mix compile` with only prod deps, then `mix test` with test deps, across an OTP/Elixir matrix that starts at Elixir 1.17 / OTP 25. This job is pinned to `ubuntu-22.04`: `erlef/setup-beam` installs OTP from builds.hex.pm, which has no OTP 25 builds for `ubuntu-latest` (26.04). Don't move it to `ubuntu-latest`. If 22.04 is retired, use `ubuntu-24.04`, which still has OTP 25.
- `minimum-poolex`: the tests on poolex 1.4.0, the minimum allowed by `poolex ~> 1.4`, with the oldest pair (Elixir 1.17 / OTP 25, `ubuntu-22.04`). `mix.lock` pins a newer poolex, so the matrix never sees the minimum. The job rewrites the requirement in its own checkout with `sed` to `{:poolex, "== 1.4.0"}`, then runs `mix deps.unlock poolex` and `mix deps.get --only test`. A `grep` after the `sed` fails the job if nothing was replaced, and the job checks that `mix.lock` resolved to 1.4.0. The pin is never committed. If the requirement in `mix.exs` changes, update the `sed` pattern and the version in this job together. To repeat it locally, run the same steps on a copy of the repo, not in the worktree.
- `mix check` on `ubuntu-latest`, with the exact Elixir/OTP from `.tool-versions` (`version-file` + `version-type: strict`). The dialyzer PLT cache key and `restore-keys` include the hash of `.tool-versions`, because dialyxir puts the OTP/Elixir versions into PLT file names.

Code has to compile on the oldest version in that matrix. Extend the matrix with new Elixir/OTP versions instead of replacing old ones. PRs target `develop` from `feature/<name>` branches. `main` is the release branch.

## Tests

- `test/support/test_prom_ex.ex` defines `Poolex.PromEx.TestPromEx`, a PromEx module with `plugins: [Poolex.PromEx]`. `mix.exs` adds `test/support` to `elixirc_paths` only in the test env. With no app config, PromEx starts only the metrics collector: the metrics server and Grafana default to `:disabled`.
- The end-to-end tests start a real Poolex pool with `pool_size_metrics: true` and read `PromEx.get_metrics/1`. Poolex emits the event once a second, so `await_metrics!/2` re-scrapes until the values match or a 5 s deadline passes. Don't replace it with a fixed `Process.sleep`, and don't call `Poolex.Private.*` to force the event: that is Poolex's private API.
- The tests hold workers busy through `Poolex.run/3`: `checkout!/1` starts a Task whose `run/3` function reports the checkout to the test process and waits for `:release`, and `checkin!/1` sends `:release` and awaits the Task. Don't switch to `Poolex.acquire/2` / `release/2`. They appeared only in poolex 1.5.0, and CI also runs the tests on poolex 1.4.0 (the `minimum-poolex` job in the CI section above). In both 1.4.0 and 1.6.5, `run/3` takes a single option, `checkout_timeout`.
- Despite its name, `poolex_is_max_overflowed` is 1 whenever the pool has at least one overflow worker (`overflow > 0` in Poolex), not only when `max_overflow` is reached. A test with `max_overflow: 2` pins this down.
- The test module is `async: false`: every test starts the same named PromEx supervisor, and PromEx attaches global telemetry handlers.
- Give each pool in the tests a unique `pool_id`. It names the pool process, Poolex's `:"<pool_id>_metrics_poller"` and the `pool_id` label.
- The scrape comes from PromEx's default storage adapter, `PromEx.Storage.Core` (`telemetry_metrics_prometheus_core`), not `peep`. The adapter is picked at compile time of the `use PromEx` module from `config :prom_ex, :storage_adapter`.
- To check stability after changing a test: `mix test --repeat-until-failure 50`.

## Updating dependencies

This is a library, so `mix.lock` is not shipped to users: lock updates only change what dev and CI run against.

- `mix hex.outdated --all` (includes transitive deps), then `mix deps.update --all`. Check `mix hex.audit` before and after: security advisories take priority.
- `mix.lock` is shared by the whole CI matrix, so don't lock a version of a prod or test dependency (including transitive ones) whose `elixir:` requirement excludes Elixir 1.17. Mix only warns about it (`the dependency ... requires Elixir`) and CI stays green. The rule doesn't apply to `only: [:dev]` tools and packages that only they pull in: the 1.17 jobs don't build them.
- For this reason `octo_fetch` (transitive, via `prom_ex`) stays on 0.5.0: 0.6.0 requires Elixir 1.19. `mix deps.update --all` pulls it in. Afterwards restore its line in `mix.lock` and run `mix deps.get`: without it `deps/` still holds 0.6.0, and `mix hex.audit`, `mix check` and `mix docs` fail with `lock mismatch: the dependency is out of date`.
- Keep requirements in `mix.exs` loose (`poolex ~> 1.4`, `plug ~> 1.16`, `prom_ex ~> 1.0`). Narrow one only for a reason (a new API the code uses, a security fix) and write that reason in `CHANGELOG.md`.
- Don't raise the minimum Elixir/OTP as a side effect of an update.
- Verify with `mix check --no-retry` and `mix docs --warnings-as-errors`, and compile with prod deps on the oldest matrix pair (Elixir 1.17 / OTP 25).
- Record lock and toolchain updates under `[Unreleased]` → `Changed` in `CHANGELOG.md`.

## Architecture

- The module is named `Poolex.PromEx`, not `PoolexPromEx`. It lives in Poolex's namespace, and users list it as `Poolex.PromEx` in their PromEx `plugins/0`.
- It uses `use PromEx.Plugin` and implements only `event_metrics/1`. That function builds `last_value` metrics from the telemetry event `[:poolex, :metrics, :pool_size]`, tagged by `:pool_id`.
- This plugin never emits anything itself. Poolex fires that event from its own metrics poller (`Poolex.Private.Metrics` in deps), and only for pools started with `pool_size_metrics: true`. The event's measurements are `idle_workers_count`, `busy_workers_count` and `overflowed` (0/1). Before adding or renaming a metric, check the event payload in `deps/poolex/lib/poolex/private/metrics.ex`.
- `plug` is a direct dependency only because `prom_ex` needs it to compile (see CHANGELOG 1.1.0).

## Conventions

- Installation instructions appear twice: in `README.md` (the ex_doc main page) and in the `@moduledoc`. Edit both together, including the `~> X.Y` version in the deps snippet.
- Record user-facing changes in `CHANGELOG.md` under `[Unreleased]`, following the Keep a Changelog format. Bumping a minimum Elixir or Poolex version counts as a breaking change there.
- When the minimum Elixir/OTP versions change, update the README requirements table, `elixir:` in `mix.exs` and the CI matrix together.
