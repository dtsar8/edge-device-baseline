#!/usr/bin/env bats
# Stage 1.3 time-sync check: chronyc is stubbed via EDGE_CHRONYC_CMD.

@test "chrony offset within threshold passes" {
  export EDGE_CHRONYC_CMD="printf 'Leap status: Normal\nStratum: 3\nSystem time: 0.000123 seconds fast\n'"
  run bash scripts/time-sync-check.sh
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: chrony offset 0.000123s"* ]]
}

@test "chrony offset beyond threshold fails" {
  export EDGE_CHRONYC_CMD="printf 'Leap status: Normal\nStratum: 3\nSystem time: 2.500000 seconds slow\n'"
  run bash scripts/time-sync-check.sh
  [ "$status" -eq 1 ]
  [[ "$output" == *"WARN"* ]]
}

@test "no chrony output fails closed" {
  export EDGE_CHRONYC_CMD="true"
  run bash scripts/time-sync-check.sh
  [ "$status" -eq 1 ]
}

@test "negative offset within threshold passes" {
  export EDGE_CHRONYC_CMD="printf 'Leap status: Normal\nStratum: 2\nSystem time: -0.500000 seconds slow\n'"
  run bash scripts/time-sync-check.sh
  [ "$status" -eq 0 ]
}

@test "unsynchronised chronyd fails despite small offset" {
  export EDGE_CHRONYC_CMD="printf 'Leap status: Not synchronised\nStratum: 0\nSystem time: 0.100000 seconds fast\n'"
  run bash scripts/time-sync-check.sh
  [ "$status" -eq 1 ]
  [[ "$output" == *"not synchronised"* ]] || [[ "$output" == *"stratum 0"* ]]
}

@test "timedatectl fallback passes when NTPSynchronized=yes" {
  if command -v chronyc >/dev/null 2>&1; then
    skip "chronyc present on this host; fallback branch unreachable"
  fi
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/timedatectl" <<'STUB'
#!/usr/bin/env bash
echo "${FAKE_NTP_SYNC:-yes}"
STUB
  chmod +x "$BATS_TEST_TMPDIR/bin/timedatectl"
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" FAKE_NTP_SYNC=yes bash scripts/time-sync-check.sh
  [ "$status" -eq 0 ]
  [[ "$output" == *"NTPSynchronized=yes"* ]]
}

@test "timedatectl fallback fails when NTPSynchronized=no" {
  if command -v chronyc >/dev/null 2>&1; then
    skip "chronyc present on this host; fallback branch unreachable"
  fi
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/timedatectl" <<'STUB'
#!/usr/bin/env bash
echo "${FAKE_NTP_SYNC:-no}"
STUB
  chmod +x "$BATS_TEST_TMPDIR/bin/timedatectl"
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" FAKE_NTP_SYNC=no bash scripts/time-sync-check.sh
  [ "$status" -eq 1 ]
}

@test "chrony output without Leap/Stratum lines fails closed" {
  export EDGE_CHRONYC_CMD="echo 'System time     : 0.000100 seconds fast'"
  run bash scripts/time-sync-check.sh
  [ "$status" -eq 1 ]
  [[ "$output" == *"missing Leap"* ]]
}
