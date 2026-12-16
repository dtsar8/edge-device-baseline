#!/usr/bin/env bash
# Shared helpers for edge-baseline scripts. Source this file from other
# scripts; do not execute it directly.
#
# Usage:
#   SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
#   # shellcheck source=/dev/null
#   source "$SCRIPT_DIR/lib-edge.sh"
#   edge_log "message"
#   edge_acquire_lock /var/lib/<service-state-dir>/<name>.lock   # oneshot scripts
# shellcheck shell=bash

# edge_log <message...>
# One log line to stdout (the journal when run under systemd), prefixed
# with EDGE_LOG_TAG (default: edge-baseline).
edge_log() {
  local tag="${EDGE_LOG_TAG:-edge-baseline}"
  printf '[%s] %s\n' "$tag" "$*"
}

# edge_acquire_lock <lockfile>
# Exclusive non-blocking flock held on FD 9 for the process lifetime.
# If another instance already holds it, log and exit 0 (skip this run) —
# intended for timer-driven oneshots that must never overlap. Long-running
# services guarded by systemd itself do not need a lock.
edge_acquire_lock() {
  local lock_file="${1:?edge_acquire_lock: lock file path required}"
  mkdir -p "$(dirname "$lock_file")"
  exec 9>"$lock_file"
  if ! flock -n 9; then
    edge_log "another instance holds lock $lock_file; skipping this run"
    exit 0
  fi
}
