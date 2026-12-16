#!/usr/bin/env bash
# time-sync-check: verify the system clock is disciplined.
#
# Why: wrong time breaks TLS validation, signature checks and log
# correlation on an unattended gateway. Uses chrony when available
# (offset from `chronyc tracking`, threshold 1s), falls back to
# systemd-timesyncd state via timedatectl. Exit 1 = clock not trusted
# (visible as a failed unit in the journal; the watchdog/timer keeps
# re-checking, chrony itself keeps trying to sync in the background).
set -euo pipefail

THRESHOLD_SEC="${EDGE_TIME_OFFSET_MAX_SEC:-1}"
if [[ ! "$THRESHOLD_SEC" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  echo "[time-sync-check] WARN: invalid EDGE_TIME_OFFSET_MAX_SEC='$THRESHOLD_SEC', using 1" >&2
  THRESHOLD_SEC=1
fi

offset_ok() {
  local offset="$1"
  awk -v v="$offset" -v t="$THRESHOLD_SEC" \
    'BEGIN { d = (v < 0 ? -v : v); exit !(d < t) }'
}

if [[ -n "${EDGE_CHRONYC_CMD:-}" ]] || command -v chronyc >/dev/null 2>&1; then
  output="$(bash -c "${EDGE_CHRONYC_CMD:-chronyc tracking}" 2>/dev/null || true)"
  # A clock that merely has a small offset is not trusted unless chronyd
  # reports itself synchronised (Leap status Normal, stratum > 0).
  leap="$(printf '%s\n' "$output" | sed -nE 's/.*Leap status[[:space:]]*:[[:space:]]*(.+)$/\1/p' | head -n 1)"
  stratum="$(printf '%s\n' "$output" | sed -nE 's/.*Stratum[[:space:]]*:[[:space:]]*([0-9]+).*/\1/p' | head -n 1)"
  if [[ -z "$leap" || -z "$stratum" ]]; then
    echo "[time-sync-check] WARN: chronyc output missing Leap status/Stratum (not trusted)" >&2
    exit 1
  fi
  if [[ "$leap" != Normal* ]]; then
    echo "[time-sync-check] WARN: chrony not synchronised (Leap status: $leap)" >&2
    exit 1
  fi
  if [[ "$stratum" -eq 0 ]]; then
    echo "[time-sync-check] WARN: chrony stratum 0 (not synchronised)" >&2
    exit 1
  fi
  offset="$(printf '%s\n' "$output" | sed -nE 's/.*System time[[:space:]]*:[[:space:]]*(-?[0-9.]+) seconds.*/\1/p' | head -n 1)"
  if [[ -n "$offset" ]] && offset_ok "$offset"; then
    echo "[time-sync-check] ok: chrony offset ${offset}s (threshold ${THRESHOLD_SEC}s)"
    exit 0
  fi
  echo "[time-sync-check] WARN: chrony offset '${offset:-unknown}'s not within ${THRESHOLD_SEC}s" >&2
  exit 1
fi

# Fallback: systemd-timesyncd state.
if command -v timedatectl >/dev/null 2>&1; then
  sync_state="$(timedatectl show -p NTPSynchronized --value 2>/dev/null || true)"
  if [[ "$sync_state" == "yes" ]]; then
    echo "[time-sync-check] ok: NTPSynchronized=yes (timesyncd)"
    exit 0
  fi
fi

echo "[time-sync-check] WARN: no usable synchronized clock (chronyc/timesyncd unavailable or not synced)" >&2
exit 1
