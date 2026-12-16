# ADR-0002: Time synchronisation (chrony) and network watchdog escalation

Status: accepted (stage 1.3)
Date: 2026-12-16

## Context

An unattended gateway in a workshop has nobody to press reset. Two failure
classes must be handled automatically:

1. **Wrong clock.** TLS, signature/package verification and log correlation
   all silently break when the clock drifts (worst case: years after a long
   power loss, RTC near epoch).
2. **Lost connectivity.** Link down, gateway gone, or DNS broken must be
   detected and recovered in escalating steps — without the cure (reboot
   loops) becoming worse than the disease.

## Decision 1: chrony as the shipped NTP client

| Criterion | chrony | systemd-timesyncd |
|---|---|---|
| Protocol/discipline | Full NTP, hardware-timestamp support, fast convergence | SNTP, simpler clock discipline |
| Offline / LAN server | Excellent: `iburst`, makestep thresholds, drift file survives reboots; keeps serving time from averaged sources | Works, but coarser stepping behaviour |
| Step vs slew control | `makestep <threshold> <limit>` — step only when far off early, slew afterwards | Limited knobs |
| Observability | `chronyc tracking/sources` (offset, stratum) — machine-readable | `timedatectl` boolean state only |
| Footprint/config | Small daemon + explicit config file (`config/chrony.conf` here) | Built into systemd, minimal config |

Decision: ship a chrony profile (`config/chrony.conf`, LAN server
`ntp.example.internal`, `makestep 1.0 3`, `rtcsync`, drift file).
`scripts/time-sync-check.sh` prefers `chronyc tracking` (offset threshold 1 s)
and falls back to `timedatectl NTPSynchronized` where chrony is absent — the
check, not the daemon choice, is what stage 1.3 tests.

## Decision 2: three-level escalation with reboot-loop protection

Detection order per run (first failure wins): **link → default gateway → DNS**
(`scripts/network-watchdog.sh`, every 60 s via timer). Persisted state
(failure counter, backoff deadline, reboot timestamps) lives in
`/var/lib/edge-baseline-watchdog/network-watchdog.state` (`StateDirectory=`, named
separately from the housekeeping unit's `edge-baseline-housekeeping` state directory:
`StateDirectory=` ownership is per-unit-identity — a root unit and a `DynamicUser=`
unit sharing one top-level name would fight over whether it is a real directory or
a `/var/lib/private/...` symlink; verified 2026-12-16).

| Level | Trigger | Action | Backoff |
|---|---|---|---|
| 1 | failures 1–2 | Reconnect (`nmcli networking on` by default) | 60 s |
| 2 | failures 3–5 | Restart NetworkManager | 300 s |
| 3 | failures ≥ 6 | Reboot — at most **2 per hour** | 900 s |

If level 3 would exceed 2 reboots within 3600 s, escalation **halts** and logs
an error instead of rebooting again: a gateway that cannot reach its network
after two reboots has a physical/config problem a third reboot will not fix,
and a reboot loop would destroy availability and media life for no gain.
Recovery (all checks pass) resets the failure counter; backoff windows skip
checks entirely so a flapping link cannot spin the escalation ladder.

Level 3 is intentionally hard to reach: with 60 s checks plus backoffs, six
consecutive failures span at least ~15 minutes of continuous outage.

## Security note (documented exception)

`edge-network-watchdog.service` is the one unit that cannot follow the
stage-1.2 sandbox profile: it must reach the network, restart
NetworkManager and reboot the machine. It therefore runs as root without
`PrivateNetwork=`/`IPAddressDeny=`/`DynamicUser=`, keeping all other
sandboxing (measured exposure 4.4 OK, see `docs/security.md`). The privileged
surface is exactly three commands; everything else about the unit is
file-based and testable with stubbed commands (see `tests/network_watchdog.bats`).

## Consequences

- Wrong-clock and no-network failures become journal-visible events with
  self-healing attempts, instead of silent degradation.
- Reboot-loop protection caps worst-case disruption at two reboots/hour and
  leaves a clear log line (`loop protection`) for the next service visit.
- Stage 1.4 packaging must install the chrony profile and enable both timers;
  stage 1.5 runbooks gain the “device unreachable” escalation table.
