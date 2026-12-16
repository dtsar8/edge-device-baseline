# Runbook: Logs erreichen den Empfänger nicht (Gerät erreichbar)

**Gilt für:** Edge-Gateway (Beispiel: `edge-sim-01`) mit dem `edge-baseline`-Stack  
**Zielgruppe:** Feldtechniker / Operator in der Rufbereitschaft  
**Umfang:** Dem entfernten Log-Empfänger fehlen aktuelle `edge-diagnostics`-Einträge, das Gerät selbst ist jedoch erreichbar.

> Neutrales Runbook ohne Umgebungsbezüge (Clean Room). Verwenden Sie in Tickets und Notizen nur generische Hostnamen (`edge-sim-01`), `*.example.internal` und RFC5737-Adressen. Fügen Sie niemals echte Kunden-Hostnamen, IPs, Secrets oder Zugangsdaten ein.

## Symptom

- Der zentrale Log-Empfänger zeigt keine neuen `edge-diagnostics`-Einträge von `edge-sim-01`.
- Das Gerät ist über SSH/Serielle Konsole/lokales Terminal erreichbar (falls nicht, zuerst das Runbook [Gerät nicht erreichbar](./device-unreachable.de.md) verwenden).

## Zuerst unterscheiden: Gerät down oder Uploader defekt

| Beobachtung | Wahrscheinliche Richtung | Nächster Schritt |
|---|---|---|
| Gerät nicht erreichbar, kein Ping/SSH, keine frischen Remote-Logs | Geräte-/Netzwerkausfall | [Gerät nicht erreichbar](./device-unreachable.de.md) verwenden. |
| Gerät erreichbar, lokale `edge-diagnostics`-Einträge vorhanden, Empfänger fehlen sie | Upload-Pfad defekt (Konfiguration, DNS, TLS, Empfänger) | Mit diesem Runbook fortfahren. |
| Gerät erreichbar, aber auch keine lokalen `edge-diagnostics`-Einträge | Lokaler Logging-/Dienstfehler | Edge-Dienste, Platte, journald-Namespace prüfen (Schritte 1, 2, Fallstricke). |

## 1. Wird lokal überhaupt protokolliert?

Die vier `edge-baseline`-Units schreiben ihre eigene Ausgabe in den Journal-Namespace `edge-diagnostics`: `edge-heartbeat.service`, `edge-housekeeping.service`, `edge-network-watchdog.service` (+ Timer), `edge-time-sync-check.service` (+ Timer).

```bash
journalctl --namespace=edge-diagnostics -u edge-heartbeat.service --no-pager --since today
ls /var/log/journal/*edge-diagnostics*
```

**Wichtig:** Verwenden Sie `--namespace=edge-diagnostics`. Ein einfaches `journalctl -u edge-heartbeat.service` (Default-Namespace) zeigt nur Start-/Stop-Zeilen des Supervisors, nicht die eigene Ausgabe der Unit.

Wenn lokale Einträge vorhanden und aktuell sind, liegt der Fehler am Upload-Pfad (Schritte 2–4). Wenn lokale Einträge fehlen, prüfen Sie Dienst und Platte:

```bash
systemctl status edge-heartbeat.service edge-housekeeping.timer --no-pager
systemctl list-timers edge-housekeeping.timer --no-pager
df -h
```

## 2. Zustand des Uploaders

Der Remote-Upload wird von `systemd-journal-upload.service` (aus dem Paket `systemd-journal-remote`) mit unserem Drop-in übernommen:

`/etc/systemd/system/systemd-journal-upload.service.d/edge-baseline.conf`

Tatsächliches Verhalten (andere Werte nicht annehmen):
- Lädt nur Folgendes hoch: `--directory=/var/log/journal/%m.edge-diagnostics`
- Ziel-URL: `--url=${EDGE_LOG_RECEIVER_URL}` (gelesen aus `/etc/edge-baseline/heartbeat.conf`)
- Cursor/State: `--save-state` (Standardpfad `/var/lib/systemd/journal-upload/state`)
- Neustartregel: `Restart=on-failure` mit `StartLimitIntervalSec=0` (versucht während eines Ausfalls unbegrenzt erneut)

Status und Logs prüfen:

```bash
systemctl status systemd-journal-upload.service --no-pager
journalctl -u systemd-journal-upload.service --no-pager --since today
```

### 2.1 Platzhalter-URL (noch nicht konfiguriert)

Wenn `EDGE_LOG_RECEIVER_URL` noch der Platzhalter `https://log-receiver.example.internal:19532` ist, ist der Empfänger nicht konfiguriert. Das ist bei einer Neuinstallation normal.

```bash
sudo grep '^EDGE_LOG_RECEIVER_URL=' /etc/edge-baseline/heartbeat.conf
```

Zum Konfigurieren:

1. Bearbeiten Sie `/etc/edge-baseline/heartbeat.conf` und tragen Sie die **echte Empfänger-URL ein, die Ihnen der Betrieb bereitstellt**. Der Platzhalter `https://log-receiver.example.internal:19532` ist ein Kennzeichen für „nicht konfiguriert" und darf nicht als einzutragender Wert übernommen werden.
2. Starten Sie den Uploader neu:
   ```bash
   sudo systemctl restart systemd-journal-upload.service
   ```
3. Bestätigen Sie, dass die Konfiguration übernommen wurde:
   ```bash
   systemctl status systemd-journal-upload.service --no-pager
   journalctl -u systemd-journal-upload.service --no-pager -n 50
   ```

Die Konfigurationsdatei `/etc/edge-baseline/heartbeat.conf` bleibt bei Paket-Upgrades erhalten.

### 2.2 Neustart-Zähler steigt während eines Ausfalls

Ein steigender Neustart-Zähler, während der Empfänger nachweislich down ist, ist **normal**. `Restart=on-failure` mit `StartLimitIntervalSec=0` bedeutet, dass der Uploader während eines Ausfalls unbegrenzt erneut versucht. Das ist für sich genommen kein Fehler; bestätigen Sie den Empfängerausfall und beobachten Sie, ob es nach Rückkehr des Empfängers wieder läuft.

## 3. Erreichbarkeit des Empfängers und TLS

Prüfen Sie vom Gerät (oder von einem Host auf demselben Pfad) den konfigurierten Empfänger-Endpunkt.

```bash
# Konfigurierte URL bestätigen
sudo grep '^EDGE_LOG_RECEIVER_URL=' /etc/edge-baseline/heartbeat.conf

# DNS-Auflösung (durch den konfigurierten Empfänger-Hostnamen ersetzen)
getent hosts log-receiver.example.internal

# TCP/TLS-Erreichbarkeit (Host/Port durch die konfigurierten Werte ersetzen)
curl -v --connect-timeout 5 https://log-receiver.example.internal:19532/ 2>&1 | tail -n 40
```

Prüfen Sie:
- **DNS:** Der Hostname wird aufgelöst. Wenn nicht, DNS-/Resolver-Pfad reparieren (siehe Runbook „Gerät nicht erreichbar", Netzwerkprüfungen).
- **Port 19532 erreichbar:** Verbindung kommt zustande. Wenn blockiert, Firewall/Routing/VPN prüfen.
- **TLS-Zertifikat gültig / nicht abgelaufen:** Zertifikatsfehler blockieren den Upload. Prüfen Sie zuerst die Gerätezeit (`chronyc tracking`, `timedatectl`), denn eine falsche Uhr verursacht falsche TLS-Fehler.

Erwartungen auf Empfängerseite (für die Person, die den Empfänger betreibt):
- Der Empfänger muss `systemd-journal-remote` mit echten Zertifikaten betreiben.
- Ein einfacher HTTP-Testaufbau ist **nur für die CI, niemals Produktion**. „Reparieren" Sie TLS-Fehler nicht dadurch, dass Sie die Produktion auf plain HTTP umstellen.

## 4. Cursor-/State-Datei

Der Cursor des Uploaders liegt hier:

```bash
ls -l /var/lib/systemd/journal-upload/state
```

- **Diese Datei nicht von Hand bearbeiten und nicht leichtfertig löschen.** Ein Löschen bewirkt eine erneute Zustellung bereits hochgeladener Einträge (Duplikate).
- Fehlt die Datei nach einer bewussten Bereinigung, kann der Uploader alte Einträge erneut senden; stimmen Sie das mit dem Betreiber des Empfängers ab.
- Ist die Datei beschädigt (die Uploader-Logs zeigen Parse-/Lesefehler), stoppen Sie den Uploader, sichern Sie eine Kopie als Beweis und entfernen/ersetzen Sie die Datei nur auf Anweisung der Betriebsperson:
  ```bash
  sudo systemctl stop systemd-journal-upload.service
  sudo cp -a /var/lib/systemd/journal-upload/state /tmp/journal-upload.state.bak.$(date +%s)
  # erst nach Bestätigung:
  # sudo rm -f /var/lib/systemd/journal-upload/state
  sudo systemctl start systemd-journal-upload.service
  ```

Zum Vergleich: Die Watchdog-State-Datei `/var/lib/edge-baseline-watchdog/network-watchdog.state` (Fehlerzähler, Backoff, Reboot-Zeitstempel) gehört zum Network-Watchdog und muss vor einem Reboot gesichert werden; ihr Löschen setzt nur den Zähler zurück. Verwechseln Sie beide Dateien nicht.

## 5. End-to-End-Test

Nachdem Sie Konfiguration/Konnektivität repariert haben, erzeugen Sie einen bekannten Log-Eintrag: Starten Sie den Housekeeping-Dienst (`edge-housekeeping.service`) manuell und bestätigen Sie dessen Ankunft.

```bash
sudo systemctl start edge-housekeeping.service
```

Anschließend:
- Am Gerät bestätigen, dass der Dienstlauf lokal protokolliert wurde:
  ```bash
  journalctl --namespace=edge-diagnostics -u edge-housekeeping.service --no-pager --since "5 min ago"
  ```
- Am Empfänger bestätigen, dass derselbe Housekeeping-Eintrag für `edge-sim-01` angekommen ist (die Prüfung auf Empfängerseite hängt vom zentralen Stack ab; bitten Sie die Betreuung des Empfängers um Bestätigung anhand von Hostname/Zeitfenster).

Wenn der lokale Eintrag existiert, der Empfänger ihn aber nicht innerhalb des erwarteten Fensters erhält, kehren Sie zu den Schritten 2–4 zurück und sichern Sie die Uploader-Logs.

## 6. Fallstricke

- **Falscher Journal-Namespace:** Uploader und lokale Prüfungen müssen den Namespace/das Verzeichnis `edge-diagnostics` verwenden. Das Standard-Journal wird **nicht** weitergeleitet (Datensparsamkeit / DSGVO). Reparieren Sie das nicht dadurch, dass Sie `--directory` auf das gesamte Journal erweitern.
- **Ratenbegrenzung:** Die Namespace-Limits von Journald lauten `RateLimitBurst=200` pro `30s`. Eine Logflut kann unterdrückt werden; unterdrückte Meldungen kommen nicht später nach.
- **Rotation / Plattenlimit:** Die Namespace-Speicherung ist persistent mit `SystemMaxUse=100M`, `SystemKeepFree=200M`. Unter Druck können alte Einträge rotiert werden. Prüfen:
  ```bash
  df -h
  journalctl --namespace=edge-diagnostics --disk-usage
  ```
- **Die Cursor-State-Datei nicht leichtfertig löschen.** Löschen = erneute Zustellung von Duplikaten.
- **Den Weiterleitungs-Umfang nicht erweitern.** Nur `edge-diagnostics` darf das Gerät verlassen.
- **Platzhalter-URL:** `https://log-receiver.example.internal:19532` bedeutet „noch nicht konfiguriert", nicht ein erreichbarer Produktions-Endpunkt.
- **TLS-Testaufbauten:** Empfänger-Einrichtungen mit plain HTTP gibt es nur für die CI. Die Produktion erfordert echte Zertifikate.

## Beweisbündel (dem Ticket beifügen)

```bash
date -Is
hostnamectl
sudo grep '^EDGE_LOG_RECEIVER_URL=' /etc/edge-baseline/heartbeat.conf
systemctl status systemd-journal-upload.service --no-pager
journalctl -u systemd-journal-upload.service --no-pager -n 200
journalctl --namespace=edge-diagnostics -u edge-heartbeat.service --no-pager --since today
journalctl --namespace=edge-diagnostics -u edge-housekeeping.service --no-pager --since "1 hour ago"
ls -l /var/lib/systemd/journal-upload/state
ls /var/log/journal/*edge-diagnostics*
df -h
journalctl --namespace=edge-diagnostics --disk-usage
chronyc tracking
timedatectl
getent hosts log-receiver.example.internal
```

Des Weiteren beifügen:
- Die konfigurierte Empfänger-URL (Secrets gegebenenfalls schwärzen; normalerweise enthält die URL keine).
- Bestätigung auf Empfängerseite (erhalten/nicht erhalten, zuletzt gesehener Zeitstempel).
- Jede vorgenommene Konfigurationsänderung (wer/wann/was).
