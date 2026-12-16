# edge-device-baseline

Stages 1.1–1.5 (done): reproducible test environment and systemd slices for Linux edge gateways
in machinery manufacturing (Maschinenbau) — heartbeat service with watchdog, weekly housekeeping timer,
measured hardening, network watchdog with escalation + reboot-loop protection, chrony-based time sync,
a lintian-clean Debian package with lifecycle tests, remote log forwarding with outage catch-up,
and DE+EN technician runbooks.
Already proven in CI: container and QEMU test setup on amd64 **and** arm64, without needing physical hardware.

> **Clean-room project.** Everything here is written from scratch against public documentation and
> standards. Device names are generic (`edge-sim-01`, `press-line-a`), addresses are from RFC 5737
> (`192.0.2.0/24`, `198.51.100.0/24`, `203.0.113.0/24`) and domains are `*.example.internal`.
> No employer code, names, topics, keys or operational data are used or reproduced.

## Status

Stage 1.1 (skeleton): repository layout, systemd test container, bats smoke tests, CI matrix amd64/arm64.
Stage 1.2 (done): `edge-heartbeat` service (`Type=notify`, `WatchdogSec`, restart/resource limits),
weekly `edge-housekeeping` timer, hardening measured with `systemd-analyze security` (9.6 → 3.2, see
`docs/security.md`), and a watchdog-restart bats suite against a real systemd PID 1 (SIGSTOP → restart).
Stage 1.3 (done): network watchdog (link/gateway/DNS checks, 3-level escalation with backoff and
reboot-loop protection) and time-sync check over a shipped chrony profile —
see `docs/adr/0002-network-watchdog-and-time.md`.
Stage 1.4 (done): Debian package `edge-baseline` (units, scripts, chrony profile and
`/etc/edge-baseline/heartbeat.conf` conffile) — lintian-clean, lifecycle-tested
(install → upgrade preserves conffile → remove → purge), built by `make package`.
One `Architecture: all` package covers both amd64 and arm64 — it ships only shell
scripts and systemd units, nothing architecture-specific; the arm64 CI job proves
the scripts run correctly there, independent of the package build.
Stage 1.5 (done): all units log into the `edge-diagnostics` journal namespace
(`LogNamespace=`); journald size/rate limits are shipped for both namespaces;
`systemd-journal-upload.service` gains a drop-in forwarding only that namespace
to a configurable receiver URL (not auto-started — see `docs/adr/0003-remote-logs.md`),
with outage buffering in the local journal and cursor-based catch-up proven by
`make test-remote-logs`. Two runbooks (DE+EN) for service technicians live in
`docs/runbooks/`: device unreachable, and logs not arriving at the receiver.

## Quick start (no hardware)

    make test             # bats smoke tests on the host
    make test-container   # same tests inside the Debian/systemd test container
    make test-arm64       # arm64 variant via QEMU/binfmt (needs: make qemu)
    make test-watchdog    # watchdog restart suite in privileged systemd container
    make test-remote-logs # remote-log forwarding: deliver -> outage -> catch-up demo + rate-limit test
    make package           # build the Debian package (builder container, lintian --fail-on error)
    make test-package      # package metadata tests + install/upgrade/remove/purge lifecycle

Requirements: Docker with buildx. For `make test` on the host: `bats`, `shellcheck`, and a Linux host with systemd (the container targets do not need host systemd).

## Layout

| Path | Contents |
|---|---|
| `units/` | systemd units and timers (heartbeat, housekeeping, network watchdog, time-sync check; stages 1.2–1.3) |
| `scripts/` | Bash helpers (`edge-heartbeat.sh`, `housekeeping.sh`, `network-watchdog.sh`, `time-sync-check.sh`; `set -euo pipefail`, shellcheck-clean) |
| `config/` | Example chrony configuration (stage 1.3) |
| `debian/` | Debian packaging (`edge-baseline` package, stage 1.4) |
| `config/` | Example configurations (chrony profile, heartbeat conffile) |
| `tests/` | bats test suites |
| `docs/adr/` | Architecture Decision Records |
| `docs/runbooks/` | Runbooks for service technicians, DE+EN (stage 1.5: device unreachable, logs not arriving) |

## Testing approach

Tests run in three places: on the host, in an amd64 container, and in an arm64 container under
QEMU user-mode emulation. Watchdog behaviour additionally runs against a real systemd PID 1 in a
privileged container (`make test-watchdog`, also in CI): SIGSTOP → watchdog restart is asserted there.
That proves unit files and scripts behave identically on both
architectures — and, honestly, it does **not** prove boot behaviour on real hardware
(bootloader, kernel, drivers). Trade-offs are recorded in `docs/adr/0001-test-environment.md`.

## Licence

MIT — see `LICENSE`. Test data and documents in this repository are original.
