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
echo "== install $DEB (maintainer scripts must enable timers themselves)"
dpkg -i "$DEB"
test -f /lib/systemd/system/edge-heartbeat.service
test -x /usr/lib/edge-baseline/network-watchdog.sh
test -f /etc/edge-baseline/heartbeat.conf
test -f /etc/chrony/conf.d/edge-baseline.conf

# No manual `systemctl enable` here: this is the actual postinst behaviour
# under test, not a precondition we set up ourselves.
systemctl is-enabled edge-housekeeping.timer edge-network-watchdog.timer edge-time-sync-check.timer
echo "timers auto-enabled by postinst: confirmed"

# The heartbeat demo service must NOT be auto-enabled/started by the package.
if systemctl is-enabled edge-heartbeat.service 2>/dev/null | grep -qv '^disabled$'; then
  echo "FAIL: edge-heartbeat.service must not be enabled by the package" >&2
  exit 1
fi
if systemctl is-active --quiet edge-heartbeat.service; then
  echo "FAIL: edge-heartbeat.service must not be started by the package" >&2
  exit 1
fi
echo "heartbeat service correctly left disabled/stopped: confirmed"

echo "== start heartbeat manually, then edit both conffiles"
systemctl start edge-heartbeat.service
systemctl is-active --quiet edge-heartbeat.service

echo 'EDGE_HEARTBEAT_INTERVAL_SEC=99' >> /etc/edge-baseline/heartbeat.conf
echo '# admin-local-note' >> /etc/chrony/conf.d/edge-baseline.conf

echo "== upgrade (reinstall same .deb): both edited conffiles must survive"
dpkg -i "$DEB"
grep -q 'EDGE_HEARTBEAT_INTERVAL_SEC=99' /etc/edge-baseline/heartbeat.conf
grep -q '# admin-local-note' /etc/chrony/conf.d/edge-baseline.conf
echo "conffiles preserved across upgrade (heartbeat + chrony)"

# Re-reinstalling a package does not change its maintainer-script "upgrade"
# argument the way a version bump would; this still proves dpkg registered
# both files as conffiles (an unregistered file would simply be overwritten).

systemctl start edge-housekeeping.service
[ "$(systemctl show -p Result --value edge-housekeeping.service)" = "success" ]
echo "housekeeping oneshot from package: success"

echo "== remove (not purge): units/scripts go, conffiles stay, heartbeat is stopped"
dpkg -r edge-baseline
test ! -e /lib/systemd/system/edge-heartbeat.service
test ! -e /usr/lib/edge-baseline/network-watchdog.sh
test -f /etc/edge-baseline/heartbeat.conf
test -f /etc/chrony/conf.d/edge-baseline.conf
if systemctl is-active --quiet edge-heartbeat.service 2>/dev/null; then
  echo "FAIL: edge-heartbeat.service still active after dpkg -r (unit gone, process orphaned)" >&2
  exit 1
fi
echo "heartbeat stopped on remove despite not being 'enabled': confirmed"
for t in edge-housekeeping.timer edge-network-watchdog.timer edge-time-sync-check.timer; do
  if systemctl is-enabled "$t" >/dev/null 2>&1; then
    echo "FAIL: $t still enabled after dpkg -r" >&2
    exit 1
  fi
done
echo "timers disabled on remove: confirmed"

echo "== purge: conffiles go too"
dpkg -P edge-baseline
test ! -e /etc/edge-baseline/heartbeat.conf
test ! -e /etc/chrony/conf.d/edge-baseline.conf

echo "PASS lifecycle"
