#!/usr/bin/env bash
# housekeeping: periodic cleanup job run by edge-housekeeping.timer.
# Intentionally boring and idempotent: remove stale project temp files and
# warn (to the journal) when disk space gets low. No other side effects.
set -euo pipefail

find /tmp -maxdepth 1 -name 'edge-baseline-*' -mtime +7 -delete 2>/dev/null || true

avail_pct="$(df --output=pcent / 2>/dev/null | tail -n 1 | tr -d ' %')"
if [[ -n "$avail_pct" && "$avail_pct" -lt 10 ]]; then
  echo "WARNING: only ${avail_pct}% disk space free on /" >&2
fi

echo "housekeeping done at $(date -Is)"
