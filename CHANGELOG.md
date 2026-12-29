# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Tests: the structure of `event_metrics/1`, plus end-to-end tests that start a real Poolex pool with `pool_size_metrics: true` and check the busy, idle and overflow metrics, with one series per pool, in the `PromEx.get_metrics/1` output.
- CI runs `mix test` on every Elixir/OTP pair of the build matrix, starting from Elixir 1.17 / Erlang/OTP 25.
- CI runs the tests against the minimum supported Poolex, 1.4.0, on Elixir 1.17 / Erlang/OTP 25. The requirement in `mix.exs` is unchanged (`~> 1.4`).

### Changed

- Updated locked dependency versions, including `plug` 1.21.0 with the fixes for [CVE-2026-120287](https://osv.dev/vulnerability/EEF-CVE-2026-120287) and [CVE-2026-155471](https://osv.dev/vulnerability/EEF-CVE-2026-155471), `mint` 1.12.2 with the fix for [CVE-2026-155482](https://osv.dev/vulnerability/EEF-CVE-2026-155482), `telemetry` 1.4.3, transitive dependencies of `prom_ex` and development tools (`dialyxir` 1.4.9, `ex_doc` 0.40.5). Version requirements in `mix.exs` are unchanged.
- Bumped the development toolchain in `.tool-versions` to Elixir 1.20.5 / Erlang/OTP 29.2.1. The static analysis job on CI now takes its Elixir/OTP versions from `.tool-versions`.
- CI builds on Elixir 1.17 / Erlang/OTP 25 again, the minimum documented in the README.

## [1.1.0] - 2025-07-01

### Added

- Added [adobe/elixir-styler](https://github.com/adobe/elixir-styler) to project.

### Changed

- Dependencies updates:
  - `prom_ex` bumped to `1.11.0`
  - added `plug ~> 1.16.0` because it is needed to compile `prom_ex`
  - removed unused dependencies from mix.lock

#### Breaking changes

- Minimum required ELixir version bumped to `~> 1.17` because it's new minimum required version for `poolex` now.

## [1.0.0] - 2024-09-23

### Changed

- Minimum required Poolex version bumped to `~> 1.0`

## [0.2.1] - 2024-08-27

### Changed

- Minimum required Poolex version bumped to `~> 0.10.0`

## [0.2.0] - 2024-08-19

### Changed

- Minimum required Elixir version bumped to `1.12`

## [0.1.1] - 2024-04-24

### Changed

- Added poolex dependency to ensure compatibility.

## [0.1.0] - 2024-04-23

First implementation

[unreleased]: https://github.com/general-CbIC/poolex_prom_ex/compare/v1.1.0...HEAD
[1.1.0]: https://github.com/general-CbIC/poolex_prom_ex/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/general-CbIC/poolex_prom_ex/compare/v0.2.1...v1.0.0
[0.2.1]: https://github.com/general-CbIC/poolex_prom_ex/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/general-CbIC/poolex_prom_ex/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/general-CbIC/poolex_prom_ex/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/general-CbIC/poolex_prom_ex/releases/tag/v0.1.0
