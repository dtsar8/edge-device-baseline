# ADR-0003: Remote log forwarding, journald limits, and data minimisation

Status: accepted (stage 1.5)
Date: 2026-12-16

## Context

A gateway with no physical access needs its logs visible off-device when it
stops reporting (see `docs/runbooks/device-unreachable.{en,de}.md`). Three
requirements collide:

1. **Flash wear / limited disk.** Default journald retention (effectively
   unbounded on a disk with free space) is wrong for eMMC/SD-backed devices.
2. **Unreliable shop-floor network.** Forwarding must survive outages
   without losing entries, and must catch up afterwards without manual
   intervention or duplicating everything.
3. **Data minimisation (DSGVO).** "Forward the logs" must not mean
   "forward the whole system journal" — SSH sessions, sudo invocations and
   other hosts' activity have no business leaving the device just because
   this package wants its own four units' operational logs visible.

## Decision 1: systemd-journal-upload/-remote, not a third-party agent

| Criterion | systemd-journal-upload/-remote | fluent-bit / rsyslog relay |
|---|---|---|
| Dependency footprint | Already in Debian (`systemd-journal-remote`), no third config language | Extra package, own config DSL, own failure modes |
| Catch-up after outage | Built in: `--save-state` cursor + the unit's own `Restart=on-failure` (see Decision 3) | Depends entirely on the agent's buffering/at-least-once config |
| Fits existing units | Reads journald directly — no separate log-shipping format | Needs its own journald/syslog input plugin and parsing rules |

Decision: ship a `systemd-journal-upload.service` drop-in
(`config/journal-upload-override.conf` →
`/etc/systemd/system/systemd-journal-upload.service.d/edge-baseline.conf`),
not a new daemon. `systemd-journal-remote` is a `Recommends:`, not a
`Depends:` — the drop-in is inert if it is absent.

## Decision 2: a dedicated journal namespace, forwarded instead of the system journal

All four edge-baseline units gain `LogNamespace=edge-diagnostics`
(`units/*.service`). This namespace is backed by its own journald instance
(`systemd-journald@edge-diagnostics.service`, spawned on first use) with its
own config (`config/journald-namespace.conf` →
`/etc/systemd/journald@edge-diagnostics.conf.d/edge-baseline.conf`) and its
own files under `/var/log/journal/<machine-id>.edge-diagnostics/`.

The upload override points `--directory=` at exactly that path (`%m` is
systemd's own machine-id specifier, expanded at unit load — no hardcoded
machine-id needed). **This is the DSGVO answer**: only this package's own
four units can ever write into `edge-diagnostics`, so only their own
structured, non-interactive operational messages (heartbeat ticks,
housekeeping results, watchdog/escalation events, time-sync results) are
upload-eligible by construction. A login shell, `sudo`, another service, or
anything else on the box logs into the *default* namespace and is never
read by `--directory=.../edge-diagnostics`, let alone uploaded. Operators
who want more must deliberately widen scope; the default cannot leak it.

Trade-off accepted: `journalctl -u edge-heartbeat.service` (default
namespace) now shows only the supervisor's start/stop lines, not the unit's
own output — `--namespace=edge-diagnostics` is required
(`tests/watchdog.bats` updated accordingly; verified empirically, not
assumed, since the first draft of this ADR got it wrong).

## Decision 3: how "buffering + catch-up" actually works (verified, not assumed)

Three mechanisms compose, and only together produce the DoD's "demo:
disconnect → logs still arrive afterwards":

1. **journald is the real buffer.** Every entry lands in the local,
   persistent `edge-diagnostics` journal the instant it is logged,
   independent of upload status. Nothing is held in the uploader's memory.
2. **`--save-state` is the dedupe/resume point.** `systemd-journal-upload`
   records the cursor of the last entry it successfully handed to the
   receiver (`/var/lib/systemd/journal-upload/state`). A process that
   starts again reads forward from that cursor — no gaps, no resend of
   already-acknowledged entries.
3. **`Restart=on-failure` is what retries.** Verified empirically: a bare
   `systemd-journal-upload` process does **not** loop/retry internally on a
   single connection failure — it logs the error and exits (confirmed by
   running it standalone against a killed receiver). It is the *unit's*
   `Restart=on-failure` (present in the upstream unit, untouched by this
   package's override, which only replaces `ExecStart=`) that respawns it
   every `RestartSec` until the receiver is reachable again, at which point
   `--directory=` + the saved cursor deliver everything that accumulated
   during the outage. This is why the drop-in must be a `.service.d/`
   override on the real unit, not a hand-rolled background process — a
   homegrown "retry loop" would just be reimplementing `Restart=on-failure`
   worse.
4. **`StartLimitIntervalSec=0` is required, not optional.** Also verified
   empirically: with systemd's stock default restart-rate limit (5 restarts
   per 10s), an outage of more than ~10s exhausted the limit and the unit
   went to a permanent `failed (Start request repeated too quickly)` state
   that never retries again — logs from that point on are silently stuck
   locally forever, with no further attempt to deliver them. The override
   disables the limit for this one unit so `Restart=on-failure` keeps
   retrying indefinitely regardless of outage length, which is the entire
   point of shipping this for a shop-floor network.

## Decision 4: journald size/rate limits

`config/journald.conf` (default namespace) and `config/journald-namespace.conf`
(`edge-diagnostics`) both set `Storage=persistent` (so a post-mortem after a
crash or the "device unreachable" runbook has something to read — the
trade-off is flash wear, bounded below), `SystemMaxUse`/`SystemKeepFree`
(hard disk-space ceiling) and `RateLimitIntervalSec=30s` with
`RateLimitBurst=200` on the diagnostics namespace (a runaway or flapping
script cannot wear out flash or flood the receiver; verified: a 3000-line
burst from one unit was cut down to ~750 delivered lines under this limit
in the test container).

## Decision 5: plaintext HTTP in the test rig, HTTPS expected in production

`tests/remote-logs-lifecycle.sh` runs `systemd-journal-remote
--listen-http=...` directly (not the packaged `systemd-journal-remote.service`,
which defaults to `--listen-https=-3` and needs real certificates) and
points the upload override at `http://127.0.0.1:...` for the duration of the
test only. This keeps the CI rig deterministic without generating
throwaway certificates on every run. `config/edge-baseline.conf` ships an
`https://` placeholder URL for the real `EDGE_LOG_RECEIVER_URL` — production
deployments terminate TLS on the receiver (the `systemd-journal-remote`
package's own unit, with `ServerKeyFile=`/`ServerCertificateFile=`/
`TrustedCertificateFile=` pointed at real certificates) and are out of this
package's scope (an edge **device** baseline configures the sender; the
central receiver is fleet infrastructure, not this repository's concern).

## Consequences

- `systemd-journal-upload.service` is shipped but not auto-started (same
  pattern as `edge-heartbeat.service`): the placeholder URL would otherwise
  retry forever against a non-resolving hostname. An operator edits
  `EDGE_LOG_RECEIVER_URL` in `/etc/edge-baseline/heartbeat.conf` itself and
  runs `systemctl enable --now systemd-journal-upload.service` once a real
  receiver exists. (Verified empirically: a drop-in `Environment=` does not
  reliably override the `EnvironmentFile=` value — the conffile is the
  single place to edit.)
- Stage-1.4's custom `debian/edge-baseline.prerm` gains the same
  stop-on-remove guard for `systemd-journal-upload.service` as for
  `edge-heartbeat.service`, for the same reason: neither unit is ever
  auto-enabled, so `dh_installsystemd` generates no stop block for either.
- `docs/runbooks/logs-not-arriving.{en,de}.md` documents how to tell "device is
  down" apart from "device is up but forwarding is broken" using exactly
  the mechanisms decided here (namespace, cursor/state file, unit status).
