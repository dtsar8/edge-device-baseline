#!/usr/bin/env bats
# Stage 1.4 package metadata checks. Skips unless a .deb was built
# (`make package` produces dist/edge-baseline_*.deb).

setup() {
  DEB="$(ls dist/*.deb 2>/dev/null | head -n 1 || true)"
  if [[ -z "$DEB" ]] || ! command -v dpkg-deb >/dev/null 2>&1; then
    skip "no built package (run 'make package' first)"
  fi
}

@test "package metadata: name and architecture-all" {
  run dpkg-deb -f "$DEB" Package
  [ "$status" -eq 0 ]
  [ "$output" = "edge-baseline" ]

  run dpkg-deb -f "$DEB" Architecture
  [ "$status" -eq 0 ]
  [ "$output" = "all" ]
}

@test "package ships units, scripts and conffile" {
  run dpkg-deb -c "$DEB"
  [ "$status" -eq 0 ]
  [[ "$output" == *"lib/systemd/system/edge-heartbeat.service"* ]]
  [[ "$output" == *"lib/systemd/system/edge-network-watchdog.timer"* ]]
  [[ "$output" == *"usr/lib/edge-baseline/network-watchdog.sh"* ]]
  [[ "$output" == *"etc/edge-baseline/heartbeat.conf"* ]]
  [[ "$output" == *"etc/chrony/conf.d/edge-baseline.conf"* ]]
  # Stage 1.5: journald limits + journal-upload drop-in, all conffiles
  [[ "$output" == *"etc/systemd/journald.conf.d/edge-baseline.conf"* ]]
  [[ "$output" == *"etc/systemd/journald@edge-diagnostics.conf.d/edge-baseline.conf"* ]]
  [[ "$output" == *"etc/systemd/system/systemd-journal-upload.service.d/edge-baseline.conf"* ]]

  tmpdir="$(mktemp -d)"
  run dpkg-deb -e "$DEB" "$tmpdir"
  [ "$status" -eq 0 ]
  run grep -q "/etc/edge-baseline/heartbeat.conf" "$tmpdir/conffiles"
  [ "$status" -eq 0 ]
  run grep -q "/etc/systemd/journald@edge-diagnostics.conf.d/edge-baseline.conf" "$tmpdir/conffiles"
  [ "$status" -eq 0 ]
  run grep -q "/etc/systemd/system/systemd-journal-upload.service.d/edge-baseline.conf" "$tmpdir/conffiles"
  [ "$status" -eq 0 ]
  run grep -q "/etc/systemd/journald.conf.d/edge-baseline.conf" "$tmpdir/conffiles"
  [ "$status" -eq 0 ]
  rm -rf "$tmpdir"
}
