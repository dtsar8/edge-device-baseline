# Runbook: Logs not arriving at receiver (device reachable)

**Applies to:** Edge gateway (example: `edge-sim-01`) running the `edge-baseline` stack  
**Audience:** Field technician / on-call operator  
**Scope:** Remote log receiver is missing recent `edge-diagnostics` entries, but the device itself is reachable.

> Clean-room runbook. Use only generic hostnames (`edge-sim-01`), `*.example.internal`, and RFC5737 addresses in notes/tickets. Never paste real customer hostnames, IPs, secrets, or credentials.

## Symptom

- Central log receiver shows no new `edge-diagnostics` entries from `edge-sim-01`.
- The device is reachable via SSH/serial/local console (if not, use the "Device unreachable" runbook first).

## First distinguish: device down vs. uploader broken

| Observation | Likely direction | Next step |
|---|---|---|
| Device unreachable, no ping/SSH, no fresh remote logs | Device/network outage | Use [Device unreachable](./device-unreachable.en.md). |
| Device reachable, local `edge-diagnostics` entries exist, receiver missing them | Upload path broken (config, DNS, TLS, receiver) | Continue this runbook. |
| Device reachable, no local `edge-diagnostics` entries either | Local logging/service fault | Check edge services, disk, journald namespace (steps 1, 2, pitfalls). |

## 1. Is anything logged locally?

The four `edge-baseline` units log their own output to the `edge-diagnostics` journal namespace: `edge-heartbeat.service`, `edge-housekeeping.service`, `edge-network-watchdog.service` (+ timer), `edge-time-sync-check.service` (+ timer).

```bash
journalctl --namespace=edge-diagnostics -u edge-heartbeat.service --no-pager --since today
ls /var/log/journal/*edge-diagnostics*
```

**Important:** Use `--namespace=edge-diagnostics`. Plain `journalctl -u edge-heartbeat.service` (default namespace) shows only supervisor start/stop lines, not the unit's own output.

If local entries are present and recent, the fault is on the upload path (steps 2-4). If local entries are missing, check the service and disk:

```bash
systemctl status edge-heartbeat.service edge-housekeeping.timer --no-pager
systemctl list-timers edge-housekeeping.timer --no-pager
df -h
```

## 2. Uploader health

Remote upload is handled by `systemd-journal-upload.service` (from the `systemd-journal-remote` package) with our drop-in:

`/etc/systemd/system/systemd-journal-upload.service.d/edge-baseline.conf`

Effective behavior (do not assume different values):
- Uploads only: `--directory=/var/log/journal/%m.edge-diagnostics`
- Target URL: `--url=${EDGE_LOG_RECEIVER_URL}` (read from `/etc/edge-baseline/heartbeat.conf`)
- Cursor/state: `--save-state` (default path `/var/lib/systemd/journal-upload/state`)
- Restart policy: `Restart=on-failure` with `StartLimitIntervalSec=0` (retries indefinitely through outages)

Check status and logs:

```bash
systemctl status systemd-journal-upload.service --no-pager
journalctl -u systemd-journal-upload.service --no-pager --since today
```

### 2.1 Placeholder URL (not configured yet)

If `EDGE_LOG_RECEIVER_URL` is still the placeholder `https://log-receiver.example.internal:19532`, the receiver is not configured. This is expected in a fresh install.

```bash
sudo grep '^EDGE_LOG_RECEIVER_URL=' /etc/edge-baseline/heartbeat.conf
```

To configure:

1. Edit `/etc/edge-baseline/heartbeat.conf` and set the real receiver URL provided by operations.
2. Restart the uploader:
   ```bash
   sudo systemctl restart systemd-journal-upload.service
   ```
3. Confirm it picked up the config:
   ```bash
   systemctl status systemd-journal-upload.service --no-pager
   journalctl -u systemd-journal-upload.service --no-pager -n 50
   ```

The conffile `/etc/edge-baseline/heartbeat.conf` is preserved on package upgrade.

### 2.2 Restart counter climbing during outage

A climbing restart counter while the receiver is known-down is **normal**. `Restart=on-failure` with `StartLimitIntervalSec=0` means the uploader retries indefinitely through outages. This is not by itself a fault; confirm the receiver outage and watch for recovery after the receiver returns.

## 3. Receiver reachability and TLS

From the device (or a host on the same path), verify the configured receiver endpoint.

```bash
# Confirm configured URL
sudo grep '^EDGE_LOG_RECEIVER_URL=' /etc/edge-baseline/heartbeat.conf

# DNS resolution (replace with the configured receiver hostname)
getent hosts log-receiver.example.internal

# TCP/TLS reachability (replace host/port with configured values)
curl -v --connect-timeout 5 https://log-receiver.example.internal:19532/ 2>&1 | tail -n 40
```

Check:
- **DNS:** hostname resolves. If not, fix DNS/resolver path (see Device unreachable runbook, network checks).
- **Port 19532 reachable:** connection established. If blocked, check firewall/routing/VPN.
- **TLS certificate valid / not expired:** certificate errors will block upload. Check device time first (`chronyc tracking`, `timedatectl`) because wrong clock causes false TLS failures.

Receiver side expectations (for the operator owning the receiver):
- Receiver must run `systemd-journal-remote` with real certificates.
- A plain HTTP test rig is **CI-only, never production**. Do not "fix" TLS errors by switching production to plain HTTP.

## 4. Cursor / state file

The uploader cursor is stored at:

```bash
ls -l /var/lib/systemd/journal-upload/state
```

- **Do not hand-edit or casually delete this file.** Deletion causes duplicate resend of already-uploaded entries.
- If the file is missing after an intentional cleanup, the uploader may resend old entries; coordinate with the receiver owner.
- If the file is corrupt (uploader logs indicate parse/read errors), stop the uploader, preserve a copy for evidence, then remove/replace only under operator direction:
  ```bash
  sudo systemctl stop systemd-journal-upload.service
  sudo cp -a /var/lib/systemd/journal-upload/state /tmp/journal-upload.state.bak.$(date +%s)
  # only after confirmation:
  # sudo rm -f /var/lib/systemd/journal-upload/state
  sudo systemctl start systemd-journal-upload.service
  ```

## 5. End-to-end test

After fixing config/connectivity, generate a known log entry and confirm it arrives.

```bash
sudo systemctl start edge-housekeeping.service
```

Then:
- On the device, confirm the run was logged locally:
  ```bash
  journalctl --namespace=edge-diagnostics -u edge-housekeeping.service --no-pager --since "5 min ago"
  ```
- On the receiver, confirm the same housekeeping entry arrived for `edge-sim-01` (receiver-side check depends on the central stack; ask the receiver operator to confirm by hostname/time window).

If local entry exists but receiver does not receive it within the expected window, return to steps 2-4 and capture uploader logs.

## 6. Pitfalls

- **Wrong journal namespace:** Uploader and local checks must use the `edge-diagnostics` namespace/directory. Default journal is **not** forwarded (data minimisation / DSGVO). Do not "fix" by widening `--directory` to the whole journal.
- **Rate limiting:** Journald namespace limits are `RateLimitBurst=200` per `30s`. A log flood can be suppressed; suppressed messages are not delivered later.
- **Rotation / disk cap:** Namespace storage is persistent with `SystemMaxUse=100M`, `SystemKeepFree=200M`. Old entries can be rotated away under pressure. Check:
  ```bash
  df -h
  journalctl --namespace=edge-diagnostics --disk-usage
  ```
- **Do not delete the cursor state file casually.** Deletion = duplicate resend.
- **Do not widen forwarding scope.** Only `edge-diagnostics` is allowed to leave the device.
- **Placeholder URL:** `https://log-receiver.example.internal:19532` means "not configured yet", not a reachable production endpoint.
- **TLS test rigs:** Plain HTTP receiver setups are for CI only. Production requires real certificates.

## Evidence bundle (attach to ticket)

```bash
date -Is
hostnamectl
sudo grep '^EDGE_LOG_RECEIVER_URL=' /etc/edge-baseline/heartbeat.conf
systemctl status systemd-journal-upload.service --no-pager
journalctl -u systemd-journal-upload.service --no-pager -n 200
journalctl --namespace=edge-diagnostics -u edge-heartbeat.service --no-pager --since today
journalctl --namespace=edge-diagnostics -u edge-housekeeping.service --no-pager --since "1 hour ago"
ls -l /var/lib/systemd/journal-upload/state
ls /var/log/journal/*edge-diagnostics*
df -h
journalctl --namespace=edge-diagnostics --disk-usage
chronyc tracking
timedatectl
getent hosts log-receiver.example.internal
```

Also attach:
- Configured receiver URL (redact secrets if any; normally none in URL).
- Receiver-side confirmation (received/not received, last timestamp seen).
- Any config change made (who/when/what).