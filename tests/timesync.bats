#!/usr/bin/env bats
# Stage 1.3 time-sync check: chronyc is stubbed via EDGE_CHRONYC_CMD.

@test "chrony offset within threshold passes" {
  export EDGE_CHRONYC_CMD="echo 'System time     : 0.000123 seconds fast'"
  run bash scripts/time-sync-check.sh
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok: chrony offset 0.000123s"* ]]
}

@test "chrony offset beyond threshold fails" {
  export EDGE_CHRONYC_CMD="echo 'System time     : 2.500000 seconds slow'"
  run bash scripts/time-sync-check.sh
  [ "$status" -eq 1 ]
  [[ "$output" == *"WARN"* ]]
}

@test "no chrony output fails closed" {
  export EDGE_CHRONYC_CMD="true"
  run bash scripts/time-sync-check.sh
  [ "$status" -eq 1 ]
}
