#!/usr/bin/env bats
# Stage 1.1 smoke suite: proves the test environment itself (host, amd64
# container, arm64 container under QEMU) before real unit/script tests land
# in later stages. Keep these tests environment-only and fast.

@test "environment is Linux" {
  run uname -s
  [ "$status" -eq 0 ]
  [ "$output" = "Linux" ]
}

@test "systemd is installed" {
  command -v systemctl
  run systemctl --version
  [ "$status" -eq 0 ]
}

@test "repository layout exists" {
  [ -d units ]
  [ -d scripts ]
  [ -d debian ]
  [ -d tests ]
  [ -d docs ]
  [ -f Makefile ]
  [ -f Dockerfile ]
}
