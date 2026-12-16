# edge-device-baseline (Kurzfassung DE)

Reproduzierbares Basis-Image für Linux-Edge-Gateways im Maschinenbau: systemd-Units, Timer und Watchdog,
Zeitsynchronisation, Network Watchdog und Debian-Pakete — in CI auf amd64 **und** arm64 (QEMU) geprüft,
ohne echte Hardware.

**Clean-Room-Projekt:** komplett neu geschrieben, generische Gerätenamen (`edge-sim-01`), Adressen nur aus
RFC 5737, Domains nur `*.example.internal`. Keine Arbeitgeber-Daten, -Namen oder -Codebestandteile.

Status: Stufe 1.1 (Gerüst) — Repo-Struktur, systemd-Testcontainer, bats-Smoke-Tests, CI-Matrix.
Einheiten, Pakete und Runbooks folgen in späteren Stufen.

    make test             # bats auf dem Host
    make test-container   # im Debian/systemd-Testcontainer
    make test-arm64       # arm64 via QEMU/binfmt

Details (EN): [README.md](README.md). Lizenz: MIT.
