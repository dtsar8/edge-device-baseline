#!/usr/bin/env bash
# Package lifecycle test: install -> upgrade (conffile preserved) ->
# remove -> purge. Run inside the privileged systemd test container by
# `make test-package` (needs a built .deb in dist/, see `make package`).
set -euo pipefail

DEB="$(find /repo/dist -maxdepth 1 -name '*.deb' 2>/dev/null | head -n 1 || true)"
if [[ -z "$DEB" ]]; then
  echo "FAIL: no .deb in dist/ (run 'make package' first)" >&2
  exit 2
fi
echo "== install $DEB"
dpkg -i "$DEB"
test -f /lib/systemd/system/edge-heartbeat.service
test -x /usr/lib/edge-baseline/network-watchdog.sh
test -f /etc/edge-baseline/heartbeat.conf
test -f /etc/chrony/conf.d/edge-baseline.conf

systemctl daemon-reload
systemctl enable edge-housekeeping.timer edge-network-watchdog.timer edge-time-sync-check.timer >/dev/null
systemctl is-enabled edge-housekeeping.timer edge-network-watchdog.timer edge-time-sync-check.timer

echo "== admin edits conffile, then upgrade (reinstall same .deb)"
echo 'EDGE_HEARTBEAT_INTERVAL_SEC=99' >> /etc/edge-baseline/heartbeat.conf
dpkg -i "$DEB"
grep -q 'EDGE_HEARTBEAT_INTERVAL_SEC=99' /etc/edge-baseline/heartbeat.conf
echo "conffile preserved across upgrade"

systemctl start edge-housekeeping.service
[ "$(systemctl show -p Result --value edge-housekeeping.service)" = "success" ]
echo "housekeeping oneshot from package: success"

echo "== remove (not purge): units/scripts go, conffile stays"
dpkg -r edge-baseline
test ! -e /lib/systemd/system/edge-heartbeat.service
test ! -e /usr/lib/edge-baseline/network-watchdog.sh
test -f /etc/edge-baseline/heartbeat.conf

echo "== purge: conffile goes too"
dpkg -P edge-baseline
test ! -e /etc/edge-baseline/heartbeat.conf

echo "PASS lifecycle"
