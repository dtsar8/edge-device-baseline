#!/usr/bin/env bats
# Stage 1.2 watchdog/integration tests.
# These run ONLY inside the privileged systemd test container (make
# test-watchdog), where units/scripts are already installed to
# /etc/systemd/system and /usr/lib/edge-baseline/. On a host or in a
# plain container they skip themselves.

setup() {
  if [ "$(ps -p 1 -o comm= 2>/dev/null | tr -d ' ')" != "systemd" ] || [ ! -f /.dockerenv ] || [ ! -f /etc/systemd/system/edge-heartbeat.service ]; then
    skip "needs systemd container with installed units (run via 'make test-watchdog')"
  fi
}

@test "heartbeat service starts and is active" {
  run systemctl is-active edge-heartbeat.service
  [ "$status" -eq 0 ]

  run systemctl show -p MainPID --value edge-heartbeat.service
  [ "$status" -eq 0 ]
  [ "$output" -gt 1 ]
}

@test "watchdog restarts heartbeat after SIGSTOP" {
  pid="$(systemctl show -p MainPID --value edge-heartbeat.service)"
  before="$(systemctl show -p NRestarts --value edge-heartbeat.service)"

  kill -STOP "$pid"

  # WatchdogSec=10s in the unit; poll with slack for the restart.
  # Require all three: increased NRestarts, changed MainPID, state active
  # (the new instance passes through "activating" before its READY notify).
  for _ in $(seq 1 30); do
    now_pid="$(systemctl show -p MainPID --value edge-heartbeat.service)"
    now_restarts="$(systemctl show -p NRestarts --value edge-heartbeat.service)"
    now_state="$(systemctl is-active edge-heartbeat.service || true)"
    if [ "$now_restarts" -gt "$before" ] && [ "$now_pid" != "$pid" ] && [ "$now_pid" -gt 1 ] && [ "$now_state" = "active" ]; then
      break
    fi
    sleep 2
  done

  run systemctl is-active edge-heartbeat.service
  [ "$status" -eq 0 ]
  [ "$(systemctl show -p NRestarts --value edge-heartbeat.service)" -gt "$before" ]
}

@test "resource and start limits are configured on the heartbeat unit" {
  run systemctl show -p MemoryMax --value edge-heartbeat.service
  [ "$output" = "67108864" ]
  run systemctl show -p CPUQuotaPerSecUSec --value edge-heartbeat.service
  [ "$output" = "250ms" ]
  run systemctl show -p StartLimitBurst --value edge-heartbeat.service
  [ "$output" = "5" ]
}

@test "watchdog timeout is visible in the journal" {
  # This message is logged by systemd itself (the supervisor noticing the
  # missed WatchdogSec ping), not by the unit's own stdout — it stays in
  # the default namespace even though edge-heartbeat.service has
  # LogNamespace=edge-diagnostics (ADR-0003; verified empirically).
  run journalctl -u edge-heartbeat.service --no-pager
  [ "$status" -eq 0 ]
  [[ "$output" == *"watchdog"* ]] || [[ "$output" == *"Watchdog"* ]]
}

@test "housekeeping timer is enabled and listed" {
  run systemctl is-enabled edge-housekeeping.timer
  [ "$status" -eq 0 ]

  run systemctl list-timers --all --no-legend edge-housekeeping.timer
  [ "$status" -eq 0 ]
  [[ "$output" == *"edge-housekeeping"* ]]
}

@test "housekeeping oneshot completes successfully" {
  run systemctl start edge-housekeeping.service
  [ "$status" -eq 0 ]

  run systemctl show -p Result --value edge-housekeeping.service
  [ "$status" -eq 0 ]
  [ "$output" = "success" ]
}

@test "network watchdog oneshot runs under its sandbox and writes state" {
  run systemctl start edge-network-watchdog.service
  [ "$status" -eq 0 ]
  [ -f /var/lib/edge-baseline-watchdog/network-watchdog.state ]

  run journalctl --namespace=edge-diagnostics -u edge-network-watchdog.service --no-pager
  [ "$status" -eq 0 ]
  [[ "$output" == *"network-watchdog"* ]]
}

@test "time-sync check runs under its sandbox (result recorded honestly)" {
  # In a container without NTP the honest outcome is Result=failure (fail
  # closed); what matters here is that the script executed under the unit's
  # sandbox and reported via the journal.
  systemctl start edge-time-sync-check.service || true

  run systemctl show -p Result --value edge-time-sync-check.service
  [ "$status" -eq 0 ]
  # exit-code is the expected honest outcome without NTP in the container.
  [[ "$output" == "success" || "$output" == "failure" || "$output" == "exit-code" ]]

  run journalctl --namespace=edge-diagnostics -u edge-time-sync-check.service --no-pager
  [ "$status" -eq 0 ]
  [[ "$output" == *"[time-sync-check]"* ]]
}
