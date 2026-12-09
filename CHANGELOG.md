# sqmDagManager - Changelog

## [0.1.6.0] - 2026-12-09

### Neu

- Zwei Port-Felder (Seite A und Seite B) statt eines. Beide werden aus dem jeweiligen Endpoint vorbelegt, die Seiten duerfen verschiedene Ports haben.
- Schaltflaeche "Repair endpoint access and ports": legt fehlende Logins und `GRANT CONNECT` auf allen Replikaten an, setzt `CREATE ANY DATABASE` auf der Ziel-AG und korrigiert bei einer bestehenden Distributed AG die Ports der `LISTENER_URL` (Dry run wird beachtet).
- Das Protokoll des PreChecks nennt bei jeder Warnung und jedem Blocker Meldung und Loesung, nicht nur "Warn".
- Benoetigt sqmSQLTool 1.9.257.0 oder neuer.

## [0.1.5.0] - 2026-12-08

### Geaendert

- Benoetigt jetzt sqmSQLTool 1.9.254.0 oder neuer. Dort blockiert der PreCheck eine leere Ziel-AG
  nicht mehr als "AG ist nicht gesund": SQL Server meldet eine AG ohne Datenbank nicht als HEALTHY,
  vor dem Anlegen der Distributed AG ist das aber der Sollzustand.

## [0.1.4.0] - 2026-12-05

### Behoben

- Das Fenster liess sich nicht mehr schliessen und reagierte nicht mehr, sobald auf dem Reiter
  Databases Datenbanken in der Liste standen. Ursache war das dunkle Scrollbalken-Design
  (DarkMode_Explorer) auf der CheckedListBox: mit Eintraegen kehrt ShowDialog nicht zurueck. Es
  wird dort nicht mehr gesetzt; die Liste hat jetzt helle Scrollbalken. Derselbe Fehler war in
  sqmOlaBackupBuilder 0.1.1.0 aufgefallen. Die bisherigen GUI-Tests oeffneten das Fenster nicht
  modal (-PassThru) und konnten ihn daher nicht sehen.

### Intern

- Neuer Offline-Test (Tests\Test-damModalClose.ps1, aufgerufen von Test-sqmDagManager.ps1): oeffnet
  das Fenster modal wie beim Anwender, fuellt die Datenbankliste und schliesst es wieder, in einem
  eigenen Prozess mit Waechter. Schlaegt ohne die Korrektur fehl (Exit-Code 3), besteht mit ihr unter
  Windows PowerShell 5.1 und PowerShell 7.

## [0.1.3.0] - 2026-12-05

### Geaendert

- Benoetigt jetzt sqmSQLTool 1.9.251.0 oder neuer. Ab dieser Version sind auch die Meldungen,
  die sqmSQLTool liefert und die GUI im Protokoll und in Fehlerdialogen durchreicht, englisch
  (Schritte, Warnungen, Fehlertexte, Gruende und LSN-Abweichungen). Das Protokoll ist damit
  durchgehend en-US.
- Testskript: die Protokollpruefung umfasst jetzt jede Zeile, auch die durchgereichten.

## [0.1.2.0] - 2026-12-05

### Geaendert

- Die Oberflaeche ist jetzt durchgehend englisch (en-US): Reiter, Beschriftungen, Knoepfe,
  Spaltenkoepfe, Hinweise, Rueckfragen, Protokoll- und Fehlermeldungen. Ursache und Loesung bei
  Fehlern kommen in der englischen Fassung aus sqmSQLTool, die Voraussetzungspruefung zeigt
  `MessageEn`/`RemedyEn`.
- Meldungen und Hilfetexte (Get-Help) der Skriptfunktionen und die Ausgaben von Install.ps1
  sind ebenfalls englisch.
- Der Hinweistext im Reiter Failover nennt jetzt auch die Commit-LSN-Pruefung.
- Testskript: neue Pruefung, dass keine deutschen Texte in der Oberflaeche stehen.
- Voraussetzungspruefung zeigt Bereich und Pruefung englisch (`CategoryEn`/`NameEn`).
- Darstellung: Hinweistexte werden nicht mehr abgeschnitten (Hoehe vorsichtiger berechnet),
  Spaltenkoepfe bleiben einzeilig und enden bei Platzmangel mit Auslassungspunkten.
- Handbuch (weiter deutsch) nennt die englischen Beschriftungen, Screenshots erneuert.

## [0.1.1.0] - 2026-12-05

### Geaendert

- Benoetigt jetzt sqmSQLTool 1.9.250.0 oder neuer. Ab dieser Version wartet
  `Invoke-sqmDistributedFailover` vor dem Rollentausch, bis die `last_commit_lsn` jeder
  Datenbank auf beiden Seiten gleich ist, und prueft nach `SET ROLE = SECONDARY` erneut. Bei
  einer Abweichung holt es den alten Primary mit `FORCE_FAILOVER` zurueck, ohne Datenverlust.
- Handbuch, Abschnitt 7 und 12: Ablauf mit LSN-Pruefung und Testumfang ergaenzt.

## [0.1.0.0] - 2026-12-05

### Erste Version

- WinForms-GUI `Show-sqmDagManager` im Visual-Studio-Dark-Design der uebrigen Werkzeuge fuer
  alle Vorgaenge rund um Distributed Availability Groups: Uebersicht, Einrichten, Datenbanken,
  Failover, Listener, Wartung, Berichte.
- Beide Seiten in einem Fenster; globaler Primary und Forwarder werden je DAG selbst ermittelt,
  jeder Befehl geht an die richtige Instanz.
- Alle Vorgaenge laufen ueber die Routinen des sqmSQLTool (ab 1.9.249.0) in einem
  Hintergrund-Runspace; Fortschritt im Protokoll und in `%APPDATA%\sqmDagManager\logs`.
- Trockenlauf (`-WhatIf`) fuer alle aendernden Aktionen, Rueckfrage vor jeder Aenderung,
  Namenseingabe beim Entfernen.
- Neue Funktionen fuer Skripte: `Get-sqmDagStatus`, `Set-sqmDistributedAvailabilityGroup`,
  `Remove-sqmDistributedAvailabilityGroup`, `Set-sqmDagDataMovement`.
- Testskript mit Docker-Labor (zwei SQL Server 2022 Container, AGs ohne Cluster) fuer den
  kompletten Lebenszyklus und einen GUI-Durchlauf.

Nicht im Labor pruefbar: der Erfolgsweg von `Invoke-sqmDistributedFailover` (eine DAG ohne
Cluster meldet nie SYNCHRONIZED) und die Listener-Funktionen (brauchen WSFC).
