# Test container for edge-device-baseline (stage 1.1).
# Debian bookworm with systemd as PID 1 — used for bats tests on amd64 and
# arm64 (QEMU user-mode in CI). See docs/adr/0001-test-environment.md for
# what this environment can and cannot prove.
FROM debian:bookworm-slim

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      systemd \
      systemd-sysv \
      dbus \
      bats \
      shellcheck \
      procps \
      iproute2 \
      iputils-ping \
 && rm -rf /var/lib/apt/lists/*

# systemd containers conventionally stop with SIGRTMIN+3
STOPSIGNAL SIGRTMIN+3

CMD ["/sbin/init"]
