# edge-device-baseline (Kurzfassung DE)

Stufen 1.1–1.2 fertig: Testumgebung und erster systemd-Schnitt für ein reproduzierbares Basis-Image
für Linux-Edge-Gateways im Maschinenbau — Heartbeat-Service mit Watchdog, wöchentlicher Housekeeping-Timer,
gemessene Härtung. Geplant als Nächstes: Zeitsynchronisation, Network Watchdog und Debian-Pakete
(Stufen 1.3–1.5). Bereits in CI geprüft: Container- und QEMU-Testsetup auf amd64 **und** arm64, ohne echte Hardware.

**Clean-Room-Projekt:** komplett neu geschrieben, generische Gerätenamen (`edge-sim-01`), Adressen nur aus
RFC 5737, Domains nur `*.example.internal`. Keine Arbeitgeber-Daten, -Namen oder -Codebestandteile.

Status: Stufe 1.1 Gerüst fertig; Stufe 1.2 fertig (Heartbeat-Service mit Watchdog, Housekeeping-Timer, Hardening 9.6 → 3.2, Watchdog-Tests gegen echtes systemd).
Debian-Pakete und Runbooks folgen in späteren Stufen.

    make test             # bats auf dem Host
    make test-container   # im Debian/systemd-Testcontainer
    make test-arm64       # arm64 via QEMU/binfmt
    make test-watchdog    # Watchdog-Test im privilegierten systemd-Container

Details (EN): [README.md](README.md). Lizenz: MIT.
