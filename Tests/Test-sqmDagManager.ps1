<#
.SYNOPSIS
    Tests fuer sqmDagManager: offline (Eingabepruefung, T-SQL-Bausteine, Modul) und live gegen das Labor.

.DESCRIPTION
    Ohne -SqlInstanceA/-SqlInstanceB laufen nur die Offline-Pruefungen.
    Live (Tests\Lab\New-DagLab.ps1): kompletter Lebenszyklus einer Distributed AG mit den sqmSQLTool-
    Routinen und den eigenen Funktionen - anlegen, Datenbank aufnehmen, Suspend/Resume, Modus aendern,
    geplanter Failover A->B ohne Datenverlust, Rollback B->A, entfernen. -Gui steuert danach dieselben
    Ablaeufe ueber die Oberflaeche (Show-sqmDagManager -PassThru) und speichert Bildschirmfotos in docs\.
    Hinterlaesst das Labor im Ausgangszustand (keine Distributed AG, DagDb2 bleibt in AG1).

.EXAMPLE
    .\Test-sqmDagManager.ps1 -SqlInstanceA 'localhost,14341' -SqlInstanceB 'localhost,14342' -SqlCredential $sa -Gui
#>
[CmdletBinding()]
param (
	[string]$SqlInstanceA,
	[string]$SqlInstanceB,
	[System.Management.Automation.PSCredential]$SqlCredential,
	[string]$HostA = 'agnode1',
	[string]$HostB = 'agnode2',
	[string]$AgA = 'AG1',
	[string]$AgB = 'AG2',
	[string]$SqmSQLToolPath,
	[switch]$Gui
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$global:damTestPass = 0; $global:damTestFail = 0
# global, damit es auch in Bloecken im Modulbereich (& $mod { ... }) sichtbar ist
function global:Assert-Test
{
	param ([string]$Name, [bool]$Condition, [string]$Detail = '')
	if ($Condition) { $global:damTestPass++; Write-Host "  [PASS] $Name" -ForegroundColor Green }
	else { $global:damTestFail++; Write-Host "  [FAIL] $Name $Detail" -ForegroundColor Red }
}

if ($SqmSQLToolPath) { $env:SQMDAG_SQMSQLTOOL_PATH = $SqmSQLToolPath }
Import-Module (Join-Path $root 'sqmDagManager.psd1') -Force
$mod = Get-Module sqmDagManager

Write-Host "== Offline (PowerShell $($PSVersionTable.PSVersion))" -ForegroundColor Cyan
$exp = @($mod.ExportedFunctions.Keys | Sort-Object)
Assert-Test 'Fuenf Funktionen exportiert' ($exp.Count -eq 5) ($exp -join ',')
Assert-Test 'sqmSQLTool nicht beim Import geladen (schneller GUI-Start)' (-not (Get-Module sqmSQLTool) -or $SqmSQLToolPath)
& $mod {
	Assert-Test 'Instanzname gueltig' ($null -eq (Test-damName -Kind Instance -Value 'SQL01\INST1'))
	Assert-Test 'Instanzname mit Port gueltig' ($null -eq (Test-damName -Kind Instance -Value 'localhost,14341'))
	Assert-Test 'Instanzname mit Leerzeichen abgelehnt' ($null -ne (Test-damName -Kind Instance -Value 'SQL 01'))
	Assert-Test 'AG-Name mit ] abgelehnt' ($null -ne (Test-damName -Kind AgName -Value 'AG]1'))
	Assert-Test 'Port 70000 abgelehnt' ($null -ne (Test-damName -Kind Port -Value '70000'))
	Assert-Test 'UNC-Pfad gueltig' ($null -eq (Test-damName -Kind Path -Value '\\fs01\backup\dag'))
	Assert-Test 'Leeres Pflichtfeld abgelehnt' ($null -ne (Test-damName -Kind Fqdn -Value ''))
	Assert-Test 'SQL-Name maskiert ]' ((ConvertTo-damSqlName 'a]b') -eq '[a]]b]')
	Assert-Test 'SQL-String maskiert Hochkomma' ((ConvertTo-damSqlString "o'k") -eq "N'o''k'")
	$e = Resolve-damError -Message 'Login failed for user sa'
	Assert-Test 'Fehlerauflösung Auth' ($e.Category -eq 'Auth')
	$e = Resolve-damError -Message 'irgendwas'
	Assert-Test 'Fehlerauflösung unbekannt behaelt Text' ($e.Category -eq 'Unknown' -and $e.Raw -eq 'irgendwas')
	$st = Get-damResultStatus -Output @([PSCustomObject]@{ Status = 'FAILED'; Error = 'kaputt' })
	Assert-Test 'Ergebnis FAILED erkannt' ($st.Status -eq 'FAILED' -and $st.Text -eq 'kaputt')
	$st = Get-damResultStatus -Output @([PSCustomObject]@{ Status = 'READY_FOR_AD_TEAM' })
	Assert-Test 'Unbekannter Erfolgsstatus bleibt erhalten' ($st.Status -eq 'READY_FOR_AD_TEAM')
	$p = Find-damSqmSQLTool
	Assert-Test "sqmSQLTool gefunden ($p)" ([bool]$p)
}
$r = Remove-sqmDistributedAvailabilityGroup -SqlInstance 'X1', 'X2' -DistributedAgName "D]AG" -ScriptOnly
Assert-Test 'DROP-Skript prueft is_distributed' ($r.Scripts['X1'] -match 'is_distributed = 1' -and $r.Scripts['X1'] -match 'DROP AVAILABILITY GROUP \[D\]\]AG\]')
$r = Set-sqmDagDataMovement -SqlInstance 'X1' -DatabaseName 'a', 'b' -Action Resume -ScriptOnly
Assert-Test 'Resume-Skript fuer zwei Datenbanken' (($r.Scripts['X1'] -split "`n").Count -eq 2 -and $r.Scripts['X1'] -match 'SET HADR RESUME')

# Fenster modal (ShowDialog wie beim Anwender) mit gefuellter Datenbankliste muss sich schliessen lassen.
# Bis 0.1.3.0 hing es hier (DarkMode_Explorer auf der CheckedListBox). Eigener Prozess, damit ein Haenger
# den Test nicht blockiert. Nicht mit -WindowStyle Hidden starten: das gilt auch fuer das erste Fenster,
# das Formular wird dann nie gezeichnet und der Fehler tritt nicht auf.
$psExe = (Get-Process -Id $PID).Path
$modalArgs = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'Test-damModalClose.ps1'), '-ModuleRoot', $root)
$modalProc = Start-Process -FilePath $psExe -ArgumentList $modalArgs -PassThru -NoNewWindow
$null = $modalProc.Handle   # PS 5.1: ohne fruehen Handle-Zugriff bleibt ExitCode leer
if (-not $modalProc.WaitForExit(60000)) { $modalProc.Kill(); $modalExit = -1 } else { $modalExit = $modalProc.ExitCode }
Assert-Test 'Fenster modal mit gefuellter Datenbankliste schliessbar (kein Haenger)' ($modalExit -eq 0) "Exit-Code $modalExit"

if (-not $SqlInstanceA -or -not $SqlInstanceB)
{
	Write-Host "`nNur offline: $global:damTestPass bestanden, $global:damTestFail fehlgeschlagen." -ForegroundColor Cyan
	exit $global:damTestFail
}

# ------------------------------------------------------------------------------------------------
Write-Host "`n== Live: $SqlInstanceA <-> $SqlInstanceB" -ForegroundColor Cyan
& $mod { Initialize-damDependency }
$c = @{}
if ($SqlCredential) { $c['SqlCredential'] = $SqlCredential }
$dag = 'DAG_Test'
$q = { param ($i, $sql) Invoke-DbaQuery -SqlInstance $i @c -Query $sql -EnableException }
function Get-DagEntry { param ($Inst) (Get-sqmDagStatus -SqlInstance $Inst @c).DistributedAgs | Where-Object DagName -EQ $dag }
function Wait-Until
{
	param ([scriptblock]$Until, [int]$Seconds = 120, [string]$What)
	$deadline = (Get-Date).AddSeconds($Seconds)
	do { if (& $Until) { return $true }; Start-Sleep -Seconds 2 } while ((Get-Date) -lt $deadline)
	Write-Host "    Zeitlimit: $What" -ForegroundColor Yellow
	return $false
}
function Reset-Lab
{
	# Ausgangszustand: keine DAG, B ohne Datenbanken, DagDb2 auf A in keiner AG.
	# Ist B noch globaler Primary (abgebrochener Lauf), erst zurueckschwenken - sonst blieben die
	# Datenbanken auf A nach dem DROP im Zustand RESTORING.
	$eb = Get-DagEntry $SqlInstanceB
	if ($eb -and $eb.IsGlobalPrimary)
	{
		Write-Host '    Reset: B ist globaler Primary, schwenke auf A zurueck' -ForegroundColor Yellow
		$modeSql = "ALTER AVAILABILITY GROUP [$dag] MODIFY AVAILABILITY GROUP ON N'$AgA' WITH (AVAILABILITY_MODE = SYNCHRONOUS_COMMIT), N'$AgB' WITH (AVAILABILITY_MODE = SYNCHRONOUS_COMMIT)"
		& $q $SqlInstanceB $modeSql | Out-Null; & $q $SqlInstanceA $modeSql | Out-Null
		Start-Sleep -Seconds 5
		& $q $SqlInstanceB "ALTER AVAILABILITY GROUP [$dag] SET (ROLE = SECONDARY)" | Out-Null
		& $q $SqlInstanceA "ALTER AVAILABILITY GROUP [$dag] FORCE_FAILOVER_ALLOW_DATA_LOSS" | Out-Null
		Start-Sleep -Seconds 5
	}
	foreach ($i in $SqlInstanceA, $SqlInstanceB) { & $q $i "IF EXISTS (SELECT 1 FROM sys.availability_groups WHERE name = '$dag' AND is_distributed = 1) DROP AVAILABILITY GROUP [$dag]" | Out-Null }
	foreach ($d in 'DagDb1', 'DagDb2')
	{
		& $q $SqlInstanceB "IF EXISTS (SELECT 1 FROM sys.availability_databases_cluster adc JOIN sys.availability_groups ag ON ag.group_id = adc.group_id WHERE ag.name = '$AgB' AND adc.database_name = '$d') ALTER AVAILABILITY GROUP [$AgB] REMOVE DATABASE [$d]" | Out-Null
		& $q $SqlInstanceB "IF DB_ID('$d') IS NOT NULL DROP DATABASE [$d]" | Out-Null
	}
	& $q $SqlInstanceA "IF EXISTS (SELECT 1 FROM sys.availability_databases_cluster adc JOIN sys.availability_groups ag ON ag.group_id = adc.group_id WHERE ag.name = '$AgA' AND adc.database_name = 'DagDb2') ALTER AVAILABILITY GROUP [$AgA] REMOVE DATABASE [DagDb2]" | Out-Null
}
Reset-Lab

$sa = Get-sqmDagStatus -SqlInstance $SqlInstanceA @c
$sb = Get-sqmDagStatus -SqlInstance $SqlInstanceB @c
Assert-Test 'Status A: HADR aktiv, sysadmin' ($sa.HadrEnabled -and $sa.IsSysadmin)
Assert-Test "Status A: $AgA ist PRIMARY" (($sa.AvailabilityGroups | Where-Object AgName -EQ $AgA).Role -eq 'PRIMARY')
Assert-Test "Status B: $AgB vorhanden, ohne Datenbanken" (@(($sb.AvailabilityGroups | Where-Object AgName -EQ $AgB).Databases).Count -eq 0)
Assert-Test 'Status A: Endpoint erkannt' ($sa.EndpointPort -eq 5022)
Assert-Test 'Status A: DagDb2 in keiner AG' ((($sa.UserDatabases | Where-Object DatabaseName -EQ 'DagDb2').AgName) -eq '')

$pre = Test-sqmDistributedAgMigrationPrerequisite -SourceInstance $SqlInstanceA -SourceAgName $AgA -TargetInstance $SqlInstanceB -TargetAgName $AgB `
	-DistributedAgName $dag -SourceFqdn $HostA -TargetFqdn $HostB -EndpointPort 5022 -SeedingMode Automatic @c
Assert-Test "Voraussetzungen gelaufen ($($pre.Passed) ok, $(@($pre.Warnings).Count) Warnungen, $(@($pre.Blockers).Count) Blocker)" (@($pre.Checks).Count -gt 5)
foreach ($b in $pre.Blockers) { Write-Host "    Blocker: $($b.Name): $($b.MessageDe)" -ForegroundColor Yellow }

$newP = @{ PrimaryInstance = $SqlInstanceA; PrimaryAgName = $AgA; SecondaryInstance = $SqlInstanceB; SecondaryAgName = $AgB
	PrimaryFqdn = $HostA; SecondaryFqdn = $HostB; DistributedAgName = $dag; EndpointPort = 5022; SeedingMode = 'Automatic'; EnableException = $true }
$r = New-sqmDistributedAvailabilityGroup @newP @c -WhatIf
Assert-Test 'Anlegen -WhatIf aendert nichts' ($r.Status -eq 'WHATIF' -and -not (Get-DagEntry $SqlInstanceA))
$r = New-sqmDistributedAvailabilityGroup @newP @c -Confirm:$false
Assert-Test 'Distributed AG angelegt (New-sqmDistributedAvailabilityGroup)' ($r.Status -eq 'SUCCESS') $r.Error
$ok = Wait-Until -What 'DagDb1 auf B' -Until { $e = Get-DagEntry $SqlInstanceB; [bool]($e.Databases | Where-Object { $_.DatabaseName -eq 'DagDb1' -and $_.IsLocal }) }
Assert-Test 'DagDb1 per Automatic Seeding auf dem Forwarder (lokale Zeile)' $ok
$ea = Get-DagEntry $SqlInstanceA; $eb = Get-DagEntry $SqlInstanceB
Assert-Test 'A ist globaler Primary, B Forwarder' ($ea.IsGlobalPrimary -and $eb -and -not $eb.IsGlobalPrimary)
Assert-Test 'Primary-Sicht: lokale und entfernte Zeile je Datenbank' ([bool]($ea.Databases | Where-Object { $_.DatabaseName -eq 'DagDb1' -and $_.IsLocal -and $_.MemberAg -eq $AgA }) -and [bool]($ea.Databases | Where-Object { $_.DatabaseName -eq 'DagDb1' -and -not $_.IsLocal -and $_.MemberAg -eq $AgB }))
Assert-Test 'Mitglieder: LISTENER_URL und Modus gelesen' (($ea.Members | Where-Object MemberAg -EQ $AgB).EndpointUrl -match $HostB -and ($ea.Members | Select-Object -First 1).AvailabilityMode -eq 'ASYNCHRONOUS_COMMIT')

# Datenbank aufnehmen (DagDb2 ist noch in keiner AG -> zuerst in AG1, dann Seeding)
$r = Add-sqmDatabaseToDistributedAg -SqlInstance $SqlInstanceA -AvailabilityGroupName $dag -DatabaseName DagDb2 -SecondaryInstance $SqlInstanceB `
	-SourceAvailabilityGroupName $AgA -TargetAvailabilityGroupName $AgB -SeedingMode Automatic -EnableException -Confirm:$false @c
Assert-Test 'DagDb2 aufgenommen (Add-sqmDatabaseToDistributedAg)' ($r.Status -ne 'FAILED') $r.Error
$ok = Wait-Until -What 'DagDb2 auf B' -Until { $e = Get-DagEntry $SqlInstanceB; [bool]($e.Databases | Where-Object { $_.DatabaseName -eq 'DagDb2' -and $_.IsLocal }) }
Assert-Test 'DagDb2 auf dem Forwarder angekommen' $ok

# Suspend / Resume auf dem Forwarder
$r = Set-sqmDagDataMovement -SqlInstance $SqlInstanceB -DatabaseName DagDb1 -Action Suspend -Confirm:$false @c
$eb = Get-DagEntry $SqlInstanceB
Assert-Test 'Suspend auf Forwarder sichtbar' ($r.Status -eq 'SUCCESS' -and ($eb.Databases | Where-Object { $_.DatabaseName -eq 'DagDb1' -and $_.IsLocal }).Suspended)
$ea = Get-DagEntry $SqlInstanceA
$rd = & $mod { param ($pe, $fe) $cx = @{ HasDag = $true; PrimaryEntry = $pe; PrimaryInstance = 'A'; PrimaryAg = 'x'; ForwarderEntry = $fe; ForwarderInstance = 'B'; ForwarderAg = 'y' }; Get-damReadiness -Ctx $cx } $ea $eb
Assert-Test 'Bereitschaft: unterbrochene Datenbank wird gemeldet' ([bool]($rd | Where-Object { -not $_.Ok -and $_.Text -match 'DagDb1' })) (($rd | ForEach-Object Text) -join ' | ')
$r = Set-sqmDagDataMovement -SqlInstance $SqlInstanceB -DatabaseName DagDb1 -Action Resume -Confirm:$false @c
$ok = Wait-Until -Seconds 60 -What 'Resume' -Until { -not ((Get-DagEntry $SqlInstanceB).Databases | Where-Object { $_.DatabaseName -eq 'DagDb1' -and $_.IsLocal }).Suspended }
Assert-Test 'Resume auf Forwarder' ($r.Status -eq 'SUCCESS' -and $ok)
$r = Set-sqmDagDataMovement -SqlInstance $SqlInstanceB -DatabaseName master -Action Suspend -Confirm:$false @c -WarningAction SilentlyContinue
Assert-Test 'Suspend einer Nicht-AG-Datenbank abgelehnt' ($r.Status -eq 'FAILED')

# Modus aendern
$r = Set-sqmDistributedAvailabilityGroup -SqlInstance $SqlInstanceA -PartnerInstance $SqlInstanceB -DistributedAgName $dag -AvailabilityMode SynchronousCommit -ScriptOnly @c
Assert-Test 'Modus-Skript fuer beide Instanzen und Mitglieder' ($r.Scripts.Count -eq 2 -and $r.Scripts[$SqlInstanceA] -match "N'$AgA' WITH \(AVAILABILITY_MODE = SYNCHRONOUS_COMMIT\)" -and $r.Scripts[$SqlInstanceA] -match "N'$AgB'")
$r = Set-sqmDistributedAvailabilityGroup -SqlInstance $SqlInstanceA -PartnerInstance $SqlInstanceB -DistributedAgName $dag -AvailabilityMode SynchronousCommit -Confirm:$false @c
Assert-Test 'SYNCHRONOUS_COMMIT auf beiden Seiten gesetzt' ($r.Status -eq 'SUCCESS' -and @((Get-DagEntry $SqlInstanceA).Members | Where-Object AvailabilityMode -NE 'SYNCHRONOUS_COMMIT').Count -eq 0 -and @((Get-DagEntry $SqlInstanceB).Members | Where-Object AvailabilityMode -NE 'SYNCHRONOUS_COMMIT').Count -eq 0) $r.Error
$r = Set-sqmDistributedAvailabilityGroup -SqlInstance $SqlInstanceA -PartnerInstance $SqlInstanceB -DistributedAgName $AgA -AvailabilityMode SynchronousCommit -Confirm:$false @c -WarningAction SilentlyContinue
Assert-Test 'Normale AG wird von Set-... abgelehnt' ($r.Status -eq 'FAILED')
$r = Set-sqmDistributedAvailabilityGroup -SqlInstance $SqlInstanceA -PartnerInstance $SqlInstanceB -DistributedAgName $dag -AvailabilityMode AsynchronousCommit -Confirm:$false @c
Assert-Test 'zurueck auf ASYNCHRONOUS_COMMIT' ($r.Status -eq 'SUCCESS')

function Test-LsnEqual
{
	# Verglichen wird last_commit_lsn der jeweils lokalen Zeile. last_hardened_lsn taugt auf dem Primary nicht:
	# er zeigt auf das Ende des geschriebenen Log-Blocks und liegt vor dem Forwarder, bis neues Log entsteht.
	param ($From, $To)
	$sql = "SELECT MAX(last_commit_lsn) AS L FROM sys.dm_hadr_database_replica_states WHERE is_local = 1 AND database_id = DB_ID('DagDb1')"
	$lf = (& $q $From $sql).L
	$lt = (& $q $To $sql).L
	[bool]($lf -isnot [DBNull] -and $null -ne $lf -and "$lf" -eq "$lt")
}

function Show-DagDbState
{
	$sql = "SELECT ag.name AS Ag, ar.replica_server_name AS Rep, drs.is_local AS Loc, drs.synchronization_state_desc AS St, drs.is_suspended AS Susp, drs.suspend_reason_desc AS Reason, drs.last_commit_lsn AS CommitLsn FROM sys.dm_hadr_database_replica_states drs JOIN sys.availability_replicas ar ON ar.replica_id = drs.replica_id JOIN sys.availability_groups ag ON ag.group_id = drs.group_id WHERE drs.database_id = DB_ID('DagDb1')"
	foreach ($inst in $SqlInstanceA, $SqlInstanceB) { Write-Host "    -- $inst"; & $q $inst $sql | Format-Table -AutoSize | Out-String -Width 200 | Write-Host }
}

# Failover ueber sqmSQLTool
& $q $SqlInstanceA "INSERT DagDb1.dbo.Ping (Note) SELECT TOP (500) 'vor Failover' FROM sys.all_objects" | Out-Null
# DagDb1 bleibt zwischen Laeufen erhalten: Zeilen von B tragen eine Lauf-Kennung, alte Laeufe zaehlen nicht mit
$runTag = 'auf B ' + [guid]::NewGuid().ToString('N').Substring(0, 12)
$cntA = (& $q $SqlInstanceA "SELECT COUNT(*) AS C FROM DagDb1.dbo.Ping WHERE Note NOT LIKE 'auf B %'").C
$lagOk = Wait-Until -Seconds 30 -What 'Verzoegerung' -Until { $null -ne ((Get-DagEntry $SqlInstanceA).Databases | Where-Object { $_.DatabaseName -eq 'DagDb1' -and -not $_.IsLocal }).LagSeconds }
Assert-Test 'Verzoegerung berechnet (nach Schreibaktivitaet)' $lagOk
$r = Invoke-sqmDistributedFailover -SqlInstance $SqlInstanceA -TargetInstance $SqlInstanceB -AvailabilityGroupName $dag -WhatIf @c
Assert-Test 'Failover -WhatIf' ($r.Status -eq 'WHATIF')
$r = Invoke-sqmDistributedFailover -SqlInstance $SqlInstanceA -TargetInstance $SqlInstanceB -AvailabilityGroupName $dag -Force -Confirm:$false -SyncTimeoutSeconds 30 @c
if ($r.Status -eq 'SUCCESS')
{
	Assert-Test 'Failover A->B (Invoke-sqmDistributedFailover)' $true
	$failedOverBySqm = $true
}
else
{
	# Im Labor (CLUSTER_TYPE = NONE) meldet die DAG auch im Sync-Modus nie SYNCHRONIZED, nur SYNCHRONIZING.
	# Dann muss der Failover sauber abbrechen: nichts umgeschaltet, Modus zurueck auf ASYNC.
	$ea = Get-DagEntry $SqlInstanceA
	Assert-Test 'Failover bricht ohne SYNCHRONIZED sicher ab (nichts umgeschaltet)' ($r.Error -match 'SYNCHRONIZED' -and $ea.IsGlobalPrimary) $r.Error
	Assert-Test 'Abbruch setzt beide Seiten auf ASYNCHRONOUS_COMMIT zurueck' (@($ea.Members | Where-Object AvailabilityMode -NE 'ASYNCHRONOUS_COMMIT').Count -eq 0 -and @((Get-DagEntry $SqlInstanceB).Members | Where-Object AvailabilityMode -NE 'ASYNCHRONOUS_COMMIT').Count -eq 0)
	Write-Host '    Labor: Rollenwechsel wird mit dem Microsoft-T-SQL nachgestellt, um Statuserkennung und Datenstand zu pruefen.' -ForegroundColor Yellow
	$failedOverBySqm = $false
	$modeSql = "ALTER AVAILABILITY GROUP [$dag] MODIFY AVAILABILITY GROUP ON N'$AgA' WITH (AVAILABILITY_MODE = SYNCHRONOUS_COMMIT), N'$AgB' WITH (AVAILABILITY_MODE = SYNCHRONOUS_COMMIT)"
	& $q $SqlInstanceA $modeSql | Out-Null; & $q $SqlInstanceB $modeSql | Out-Null
	# Ablauf nach Microsoft: warten, bis beide Seiten denselben Stand haben, SET ROLE = SECONDARY, Stand erneut
	# vergleichen (jeweils die LOKALE Zeile), erst dann FORCE_FAILOVER. Ohne das Warten vorher kann die
	# Gegenseite noch im Neuaufbau der Verbindung stecken; nach SET ROLE fliesst dann nichts mehr.
	$null = Wait-Until -Seconds 90 -What 'Stand gleich vor SET ROLE' -Until { Test-LsnEqual $SqlInstanceA $SqlInstanceB }
	& $q $SqlInstanceA "ALTER AVAILABILITY GROUP [$dag] SET (ROLE = SECONDARY)" | Out-Null
	$lsnOk = Wait-Until -Seconds 60 -What 'LSN gleich' -Until { Test-LsnEqual $SqlInstanceA $SqlInstanceB }
	Assert-Test 'Commit-LSN von DagDb1 auf beiden Seiten gleich (lokale Zeilen)' $lsnOk
	if (-not $lsnOk) { Show-DagDbState }
	& $q $SqlInstanceB "ALTER AVAILABILITY GROUP [$dag] FORCE_FAILOVER_ALLOW_DATA_LOSS" | Out-Null
}
$ok = Wait-Until -Seconds 60 -What 'B Primary' -Until { (Get-DagEntry $SqlInstanceB).IsGlobalPrimary }
Assert-Test 'Status erkennt B als globalen Primary' $ok
$ea = Get-DagEntry $SqlInstanceA
Assert-Test 'Status erkennt A als Forwarder' ($ea -and -not $ea.IsGlobalPrimary)
$w = Wait-Until -Seconds 60 -What 'Schreiben auf B' -Until { try { & $q $SqlInstanceB "INSERT DagDb1.dbo.Ping (Note) VALUES ('$runTag')" | Out-Null; $true } catch { $false } }
Assert-Test 'Neuer globaler Primary ist beschreibbar' $w
$cntB = (& $q $SqlInstanceB "SELECT COUNT(*) AS C FROM DagDb1.dbo.Ping WHERE Note NOT LIKE 'auf B %'").C
Assert-Test "Kein Datenverlust (A $cntA = B $cntB Zeilen vor dem Schreiben auf B)" ($cntA -eq $cntB)

# Zurueck B -> A
if ($failedOverBySqm)
{
	$r = Invoke-sqmDistributedFailover -SqlInstance $SqlInstanceB -TargetInstance $SqlInstanceA -AvailabilityGroupName $dag -Rollback -Force -Confirm:$false -SyncTimeoutSeconds 120 @c
	Assert-Test 'Rollback B->A (Invoke-sqmDistributedFailover -Rollback)' ($r.Status -eq 'SUCCESS') $r.Error
}
else
{
	$null = Wait-Until -Seconds 90 -What 'Stand gleich vor SET ROLE (Rueckweg)' -Until { Test-LsnEqual $SqlInstanceB $SqlInstanceA }
	& $q $SqlInstanceB "ALTER AVAILABILITY GROUP [$dag] SET (ROLE = SECONDARY)" | Out-Null
	$lsnOk = Wait-Until -Seconds 60 -What 'LSN gleich (Rueckweg)' -Until { Test-LsnEqual $SqlInstanceB $SqlInstanceA }
	Assert-Test 'Rueckweg: Commit-LSN auf beiden Seiten gleich (lokale Zeilen)' $lsnOk
	if (-not $lsnOk) { Show-DagDbState }
	& $q $SqlInstanceA "ALTER AVAILABILITY GROUP [$dag] FORCE_FAILOVER_ALLOW_DATA_LOSS" | Out-Null
}
$ok = Wait-Until -Seconds 60 -What 'A Primary' -Until { (Get-DagEntry $SqlInstanceA).IsGlobalPrimary }
Assert-Test 'A wieder globaler Primary' $ok
$ok = Wait-Until -Seconds 60 -What 'Zeile von B auf A' -Until { try { (& $q $SqlInstanceA "SELECT COUNT(*) AS C FROM DagDb1.dbo.Ping WHERE Note = '$runTag'").C -eq 1 } catch { $false } }
Assert-Test 'Auf B geschriebene Zeile nach dem Rueckweg auf A vorhanden' $ok
Set-sqmDistributedAvailabilityGroup -SqlInstance $SqlInstanceA -PartnerInstance $SqlInstanceB -DistributedAgName $dag -AvailabilityMode AsynchronousCommit -Confirm:$false @c | Out-Null

# Entfernen
$r = Remove-sqmDistributedAvailabilityGroup -SqlInstance $SqlInstanceA -DistributedAgName $AgA -Confirm:$false @c -WarningAction SilentlyContinue
Assert-Test 'Remove lehnt normale AG ab' ($r.Status -eq 'FAILED' -and ((Get-sqmDagStatus -SqlInstance $SqlInstanceA @c).AvailabilityGroups | Where-Object AgName -EQ $AgA))
$r = Remove-sqmDistributedAvailabilityGroup -SqlInstance $SqlInstanceA, $SqlInstanceB -DistributedAgName $dag -WhatIf @c
Assert-Test 'Remove -WhatIf laesst die DAG bestehen' ([bool](Get-DagEntry $SqlInstanceA))
$r = Remove-sqmDistributedAvailabilityGroup -SqlInstance $SqlInstanceA, $SqlInstanceB -DistributedAgName $dag -Confirm:$false @c
Assert-Test 'Distributed AG auf beiden Seiten entfernt' ($r.Status -eq 'SUCCESS' -and -not (Get-DagEntry $SqlInstanceA) -and -not (Get-DagEntry $SqlInstanceB))
Assert-Test "Mitglieds-AG $AgA mit Datenbanken unberuehrt" (@(((Get-sqmDagStatus -SqlInstance $SqlInstanceA @c).AvailabilityGroups | Where-Object AgName -EQ $AgA).Databases).Count -eq 2)

if ($Gui)
{
	# --------------------------------------------------------------------------------------------
	Write-Host "`n== GUI (Show-sqmDagManager -PassThru)" -ForegroundColor Cyan
	Reset-Lab
	$ui = Show-sqmDagManager -SideA $SqlInstanceA -SideB $SqlInstanceB -PassThru
	$ui.NoDialogs = $true; $ui.AutoConfirm = $true
	$ui.Auth.SelectedIndex = $(if ($SqlCredential) { 1 } else { 0 })
	if ($SqlCredential) { $ui.User.Text = $SqlCredential.UserName; $ui.Password.Text = $SqlCredential.GetNetworkCredential().Password }
	function Wait-Gui
	{
		param ([scriptblock]$Until, [int]$Seconds = 120)
		$deadline = (Get-Date).AddSeconds($Seconds)
		while ((Get-Date) -lt $deadline)
		{
			[System.Windows.Forms.Application]::DoEvents()
			if (& $Until) { return $true }
			Start-Sleep -Milliseconds 100
		}
		return $false
	}
	function Wait-GuiIdle { param ([int]$Seconds = 180) Wait-Gui -Seconds $Seconds -Until { -not $ui.Busy -and $ui.Jobs.Count -eq 0 -and $ui.RefreshPending -eq 0 } }
	function Invoke-GuiRefresh { & $mod { Invoke-damRefresh -Quiet }; Wait-GuiIdle | Out-Null }
	function Save-GuiShot
	{
		param ([int]$Tab, [string]$File)
		$ui.Tabs.SelectedIndex = $Tab
		Wait-Gui -Seconds 1 -Until { $false } | Out-Null
		$bmp = New-Object System.Drawing.Bitmap($ui.Form.Width, $ui.Form.Height)
		$ui.Form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $ui.Form.Width, $ui.Form.Height)))
		$bmp.Save((Join-Path $root "docs\$File"), [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
	}
	function Get-LogText { $ui.Log.Text }

	Assert-Test 'Module im Hintergrund geladen' (Wait-Gui -Seconds 180 -Until { $ui.PoolReady -and $ui.SqmVersion })
	Invoke-GuiRefresh
	Assert-Test 'Beide Seiten gelesen' ([bool]($ui.Status.A -and $ui.Status.B))
	Assert-Test 'Noch keine Distributed AG in der Auswahl' ($ui.DagCombo.Items.Count -eq 0)
	Assert-Test 'Anlegen freigegeben, Failover gesperrt' ($ui.BtnCreate.Enabled -and -not $ui.BtnFailover.Enabled)

	# Einrichten
	$ui.SetupSrcAg.SelectedItem = @($ui.SetupSrcAg.Items | Where-Object { $_ -like "$AgA *" })[0]
	$ui.SetupTgtAg.SelectedItem = @($ui.SetupTgtAg.Items | Where-Object { $_ -like "$AgB *" })[0]
	$ui.SetupDagName.Text = $dag; $ui.SetupFqdnA.Text = $HostA; $ui.SetupFqdnB.Text = $HostB
	& $mod { Show-damSetupPreview }
	Assert-Test 'T-SQL-Vorschau CREATE + JOIN' ($ui.SetupScript.Text -match "CREATE AVAILABILITY GROUP \[$dag\]" -and $ui.SetupScript.Text -match 'JOIN' -and $ui.SetupScript.Text -match "TCP://$($HostB):5022")
	& $mod { Invoke-damPrerequisite }; Wait-GuiIdle | Out-Null
	Assert-Test 'Voraussetzungen in der Tabelle' ($ui.GridPrereq.Rows.Count -gt 5)
	Save-GuiShot 1 'sqmDagManager-einrichten.png'
	$ui.SetupDagName.Text = 'bad]name'
	& $mod { Invoke-damCreateDag }
	Assert-Test 'Ungueltiger DAG-Name wird vor dem Start abgefangen' (-not $ui.Busy -and $ui.Log.Text -match 'Invalid characters')
	$ui.SetupDagName.Text = $dag
	$ui.DryRun.Checked = $true
	& $mod { Invoke-damCreateDag }; Wait-GuiIdle | Out-Null
	Assert-Test 'Trockenlauf legt nichts an' (-not (Get-DagEntry $SqlInstanceA) -and $ui.Log.Text -match 'dry run, nothing changed')
	$ui.DryRun.Checked = $false
	& $mod { Invoke-damCreateDag }; Wait-GuiIdle | Out-Null
	Assert-Test 'Distributed AG ueber die GUI angelegt' ([bool](Get-DagEntry $SqlInstanceA)) ($ui.Log.Text -split "`n" | Select-Object -Last 5)
	$ok = Wait-Gui -Seconds 120 -Until { if (-not $ui.Busy -and $ui.RefreshPending -eq 0 -and $ui.Jobs.Count -eq 0) { & $mod { Invoke-damRefresh -Quiet } }; $ui.Ctx -and $ui.Ctx.ForwarderEntry -and @($ui.Ctx.ForwarderEntry.Databases).Count -ge 1 }
	Wait-GuiIdle | Out-Null
	Assert-Test 'Auswahl zeigt die neue DAG, Kontext A=Primary B=Forwarder' ($ok -and $ui.DagCombo.SelectedItem -eq $dag -and $ui.Ctx.PrimarySide -eq 'A' -and $ui.Ctx.ForwarderSide -eq 'B')
	Assert-Test 'Uebersicht: Mitglieder- und Datenbanktabelle gefuellt' ($ui.GridMembers.Rows.Count -ge 3 -and $ui.GridDbs.Rows.Count -ge 2)
	Assert-Test 'Zusammenfassung nennt Richtung' ($ui.Summary.Text -match "Primary A: $AgA" -and $ui.Summary.Text -match "Forwarder B: $AgB")
	# Oberflaeche durchgehend en-US: keine deutschen Texte in Reitern, Beschriftungen, Knoepfen, Spaltenkoepfen und Hinweisen
	$germanPattern = '(?i)\b(und|nicht|der|die|das|auf|fuer|ueber|bitte|seite|datenbank\w*|pruef\w*|aender\w*|anlegen|entfernen|verbinden|aktualisieren|keine?|wird|ausfuehren|trockenlauf|protokoll|zustand|verzoegerung|unterbrochen)\b'
	$uiTexts = New-Object System.Collections.Generic.List[string]
	$collectTexts = { param ($c) if ($c.Text -and $c -isnot [System.Windows.Forms.RichTextBox]) { $uiTexts.Add([string]$c.Text) }; if ($c -is [System.Windows.Forms.DataGridView]) { foreach ($col in $c.Columns) { $uiTexts.Add([string]$col.HeaderText) } }; foreach ($k in $c.Controls) { & $collectTexts $k } }
	& $collectTexts $ui.Form
	$germanHits = @($uiTexts | Where-Object { $_ -match $germanPattern -and $_ -notmatch '^(-- |CREATE |ALTER )' })
	Assert-Test 'Oberflaeche en-US (keine deutschen Texte)' ($germanHits.Count -eq 0) ($germanHits -join ' | ')

	# Datenbanken
	Assert-Test 'DagDb2 wird zum Aufnehmen angeboten' (@($ui.DbList.Items | Where-Object { $_ -like 'DagDb2 *' }).Count -eq 1)
	for ($k = 0; $k -lt $ui.DbList.Items.Count; $k++) { if ($ui.DbList.Items[$k] -like 'DagDb2 *') { $ui.DbList.SetItemChecked($k, $true) } }
	& $mod { Invoke-damAddDatabase }; Wait-GuiIdle | Out-Null
	$ok = Wait-Gui -Seconds 120 -Until { if (-not $ui.Busy -and $ui.RefreshPending -eq 0 -and $ui.Jobs.Count -eq 0) { & $mod { Invoke-damRefresh -Quiet } }; [bool]($ui.Ctx.ForwarderEntry.Databases | Where-Object { $_.DatabaseName -eq 'DagDb2' -and $_.IsLocal }) }
	Wait-GuiIdle | Out-Null
	Assert-Test 'DagDb2 ueber die GUI aufgenommen und auf B angekommen' $ok
	Assert-Test 'Datenbank-Reiter listet beide Datenbanken' ($ui.GridDagDbs.Rows.Count -eq 2)
	$ui.GridDagDbs.ClearSelection(); $ui.GridDagDbs.Rows[0].Selected = $true
	$selDb = [string]$ui.GridDagDbs.Rows[0].Cells[0].Value
	& $mod { Invoke-damDataMovement -Where F -Action Suspend }; Wait-GuiIdle | Out-Null
	Invoke-GuiRefresh
	Assert-Test "Unterbrechen ($selDb) ueber die GUI" ([bool]($ui.Ctx.ForwarderEntry.Databases | Where-Object { $_.DatabaseName -eq $selDb -and $_.IsLocal -and $_.Suspended }))
	Assert-Test 'Failover-Reiter: Bereitschaft NEIN bei unterbrochener Datenbank' (-not $ui.Ready)
	Save-GuiShot 2 'sqmDagManager-datenbanken.png'
	$ui.GridDagDbs.ClearSelection(); foreach ($row in $ui.GridDagDbs.Rows) { if ($row.Cells[0].Value -eq $selDb) { $row.Selected = $true } }
	& $mod { Invoke-damDataMovement -Where F -Action Resume }; Wait-GuiIdle | Out-Null
	$ok = Wait-Gui -Seconds 60 -Until { if (-not $ui.Busy -and $ui.RefreshPending -eq 0 -and $ui.Jobs.Count -eq 0) { & $mod { Invoke-damRefresh -Quiet } }; -not ($ui.Ctx.ForwarderEntry.Databases | Where-Object { $_.Suspended }) }
	Wait-GuiIdle | Out-Null
	Assert-Test 'Fortsetzen ueber die GUI' $ok
	Assert-Test 'Bereitschaft wieder OK' ($ui.Ready)
	Save-GuiShot 0 'sqmDagManager-uebersicht.png'
	Save-GuiShot 3 'sqmDagManager-failover.png'

	# Wartung: Skriptvorschau
	$ui.MaintAvail.SelectedItem = 'SynchronousCommit'
	& $mod { Invoke-damMaintMode -ScriptOnly }; Wait-GuiIdle | Out-Null
	Assert-Test 'Wartung: T-SQL fuer beide Seiten' ($ui.MaintScript.Text -match "on $([regex]::Escape($SqlInstanceA))" -and $ui.MaintScript.Text -match "on $([regex]::Escape($SqlInstanceB))" -and $ui.MaintScript.Text -match 'SYNCHRONOUS_COMMIT')
	Save-GuiShot 5 'sqmDagManager-wartung.png'

	# Failover ueber die GUI
	$ui.FoTimeout.Value = 30
	& $mod { Invoke-damFailover }; Wait-GuiIdle -Seconds 240 | Out-Null
	Invoke-GuiRefresh
	if ($ui.Ctx.PrimarySide -eq 'B')
	{
		Assert-Test 'Failover ueber die GUI: B ist globaler Primary' $true
		$ui.FoRollback.Checked = $true
		& $mod { Invoke-damFailover }; Wait-GuiIdle -Seconds 240 | Out-Null
		Invoke-GuiRefresh
		Assert-Test 'Rollback ueber die GUI: A wieder globaler Primary' ($ui.Ctx.PrimarySide -eq 'A')
	}
	else
	{
		Assert-Test 'Failover ueber die GUI: Labor-Abbruch korrekt gemeldet, A bleibt Primary' ($ui.Ctx.PrimarySide -eq 'A' -and $ui.Log.Text -match 'SYNCHRONIZED' -and $ui.Log.Text -match 'FAILED')
		Assert-Test 'Aktionsknoepfe nach dem Fehler wieder frei' ($ui.BtnFailover.Enabled -and -not $ui.Busy)
	}

	# Listener-Reiter (ohne WSFC nur Anzeige und Eingabepruefung)
	Assert-Test 'Listener-Richtung aus der DAG vorbelegt' ($ui.LsnFrom.SelectedItem -eq "A: $AgA" -and $ui.LsnTo.SelectedItem -eq "B: $AgB")
	$ui.LsnName.Text = ''
	& $mod { Invoke-damListener -Mode Prep }
	Assert-Test 'Listener ohne Namen abgelehnt' (-not $ui.Busy -and $ui.Log.Text -match 'Listener name: Required')
	Save-GuiShot 4 'sqmDagManager-listener.png'

	# Berichte
	& $mod { Invoke-damHealthReport }; Wait-GuiIdle | Out-Null
	Assert-Test 'Health-Report fuer beide Seiten' ($ui.ReportText.Text -match [regex]::Escape($SqlInstanceA) -and $ui.ReportText.Text -match 'HTML')
	# Protokoll: jede Zeile muss englisch sein, auch die von sqmSQLTool durchgereichten Schritt- und Fehlermeldungen (ab sqmSQLTool 1.9.251.0)
	$logHits = @($ui.Log.Lines | Where-Object { $_ -match $germanPattern })
	Assert-Test 'Protokoll en-US (alle Zeilen)' ($logHits.Count -eq 0) ($logHits -join ' | ')
	Save-GuiShot 6 'sqmDagManager-berichte.png'

	# Entfernen ueber die GUI
	& $mod { Invoke-damRemoveDag }; Wait-GuiIdle | Out-Null
	Invoke-GuiRefresh
	Assert-Test 'Distributed AG ueber die GUI entfernt' (-not (Get-DagEntry $SqlInstanceA) -and -not (Get-DagEntry $SqlInstanceB) -and $ui.DagCombo.Items.Count -eq 0)
	$ui.Form.Close()
	Wait-Gui -Seconds 2 -Until { $false } | Out-Null
}

Reset-Lab
Write-Host "`nErgebnis: $global:damTestPass bestanden, $global:damTestFail fehlgeschlagen." -ForegroundColor Cyan
exit $global:damTestFail
