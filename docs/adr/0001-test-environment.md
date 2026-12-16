# ADR-0001: Test environment — systemd-in-container and QEMU user-mode

Status: accepted (stage 1.1)
Date: 2026-12-16

## Context

Units, scripts and packages must be verified on amd64 **and** arm64, in CI and
on a developer laptop, without physical hardware. Reviewers must be able to
reproduce every check with `make test` / `make test-container` / `make test-arm64`.

## Decision

1. **systemd-in-container as the test init.** The test image is Debian bookworm
   with systemd as PID 1 (`/sbin/init`), run privileged with tmpfs `/run` and
   `/run/lock` for the systemd smoke test (a host cgroup bind-mount makes
   systemd exit immediately on this Docker version — verified 2026-12-16).
   For bats runs the container is started
   with `bats tests/` as command instead — the image contents are identical,
   only the entrypoint differs.

   *Compromise:* a container shares the host kernel. Boot ordering, unit
   failure modes and cgroup behaviour are close enough for unit/script tests,
   but anything kernel-, driver- or firmware-related gets no coverage here.
   A full VM would be more faithful and much slower in CI; real hardware
   cannot be a CI gate at all.

2. **QEMU user-mode (`binfmt_misc` + buildx `--platform linux/arm64`) for arm64.**
   arm64 binaries run translated on the amd64 host kernel. Fast, and it proves
   architecture-specific behaviour of our own code (paths, `uname -m`, package
   architecture). It does **not** emulate an arm64 kernel, bootloader or devices.

## What this environment does not prove

- Bootloader, kernel version, drivers and firmware of a real gateway
- Real systemd boot sequence on bare metal (ordering with hardware units)
- Hardware watchdog behaviour, eMMC/SD wear, power-loss behaviour
- Anything requiring real network interfaces of a target device

Those gaps are accepted for stages 1.1–1.5 and are documented as limitations
in the README instead of being implicitly claimed. Where a real arm64 board
is available, an additional manual smoke test on hardware is welcome — but it
must never become a CI gate, because reviewers and CI runners have no Jetson.

## Consequences

- Every test must pass on host, amd64 container and arm64/QEMU container.
- CI asserts `uname -m` = `aarch64` in the arm64 job, so a silent fallback to
  amd64 emulation would turn the build red.
- Privileged systemd boot is a manual/local smoke target (`make systemd-smoke`),
  not part of the default bats run.
