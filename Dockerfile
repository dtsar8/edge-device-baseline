# Test container for edge-device-baseline.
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
      systemd-journal-remote \
 && rm -rf /var/lib/apt/lists/*

# debian:bookworm-slim ships /usr/sbin/policy-rc.d returning 101, which makes
# invoke-rc.d/deb-systemd-invoke (and so dpkg maintainer scripts) silently
# skip every start/stop/restart — correct for apt-get during `docker build`,
# but wrong here: this image runs a real systemd as PID 1 and the package
# lifecycle test (make test-package) needs actual start/stop to happen.
RUN rm -f /usr/sbin/policy-rc.d

# systemd containers conventionally stop with SIGRTMIN+3
STOPSIGNAL SIGRTMIN+3

CMD ["/sbin/init"]
