# edge-device-baseline (Kurzfassung DE)

Stufen 1.1–1.3 fertig: Testumgebung und systemd-Schnitte für ein reproduzierbares Basis-Image
für Linux-Edge-Gateways im Maschinenbau — Heartbeat-Service mit Watchdog, wöchentlicher Housekeeping-Timer,
gemessene Härtung, Network Watchdog mit Eskalationsstufen und Reboot-Schutz, Zeitsync via chrony.
Geplant als Nächstes: Debian-Pakete und Runbooks (Stufen 1.4–1.5). Bereits in CI geprüft: Container- und
QEMU-Testsetup auf amd64 **und** arm64, ohne echte Hardware.

**Clean-Room-Projekt:** komplett neu geschrieben, generische Gerätenamen (`edge-sim-01`), Adressen nur aus
RFC 5737, Domains nur `*.example.internal`. Keine Arbeitgeber-Daten, -Namen oder -Codebestandteile.

Status: Stufen 1.1–1.3 fertig (Gerüst, Heartbeat-Service mit Watchdog, Housekeeping-Timer, Hardening 9.6 → 3.2, Network Watchdog mit Eskalation + Reboot-Schutz, Zeitsync-Check, Watchdog-Tests gegen echtes systemd PID 1).
Debian-Pakete und Runbooks folgen in späteren Stufen.

    make test             # bats auf dem Host
    make test-container   # im Debian/systemd-Testcontainer
    make test-arm64       # arm64 via QEMU/binfmt
    make test-watchdog    # Watchdog-Test im privilegierten systemd-Container

Details (EN): [README.md](README.md). Lizenz: MIT.
