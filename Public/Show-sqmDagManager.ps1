function Show-sqmDagManager
{
	<#
	.SYNOPSIS
	    Startet die GUI fuer alle Vorgaenge rund um Distributed AlwaysOn Availability Groups.

	.DESCRIPTION
	    Eine Konsole statt eines Assistenten: zwei Seiten (A/B) verbinden, die Distributed AG waehlen,
	    dann je Reiter:
	    - Uebersicht: Mitglieds-AGs, Datenbanken, Queues, Verzoegerung, Seeding (mit Auto-Aktualisierung)
	    - Einrichten: Voraussetzungen pruefen, T-SQL-Vorschau, Distributed AG anlegen
	    - Datenbanken: Datenbanken aufnehmen, Datenbewegung unterbrechen/fortsetzen
	    - Failover: Bereitschaft, geplanter Failover/Rollback ohne Datenverlust, Modus zuruecksetzen
	    - Listener: Listener sichern/entfernen, verschieben, auf der neuen AG registrieren
	    - Wartung: Verfuegbarkeits-/Seeding-Modus aendern, Distributed AG entfernen
	    - Berichte: Health-Report, Failover-Historie, Status-Export
	    Die Aktionen kommen aus sqmSQLTool (New-/Add-/Invoke-/Complete-...) und laufen im Hintergrund;
	    jede aendernde Aktion wird vorher bestaetigt, kritische nur nach Eingabe des DAG-Namens.
	    "Trockenlauf" reicht -WhatIf an alle Funktionen durch.

	.PARAMETER SideA
	    Vorbelegung Seite A (z. B. globaler Primary / alter Cluster).

	.PARAMETER SideB
	    Vorbelegung Seite B (z. B. Forwarder / neuer Cluster).

	.PARAMETER SqmSQLToolPath
	    Pfad zu sqmSQLTool.psd1 oder dessen Ordner, falls nicht die installierte Version verwendet werden soll.

	.PARAMETER PassThru
	    Formular nicht modal anzeigen und den GUI-Zustand zurueckgeben (fuer Tests).

	.EXAMPLE
	    Show-sqmDagManager -SideA SQLC1N1 -SideB SQLC2N1

	.NOTES
	    Teil von sqmDagManager. Benoetigt sqmSQLTool ab 1.9.228.0.
	#>
	[CmdletBinding()]
	param (
		[string]$SideA,
		[string]$SideB,
		[string]$SqmSQLToolPath,
		[switch]$PassThru
	)

	$sqmPath = Find-damSqmSQLTool -Path $SqmSQLToolPath
	[System.Windows.Forms.Application]::EnableVisualStyles()

	$cfg = Get-damConfig
	if (-not $SideA) { $SideA = [string]$cfg.SideA }
	if (-not $SideB) { $SideB = [string]$cfg.SideB }

	$ui = @{
		Jobs = New-Object System.Collections.ArrayList
		ActionButtons = New-Object System.Collections.Generic.List[object]
		Status = @{ A = $null; B = $null }
		Busy = $false; BusyName = ''; PoolReady = $false; RefreshPending = 0
		NoDialogs = $false; AutoConfirm = $false; Ctx = $null
	}
	$script:damUi = $ui

	# ------------------------------------------------------------------ Formular
	$form = New-Object System.Windows.Forms.Form
	$form.Text = "sqmDagManager $script:damModuleVersion  -  Distributed AlwaysOn"
	$form.Size = New-Object System.Drawing.Size(1320, 900)
	$form.MinimumSize = New-Object System.Drawing.Size(1120, 740)
	$form.StartPosition = 'CenterScreen'
	$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)
	$icoPath = Join-Path $script:damModuleRoot 'Assets\sqmDagManager.ico'
	if (Test-Path -LiteralPath $icoPath) { try { $form.Icon = New-Object System.Drawing.Icon($icoPath) } catch { Write-Verbose $_.Exception.Message } }
	$ui.Form = $form

	# ------------------------------------------------------------------ Kopfleiste
	$top = New-Object System.Windows.Forms.Panel
	$top.Dock = 'Top'; $top.Height = 78
	$top.Controls.Add((New-damLabel -Text 'Seite A' -X 10 -Y 10 -W 50))
	$ui.SideA = New-damTextBox -X 62 -Y 10 -W 190 -Text $SideA
	$top.Controls.Add($ui.SideA)
	$btnSwap = New-damButton -Text 'Tauschen' -X 258 -Y 8 -W 72 -H 26
	$top.Controls.Add($btnSwap)
	$top.Controls.Add((New-damLabel -Text 'Seite B' -X 338 -Y 10 -W 50))
	$ui.SideB = New-damTextBox -X 390 -Y 10 -W 190 -Text $SideB
	$top.Controls.Add($ui.SideB)
	$ui.Auth = New-damCombo -X 594 -Y 10 -W 150 -Items @('Windows-Anmeldung', 'SQL-Anmeldung')
	$top.Controls.Add($ui.Auth)
	$top.Controls.Add((New-damLabel -Text 'Benutzer' -X 752 -Y 10 -W 58))
	$ui.User = New-damTextBox -X 810 -Y 10 -W 120 -Text ([string]$cfg.User)
	$top.Controls.Add($ui.User)
	$top.Controls.Add((New-damLabel -Text 'Kennwort' -X 936 -Y 10 -W 60))
	$ui.Password = New-damTextBox -X 998 -Y 10 -W 120 -Password
	$top.Controls.Add($ui.Password)
	$btnConnect = New-damButton -Text 'Verbinden / Aktualisieren' -X 1128 -Y 8 -W 166 -H 26 -Primary
	$top.Controls.Add($btnConnect)
	if ($cfg.Auth -eq 1) { $ui.Auth.SelectedIndex = 1 }

	$top.Controls.Add((New-damLabel -Text 'Distributed AG' -X 10 -Y 44 -W 92))
	$ui.DagCombo = New-damCombo -X 104 -Y 44 -W 226
	$top.Controls.Add($ui.DagCombo)
	$ui.Summary = New-damLabel -Text 'Noch nicht verbunden.' -X 338 -Y 44 -W 640 -H 22
	$ui.Summary.AutoEllipsis = $true   # einzeilig; der volle Text steht im Tooltip
	$top.Controls.Add($ui.Summary)
	$top.Controls.Add((New-damLabel -Text 'Aktualisieren' -X 986 -Y 44 -W 80))
	$ui.AutoRefresh = New-damCombo -X 1066 -Y 44 -W 80 -Items @('aus', '5 s', '15 s', '60 s')
	$top.Controls.Add($ui.AutoRefresh)
	$ui.DryRun = New-Object System.Windows.Forms.CheckBox
	$ui.DryRun.Text = 'Trockenlauf'; $ui.DryRun.Location = New-Object System.Drawing.Point(1156, 46); $ui.DryRun.AutoSize = $true
	$top.Controls.Add($ui.DryRun)
	$tip = New-Object System.Windows.Forms.ToolTip
	Set-damDarkToolTip $tip
	$ui.Tip = $tip
	$tip.SetToolTip($ui.DryRun, 'Alle aendernden Aktionen nur mit -WhatIf ausfuehren: es wird nichts am Server geaendert.')
	$tip.SetToolTip($btnSwap, 'Seite A und B tauschen (z. B. um in Gegenrichtung einzurichten).')
	$tip.SetToolTip($ui.SideA, 'SERVER, SERVER\INSTANZ oder SERVER,Port. Beim Anlegen ist Seite A die Quelle (globaler Primary).')
	$tip.SetToolTip($ui.SideB, 'Instanz der Gegenseite. Beim Anlegen ist Seite B das Ziel (Forwarder).')

	# ------------------------------------------------------------------ Statusleiste
	$statusBar = New-Object System.Windows.Forms.Panel
	$statusBar.Dock = 'Bottom'; $statusBar.Height = 26
	$ui.StatusText = New-damLabel -Text 'Module werden geladen ...' -X 10 -Y 3 -W 900
	$ui.StatusText.Anchor = 'Left,Top,Right'
	$statusBar.Controls.Add($ui.StatusText)
	$ui.Progress = New-Object System.Windows.Forms.ProgressBar
	$ui.Progress.Style = 'Marquee'; $ui.Progress.MarqueeAnimationSpeed = 30
	$ui.Progress.Size = New-Object System.Drawing.Size(180, 14); $ui.Progress.Location = New-Object System.Drawing.Point(1110, 6)
	$ui.Progress.Anchor = 'Top,Right'
	$statusBar.Controls.Add($ui.Progress)

	# ------------------------------------------------------------------ Reiter + Protokoll
	$split = New-Object System.Windows.Forms.SplitContainer
	$split.Dock = 'Fill'; $split.Orientation = 'Horizontal'; $split.SplitterWidth = 5
	$split.FixedPanel = 'Panel2'   # Protokoll behaelt seine Hoehe, die Reiter bekommen den Zuwachs
	# Protokollhoehe erst setzen, wenn der Container seine echte Hoehe hat (sonst kappt WinForms den Wert)
	$split.Tag = @{ Applied = $false }
	$split.Add_SizeChanged({
			if (-not $this.Tag.Applied -and $this.Height -gt 500)
			{
				$this.Tag.Applied = $true
				try { $this.SplitterDistance = $this.Height - 190 } catch { Write-Verbose $_.Exception.Message }
			}
		})
	$tabs = New-Object System.Windows.Forms.TabControl
	$tabs.Dock = 'Fill'
	$split.Panel1.Controls.Add($tabs)
	$ui.Tabs = $tabs

	$logPanel = New-Object System.Windows.Forms.Panel
	$logPanel.Dock = 'Fill'
	$logHead = New-Object System.Windows.Forms.Panel
	$logHead.Dock = 'Top'; $logHead.Height = 26
	$logHead.Controls.Add((New-damLabel -Text 'Protokoll' -X 6 -Y 3 -W 200 -Bold))
	$btnLogClear = New-damButton -Text 'Leeren' -X 0 -Y 1 -W 70 -H 23
	$btnLogClear.Anchor = 'Top,Right'
	$btnLogFolder = New-damButton -Text 'Protokollordner' -X 0 -Y 1 -W 110 -H 23
	$btnLogFolder.Anchor = 'Top,Right'
	$logHead.Controls.Add($btnLogClear); $logHead.Controls.Add($btnLogFolder)
	$logHead.Add_Resize({ $c = $this.Controls; $c[1].Left = $this.Width - 76; $c[2].Left = $this.Width - 192 })
	$ui.Log = New-Object System.Windows.Forms.RichTextBox
	$ui.Log.Dock = 'Fill'; $ui.Log.ReadOnly = $true; $ui.Log.Font = New-Object System.Drawing.Font('Consolas', 9)
	$logPanel.Controls.Add($ui.Log); $logPanel.Controls.Add($logHead)
	$split.Panel2.Controls.Add($logPanel)

	$form.Controls.Add($split)
	$form.Controls.Add($statusBar)
	$form.Controls.Add($top)

	New-damOverviewTab
	New-damSetupTab
	New-damDatabaseTab
	New-damFailoverTab
	New-damListenerTab
	New-damMaintenanceTab
	New-damReportTab

	Set-damTheme $form
	Set-damButtonAccent $form
	$ui.Summary.ForeColor = $script:damColors.Subtle

	# ------------------------------------------------------------------ Ereignisse Kopfleiste
	$btnSwap.Add_Click({
			$u = $script:damUi
			$tmpSide = $u.SideA.Text; $u.SideA.Text = $u.SideB.Text; $u.SideB.Text = $tmpSide
			$tmpStatus = $u.Status.A; $u.Status.A = $u.Status.B; $u.Status.B = $tmpStatus
			Update-damView
		})
	$btnConnect.Add_Click({ Invoke-damRefresh })
	$ui.Auth.Add_SelectedIndexChanged({ $u = $script:damUi; $sqlAuth = ($u.Auth.SelectedIndex -eq 1); $u.User.Enabled = $sqlAuth; $u.Password.Enabled = $sqlAuth })
	$ui.User.Enabled = ($ui.Auth.SelectedIndex -eq 1); $ui.Password.Enabled = ($ui.Auth.SelectedIndex -eq 1)
	$ui.DagCombo.Add_SelectedIndexChanged({ if (-not $script:damUi.Filling) { Update-damView } })
	$btnLogClear.Add_Click({ $script:damUi.Log.Clear() })
	$btnLogFolder.Add_Click({
			$logDir = Join-Path $env:APPDATA 'sqmDagManager\logs'
			if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
			Start-Process explorer.exe -ArgumentList "`"$logDir`""
		})

	# Job-Abfrage und Auto-Aktualisierung
	$ui.PollTimer = New-Object System.Windows.Forms.Timer
	$ui.PollTimer.Interval = 300
	$ui.PollTimer.Add_Tick({ Invoke-damJobPoll })
	$ui.RefreshTimer = New-Object System.Windows.Forms.Timer
	$ui.RefreshTimer.Add_Tick({ if ($script:damUi.RefreshPending -eq 0 -and -not $script:damUi.Busy) { Invoke-damRefresh -Quiet } })
	$ui.AutoRefresh.Add_SelectedIndexChanged({
			$u = $script:damUi
			$sec = switch ($u.AutoRefresh.SelectedIndex) { 1 { 5 } 2 { 15 } 3 { 60 } default { 0 } }
			$u.RefreshTimer.Stop()
			if ($sec -gt 0) { $u.RefreshTimer.Interval = $sec * 1000; $u.RefreshTimer.Start() }
		})

	$form.Add_Shown({
			$u = $script:damUi
			Write-damLog "sqmDagManager $script:damModuleVersion gestartet. sqmSQLTool: $($u.SqmPath)" 'Head'
			Write-damLog 'Module werden im Hintergrund geladen (dbatools + sqmSQLTool, einige Sekunden) ...'
			$u.Progress.Visible = $true
			$u.PoolTimerStarted = $true
			$u.PollTimer.Start()
		})
	$form.Add_FormClosing({
			param ($s, $e)
			$u = $script:damUi
			if ($u.Busy -and -not $u.NoDialogs)
			{
				$answer = [System.Windows.Forms.MessageBox]::Show($u.Form, "Es laeuft noch: $($u.BusyName).`r`nTrotzdem schliessen? Die Aktion wird abgebrochen und der Zustand muss danach geprueft werden.", 'sqmDagManager', 'YesNo', 'Warning')
				if ($answer -ne 'Yes') { $e.Cancel = $true; return }
			}
			Save-damConfig
			$u.PollTimer.Stop(); $u.RefreshTimer.Stop()
			foreach ($j in @($u.Jobs)) { try { $j.PowerShell.Stop(); $j.PowerShell.Dispose() } catch { Write-Verbose $_.Exception.Message } }
			if ($u.PoolInfo) { try { $u.PoolInfo.Pool.Close(); $u.PoolInfo.Pool.Dispose() } catch { Write-Verbose $_.Exception.Message } }
		})

	$ui.SqmPath = $sqmPath
	$ui.PoolInfo = New-damRunspacePool -SqmSQLToolPath $sqmPath
	Update-damActionState

	if ($PassThru)
	{
		$form.Show()
		return $ui
	}
	[void]$form.ShowDialog()
	$form.Dispose()
	$script:damUi = $null
}

# =============================================================================================
# Konfiguration (ohne Kennwort)
# =============================================================================================

function Get-damConfig
{
	try
	{
		if (Test-Path -LiteralPath $script:damConfigPath) { return (Get-Content -LiteralPath $script:damConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json) }
	}
	catch { Write-Verbose $_.Exception.Message }
	return [PSCustomObject]@{ SideA = ''; SideB = ''; Auth = 0; User = '' }
}

function Save-damConfig
{
	$u = $script:damUi
	if (-not $u -or $u.NoDialogs) { return }
	try
	{
		$dir = Split-Path $script:damConfigPath -Parent
		if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
		$o = [PSCustomObject]@{ SideA = $u.SideA.Text.Trim(); SideB = $u.SideB.Text.Trim(); Auth = $u.Auth.SelectedIndex; User = $u.User.Text.Trim() }
		[System.IO.File]::WriteAllText($script:damConfigPath, ($o | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))
	}
	catch { Write-Verbose $_.Exception.Message }
}

# =============================================================================================
# Aktualisieren und Kontext
# =============================================================================================

function Invoke-damRefresh
{
	param ([switch]$Quiet)
	$u = $script:damUi
	$sides = @()
	foreach ($side in 'A', 'B')
	{
		$inst = $u["Side$side"].Text.Trim()
		if (-not $inst) { $u.Status[$side] = $null; continue }
		$bad = Test-damName -Kind Instance -Value $inst
		if ($bad) { Show-damMessage "Seite ${side}: $bad" -Kind Warning; return }
		$sides += $side
	}
	if ($sides.Count -eq 0) { Show-damMessage 'Bitte mindestens Seite A angeben.' -Kind Warning; return }
	if ($u.Auth.SelectedIndex -eq 1 -and -not $u.User.Text.Trim()) { Show-damMessage 'Fuer die SQL-Anmeldung einen Benutzer angeben.' -Kind Warning; return }
	$cred = Get-damCredential
	foreach ($side in $sides)
	{
		$inst = $u["Side$side"].Text.Trim()
		$u.RefreshPending++
		if (-not $Quiet) { Write-damLog "Lese Status von Seite $side ($inst) ..." }
		$statusCode = @'
param($i, $c, $s)
try { $o = Get-sqmDagStatus -SqlInstance $i -SqlCredential $c; $o | Add-Member -NotePropertyName Side -NotePropertyValue $s -Force; $o }
catch { [PSCustomObject]@{ Side = $s; SqlInstance = $i; Error = $_.Exception.Message } }
'@
		$job = Invoke-damAction -Name "Status $side" -Quiet -Code $statusCode -Arguments @{ i = $inst; c = $cred; s = $side } -OnDone {
			param ($res)
			$uu = $script:damUi
			$uu.RefreshPending = [math]::Max(0, $uu.RefreshPending - 1)
			$o = $res.Output | Select-Object -Last 1
			if ($res.Failed -or -not $o)
			{
				Write-damLog "Status konnte nicht gelesen werden: $($res.Error)" 'Error'
			}
			elseif ($o.PSObject.Properties['Error'] -and $o.Error)
			{
				$uu.Status[$o.Side] = $null
				$e = Resolve-damError -Message ([string]$o.Error)
				Write-damLog "Seite $($o.Side) ($($o.SqlInstance)) nicht lesbar: $($o.Error)" 'Error'
				Write-damLog "   Ursache: $($e.Cause)  Loesung: $($e.Fix)" 'Warning'
			}
			elseif ($o.SqlInstance -eq $uu["Side$($o.Side)"].Text.Trim())
			{
				$uu.Status[$o.Side] = $o
			}
			if ($uu.RefreshPending -eq 0) { Update-damView }
		}
		if (-not $job) { $u.RefreshPending-- }
	}
}

function Get-damContext
{
	<#
	.SYNOPSIS
	    Ermittelt fuer die gewaehlte Distributed AG, welche Seite globaler Primary und welche Forwarder ist.
	#>
	$u = $script:damUi
	$dag = [string]$u.DagCombo.SelectedItem
	$ctx = @{
		Dag = $dag; HasDag = [bool]$dag
		PrimarySide = $null; PrimaryInstance = $null; PrimaryAg = $null; PrimaryEntry = $null
		ForwarderSide = $null; ForwarderInstance = $null; ForwarderAg = $null; ForwarderEntry = $null
		BothConnected = [bool]($u.Status.A -and $u.Status.B)
	}
	if (-not $dag) { return $ctx }
	foreach ($side in 'A', 'B')
	{
		$st = $u.Status[$side]
		if (-not $st) { continue }
		$entry = $st.DistributedAgs | Where-Object { $_.DagName -eq $dag } | Select-Object -First 1
		if (-not $entry) { continue }
		if ($entry.IsGlobalPrimary)
		{
			$ctx.PrimarySide = $side; $ctx.PrimaryInstance = $st.SqlInstance; $ctx.PrimaryAg = $entry.LocalAg; $ctx.PrimaryEntry = $entry
			if (-not $ctx.ForwarderAg) { $ctx.ForwarderAg = $entry.RemoteAg }
		}
		else
		{
			$ctx.ForwarderSide = $side; $ctx.ForwarderInstance = $st.SqlInstance; $ctx.ForwarderAg = $entry.LocalAg; $ctx.ForwarderEntry = $entry
			if (-not $ctx.PrimaryAg) { $ctx.PrimaryAg = $entry.RemoteAg }
		}
	}
	# Forwarder noch nicht beigetreten, aber Gegenseite verbunden
	if ($ctx.PrimarySide -and -not $ctx.ForwarderSide)
	{
		$other = if ($ctx.PrimarySide -eq 'A') { 'B' } else { 'A' }
		if ($u.Status[$other]) { $ctx.ForwarderSide = $other; $ctx.ForwarderInstance = $u.Status[$other].SqlInstance }
	}
	return $ctx
}

function Get-damReadiness
{
	<#
	.SYNOPSIS
	    Bewertet, ob ein geplanter Failover starten darf (dieselben Regeln wie Invoke-sqmDistributedFailover).
	#>
	param ($Ctx, [int]$MaxQueueKB = 1024)
	$items = New-Object System.Collections.Generic.List[object]
	$add = { param ($ok, $text) $items.Add([PSCustomObject]@{ Ok = $ok; Text = $text }) }
	if (-not $Ctx.HasDag) { & $add $false 'Keine Distributed AG gewaehlt.'; return $items }
	& $add ([bool]$Ctx.PrimaryEntry) $(if ($Ctx.PrimaryEntry) { "Globaler Primary: $($Ctx.PrimaryInstance) ($($Ctx.PrimaryAg))" } else { 'Globaler Primary nicht verbunden.' })
	& $add ([bool]$Ctx.ForwarderEntry) $(if ($Ctx.ForwarderEntry) { "Forwarder: $($Ctx.ForwarderInstance) ($($Ctx.ForwarderAg))" } else { 'Forwarder nicht verbunden oder nicht beigetreten.' })
	if ($Ctx.PrimaryEntry)
	{
		$remote = $Ctx.PrimaryEntry.Members | Where-Object { -not $_.IsLocal } | Select-Object -First 1
		if ($remote) { & $add ($remote.ConnectedState -eq 'CONNECTED' -or -not $remote.ConnectedState) "Verbindung zum Forwarder: $(if ($remote.ConnectedState) { $remote.ConnectedState } else { 'unbekannt' })" }
		$rows = @($Ctx.PrimaryEntry.Databases | Where-Object { -not $_.IsLocal })
		& $add ($rows.Count -gt 0) "Datenbanken in der Distributed AG: $($rows.Count)"
		foreach ($r in $rows)
		{
			if ($r.Suspended) { & $add $false "[$($r.DatabaseName)] ist unterbrochen ($($r.SuspendReason))."; continue }
			if ($r.SyncState -notin 'SYNCHRONIZED', 'SYNCHRONIZING') { & $add $false "[$($r.DatabaseName)] Zustand $($r.SyncState)."; continue }
			if ($r.SendQueueKB -gt $MaxQueueKB -or $r.RedoQueueKB -gt $MaxQueueKB) { & $add $false "[$($r.DatabaseName)] Send-Queue $($r.SendQueueKB) KB, Redo-Queue $($r.RedoQueueKB) KB (max. $MaxQueueKB)."; continue }
			& $add $true "[$($r.DatabaseName)] $($r.SyncState), Queues $($r.SendQueueKB)/$($r.RedoQueueKB) KB$(if ($null -ne $r.LagSeconds) { ", Verzoegerung $($r.LagSeconds) s" })"
		}
	}
	return $items
}

function Update-damView
{
	$u = $script:damUi
	# DAG-Auswahl aus beiden Seiten
	$names = @()
	foreach ($side in 'A', 'B') { if ($u.Status[$side]) { $names += @($u.Status[$side].DistributedAgs | ForEach-Object { $_.DagName }) } }
	$names = @($names | Sort-Object -Unique)
	$keep = [string]$u.DagCombo.SelectedItem
	$u.Filling = $true
	try
	{
		$current = @($u.DagCombo.Items | ForEach-Object { [string]$_ })
		if (($current -join '|') -ne ($names -join '|'))
		{
			$u.DagCombo.Items.Clear()
			foreach ($n in $names) { [void]$u.DagCombo.Items.Add($n) }
		}
		if ($keep -and $names -contains $keep) { $u.DagCombo.SelectedItem = $keep }
		elseif ($names.Count -gt 0) { $u.DagCombo.SelectedIndex = 0 }
	}
	finally { $u.Filling = $false }

	$ctx = Get-damContext
	$u.Ctx = $ctx

	# Zusammenfassung
	$parts = @()
	foreach ($side in 'A', 'B')
	{
		$st = $u.Status[$side]
		if ($st) { $parts += "$side=$($st.ServerName) (v$($st.ProductVersion)$(if (-not $st.HadrEnabled) { ', HADR AUS' })$(if (-not $st.IsSysadmin) { ', kein sysadmin' }))" }
	}
	if ($ctx.HasDag -and $ctx.PrimaryEntry)
	{
		$dbRows = @($ctx.PrimaryEntry.Databases | Where-Object { -not $_.IsLocal })
		$syncd = @($dbRows | Where-Object { $_.SyncState -eq 'SYNCHRONIZED' }).Count
		$lagMax = ($dbRows | Where-Object { $null -ne $_.LagSeconds } | Measure-Object -Property LagSeconds -Maximum).Maximum
		$mode = ($ctx.PrimaryEntry.Members | Select-Object -First 1).AvailabilityMode
		$u.Summary.Text = "Primary $($ctx.PrimarySide): $($ctx.PrimaryAg) -> Forwarder $($ctx.ForwarderSide): $($ctx.ForwarderAg)  |  $mode  |  $syncd/$($dbRows.Count) DBs synchronisiert  |  Verzoegerung $(if ($null -ne $lagMax) { "$lagMax s" } else { '-' })"
	}
	elseif ($ctx.HasDag)
	{
		$u.Summary.Text = "Distributed AG [$($ctx.Dag)]: globaler Primary nicht verbunden.  " + ($parts -join '   ')
	}
	else
	{
		$u.Summary.Text = if ($parts) { 'Keine Distributed AG gefunden.  ' + ($parts -join '   ') } else { 'Noch nicht verbunden.' }
	}
	if ($u.Tip) { $u.Tip.SetToolTip($u.Summary, $u.Summary.Text) }

	Update-damOverviewTab
	Update-damSetupTab
	Update-damDatabaseTab
	Update-damFailoverTab
	Update-damListenerTab
	Update-damActionState
	$u.StatusText.Text = "Stand: $(Get-Date -Format 'HH:mm:ss')"
}

function Update-damActionState
{
	$u = $script:damUi
	if ($u.Busy) { return }
	$ctx = $u.Ctx
	$hasDag = $ctx -and $ctx.HasDag
	$both = $ctx -and $ctx.PrimaryInstance -and $ctx.ForwarderInstance
	if ($u.BtnFailover) { $u.BtnFailover.Enabled = [bool]$both }
	if ($u.BtnAsync) { $u.BtnAsync.Enabled = [bool]$hasDag }
	if ($u.BtnModeApply) { $u.BtnModeApply.Enabled = [bool]$hasDag }
	if ($u.BtnRemove) { $u.BtnRemove.Enabled = [bool]$hasDag }
	if ($u.BtnAddDb) { $u.BtnAddDb.Enabled = [bool]$both }
	if ($u.BtnCreate) { $u.BtnCreate.Enabled = [bool]($u.Status.A -and $u.Status.B) }
	if ($u.BtnPrereq) { $u.BtnPrereq.Enabled = [bool]($u.Status.A -and $u.Status.B) }
}

function Complete-damResult
{
	<#
	.SYNOPSIS
	    Einheitliche Auswertung einer Aktion: Protokoll, Meldung, anschliessend Status neu lesen.
	#>
	param ($Res, [string]$Label, [switch]$NoRefresh)
	if ($Res.Failed)
	{
		$e = Resolve-damError -Message ([string]$Res.Error)
		Show-damMessage "$Label ist fehlgeschlagen.`r`n`r`n$($Res.Error)`r`n`r`nUrsache: $($e.Cause)`r`nLoesung: $($e.Fix)" -Kind Error
		if (-not $NoRefresh) { Invoke-damRefresh -Quiet }
		return $null
	}
	$st = Get-damResultStatus -Output $Res.Output
	switch ($st.Status)
	{
		'OK' { Write-damLog "$Label erfolgreich." 'Ok' }
		'WHATIF' { Write-damLog "$Label - Trockenlauf, nichts geaendert." 'Warning' }
		'CANCELLED' { Write-damLog "$Label abgebrochen." 'Warning' }
		'FAILED'
		{
			$e = Resolve-damError -Message $st.Text
			Write-damLog "$Label FEHLGESCHLAGEN: $($st.Text)" 'Error'
			Show-damMessage "$Label ist fehlgeschlagen.`r`n`r`n$($st.Text)`r`n`r`nUrsache: $($e.Cause)`r`nLoesung: $($e.Fix)" -Kind Error
		}
		default { Write-damLog "$Label beendet: $($st.Status) $($st.Text)" $(if ($st.Status -match 'PARTIAL|WARN') { 'Warning' } else { 'Ok' }) }
	}
	$r = $st.Result
	foreach ($prop in 'ReportFile', 'DocumentationFile', 'CompletionReport', 'HtmlFile')
	{
		if ($r -and $r.PSObject.Properties[$prop] -and $r.$prop) { Write-damLog "   Bericht: $($r.$prop)" }
	}
	if (-not $NoRefresh) { Invoke-damRefresh -Quiet }
	return $st
}

function Get-damWhatIfSplat
{
	# Trockenlauf -> -WhatIf, sonst -Confirm:$false (der Hintergrund-Runspace darf nie nachfragen)
	if ($script:damUi.DryRun.Checked) { return @{ WhatIf = $true } }
	return @{ Confirm = $false }
}

function Add-damActionButton
{
	param ($Button)
	$script:damUi.ActionButtons.Add($Button)
	return $Button
}

function Set-damGridRows
{
	<#
	.SYNOPSIS
	    Fuellt ein Grid neu und haelt Auswahl und Scrollposition. Rows: Arrays von Zellwerten.
	    Color: Scriptblock (Zeilenwerte) -> Farbe oder $null.
	#>
	param ($Grid, [object[]]$Rows, [scriptblock]$Color)
	$first = $Grid.FirstDisplayedScrollingRowIndex
	$sel = @($Grid.SelectedRows | ForEach-Object { $_.Index })
	$Grid.SuspendLayout()
	$Grid.Rows.Clear()
	foreach ($r in $Rows)
	{
		$i = $Grid.Rows.Add([object[]]$r)
		if ($Color)
		{
			$col = & $Color $r
			if ($col) { $Grid.Rows[$i].DefaultCellStyle.ForeColor = $col }
		}
	}
	$Grid.ClearSelection()
	foreach ($s in $sel) { if ($s -lt $Grid.Rows.Count) { $Grid.Rows[$s].Selected = $true } }
	if ($first -ge 0 -and $first -lt $Grid.Rows.Count) { try { $Grid.FirstDisplayedScrollingRowIndex = $first } catch { Write-Verbose $_.Exception.Message } }
	$Grid.ResumeLayout()
}

function New-damSection
{
	# Ueberschrift + Grid in einer Tabellenzeile
	param ($Table, [string]$Title, $Grid, [int]$Row)
	$l = New-damLabel -Text $Title -X 0 -Y 0 -W 400 -Bold
	$l.Dock = 'Fill'
	$Table.Controls.Add($l, 0, $Row)
	$Table.Controls.Add($Grid, 0, $Row + 1)
}

function Get-damStateColor
{
	param ([string]$State, [bool]$Suspended = $false)
	$c = $script:damColors
	if ($Suspended) { return $c.Critical }
	switch -Regex ($State)
	{
		'^(SYNCHRONIZED|HEALTHY|CONNECTED|COMPLETED)$' { return $c.Ok }
		'^(SYNCHRONIZING|PARTIALLY_HEALTHY|SEEDING|TRANSFERRING|WAIT)' { return $c.Info }
		'^(NOT_SYNCHRONIZING|NOT_HEALTHY|DISCONNECTED|FAILED|REVERTING)' { return $c.Critical }
	}
	return $null
}
