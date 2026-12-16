#!/usr/bin/env bats
# Stage 1.3 network-watchdog scenarios. Pure logic tests: every external
# check/action is stubbed through EDGE_* env vars (see network-watchdog.sh),
# so these run on the host and in plain/QEMU containers without systemd.

setup() {
  export EDGE_WATCHDOG_STATE="$BATS_TEST_TMPDIR/state"
  export EDGE_NOW_EPOCH=1700000000
  export EDGE_GATEWAY=192.0.2.1
  export LOG="$BATS_TEST_TMPDIR/cmds.log"
  export EDGE_RECONNECT_CMD="echo reconnect >> $LOG"
  export EDGE_NM_RESTART_CMD="echo nm-restart >> $LOG"
  export EDGE_REBOOT_CMD="echo reboot >> $LOG"
  # Default: everything healthy.
  export EDGE_LINK_CHECK="true"
  export EDGE_GW_CHECK="true"
  export EDGE_DNS_CHECK="true"
}

seed_state() {
  # seed_state <failures> <next_allowed> <reboots>
  printf 'failures=%s\nnext_allowed=%s\nreboots=%s\n' "$1" "$2" "$3" > "$EDGE_WATCHDOG_STATE"
}

state_value() {
  grep "^$1=" "$EDGE_WATCHDOG_STATE" | cut -d= -f2-
}

run_watchdog() {
  run bash scripts/network-watchdog.sh
}

@test "healthy: no escalation commands, counter stays zero" {
  run_watchdog
  [ "$status" -eq 0 ]
  [[ "$output" == *"connectivity ok"* ]]
  [ ! -f "$LOG" ]
  [ "$(state_value failures)" = "0" ]
}

@test "no link: first failure triggers reconnect (level 1)" {
  export EDGE_LINK_CHECK="false"
  run_watchdog
  [ "$status" -eq 0 ]
  [[ "$output" == *"class=link"* ]]
  [ "$(cat "$LOG")" = "reconnect" ]
  [ "$(state_value failures)" = "1" ]
}

@test "no gateway: first failure triggers reconnect (level 1)" {
  export EDGE_GW_CHECK="false"
  run_watchdog
  [ "$status" -eq 0 ]
  [[ "$output" == *"class=gateway"* ]]
  [ "$(cat "$LOG")" = "reconnect" ]
}

@test "no DNS: first failure triggers reconnect (level 1)" {
  export EDGE_DNS_CHECK="false"
  run_watchdog
  [ "$status" -eq 0 ]
  [[ "$output" == *"class=dns"* ]]
  [ "$(cat "$LOG")" = "reconnect" ]
}

@test "recovery resets the failure counter without actions" {
  seed_state 2 0 ""
  run_watchdog
  [ "$status" -eq 0 ]
  [[ "$output" == *"recovered"* ]]
  [ ! -f "$LOG" ]
  [ "$(state_value failures)" = "0" ]
}

@test "third consecutive failure restarts NetworkManager (level 2)" {
  seed_state 2 0 ""
  export EDGE_GW_CHECK="false"
  run_watchdog
  [ "$status" -eq 0 ]
  [[ "$output" == *"level=2"* ]]
  [ "$(cat "$LOG")" = "nm-restart" ]
  [ "$(state_value failures)" = "3" ]
}

@test "sixth consecutive failure reboots once (level 3)" {
  seed_state 5 0 ""
  export EDGE_LINK_CHECK="false"
  run_watchdog
  [ "$status" -eq 0 ]
  [[ "$output" == *"level=3 (reboot)"* ]]
  [ "$(cat "$LOG")" = "reboot" ]
  [ "$(state_value reboots)" = "1700000000" ]
}

@test "reboot-loop protection: third reboot within an hour is halted" {
  seed_state 9 0 "1699999900,1699999800"
  export EDGE_LINK_CHECK="false"
  run_watchdog
  [ "$status" -eq 0 ]
  [[ "$output" == *"loop protection"* ]]
  [ ! -f "$LOG" ]
}

@test "backoff window skips checks entirely" {
  seed_state 1 1700000600 ""
  export EDGE_LINK_CHECK="false"
  run_watchdog
  [ "$status" -eq 0 ]
  [[ "$output" == *"backoff"* ]]
  [ ! -f "$LOG" ]
  [ "$(state_value failures)" = "1" ]
}
