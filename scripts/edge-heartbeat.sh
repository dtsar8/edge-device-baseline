#!/usr/bin/env bash
# edge-heartbeat: demo service proving Type=notify + WatchdogSec semantics.
# Sends sd_notify READY once, then WATCHDOG=1 every EDGE_HEARTBEAT_INTERVAL_SEC
# seconds. If the process hangs (e.g. SIGSTOP), systemd's watchdog detects the
# missing pings and restarts the service (see tests/watchdog.bats).
set -euo pipefail

INTERVAL="${EDGE_HEARTBEAT_INTERVAL_SEC:-3}"

notify() {
  # No-op outside systemd (NOTIFY_SOCKET unset), e.g. manual shell runs.
  if [[ -n "${NOTIFY_SOCKET:-}" ]]; then
    systemd-notify --status="$1" "$2"
  fi
}

notify_watchdog() {
  # Watchdog ping is a plain sd_notify message, not a systemd-notify flag.
  # A transient ping failure must not kill the loop: if pings keep failing,
  # systemd's watchdog timeout restarts the service anyway.
  if [[ -n "${NOTIFY_SOCKET:-}" ]]; then
    systemd-notify WATCHDOG=1 || true
  fi
}

trap 'echo "edge-heartbeat stopping"; exit 0' TERM INT

notify "edge-heartbeat ready" --ready
echo "edge-heartbeat ready (interval=${INTERVAL}s)"

while true; do
  notify_watchdog
  sleep "$INTERVAL"
done
