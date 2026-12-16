#!/usr/bin/env bash
# housekeeping: periodic cleanup job run by edge-housekeeping.timer.
# Intentionally boring and idempotent: remove stale project temp files and
# warn (to the journal) when disk space gets low. No other side effects.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/lib-edge.sh"
export EDGE_LOG_TAG=housekeeping

edge_acquire_lock "${EDGE_HOUSEKEEPING_LOCK:-/var/lib/edge-baseline-housekeeping/housekeeping.lock}"

find /tmp -maxdepth 1 -name 'edge-baseline-*' -mtime +7 -delete 2>/dev/null || true

avail_pct="$(df --output=pcent / 2>/dev/null | tail -n 1 | tr -d ' %')"
if [[ -n "$avail_pct" && "$avail_pct" -lt 10 ]]; then
  edge_log "WARNING: only ${avail_pct}% disk space free on /" >&2
fi

edge_log "housekeeping done at $(date -Is)"
