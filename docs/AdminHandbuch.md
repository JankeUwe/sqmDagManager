# sqmDagManager - Handbuch

Stand: 2026-12-09, sqmDagManager 0.1.6.0, benoetigt sqmSQLTool 1.9.257.0 oder neuer.

## 1. Zweck

Eine Distributed Availability Group (DAG) verbindet zwei Availability Groups, die in
verschiedenen Clustern, Rechenzentren oder Domaenen liegen. Typische Einsaetze sind die
Migration auf neue Hardware oder eine neue SQL-Server-Version mit kurzer Ausfallzeit und ein
Notfallstandort.

Die Pflege einer DAG ist fehleranfaellig: Die Befehle muessen auf zwei Instanzen in der
richtigen Reihenfolge laufen, die Sicht der DMVs ist je Seite verschieden, und ein Failover
ohne vorherige Synchronisation verliert Daten.

Der sqmDagManager zeigt beide Seiten in einem Fenster und fuehrt alle Vorgaenge ueber die
getesteten Routinen des sqmSQLTool aus. Er bestimmt selbst, welche Seite globaler Primary
und welche Forwarder ist, und schickt jeden Befehl an die richtige Instanz.

## 2. Start und Installation

| Weg | Befehl |
|---|---|
| Ohne Installation | `Start-sqmDagManager.cmd` im Modulordner doppelklicken |
| Installation | `Install.cmd` (immer fuer alle Benutzer, fordert UAC an; legt den Startmenue-Eintrag `sqmDagManager` an) |
| Nach Installation | `Show-sqmDagManager` bzw. `Show-sqmDagManager -SideA SQL01 -SideB SQL02` |

Voraussetzungen:

- Windows PowerShell 5.1 oder PowerShell 7
- sqmSQLTool 1.9.257.0 oder neuer, dbatools
- sysadmin auf beiden Instanzen, AlwaysOn (HADR) aktiviert, Datenbankspiegelungs-Endpunkte
  auf beiden Seiten erreichbar

Das sqmSQLTool wird in dieser Reihenfolge gesucht: Parameter `-SqmSQLToolPath`,
Umgebungsvariable `SQMDAG_SQMSQLTOOL_PATH`, bereits geladenes Modul, installiertes Modul,
Nachbarordner `..\sqmSQLTool`. Aeltere Versionen als 1.9.257.0 werden uebersprungen. Das Modul
wird erst beim Verbinden geladen, das Fenster erscheint daher sofort.

## 3. Aufbau der Oberflaeche

Die Oberflaeche ist englisch (en-US). Dieses Handbuch nennt die Beschriftungen so, wie sie
im Fenster stehen. Auch die Meldungen, die sqmSQLTool liefert und die im Protokoll erscheinen,
sind ab sqmSQLTool 1.9.257.0 englisch.

![sqmDagManager: Reiter Overview mit Mitglieds-AGs, Datenbanken und Seeding](sqmDagManager-uebersicht.png)

1. **Kopfleiste**: Side A und Side B (Instanzname, bei Bedarf mit Port), Knopf "Swap",
   Authentifizierung (Windows oder SQL mit User und Password), "Connect / Refresh",
   Auswahl der Distributed AG, Kurzstatus, "Auto refresh" und der Schalter **Dry run**.
2. **Reiter** fuer die einzelnen Vorgaenge (Abschnitte 4 bis 10).
3. **Log** unten: jeder Schritt mit Uhrzeit und Ergebnis. Dieselben Zeilen landen in
   `%APPDATA%\sqmDagManager\logs\<Datum>.log`. "Log folder" oeffnet den Ordner.

Alle Aktionen laufen im Hintergrund, das Fenster bleibt bedienbar. Waehrend eine Aktion laeuft,
sind die uebrigen Aktionsknoepfe gesperrt. Knoepfe, die zur aktuellen Lage nicht passen (zum
Beispiel Failover ohne verbundenen Forwarder), sind ausgegraut.

Die Server, die Authentifizierungsart und der Benutzer werden in
`%APPDATA%\sqmDagManager\config.json` gespeichert. Das Kennwort wird nie gespeichert.

### Dry run

Ist "Dry run" gesetzt, laufen alle aendernden Aktionen mit `-WhatIf`. Das Protokoll zeigt,
was geschehen wuerde, an den Servern aendert sich nichts. Empfohlen fuer den ersten Durchgang
in jeder neuen Umgebung.

### Rueckfragen

Jede aendernde Aktion fragt vorher nach und nennt Instanz und Objekt. Beim Entfernen einer
DAG muss ihr Name eingetippt werden.

## 4. Overview

Drei Tabellen:

- **Member AGs**: beide AGs der DAG mit Rolle, Verfuegbarkeits- und Seeding-Modus,
  Verbindungsstatus und Zustand, aus Sicht beider Seiten.
- **Databases and replication**: je Datenbank Synchronisationsstatus, unterbrochen ja/nein,
  Send- und Redo-Queue in KB, Verzoegerung in Sekunden (Vergleich des letzten Commits beider
  Seiten).
- **Automatic seeding**: laufende und letzte Seeding-Vorgaenge mit Fortschritt
  (`sys.dm_hadr_physical_seeding_stats`).

Farben: gruen = in Ordnung, gelb = laeuft oder Warnung, rot = Fehler oder getrennt.

Hinweis zur Sicht der DMVs: Auf dem globalen Primary zeigt die DAG nur die Zeile der
Gegenseite, auf dem Forwarder gar keine Datenbankzeilen. Der lokale Zustand steht bei der
lokalen Mitglieds-AG. Der sqmDagManager fuehrt beides zusammen, darum sind auf beiden Seiten
alle Datenbanken zu sehen.

## 5. Setup

![Reiter Setup](sqmDagManager-einrichten.png)

Felder: Source AG (side A), Target AG (side B), Distributed AG name, `LISTENER_URL`-Host je
Seite, Endpoint port je Seite (side A und side B), Seeding (Automatic oder Manual), Backup path
fuer manuelles Seeding, optional ein zusaetzliches Service account. Die beiden Ports werden aus
dem jeweiligen Endpoint vorbelegt und duerfen verschieden sein (zum Beispiel 5023 und 5022).

1. **Check prerequisites** ruft `Test-sqmDistributedAgMigrationPrerequisite` auf und zeigt
   jedes Ergebnis mit Status.
2. **T-SQL preview** zeigt die Befehle fuer beide Seiten, wie sie
   `New-sqmDistributedAvailabilityGroup` ausfuehrt.
3. **Create Distributed AG** legt die DAG auf dem globalen Primary an und tritt ihr auf der
   Gegenseite bei. Vorher werden alle Replikate beider Seiten gelesen: Login und `GRANT CONNECT`
   auf dem Endpoint werden fuer die Anmeldekonten aller Replikate der Gegenseite angelegt
   (laufen die beiden Seiten unter verschiedenen Dienstkonten, ist das noetig), und
   `CREATE ANY DATABASE` wird auf jedem Replikat der Ziel-AG gesetzt. Passt ein Port nicht zum
   tatsaechlichen Endpoint, bricht die Aktion vor dem Anlegen ab.
4. **Repair endpoint access and ports** repariert eine bestehende oder halb angelegte
   Konstellation: fehlende CONNECT-Rechte, `CREATE ANY DATABASE` und, wenn die Distributed AG
   schon existiert, den Port der `LISTENER_URL` jeder Seite (Aufruf von
   `Repair-sqmDagEndpointAccess`). Mit Dry run wird nichts geaendert. Der Knoten einer DAG,
   der nach dem Anlegen nicht verbindet, hat meist einen falschen Port in der `LISTENER_URL`
   oder ein fehlendes CONNECT-Recht.

Im Protokoll nennt der PreCheck zu jeder Warnung und jedem Blocker Meldung und Loesung.
Rechte, die ueber eine Windows-Gruppe gelten, erkennt der PreCheck nicht und meldet sie als
fehlend.

Die Eingaben werden vorher geprueft (Namen, Port, FQDN, Pfad). Ungueltige Felder werden
markiert, der Knopf bleibt gesperrt.

## 6. Databases

![Reiter Databases](sqmDagManager-datenbanken.png)

Die Liste zeigt die Benutzerdatenbanken des globalen Primary, die noch in keiner AG oder schon in
der lokalen Mitglieds-AG sind; Datenbanken anderer AGs werden nicht angeboten.
"Add selected" nimmt sie ueber `Add-sqmDatabaseToDistributedAg` in die lokale AG und
die DAG auf, mit automatischem Seeding oder ueber Backup und Restore.

Die Datenbewegung laesst sich je Datenbank auf dem Forwarder oder dem globalen Primary
unterbrechen und fortsetzen ("Suspend" und "Resume", `ALTER DATABASE ... SET HADR SUSPEND/RESUME`).

## 7. Failover

![Reiter Failover](sqmDagManager-failover.png)

**Refresh readiness** prueft:

- globaler Primary und Forwarder verbunden
- Verbindung zwischen den Mitgliedern
- mindestens eine Datenbank in der DAG
- jede Datenbank synchronisiert oder synchronisierend, nicht unterbrochen
- Send- und Redo-Queue unter 1 MB

**Run failover** ruft `Invoke-sqmDistributedFailover` auf. Ablauf:

1. beide Mitglieder auf `SYNCHRONOUS_COMMIT`
2. warten, bis alle Datenbanken `SYNCHRONIZED` sind (Zeitlimit einstellbar unter
   "Synchronization timeout")
3. warten, bis die `last_commit_lsn` jeder Datenbank auf beiden Seiten gleich ist
   (`-LsnTimeoutSeconds`, Standard 120 Sekunden)
4. globaler Primary auf `SECONDARY`
5. Commit-LSN beider Seiten erneut vergleichen
6. `FORCE_FAILOVER_ALLOW_DATA_LOSS` auf dem neuen Primary (ohne Datenverlust, weil beide Seiten
   synchronisiert sind und auf derselben Commit-LSN stehen)

Wird die Synchronisation oder der LSN-Gleichstand vor dem Rollentausch im Zeitlimit nicht
erreicht, bricht der Failover ab und setzt beide Seiten auf asynchron zurueck. Weichen die
Commit-LSNs nach `SET ROLE = SECONDARY` ab, holt die Funktion den alten Primary mit
`FORCE_FAILOVER` zurueck. Er hat alle Daten, es geht also nichts verloren. Auch dann wird
nichts umgeschaltet. Die LSN-Pruefung gibt es ab sqmSQLTool 1.9.250.0.

**Rollback mode** ueberspringt die Bereitschaftspruefung. Er ist fuer das Zurueckschwenken nach
einem Failover gedacht, wenn die Pruefung wegen der neuen Rollen nicht passt.

**Both sides ASYNCHRONOUS_COMMIT** setzt nach einem Failover oder einem Abbruch beide
Mitglieder wieder auf asynchron.

## 8. Listener

![Reiter Listener](sqmDagManager-listener.png)

Die Richtung ("From AG", "To AG") wird aus den aktuellen DAG-Rollen vorbelegt, "Swap" dreht
sie um. Zwei Wege:

- **Option 1, mit Cluster- und AD-Team**: "a) Save and remove" sichert und entfernt den
  Listener (`Invoke-sqmListenerMigrationPrep`), "b) Register on target AG" registriert ihn auf
  der Ziel-AG neu (`Complete-sqmListenerMigration`). Fuer Umgebungen, in denen das Computerkonto des Listeners
  von einem anderen Team angelegt wird.
- **Option 2, direkt verschieben** ("Move listener", `Move-sqmAlwaysOnListener`): wenn die IP gleich bleibt und
  das Netz von beiden Clustern erreichbar ist.

Beide Wege brauchen einen Windows Server Failover Cluster. Der Listener-Name bleibt gleich.

## 9. Maintenance

![Reiter Maintenance](sqmDagManager-wartung.png)

- **Availability and seeding mode** fuer beide Mitglieder aendern
  (`Set-sqmDistributedAvailabilityGroup`), Knopf "Apply". "Show T-SQL" zeigt die Befehle vorher. Bei
  automatischem Seeding wird auf der Gegenseite `GRANT CREATE ANY DATABASE` gesetzt.
- **Remove Distributed AG** (`Remove-sqmDistributedAvailabilityGroup`) loescht die DAG auf
  beiden Seiten. Vor jedem `DROP` wird geprueft, dass es wirklich eine DAG ist; normale AGs
  werden abgelehnt. Die lokalen AGs und Datenbanken bleiben erhalten.

## 10. Reports

![Reiter Reports](sqmDagManager-berichte.png)

- **Health report of both sides** (`Get-sqmDistributedAgHealth`): TXT und HTML je Instanz,
  die HTML-Datei wird geoeffnet.
- **Failover history (30 days)** (`Get-sqmAlwaysOnFailoverHistory`).
- **Save status as JSON**: der komplette Status beider Seiten, wie ihn
  `Get-sqmDagStatus` liefert, zum Beispiel fuer ein Ticket.
- **Open output folder**.

## 11. Skripting

| Funktion | Zweck |
|---|---|
| `Get-sqmDagStatus` | Server-, AG-, DAG-, Datenbank- und Seeding-Status einer Instanz als Objekt |
| `Set-sqmDistributedAvailabilityGroup` | Verfuegbarkeits- und/oder Seeding-Modus beider Mitglieder |
| `Remove-sqmDistributedAvailabilityGroup` | DAG auf beiden Seiten loeschen, normale AGs werden abgelehnt |
| `Set-sqmDagDataMovement` | `SET HADR SUSPEND / RESUME` fuer eine Datenbank |

Die drei aendernden Funktionen unterstuetzen `-WhatIf` und `-Confirm`,
`Set-sqmDistributedAvailabilityGroup` und `Remove-sqmDistributedAvailabilityGroup` zusaetzlich
`-ScriptOnly` (nur T-SQL ausgeben).

```powershell
Get-sqmDagStatus -SqlInstance SQL01 | Select-Object -ExpandProperty DistributedAgs
Set-sqmDistributedAvailabilityGroup -SqlInstance SQL01 -PartnerInstance SQL02 -DistributedAgName DAG1 -AvailabilityMode SynchronousCommit -ScriptOnly
```

## 12. Getestet und nicht getestet

Getestet unter Windows PowerShell 5.1 gegen zwei SQL Server 2022 Container mit AGs ohne
Cluster (`CLUSTER_TYPE = NONE`): Anlegen, Datenbank aufnehmen, Datenfluss, Moduswechsel,
Unterbrechen und Fortsetzen, Berichte, Entfernen und ein Durchlauf aller Reiter der GUI.

Grenzen der Testumgebung:

- Eine DAG ohne Cluster meldet nie `SYNCHRONIZED`. `Invoke-sqmDistributedFailover` bricht dort
  korrekt ab und setzt auf asynchron zurueck. Der Rollentausch selbst wurde mit den
  gleichwertigen T-SQL-Befehlen in beide Richtungen getestet: vor `SET ROLE` und vor
  `FORCE_FAILOVER_ALLOW_DATA_LOSS` stimmte die `last_commit_lsn` beider Seiten ueberein, die
  Zeilenzahl war gleich, und eine auf dem neuen Primary geschriebene Zeile kam nach dem
  Rueckweg auf der alten Seite an. Den vollstaendigen Erfolgsweg von
  `Invoke-sqmDistributedFailover` vor dem ersten produktiven Einsatz in einer Testumgebung mit
  Cluster pruefen.
- Die Commit-LSN-Pruefung von `Invoke-sqmDistributedFailover` (ab sqmSQLTool 1.9.250.0) wurde
  live getestet: Gleichstand nach Schreiblast im synchronen Modus, erkannte Abweichung bei
  unterbrochenem Forwarder, Gleichstand nach dem Fortsetzen, und der Rueckholweg
  (`SET ROLE = SECONDARY`, dann `FORCE_FAILOVER` auf dem alten Primary) ohne Datenverlust.
- Fuer eigene Pruefungen vor `FORCE_FAILOVER`: `last_hardened_lsn` taugt auf dem Primary nicht
  als Vergleichswert, er zeigt auf das Ende des geschriebenen Log-Blocks und liegt vor dem
  Forwarder, bis neues Log entsteht. `last_commit_lsn` der jeweils lokalen Zeile vergleichen.
- Die Listener-Funktionen brauchen einen Windows Server Failover Cluster. Getestet sind nur
  Eingabepruefung und Ablauf in der GUI.
