IMAGE := edge-baseline:test
IMAGE_ARM64 := edge-baseline:test-arm64

.PHONY: test lint test-container systemd-smoke test-watchdog test-remote-logs test-arm64 qemu package test-package clean

## Host tests (needs bats + shellcheck on the host)
test:
	bats tests/

lint:
	@if ls scripts/*.sh >/dev/null 2>&1; then shellcheck scripts/*.sh; else echo "no scripts yet"; fi

## Build the Debian/systemd test container and run bats inside it (amd64)
test-container:
	docker build -t $(IMAGE) .
	docker run --rm -v $(PWD):/repo -w /repo $(IMAGE) bats tests/

## Boot the container with systemd as PID 1 (privileged) and smoke-check it
systemd-smoke:
	docker build -t $(IMAGE) .
	docker run --privileged -d --name edge-baseline-smoke \
		--tmpfs /run --tmpfs /run/lock -e container=docker $(IMAGE)
	@sleep 5
	docker exec edge-baseline-smoke systemctl --version
	docker exec edge-baseline-smoke uname -m
	docker rm -f edge-baseline-smoke

## Boot systemd, install units+scripts, verify units, run watchdog bats suite
test-watchdog:
	docker build -t $(IMAGE) .
	docker run --privileged -d --name edge-baseline-sysd --tmpfs /run --tmpfs /run/lock -e container=docker -v $(PWD):/repo $(IMAGE); \
	code=0; \
	for i in $$(seq 1 30); do docker exec edge-baseline-sysd test -S /run/dbus/system_bus_socket && break; sleep 1; done; \
	docker exec edge-baseline-sysd bash -c "mkdir -p /usr/lib/edge-baseline && cp /repo/scripts/*.sh /usr/lib/edge-baseline/ && chmod +x /usr/lib/edge-baseline/*.sh && cp /repo/units/*.service /repo/units/*.timer /etc/systemd/system/ && chmod 644 /etc/systemd/system/edge-* && systemctl daemon-reload && systemd-analyze verify edge-heartbeat.service edge-housekeeping.service edge-housekeeping.timer edge-network-watchdog.service edge-network-watchdog.timer edge-time-sync-check.service edge-time-sync-check.timer && systemctl enable --now edge-housekeeping.timer && systemctl start edge-heartbeat.service" || code=$$?; \
	if [ $$code -eq 0 ]; then docker exec edge-baseline-sysd bats /repo/tests/watchdog.bats || code=$$?; fi; \
	docker rm -f edge-baseline-sysd >/dev/null 2>&1; exit $$code

## Boot systemd, install units/scripts/remote-log config, run remote-logs
## bats (incl. rate-limit flood) + forwarding/outage/catch-up demo
test-remote-logs:
	docker build -t $(IMAGE) .
	docker run --privileged -d --name edge-baseline-logs --tmpfs /run --tmpfs /run/lock -e container=docker -v $(PWD):/repo $(IMAGE); \
	code=0; \
	for i in $$(seq 1 30); do docker exec edge-baseline-logs test -S /run/dbus/system_bus_socket && break; sleep 1; done; \
	docker exec edge-baseline-logs bash -c "mkdir -p /usr/lib/edge-baseline && cp /repo/scripts/*.sh /usr/lib/edge-baseline/ && chmod +x /usr/lib/edge-baseline/*.sh && cp /repo/units/*.service /repo/units/*.timer /etc/systemd/system/ && chmod 644 /etc/systemd/system/edge-* && mkdir -p /etc/systemd/journald.conf.d '/etc/systemd/journald@edge-diagnostics.conf.d' /etc/systemd/system/systemd-journal-upload.service.d && cp /repo/config/journald.conf /etc/systemd/journald.conf.d/edge-baseline.conf && cp /repo/config/journald-namespace.conf '/etc/systemd/journald@edge-diagnostics.conf.d/edge-baseline.conf' && cp /repo/config/journal-upload-override.conf /etc/systemd/system/systemd-journal-upload.service.d/edge-baseline.conf && mkdir -p /etc/edge-baseline && cp /repo/config/edge-baseline.conf /etc/edge-baseline/heartbeat.conf && chmod 644 /etc/systemd/journald.conf.d/edge-baseline.conf '/etc/systemd/journald@edge-diagnostics.conf.d/edge-baseline.conf' /etc/systemd/system/systemd-journal-upload.service.d/edge-baseline.conf /etc/edge-baseline/heartbeat.conf && systemctl daemon-reload && systemd-analyze verify edge-heartbeat.service edge-housekeeping.service edge-network-watchdog.service edge-time-sync-check.service" || code=$$?; \
	if [ $$code -eq 0 ]; then docker exec -w /repo edge-baseline-logs bats tests/remote-logs.bats || code=$$?; fi; \
	if [ $$code -eq 0 ]; then docker exec edge-baseline-logs bash /repo/tests/remote-logs-lifecycle.sh || code=$$?; fi; \
	docker rm -f edge-baseline-logs >/dev/null 2>&1; exit $$code

## arm64 variant via QEMU user-mode (binfmt). One-time setup: make qemu
qemu:
	docker run --privileged --rm tonistiigi/binfmt --install arm64

test-arm64:
	docker buildx build --platform linux/arm64 -t $(IMAGE_ARM64) --load .
	docker run --rm --platform linux/arm64 -v $(PWD):/repo -w /repo $(IMAGE_ARM64) bats tests/
	@arch=$$(docker run --rm --platform linux/arm64 $(IMAGE_ARM64) uname -m); echo "uname -m: $$arch"; test "$$arch" = "aarch64"

## Build the Debian package in a builder container and run lintian (no errors allowed)
package:
	docker run --rm -v $(PWD):/src debian:bookworm-slim bash -c "apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends debhelper lintian build-essential >/dev/null && mkdir -p /build && cp -a /src/. /build/ && cd /build && rm -rf .git && dpkg-buildpackage -us -uc -b && mkdir -p /src/dist && cp ../edge-baseline_*.deb /src/dist/ && lintian --fail-on error /src/dist/*.deb"

## Install -> upgrade -> remove -> purge lifecycle test (needs: make package)
test-package:
	bats tests/package.bats
	docker build -t $(IMAGE) .
	docker run --privileged -d --name edge-baseline-pkg --tmpfs /run --tmpfs /run/lock -e container=docker -v $(PWD):/repo $(IMAGE); \
	code=0; \
	for i in $$(seq 1 30); do docker exec edge-baseline-pkg test -S /run/dbus/system_bus_socket && break; sleep 1; done; \
	docker exec edge-baseline-pkg bash /repo/tests/package-lifecycle.sh || code=$$?; \
	docker rm -f edge-baseline-pkg >/dev/null 2>&1; exit $$code

clean:
	docker rmi -f $(IMAGE) $(IMAGE_ARM64) 2>/dev/null || true
