IMAGE := edge-baseline:test
IMAGE_ARM64 := edge-baseline:test-arm64

.PHONY: test lint test-container systemd-smoke test-arm64 qemu clean

## Host tests (needs bats + shellcheck on the host)
test:
	bats tests/

lint:
	@if ls scripts/*.sh >/dev/null 2>&1; then shellcheck scripts/*.sh; else echo "no scripts yet (stage 1.1)"; fi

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

## arm64 variant via QEMU user-mode (binfmt). One-time setup: make qemu
qemu:
	docker run --privileged --rm tonistiigi/binfmt --install arm64

test-arm64:
	docker buildx build --platform linux/arm64 -t $(IMAGE_ARM64) --load .
	docker run --rm --platform linux/arm64 -v $(PWD):/repo -w /repo $(IMAGE_ARM64) bats tests/
	@arch=$$(docker run --rm --platform linux/arm64 $(IMAGE_ARM64) uname -m); echo "uname -m: $$arch"; test "$$arch" = "aarch64"

clean:
	docker rmi -f $(IMAGE) $(IMAGE_ARM64) 2>/dev/null || true
