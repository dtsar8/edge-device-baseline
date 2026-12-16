# Architecture (stage 1.1: test skeleton)

This project ships a reproducible baseline for Linux edge gateways. Stage 1.1
establishes only the repository layout and the test environment; units,
scripts and packaging arrive in later stages on top of this skeleton.

```mermaid
flowchart LR
    subgraph repo [Repository]
        U[units/ systemd units]
        S[scripts/ bash helpers]
        D[debian/ packaging]
        T[tests/ bats suites]
        DOC[docs/ ADR + runbooks]
    end
    subgraph ci [CI / local]
        H[host: make test]
        A[amd64 container: make test-container]
        Q[arm64 container via QEMU: make test-arm64]
    end
    U --> A
    S --> A
    D --> A
    T --> H
    T --> A
    T --> Q
    A --> Q
```

Test flow: the same bats suites run on the host, in the amd64 Debian/systemd
container and in the arm64 container under QEMU user-mode. The arm64 job
asserts `uname -m` prints `aarch64` before running tests, so an accidental
amd64 fallback fails the build. Trade-offs of this setup (systemd-in-container
compromise, QEMU user-mode limits) are recorded in
`docs/adr/0001-test-environment.md`.
