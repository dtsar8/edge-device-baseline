#!/usr/bin/env bash
# network-watchdog: connectivity checks with escalating recovery actions.
#
# Detection order: link up -> default gateway reachable -> DNS resolves.
# Escalation (persisted failure counter in the state file):
#   failures 1-2 : reconnect (EDGE_RECONNECT_CMD)
#   failures 3-5 : restart NetworkManager (EDGE_NM_RESTART_CMD)
#   failures 6+  : reboot (EDGE_REBOOT_CMD) — guarded by reboot-loop
#                  protection: at most 2 reboots per hour, then escalation
#                  halts and logs an error instead of rebooting again.
# Between runs a backoff window applies (60s / 300s / 900s by level).
#
# All external commands are overridable via EDGE_* env vars, which is how the
# bats suite simulates link/gateway/DNS failures without real hardware.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/lib-edge.sh"

STATE_FILE="${EDGE_WATCHDOG_STATE:-/var/lib/edge-baseline-watchdog/network-watchdog.state}"
NOW="${EDGE_NOW_EPOCH:-$(date +%s)}"
NTP_HOST="${EDGE_NTP_HOST:-ntp.example.internal}"
LINK_CHECK="${EDGE_LINK_CHECK:-ip link show | grep -q 'state UP'}"
RECONNECT_CMD="${EDGE_RECONNECT_CMD:-nmcli networking on}"
NM_RESTART_CMD="${EDGE_NM_RESTART_CMD:-systemctl restart NetworkManager}"
REBOOT_CMD="${EDGE_REBOOT_CMD:-systemctl reboot}"

failures=0
next_allowed=0
reboots=""

log() { EDGE_LOG_TAG=network-watchdog edge_log "$@"; }

valid_uint() { [[ "$1" =~ ^[0-9]+$ ]]; }

load_state() {
  [[ -f "$STATE_FILE" ]] || return 0
  # Corrupt values must never wedge the watchdog: log and reset the field.
  while IFS='=' read -r key value || [[ -n "${key:-}" ]]; do
    case "$key" in
      failures)
        if valid_uint "$value"; then failures=$((10#$value));
        else log "ERROR: corrupt failures value '$value' in state file; resetting to 0"; failures=0; fi ;;
      next_allowed)
        if valid_uint "$value"; then next_allowed=$((10#$value));
        else log "ERROR: corrupt next_allowed value '$value' in state file; resetting to 0"; next_allowed=0; fi ;;
      reboots)
        reboots=""
        local old_ifs="$IFS" ts
        IFS=','
        # shellcheck disable=SC2086 # intentional word splitting on commas
        for ts in $value; do
          if valid_uint "$ts"; then
            ts=$((10#$ts))
            reboots="${reboots:+$reboots,}$ts"
          else
            log "ERROR: dropping corrupt reboot timestamp '$ts' from state"
          fi
        done
        IFS="$old_ifs" ;;
    esac
  done < "$STATE_FILE"
}

save_state() {
  mkdir -p "$(dirname "$STATE_FILE")"
  printf 'failures=%s\nnext_allowed=%s\nreboots=%s\n' \
    "$failures" "$next_allowed" "$reboots" > "$STATE_FILE"
}

check_gateway() {
  local gateway="${EDGE_GATEWAY:-}"
  if [[ -z "$gateway" ]]; then
    gateway="$(ip route show default 2>/dev/null | awk '/default/ {print $3; exit}')"
  fi
  [[ -n "$gateway" ]] || return 1
  if [[ -n "${EDGE_GW_CHECK:-}" ]]; then
    bash -c "$EDGE_GW_CHECK" >/dev/null 2>&1
  else
    ping -c 1 -W 2 "$gateway" >/dev/null 2>&1
  fi
}

classify_failure() {
  # Echoes the failure class, or "ok". First failing check wins.
  if ! bash -c "$LINK_CHECK" >/dev/null 2>&1; then
    echo "link"
  elif ! check_gateway; then
    echo "gateway"
  elif ! bash -c "${EDGE_DNS_CHECK:-getent hosts $NTP_HOST}" >/dev/null 2>&1; then
    echo "dns"
  else
    echo "ok"
  fi
}

prune_reboots() {
  # Keep only reboot timestamps inside the last hour relative to NOW.
  local kept="" ts
  local old_ifs="$IFS"
  IFS=','
  for ts in $reboots; do
    [[ -n "$ts" ]] || continue
    if (( NOW - ts < 3600 )); then
      kept="${kept:+$kept,}$ts"
    fi
  done
  IFS="$old_ifs"
  reboots="$kept"
}

run_cmd() {
  log "running: $1"
  bash -c "$1" || log "ERROR: command failed: $1"
}

main() {
  edge_acquire_lock "${EDGE_WATCHDOG_LOCK:-$(dirname "$STATE_FILE")/network-watchdog.lock}"
  load_state

  if (( NOW < next_allowed )); then
    log "backoff active until epoch $next_allowed (now=$NOW); skipping checks"
    return 0
  fi

  local failure_class
  failure_class="$(classify_failure)"

  if [[ "$failure_class" == "ok" ]]; then
    if (( failures > 0 )); then
      log "recovered after $failures failure(s); resetting counter"
    fi
    failures=0
    next_allowed=0
    prune_reboots
    save_state
    log "connectivity ok"
    return 0
  fi

  failures=$((failures + 1))
  prune_reboots

  local delay action_cmd=""
  if (( failures <= 2 )); then
    delay=60
    log "WARN: connectivity failure class=$failure_class failures=$failures level=1 (reconnect)"
    action_cmd="$RECONNECT_CMD"
  elif (( failures <= 5 )); then
    delay=300
    log "WARN: connectivity failure class=$failure_class failures=$failures level=2 (restart NetworkManager)"
    action_cmd="$NM_RESTART_CMD"
  else
    delay=900
    local reboot_count=0
    if [[ -n "$reboots" ]]; then
      reboot_count="$(printf '%s' "$reboots" | tr ',' '\n' | grep -c . || true)"
    fi
    if (( reboot_count >= 2 )); then
      log "ERROR: connectivity failure class=$failure_class failures=$failures level=3 HALTED by reboot-loop protection (${reboot_count} reboots within 1h); not rebooting again"
    else
      log "WARN: connectivity failure class=$failure_class failures=$failures level=3 (reboot)"
      reboots="${reboots:+$reboots,}$NOW"
      action_cmd="$REBOOT_CMD"
    fi
  fi

  next_allowed=$((NOW + delay))
  # Persist BEFORE running the escalation action: if the action is a reboot,
  # the timestamp must already be on disk or the loop protection resets
  # on every boot and never engages.
  save_state
  if [[ -n "$action_cmd" ]]; then
    run_cmd "$action_cmd"
  fi
  log "state saved: failures=$failures next_allowed=$next_allowed reboots=[$reboots]"
}

main "$@"
