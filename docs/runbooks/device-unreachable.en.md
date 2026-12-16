# Runbook: Device unreachable

**Applies to:** Edge gateway (example: `edge-sim-01`) running the `edge-baseline` stack  
**Audience:** Field technician / on-call operator  
**Scope:** Device does not respond to SSH, does not appear in remote logs, or is otherwise unreachable.

> Clean-room runbook. Use only generic hostnames (`edge-sim-01`), `*.example.internal`, and RFC5737 addresses in notes/tickets. Never paste real customer hostnames, IPs, secrets, or credentials.

## Symptom

- SSH/ping to the device fails from the operations network.
- Fleet view or remote log receiver shows no recent `edge-diagnostics` entries from the device.
- Local users report the machine/gateway is offline.

## Safety first

- **Preserve evidence before any reboot.** Copy logs and the watchdog state file before manual recovery actions.
- **Do not perform repeated manual reboots.** The network watchdog already enforces a reboot limit (max 2 per hour). Repeated manual reboots destroy volatile evidence and can mask the real fault.
- **Do not widen log forwarding scope** to "get more data". Only the `edge-diagnostics` journal namespace is forwarded (data minimisation / DSGVO).
- If the device is in a production cell, coordinate with the responsible operator before power-cycling or disconnecting network cables.

## 1. Check from outside (no device access required)

Collect timestamps — they define when the fault started.

1. **Power / physical:** Is the device powered? Any status LEDs? Fans running?
2. **Link:** Check the switch/router port for link/activity LEDs. Confirm the correct port/VLAN/cable.
3. **Network reachability (from a management host on the same network):**
   ```bash
   ping -c3 <device-management-ip>      # use the documented management address
   ping -c3 <default-gateway-ip>         # confirms the local network path
   ```
4. **Remote logs / fleet signal:** Check the central log receiver for the last `edge-diagnostics` entries from `edge-sim-01`. Note the timestamp of the last heartbeat/housekeeping record. A clean stop (entries stop at a known maintenance window) points to power/shutdown; an abrupt stop points to network, crash, or power loss.
5. **Time correlation:** Compare "last seen" timestamps with local site time. Wrong clocks make correlation misleading (see step 2 time checks).

If the device is reachable over serial console or local terminal, continue with step 2.

## 2. On the device (serial / SSH / local console)

Run the following and save the output as part of the evidence bundle.

### 2.1 Network state

```bash
ip link
ip route
getent hosts ntp.example.internal
resolvectl status || true    # command may be absent on minimal images; do not treat as fatal
```

What to look for:
- Interface down / `NO-CARRIER` -> physical/link problem.
- Missing default route -> DHCP/static route/config problem.
- DNS failure for `ntp.example.internal` or resolver errors -> DNS/upstream problem (affects time sync and log upload).

### 2.2 Service health

```bash
systemctl status edge-network-watchdog.service edge-heartbeat.service NetworkManager.service chrony.service --no-pager
# On some images the NetworkManager unit may be named network-manager.service:
# systemctl status network-manager.service --no-pager
```

Also useful:

```bash
systemctl list-timers edge-network-watchdog.timer edge-time-sync-check.timer --no-pager
df -h
```

### 2.3 Network watchdog logs (edge-diagnostics namespace)

The four `edge-baseline` units (`edge-heartbeat.service`, `edge-housekeeping.service`, `edge-network-watchdog.service` + timer, `edge-time-sync-check.service` + timer) log their **own output** to the `edge-diagnostics` journal namespace.

```bash
journalctl --namespace=edge-diagnostics -u edge-network-watchdog.service --no-pager --since today
```

**Important:** `journalctl -u edge-network-watchdog.service --no-pager` (without `--namespace=edge-diagnostics`) shows only supervisor start/stop lines from the default namespace, not the watchdog's own decisions. The systemd-generated watchdog-timeout message does remain in the default namespace — if you suspect a service watchdog timeout (not the network watchdog script), also check:

```bash
journalctl -u edge-network-watchdog.service --no-pager --since today
```

### 2.4 Watchdog state file (preserve before reboot)

```bash
sudo cp -a /var/lib/edge-baseline-watchdog/network-watchdog.state /tmp/network-watchdog.state.bak
sudo cat /var/lib/edge-baseline-watchdog/network-watchdog.state
```

The state file contains the failure counter, backoff/escalation state, and reboot timestamps. **Preserve/copy it before any manual reboot**; it is key evidence for why the watchdog escalated.

### 2.5 Time sync

Wrong clock breaks TLS certificate validation and makes log correlation unreliable.

```bash
chronyc tracking
timedatectl
```

Expected profile: chrony uses the LAN NTP server `ntp.example.internal` (see chrony profile). Large offset, `Not synchronised`, or unreachable NTP source must be treated as a real fault.

## 3. Decision table — network watchdog escalation

The watchdog checks in order: **link -> default route -> DNS**. It escalates only after checks fail.

| Observed level / evidence | Meaning | Action |
|---|---|---|
| Link check failing (`NO-CARRIER`, interface down) | Physical/connectivity fault; software recovery cannot fix a dead link. | Check cable, port, switch, SFP, power on upstream device. Do not reboot repeatedly. |
| Link up, default route missing | Local network config/DHCP/routing problem. | Check DHCP/static config, VLAN, gateway address. Inspect NetworkManager logs in default namespace if needed: `journalctl -u NetworkManager.service --no-pager --since today`. |
| Link + route OK, DNS failing | Resolver/upstream DNS problem; external names fail but local IP routing may work. | Check resolver config, `resolvectl status \|\| true`, upstream DNS, firewall. Verify `getent hosts ntp.example.internal`. |
| L1: reconnect attempted (`nmcli networking on` / reconnect logged) | Transient network glitch; watchdog tried the least disruptive recovery. | Confirm network recovered. If it repeats, investigate link/DHCP stability. |
| L2: NetworkManager restarted | L1 did not recover connectivity. | Check why NM lost state; inspect `journalctl -u NetworkManager.service --no-pager --since today`. |
| L3: reboot requested/performed (max 2 per hour) | L1/L2 failed; watchdog used last-resort recovery within rate limit. | After boot, preserve state file + logs immediately. Investigate root cause; do not add manual reboots. |
| "loop protection" / watchdog halted, no further reboots | Reboot limit reached (2/hour); watchdog stopped escalating to avoid a boot loop. | **Do not keep rebooting.** Fault is physical or configuration. Escalate with evidence bundle. |
| Disk full (`df -h` shows / or /var full) | Can break logging, state updates, and services. | Free space safely, capture evidence, escalate per disk/runbook policy. |

## 4. When to stop and escalate

Stop local recovery attempts and escalate when:

- Watchdog is in **loop protection** / halted after reboot limit.
- **No link LED** / physical link is dead.
- **Disk full** prevents normal logging or service operation.
- Device reboots but loses connectivity again immediately (configuration/physical fault).
- Time is wildly wrong and NTP source is unreachable (TLS/log correlation cannot be trusted).

Escalate to the responsible operations/network team with a clear fault description and timestamps.

## 5. Evidence bundle (attach to ticket)

Collect before reboot/reimage where possible. Include command output with timestamps.

```bash
date -Is
hostnamectl
ip link
ip route
getent hosts ntp.example.internal
resolvectl status || true
systemctl status edge-network-watchdog.service edge-heartbeat.service NetworkManager.service chrony.service --no-pager
journalctl --namespace=edge-diagnostics -u edge-network-watchdog.service --no-pager -n 200
journalctl -u edge-network-watchdog.service --no-pager -n 200
sudo cat /var/lib/edge-baseline-watchdog/network-watchdog.state
df -h
chronyc tracking
timedatectl
```

Also attach:
- Last-seen timestamp from remote log receiver / fleet view.
- Photo or note of link LEDs / switch port (if physical fault suspected).
- Any manual action taken (who/when/what), especially power cycles.
