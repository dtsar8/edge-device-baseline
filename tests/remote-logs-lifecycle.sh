#!/usr/bin/env bash
# Remote log forwarding demo/lifecycle test: deliver -> receiver outage ->
# logs keep accumulating locally -> receiver back -> catch-up with no
# gaps. Run inside the privileged systemd test container by
# `make test-remote-logs` (needs units/config already installed there,
# see Makefile). Uses systemd-journal-remote in plain HTTP mode on
# loopback — a test-only shortcut documented in docs/adr/0003-remote-logs.md
# (production terminates TLS on the receiver).
set -euo pipefail

RECEIVER_OUT=/var/log/journal/remote
RECEIVER_LOG=/tmp/remote-logs-test-receiver.log
MID="$(cat /etc/machine-id)"
NS_DIR="/var/log/journal/${MID}.edge-diagnostics"

start_receiver() {
  mkdir -p "$RECEIVER_OUT"
  /lib/systemd/systemd-journal-remote --listen-http=19532 --output="$RECEIVER_OUT/" >>"$RECEIVER_LOG" 2>&1 &
  REMOTE_PID=$!
  for _ in $(seq 1 20); do
    (echo >/dev/tcp/127.0.0.1/19532) 2>/dev/null && return 0
    sleep 0.5
  done
  echo "FAIL: test receiver did not start listening on 19532" >&2
  exit 1
}

remote_count() {
  journalctl --file="$RECEIVER_OUT"/remote-*.journal --no-pager 2>/dev/null | grep -c "$1" || true
}

echo "== start test receiver (plain HTTP, test-only)"
start_receiver

echo "== point the shipped conffile at the loopback test receiver"
# Realistic operator flow: edit EDGE_LOG_RECEIVER_URL in the installed
# /etc/edge-baseline/heartbeat.conf (the Makefile target installs it).
# An Environment= drop-in does NOT reliably override EnvironmentFile
# values (verified empirically: the placeholder won), hence sed here.
sed -i 's|^EDGE_LOG_RECEIVER_URL=.*|EDGE_LOG_RECEIVER_URL=http://127.0.0.1:19532|' /etc/edge-baseline/heartbeat.conf
grep -q '^EDGE_LOG_RECEIVER_URL=http://127.0.0.1:19532$' /etc/edge-baseline/heartbeat.conf
systemctl daemon-reload

write_logtest_unit() {
  local phase="$1"
  cat > /etc/systemd/system/edge-logtest.service <<EOF
[Service]
Type=oneshot
LogNamespace=edge-diagnostics
ExecStart=/bin/sh -c 'echo logtest-${phase}-a; echo logtest-${phase}-b; echo logtest-${phase}-c'
EOF
  systemctl daemon-reload
}

echo "== phase 1: emit while receiver is up, confirm delivery"
write_logtest_unit 1
systemctl start edge-logtest.service
systemctl start systemd-journal-upload.service
for _ in $(seq 1 20); do
  [ "$(remote_count 'logtest-1-')" -ge 3 ] && break
  sleep 1
done
got="$(remote_count 'logtest-1-')"
[ "$got" -ge 3 ] || { echo "FAIL: phase-1 messages never reached the receiver (got $got)" >&2; exit 1; }
echo "phase 1 (receiver up) delivered: confirmed ($got lines)"

echo "== phase 2: kill the receiver, emit more (must not be lost)"
kill "$REMOTE_PID"
wait "$REMOTE_PID" 2>/dev/null || true
sleep 2
write_logtest_unit 2
systemctl start edge-logtest.service
sleep 3
ls "$NS_DIR" >/dev/null
# Assert the buffered content itself (not just that the directory exists):
# phase-2 lines must be readable from the local namespace journal now,
# before any catch-up has had a chance to happen.
journalctl --namespace=edge-diagnostics -u edge-logtest.service --no-pager | grep -q 'logtest-2-a' \
  || { echo "FAIL: phase-2 messages not buffered in local edge-diagnostics journal" >&2; exit 1; }
echo "phase 2 messages buffered in local edge-diagnostics journal while receiver is down: confirmed"

echo "== phase 3: bring the receiver back, confirm catch-up without manual restart"
start_receiver
for _ in $(seq 1 40); do
  [ "$(remote_count 'logtest-2-')" -ge 3 ] && break
  sleep 1
done
got2="$(remote_count 'logtest-2-')"
[ "$got2" -ge 3 ] || { echo "FAIL: phase-2 messages never caught up after receiver came back (got $got2)" >&2; exit 1; }
echo "phase 2 (buffered during outage) caught up after reconnect: confirmed ($got2 lines)"

echo "== sanity: default-namespace journalctl for the demo unit does not show its own log lines"
if journalctl -u edge-logtest.service --no-pager 2>/dev/null | grep -q 'logtest-1-a'; then
  echo "FAIL: edge-logtest.service output leaked into the default namespace" >&2
  exit 1
fi
echo "namespace isolation (DSGVO scoping) holds: confirmed"

echo "PASS remote-logs lifecycle"
