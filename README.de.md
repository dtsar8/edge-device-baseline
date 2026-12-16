# edge-device-baseline (Kurzfassung DE)

Stufe 1.1 Gerüst (in Arbeit): Testumgebung für ein reproduzierbares Basis-Image für Linux-Edge-Gateways
im Maschinenbau. Geplanter Umfang: systemd-Units, Timer und Watchdog, Zeitsynchronisation, Network
Watchdog und Debian-Pakete (Stufen 1.2–1.5). Bereits in CI geprüft: Container- und QEMU-Testsetup auf
amd64 **und** arm64, ohne echte Hardware.

**Clean-Room-Projekt:** komplett neu geschrieben, generische Gerätenamen (`edge-sim-01`), Adressen nur aus
RFC 5737, Domains nur `*.example.internal`. Keine Arbeitgeber-Daten, -Namen oder -Codebestandteile.

Status: Stufe 1.1 Gerüst fertig; Stufe 1.2 fertig (Heartbeat-Service mit Watchdog, Housekeeping-Timer, Hardening 9.6 → 3.2, Watchdog-Tests gegen echtes systemd).
Einheiten, Pakete und Runbooks folgen in späteren Stufen.

    make test             # bats auf dem Host
    make test-container   # im Debian/systemd-Testcontainer
    make test-arm64       # arm64 via QEMU/binfmt

Details (EN): [README.md](README.md). Lizenz: MIT.
