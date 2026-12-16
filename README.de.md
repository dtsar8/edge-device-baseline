# edge-device-baseline (Kurzfassung DE)

Stufen 1.1–1.4 fertig: Testumgebung und systemd-Schnitte für ein reproduzierbares Basis-Image
für Linux-Edge-Gateways im Maschinenbau — Heartbeat-Service mit Watchdog, wöchentlicher Housekeeping-Timer,
gemessene Härtung, Network Watchdog mit Eskalationsstufen und Reboot-Schutz, Zeitsync via chrony und ein
lintian-sauberes Debian-Paket mit Lifecycle-Tests.
Geplant als Nächstes: Runbooks und Release (Stufe 1.5). Bereits in CI geprüft: Container- und
QEMU-Testsetup auf amd64 **und** arm64, ohne echte Hardware.

**Clean-Room-Projekt:** komplett neu geschrieben, generische Gerätenamen (`edge-sim-01`), Adressen nur aus
RFC 5737, Domains nur `*.example.internal`. Keine Arbeitgeber-Daten, -Namen oder -Codebestandteile.

Status: Stufen 1.1–1.4 fertig (Gerüst, Heartbeat-Service mit Watchdog, Housekeeping-Timer, Hardening 9.6 → 3.2, Network Watchdog mit Eskalation + Reboot-Schutz, Zeitsync-Check, Debian-Paket `edge-baseline` lintian-sauber mit Lifecycle-Tests, Watchdog-Tests gegen echtes systemd PID 1).
Runbooks folgen in Stufe 1.5.

    make test             # bats auf dem Host
    make test-container   # im Debian/systemd-Testcontainer
    make test-arm64       # arm64 via QEMU/binfmt
    make test-watchdog    # Watchdog-Test im privilegierten systemd-Container
    make package           # Debian-Paket bauen (Builder-Container, lintian --fail-on error)
    make test-package      # Paket-Metadaten + Install/Upgrade/Remove/Purge-Lifecycle

Details (EN): [README.md](README.md). Lizenz: MIT.
