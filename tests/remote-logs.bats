#!/usr/bin/env bats
# Stage 1.5 remote-logs config/behaviour tests. Config-presence checks run
# anywhere; the rate-limit flood test needs the privileged systemd test
# container with the journald drop-ins installed (make test-remote-logs),
# where it skips itself otherwise.

@test "all four units log into the edge-diagnostics namespace" {
  for unit in edge-heartbeat edge-housekeeping edge-network-watchdog edge-time-sync-check; do
    grep -q '^LogNamespace=edge-diagnostics$' "units/${unit}.service"
  done
}

@test "journald default-namespace limits are shipped" {
  grep -q '^Storage=persistent$' config/journald.conf
  grep -q '^SystemMaxUse=' config/journald.conf
  grep -q '^RateLimitBurst=' config/journald.conf
}

@test "journald edge-diagnostics namespace limits are shipped" {
  grep -q '^Storage=persistent$' config/journald-namespace.conf
  grep -q '^SystemMaxUse=' config/journald-namespace.conf
  grep -q '^RateLimitIntervalSec=30s$' config/journald-namespace.conf
  grep -q '^RateLimitBurst=200$' config/journald-namespace.conf
}

@test "systemd-journal-upload override points at the namespace directory and a configurable URL" {
  grep -q -- '--directory=/var/log/journal/%m.edge-diagnostics' config/journal-upload-override.conf
  grep -q -- '--url=\${EDGE_LOG_RECEIVER_URL}' config/journal-upload-override.conf
  grep -q '^EDGE_LOG_RECEIVER_URL=' config/edge-baseline.conf
}

setup_namespace_flood() {
  if [ "$(ps -p 1 -o comm= 2>/dev/null | tr -d ' ')" != "systemd" ] || [ ! -f /.dockerenv ] || [ ! -f "/etc/systemd/journald@edge-diagnostics.conf.d/edge-baseline.conf" ]; then
    skip "needs systemd container with the namespace config installed (run via 'make test-remote-logs')"
  fi
}

@test "RateLimitBurst=200/30s suppresses a flood under the real journald instance" {
  setup_namespace_flood

  cat > /etc/systemd/system/edge-flood-test.service <<'EOF'
[Service]
Type=oneshot
LogNamespace=edge-diagnostics
ExecStart=/bin/sh -c 'i=0; while [ $i -lt 3000 ]; do echo flood-line-$i; i=$((i+1)); done'
EOF
  systemctl daemon-reload
  run systemctl start edge-flood-test.service
  [ "$status" -eq 0 ]
  sleep 2

  run bash -c "journalctl --namespace=edge-diagnostics -u edge-flood-test.service --no-pager | grep -c flood-line"
  [ "$status" -eq 0 ]
  # 3000 lines sent; the 200/30s limit must cut this down hard. Threshold
  # has a wide margin (observed ~750 in manual verification) to avoid
  # flakiness while still proving suppression, not just "fewer than sent".
  [ "$output" -lt 1500 ]
  [ "$output" -gt 0 ]
}
