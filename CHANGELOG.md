# Changelog

All notable changes to this project are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- Stage 1.4: Debian package `edge-baseline` (1.3.0, native format) — units/scripts/chrony profile/heartbeat conffile, timers auto-enabled, lintian-clean (`make package`), install→upgrade→remove→purge lifecycle test (`make test-package`), shared script library (`lib-edge.sh`: journal logging + flock guard)
- Stage 1.3: network watchdog (link/gateway/DNS checks, 3-level escalation with backoff and reboot-loop protection) + timer, time-sync check script + chrony profile (`config/chrony.conf`), ADR-0002 (chrony vs timesyncd, escalation design); scenario bats suites for watchdog logic and time-sync parsing
- Stage 1.2: `edge-heartbeat` service (Type=notify, WatchdogSec=10s, restart limits, resource caps), weekly `edge-housekeeping` timer, sandbox hardening (security exposure 9.6 → 3.2, see `docs/security.md`), watchdog-restart bats suite (`make test-watchdog`) + CI job
- Stage 1.1 skeleton: repository layout (`units/`, `scripts/`, `debian/`, `tests/`, `docs/`)
- Debian/systemd test container (amd64 + arm64 via QEMU/binfmt)
- bats smoke tests and `make test` / `make test-container` / `make test-arm64` targets
- CI matrix: shellcheck + bats on amd64 and arm64
- ADR-0001: test-environment trade-offs (systemd-in-container, QEMU user-mode)
