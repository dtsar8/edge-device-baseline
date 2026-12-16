# Security hardening — measured scores (stages 1.2–1.3) and remote logs (1.5)

Scores produced by `systemd-analyze security` (systemd 252, Debian bookworm) inside the test
container with the units installed, measured 2026-12-16. Reproduce with:

    systemd-analyze security edge-heartbeat.service

| Unit | Exposure level |
|---|---|
| `tests/fixtures/edge-heartbeat.plain.service` (unhardened fixture, same service without sandboxing) | **9.6 UNSAFE** |
| `units/edge-heartbeat.service` (shipped, hardened) | **3.2 OK** |
| `units/edge-time-sync-check.service` (stage 1.3, same profile) | **3.5 OK** |
| `units/edge-network-watchdog.service` (stage 1.3, privileged by design — see below) | **4.4 OK** |

The network watchdog deliberately runs without `PrivateNetwork=`/`IPAddressDeny=`/`DynamicUser=`
and as root: its job *is* network recovery (reconnect, NetworkManager restart, reboot). All other
sandboxing applies; measured exposure is still OK at 4.4 (same measurement command, 2026-12-16, after adding `CAP_NET_RAW` for the ping path).
Rationale and escalation design: `docs/adr/0002-network-watchdog-and-time.md`.

## Directives applied to the shipped units

`units/edge-heartbeat.service` and `units/edge-housekeeping.service` both set:

- **User isolation:** `DynamicUser=yes` (disposable system user per service)
- **Filesystem:** `ProtectSystem=strict`, `ProtectHome=read-only`, `PrivateTmp=yes`, `PrivateDevices=yes`
- **Privilege:** `NoNewPrivileges=yes`, `CapabilityBoundingSet=` (empty), `RestrictSUIDSGID=yes`, `LockPersonality=yes`
- **Kernel/OS surface:** `ProtectKernelTunables=yes`, `ProtectKernelModules=yes`, `ProtectKernelLogs=yes`, `ProtectControlGroups=yes`, `ProtectHostname=yes`, `ProtectClock=yes`, `SystemCallArchitectures=native`
- **Network:** `PrivateNetwork=yes`, `IPAddressDeny=any`, `RestrictAddressFamilies=AF_UNIX` (the heartbeat only talks to the systemd notify socket; housekeeping needs no network at all)
- **IPC:** `RemoveIPC=yes`
- **Resources (heartbeat only):** `MemoryMax=64M`, `CPUQuota=25%`, `StartLimitIntervalSec=60s`, `StartLimitBurst=5`

## Remote log forwarding (stage 1.5) — data minimisation by construction

`systemd-journal-upload.service` is configured by this package but **not**
auto-started (same pattern as `edge-heartbeat.service`): the shipped
`EDGE_LOG_RECEIVER_URL` is a documentation placeholder until an operator
points it at a real receiver. Two properties are worth stating plainly:

- **Scope:** the upload drop-in reads only `--directory=/var/log/journal/%m.edge-diagnostics`.
  Only the four edge-baseline units can write to that namespace
  (`LogNamespace=edge-diagnostics`), so logins, `sudo` and unrelated
  services are never forwarded — data minimisation holds by construction,
  not by a filter rule someone could widen accidentally. See ADR-0003.
- **Transport:** the CI test rig uses plain HTTP on loopback
  (`systemd-journal-remote --listen-http`, test-only, no certificates to
  generate per run). Production receivers must terminate TLS
  (`--listen-https` with real certificates); that receiver is fleet
  infrastructure outside this repo.

## Deliberate trade-off

`NotifyAccess=all` on `edge-heartbeat.service`: the Bash script sends its
`READY`/`WATCHDOG=1` notifications through the `systemd-notify` *child* process, and systemd
by default only accepts notifications from the main PID (verified in the journal during
development). The alternative — a Python heartbeat whose main process sends datagrams itself —
keeps `NotifyAccess=main` and is the planned hardening step if the script language changes;
for a Bash demo service `NotifyAccess=all` is documented here instead of hidden.

## Not yet applied

- `SystemCallFilter=` profiles (needs per-service testing on the target image; deferred past 1.3, tracked for 1.4+)
- `MemoryDenyWriteExecute=` (compatibility with the chosen interpreter must be proven first)

These remaining items explain most of the residual exposure and are tracked as follow-up work (1.4+), not silently claimed as done.
