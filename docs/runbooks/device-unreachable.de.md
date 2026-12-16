# Runbook: Gerät nicht erreichbar

**Gilt für:** Edge-Gateway (Beispiel: `edge-sim-01`) mit dem `edge-baseline`-Stack  
**Zielgruppe:** Feldtechniker / Operator in der Rufbereitschaft  
**Umfang:** Das Gerät antwortet nicht auf SSH, erscheint nicht in den entfernten Logs oder ist auf andere Weise nicht erreichbar.

> Neutrales Runbook ohne Umgebungsbezüge (Clean Room). Verwenden Sie in Tickets und Notizen nur generische Hostnamen (`edge-sim-01`), `*.example.internal` und RFC5737-Adressen. Fügen Sie niemals echte Kunden-Hostnamen, IPs, Secrets oder Zugangsdaten ein.

## Symptom

- SSH/Ping zum Gerät schlägt aus dem Betriebsnetz fehl.
- Die Flottenübersicht (Fleet View) oder der zentrale Log-Empfänger zeigt keine aktuellen `edge-diagnostics`-Einträge des Geräts.
- Lokale Nutzer melden, dass der Rechner/das Gateway offline ist.

## Sicherheit zuerst

- **Sichern Sie Beweise vor jedem Reboot.** Kopieren Sie Logs und die Watchdog-State-Datei, bevor Sie manuelle Wiederherstellungsmaßnahmen durchführen.
- **Führen Sie keine wiederholten manuellen Reboots durch.** Der Network-Watchdog begrenzt Reboots bereits selbst (max. 2 pro Stunde). Wiederholte manuelle Reboots vernichten flüchtige Beweise und können den eigentlichen Fehler überdecken.
- **Erweitern Sie den Log-Weiterleitungs-Umfang nicht**, um „mehr Daten zu bekommen". Nur der Journal-Namespace `edge-diagnostics` wird weitergeleitet (Datensparsamkeit / DSGVO).
- Wenn sich das Gerät in einer Fertigungszelle befindet, stimmen Sie vor dem Ausschalten oder dem Trennen von Netzwerkkabeln mit der zuständigen Bedienperson ab.

## 1. Prüfung von außen (kein Gerätezugriff erforderlich)

Sammeln Sie Zeitstempel – sie legen fest, wann der Fehler begonnen hat.

1. **Strom / physisch:** Ist das Gerät mit Strom? Leuchten Status-LEDs? Laufen die Lüfter?
2. **Link:** Prüfen Sie die Link-/Aktivitäts-LEDs am Switch-/Router-Port. Bestätigen Sie den richtigen Port/VLAN/das richtige Kabel.
3. **Netzwerk-Erreichbarkeit (von einem Management-Host im selben Netzwerk):**
   ```bash
   ping -c3 <device-management-ip>      # die dokumentierte Management-Adresse verwenden
   ping -c3 <default-gateway-ip>         # bestätigt den lokalen Netzpfad
   ```
4. **Remote-Logs / Flottensignal:** Prüfen Sie den zentralen Log-Empfänger auf die letzten `edge-diagnostics`-Einträge von `edge-sim-01`. Notieren Sie den Zeitstempel des letzten Heartbeat-/Housekeeping-Eintrags. Ein sauberer Stopp (Einträge enden in einem bekannten Wartungsfenster) deutet auf ein Strom-/Shutdown-Problem hin; ein abrupter Stopp deutet auf Netzwerk, Absturz oder Stromausfall hin.
5. **Zeitkorrelation:** Vergleichen Sie „zuletzt gesehen"-Zeitstempel mit der lokalen Ortszeit. Falsche Uhren machen die Korrelation irreführend (siehe Zeitprüfungen in Schritt 2).

Wenn das Gerät über die serielle Konsole oder ein lokales Terminal erreichbar ist, fahren Sie mit Schritt 2 fort.

## 2. Am Gerät (seriell / SSH / lokales Terminal)

Führen Sie Folgendes aus und speichern Sie die Ausgabe als Teil des Beweisbündels.

### 2.1 Netzwerkzustand

```bash
ip link
ip route
getent hosts ntp.example.internal
resolvectl status || true    # Befehl kann auf Minimalsystemen fehlen; nicht als fatal behandeln
```

Worauf Sie achten müssen:
- Interface down / `NO-CARRIER` -> physisches/Link-Problem.
- Fehlende Default-Route -> DHCP/Statische-Route/Konfigurationsproblem.
- DNS-Fehler für `ntp.example.internal` oder Resolver-Fehler -> DNS-/Upstream-Problem (beeinflusst Zeitsynchronisierung und Log-Upload).

### 2.2 Dienstzustand

```bash
systemctl status edge-network-watchdog.service edge-heartbeat.service NetworkManager.service chrony.service --no-pager
# Auf einigen Images kann die NetworkManager-Unit network-manager.service heißen:
# systemctl status network-manager.service --no-pager
```

Ebenfalls hilfreich:

```bash
systemctl list-timers edge-network-watchdog.timer edge-time-sync-check.timer --no-pager
df -h
```

### 2.3 Watchdog-Protokolle (edge-diagnostics-Namespace)

Die vier `edge-baseline`-Units (`edge-heartbeat.service`, `edge-housekeeping.service`, `edge-network-watchdog.service` + Timer, `edge-time-sync-check.service` + Timer) schreiben ihre **eigene Ausgabe** in den Journal-Namespace `edge-diagnostics`.

```bash
journalctl --namespace=edge-diagnostics -u edge-network-watchdog.service --no-pager --since today
```

**Wichtig:** `journalctl -u edge-network-watchdog.service --no-pager` (ohne `--namespace=edge-diagnostics`) zeigt nur Start-/Stop-Zeilen des Supervisors aus dem Default-Namespace, nicht die eigenen Entscheidungen des Watchdogs. Die von systemd erzeugte Watchdog-Timeout-Meldung verbleibt im Default-Namespace – wenn Sie einen Service-Watchdog-Timeout vermuten (nicht das Network-Watchdog-Skript), prüfen Sie zusätzlich:

```bash
journalctl -u edge-network-watchdog.service --no-pager --since today
```

### 2.4 Watchdog-State-Datei (vor Reboot sichern)

```bash
sudo cp -a /var/lib/edge-baseline-watchdog/network-watchdog.state /tmp/network-watchdog.state.bak
sudo cat /var/lib/edge-baseline-watchdog/network-watchdog.state
```

Die State-Datei enthält den Fehlerzähler, den Backoff-/Eskalationszustand und die Reboot-Zeitstempel. **Sichern Sie sie (Kopie anlegen) vor jedem manuellen Reboot**; sie ist das zentrale Beweisstück dafür, warum der Watchdog eskaliert hat. Ein Löschen der Datei setzt nur den Fehlerzähler zurück und vernichtet die Eskalationsbeweise – es erzeugt im Gegensatz zur Journal-Upload-Cursor-Datei keine doppelten Einträge. Greifen Sie daher nur lesend auf die Datei zu.

### 2.5 Zeitsynchronisierung

Eine falsche Uhr zerstört die TLS-Zertifikatsvalidierung und macht die Log-Korrelation unzuverlässig.

```bash
chronyc tracking
timedatectl
```

Erwartetes Profil: chrony verwendet den LAN-NTP-Server `ntp.example.internal` (siehe chrony-Profil). Großer Offset, `Not synchronised` oder ein nicht erreichbarer NTP-Quellserver muss als echter Fehler behandelt werden.

## 3. Entscheidungstabelle — Eskalation des Network-Watchdog

Der Watchdog prüft in dieser Reihenfolge: **Link -> Default-Route -> DNS**. Er eskaliert erst, wenn die Prüfungen fehlschlagen.

Die Stufen zählen aufeinanderfolgende Fehlschläge: **L1 bei Fehlern 1–2** (Reconnect), **L2 bei Fehlern 3–5** (NetworkManager neu starten), **L3 ab 6 Fehlern** (Reboot, max. 2 pro Stunde). Danach stoppt die Eskalation und protokolliert `loop protection` – dies ist kein weiteres Eskalationslevel, sondern das Ende der Eskalation (der Halt des Watchdog).

| Beobachtete Stufe / Indiz | Bedeutung | Maßnahme |
|---|---|---|
| Link-Prüfung schlägt fehl (`NO-CARRIER`, Interface down) | Physischer/Connectivitätsfehler; Software-Recovery kann einen toten Link nicht reparieren. | Kabel, Port, Switch, SFP und Strom am nachgeschalteten Gerät prüfen. Nicht wiederholt rebooten. |
| Link up, Default-Route fehlt | Lokales Netzwerk-/DHCP-/Routing-Problem. | DHCP-/Statische-Konfiguration, VLAN und Gateway-Adresse prüfen. Bei Bedarf NetworkManager-Logs im Default-Namespace auswerten: `journalctl -u NetworkManager.service --no-pager --since today`. |
| Link + Route OK, DNS schlägt fehl | Resolver-/Upstream-DNS-Problem; externe Namen schlagen fehl, das lokale IP-Routing kann weiter funktionieren. | Resolver-Konfiguration, `resolvectl status \|\| true`, Upstream-DNS und Firewall prüfen. `getent hosts ntp.example.internal` verifizieren. |
| L1: Reconnect versucht (`nmcli networking on` / Reconnect protokolliert) | Vorübergehende Netzwerkstörung; der Watchdog hat die am wenigsten eingreifende Maßnahme versucht. | Bestätigen, dass das Netzwerk wieder funktioniert. Bei Wiederholung die Stabilität von Link/DHCP untersuchen. |
| L2: NetworkManager neu gestartet | L1 hat die Konnektivität nicht wiederhergestellt. | Prüfen, warum NetworkManager den Zustand verloren hat; `journalctl -u NetworkManager.service --no-pager --since today` auswerten. |
| L3: Reboot angefordert/durchgeführt (max. 2 pro Stunde) | L1/L2 schlugen fehl; der Watchdog hat die Maßnahme letzter Wahl im Rahmen des Ratenlimits eingesetzt. | Nach dem Boot sofort State-Datei + Logs sichern. Ursache untersuchen; keine manuellen Reboots hinzufügen. |
| „loop protection" / Watchdog angehalten, keine weiteren Reboots | Reboot-Limit erreicht (2 pro Stunde); der Watchdog hat die Eskalation gestoppt, um einen Boot-Loop zu vermeiden. | **Weiter rebooten ist verboten.** Der Fehler ist physisch oder konfigurationsbedingt. Mit Beweisbündel eskalieren. |
| Platte voll (`df -h` zeigt / oder /var voll) | Kann Logging, State-Updates und Dienste beeinträchtigen. | Platz sicher freigeben, Beweise sichern, gemäß Platten-/Runbook-Richtlinie eskalieren. |

## 4. Wann aufhören und eskalieren

Beenden Sie lokale Wiederherstellungsversuche und eskalieren Sie, wenn:

- Der Watchdog nach dem Reboot-Limit in der **Loop Protection** steckt / nach dem Reboot-Limit angehalten ist.
- **Keine Link-LED** leuchtet / der physische Link tot ist.
- **Die Platte voll** ist und dadurch normales Logging oder der Dienstbetrieb verhindert wird.
- Das Gerät neu startet, aber sofort wieder die Konnektivität verliert (Konfigurations- oder Hardwarefehler).
- Die Zeit massiv falsch ist und die NTP-Quelle nicht erreichbar ist (TLS-/Log-Korrelation nicht vertrauenswürdig).

Eskalieren Sie an das zuständige Betriebs-/Netzwerkteam mit klarer Fehlerbeschreibung und Zeitstempeln.

## 5. Beweisbündel (dem Ticket beifügen)

Sammeln Sie dies nach Möglichkeit vor Reboot/Neuaufspielung. Fügen Sie Befehlsausgaben mit Zeitstempeln ein.

```bash
date -Is
hostnamectl
ip link
ip route
getent hosts ntp.example.internal
resolvectl status || true
systemctl status edge-network-watchdog.service edge-heartbeat.service NetworkManager.service chrony.service --no-pager
journalctl --namespace=edge-diagnostics -u edge-network-watchdog.service --no-pager -n 200
journalctl -u edge-network-watchdog.service --no-pager -n 200
sudo cat /var/lib/edge-baseline-watchdog/network-watchdog.state
df -h
chronyc tracking
timedatectl
```

Des Weiteren beifügen:
- Den „zuletzt gesehen"-Zeitstempel aus dem entfernten Log-Empfänger / der Flottenübersicht.
- Ein Foto oder eine Notiz zu den Link-LEDs / Switch-Port (bei Verdacht auf physischen Fehler).
- Alle durchgeführten manuellen Maßnahmen (wer/wann/was), insbesondere Stromzyklen.
