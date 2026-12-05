<#
	Die Reiter der GUI. Jeder Reiter hat New-dam<Name>Tab (Aufbau + Ereignisse) und
	Update-dam<Name>Tab (fuellt aus $script:damUi.Status / .Ctx).
#>

function New-damTabPage
{
	param ([string]$Title)
	$p = New-Object System.Windows.Forms.TabPage
	$p.Text = $Title; $p.Padding = New-Object System.Windows.Forms.Padding(8)
	$script:damUi.Tabs.TabPages.Add($p)
	return $p
}

function New-damScriptBox
{
	$b = New-Object System.Windows.Forms.RichTextBox
	$b.Dock = 'Fill'; $b.ReadOnly = $true; $b.Font = New-Object System.Drawing.Font('Consolas', 9.5); $b.WordWrap = $false
	return $b
}

function New-damTwoPane
{
	# links feste Breite (Formular), rechts Rest
	param ($Page, [int]$LeftWidth = 470)
	$sp = New-Object System.Windows.Forms.SplitContainer
	$sp.Dock = 'Fill'; $sp.FixedPanel = 'Panel1'; $sp.SplitterWidth = 5
	$sp.Panel1MinSize = 250
	$Page.Controls.Add($sp)
	$sp.Panel1.AutoScroll = $true
	# SplitterDistance erst setzen, wenn der Container seine echte Breite hat. Vorher (Standardgroesse
	# 150 px) kappt WinForms den Wert, und FixedPanel = Panel1 haelt die gekappte Breite dann fest.
	$sp.Tag = @{ LeftWidth = $LeftWidth; Applied = $false }
	$sp.Add_SizeChanged({
			$t = $this.Tag
			if (-not $t.Applied -and $this.Width -gt ($t.LeftWidth + 300))
			{
				$t.Applied = $true
				try { $this.SplitterDistance = $t.LeftWidth } catch { Write-Verbose $_.Exception.Message }
			}
		})
	return $sp
}

# =============================================================================================
# Uebersicht
# =============================================================================================

function New-damOverviewTab
{
	$u = $script:damUi
	$page = New-damTabPage 'Uebersicht'
	$tbl = New-Object System.Windows.Forms.TableLayoutPanel
	$tbl.Dock = 'Fill'; $tbl.ColumnCount = 1; $tbl.RowCount = 7
	[void]$tbl.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 30)))
	[void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 26)))
	[void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 42)))
	[void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 26)))
	[void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 28)))
	[void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 22)))
	$u.GridMembers = New-damGrid @('Gesehen von', 'Mitglieds-AG', 'Lokal', 'DAG-Rolle', 'Verfuegbarkeit', 'Seeding', 'Verbindung', 'Zustand', 'LISTENER_URL', 'Letzter Verbindungsfehler')
	$u.GridDbs = New-damGrid @('Gesehen von', 'Datenbank', 'Mitglieds-AG', 'Lokal', 'Synchronisation', 'Zustand', 'Unterbrochen', 'Send-Queue KB', 'Senderate KB/s', 'Redo-Queue KB', 'Verzoegerung s', 'Letzter Commit')
	$u.GridSeed = New-damGrid @('Seite', 'Datenbank', 'Rolle', 'Status', 'Fortschritt %', 'MB/s', 'Gegenstelle', 'Start (UTC)', 'Ende/ETA (UTC)', 'Fehler')
	New-damSection $tbl 'Mitglieds-AGs der Distributed AG (aus Sicht beider Seiten)' $u.GridMembers 0
	New-damSection $tbl 'Datenbanken und Replikation' $u.GridDbs 2
	New-damSection $tbl 'Automatisches Seeding (sys.dm_hadr_physical_seeding_stats)' $u.GridSeed 4
	$u.ServerInfo = New-damLabel -Text '' -X 0 -Y 0 -W 400 -Subtle
	$u.ServerInfo.Dock = 'Fill'
	$tbl.Controls.Add($u.ServerInfo, 0, 6)
	$page.Controls.Add($tbl)
}

function Update-damOverviewTab
{
	$u = $script:damUi
	$ctx = $u.Ctx
	$memberRows = @(); $dbRows = @(); $seedRows = @(); $info = @()
	foreach ($side in 'A', 'B')
	{
		$st = $u.Status[$side]
		if (-not $st) { continue }
		$info += "$side $($st.ServerName): $($st.Edition), Endpoint $(if ($st.EndpointName) { "$($st.EndpointName):$($st.EndpointPort) $($st.EndpointState)" } else { 'FEHLT' })"
		foreach ($s in $st.Seeding)
		{
			$pct = if ([double]$s.DatabaseBytes -gt 0) { [math]::Round(100 * [double]$s.TransferredBytes / [double]$s.DatabaseBytes, 1) } else { '' }
			$mbs = if ($s.RateBytesPerSec -isnot [System.DBNull]) { [math]::Round([double]$s.RateBytesPerSec / 1MB, 1) } else { '' }
			$end = if ($s.EndUtc -isnot [System.DBNull] -and $s.EndUtc) { $s.EndUtc } else { $s.EtaUtc }
			$seedRows += , @($side, $s.DatabaseName, $s.Role, $s.State, $pct, $mbs, $s.Remote, $s.StartUtc, $end, $s.Failure)
		}
		if (-not $ctx -or -not $ctx.HasDag) { continue }
		$entry = $st.DistributedAgs | Where-Object { $_.DagName -eq $ctx.Dag } | Select-Object -First 1
		if (-not $entry) { continue }
		foreach ($m in $entry.Members)
		{
			$memberRows += , @($side, $m.MemberAg, $(if ($m.IsLocal) { 'ja' } else { '' }), $(if ($m.IsLocal) { $m.Role } else { '' }), $m.AvailabilityMode, $m.SeedingMode, $m.ConnectedState, $m.Health, $m.EndpointUrl, $m.LastConnectError)
		}
		foreach ($d in $entry.Databases)
		{
			$dbRows += , @($side, $d.DatabaseName, $d.MemberAg, $(if ($d.IsLocal) { 'ja' } else { '' }), $d.SyncState, $d.Health, $(if ($d.Suspended) { "ja ($($d.SuspendReason))" } else { '' }), $d.SendQueueKB, $d.SendRateKBs, $d.RedoQueueKB, $d.LagSeconds, $d.LastCommit)
		}
	}
	Set-damGridRows $u.GridMembers $memberRows { param ($r) Get-damStateColor -State $r[7] }
	Set-damGridRows $u.GridDbs $dbRows { param ($r) Get-damStateColor -State $r[4] -Suspended ([bool]$r[6]) }
	Set-damGridRows $u.GridSeed $seedRows { param ($r) if ($r[9]) { $script:damColors.Critical } else { Get-damStateColor -State $r[3] } }
	$u.ServerInfo.Text = $info -join '    |    '
}

# =============================================================================================
# Einrichten
# =============================================================================================

function New-damSetupTab
{
	$u = $script:damUi
	$page = New-damTabPage 'Einrichten'
	$sp = New-damTwoPane $page 480
	$p = $sp.Panel1
	$y = 6
	$y = Add-damHint $p -Text 'Legt eine Distributed AG zwischen der AG auf Seite A (Quelle, wird globaler Primary) und der AG auf Seite B (Ziel, wird Forwarder) an. Beide AGs muessen existieren, die Ziel-AG ohne Datenbanken. Die Endpoints muessen auf beiden Seiten laufen und sich gegenseitig erreichen.' -X 8 -Y $y -W 450 -H 58
	$p.Controls.Add((New-damLabel -Text 'Quell-AG (Seite A)' -X 8 -Y $y -W 150)); $u.SetupSrcAg = New-damCombo -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupSrcAg); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Ziel-AG (Seite B)' -X 8 -Y $y -W 150)); $u.SetupTgtAg = New-damCombo -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupTgtAg); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Name der Distributed AG' -X 8 -Y $y -W 160)); $u.SetupDagName = New-damTextBox -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupDagName); $y += 30
	$p.Controls.Add((New-damLabel -Text 'LISTENER_URL Host A' -X 8 -Y $y -W 160)); $u.SetupFqdnA = New-damTextBox -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupFqdnA); $y += 30
	$p.Controls.Add((New-damLabel -Text 'LISTENER_URL Host B' -X 8 -Y $y -W 160)); $u.SetupFqdnB = New-damTextBox -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupFqdnB); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Endpoint-Port' -X 8 -Y $y -W 160)); $u.SetupPort = New-damTextBox -X 170 -Y $y -W 80 -Text '5022'; $p.Controls.Add($u.SetupPort)
	$p.Controls.Add((New-damLabel -Text 'Name' -X 262 -Y $y -W 40)); $u.SetupEndpoint = New-damTextBox -X 304 -Y $y -W 146 -Text 'Hadr_endpoint'; $p.Controls.Add($u.SetupEndpoint); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Seeding' -X 8 -Y $y -W 160)); $u.SetupSeeding = New-damCombo -X 170 -Y $y -W 140 -Items @('Automatic', 'Manual'); $p.Controls.Add($u.SetupSeeding); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Backup-Pfad (manuell)' -X 8 -Y $y -W 160)); $u.SetupBackup = New-damTextBox -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupBackup); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Dienstkonto (optional)' -X 8 -Y $y -W 160)); $u.SetupSvc = New-damTextBox -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupSvc); $y += 26
	$y = Add-damHint $p -Text 'LISTENER_URL: bei WSFC-AGs der FQDN des AG-Listeners, sonst des Primary-Knotens. Das Dienstkonto erhaelt CONNECT auf dem Endpoint beider Seiten (nur bei Windows-Endpoint-Authentifizierung noetig).' -X 8 -Y $y -W 450 -H 44
	$u.BtnPrereq = Add-damActionButton (New-damButton -Text 'Voraussetzungen pruefen' -X 8 -Y $y -W 170)
	$btnPreview = New-damButton -Text 'T-SQL-Vorschau' -X 186 -Y $y -W 120
	$u.BtnCreate = Add-damActionButton (New-damButton -Text 'Distributed AG anlegen' -X 314 -Y $y -W 150 -Danger)
	$p.Controls.Add($u.BtnPrereq); $p.Controls.Add($btnPreview); $p.Controls.Add($u.BtnCreate)

	$right = New-Object System.Windows.Forms.TableLayoutPanel
	$right.Dock = 'Fill'; $right.ColumnCount = 1; $right.RowCount = 4
	[void]$right.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$right.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$right.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 60)))
	[void]$right.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 26)))
	[void]$right.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 40)))
	$u.GridPrereq = New-damGrid @('Ergebnis', 'Bereich', 'Pruefung', 'Schwere', 'Meldung', 'Loesung')
	$u.GridPrereq.Columns[0].FillWeight = 40; $u.GridPrereq.Columns[3].FillWeight = 50
	$u.GridPrereq.Columns[4].FillWeight = 180; $u.GridPrereq.Columns[5].FillWeight = 160
	$u.SetupScript = New-damScriptBox
	New-damSection $right 'Voraussetzungen (Test-sqmDistributedAgMigrationPrerequisite)' $u.GridPrereq 0
	New-damSection $right 'T-SQL (entspricht New-sqmDistributedAvailabilityGroup)' $u.SetupScript 2
	$sp.Panel2.Controls.Add($right)

	$u.SetupSrcAg.Add_SelectedIndexChanged({ Update-damSetupDefaults })
	$u.SetupTgtAg.Add_SelectedIndexChanged({ Update-damSetupDefaults })
	$btnPreview.Add_Click({ Show-damSetupPreview })
	$u.BtnPrereq.Add_Click({ Invoke-damPrerequisite })
	$u.BtnCreate.Add_Click({ Invoke-damCreateDag })
}

function Get-damAgItems
{
	# "AG  (ROLLE)" fuer die Auswahllisten; Name ueber Get-damAgFromItem zurueck
	param ($Status)
	if (-not $Status) { return @() }
	return @($Status.AvailabilityGroups | ForEach-Object { "$($_.AgName)  ($($_.Role), $($_.Databases.Count) DB)" })
}

function Get-damAgFromItem
{
	param ($Item)
	if (-not $Item) { return '' }
	return (([string]$Item) -replace '\s+\(.*\)$', '').Trim()
}

function Set-damComboItems
{
	# Items ersetzen, Auswahl moeglichst halten
	param ($Combo, [string[]]$Items)
	$keep = [string]$Combo.SelectedItem
	$cur = @($Combo.Items | ForEach-Object { [string]$_ })
	if (($cur -join '|') -eq ($Items -join '|')) { return }
	$Combo.Items.Clear()
	foreach ($i in $Items) { [void]$Combo.Items.Add($i) }
	$hit = $Items | Where-Object { (Get-damAgFromItem $_) -eq (Get-damAgFromItem $keep) } | Select-Object -First 1
	if ($hit) { $Combo.SelectedItem = $hit } elseif ($Combo.Items.Count -gt 0) { $Combo.SelectedIndex = 0 }
}

function Update-damSetupTab
{
	$u = $script:damUi
	$srcItems = Get-damAgItems $u.Status.A
	# als Quelle bevorzugt die AGs, deren Primary auf Seite A liegt
	$srcItems = @($srcItems | Where-Object { $_ -match '\(PRIMARY' }) + @($srcItems | Where-Object { $_ -notmatch '\(PRIMARY' })
	Set-damComboItems $u.SetupSrcAg $srcItems
	Set-damComboItems $u.SetupTgtAg (Get-damAgItems $u.Status.B)
	if ($u.Status.A -and $u.Status.A.EndpointPort) { $u.SetupPort.Text = [string]$u.Status.A.EndpointPort; $u.SetupEndpoint.Text = [string]$u.Status.A.EndpointName }
	Update-damSetupDefaults
}

function Get-damListenerHost
{
	# Vorschlag fuer LISTENER_URL: Listener der AG (+ DNS-Suffix des Hosts), sonst FQDN des Hosts
	param ($Status, [string]$AgName)
	if (-not $Status) { return '' }
	$ag = $Status.AvailabilityGroups | Where-Object { $_.AgName -eq $AgName } | Select-Object -First 1
	$fq = [string]$Status.HostFqdn
	if ($ag -and @($ag.Listeners).Count -gt 0)
	{
		$ln = [string]$ag.Listeners[0].Name
		if ($ln -notmatch '\.' -and $fq -match '^[^.]+\.(.+)$') { return "$ln.$($Matches[1])" }
		return $ln
	}
	if ($fq) { return $fq }
	return ([string]$Status.ServerName -split '\\')[0]
}

function Update-damSetupDefaults
{
	$u = $script:damUi
	$src = Get-damAgFromItem $u.SetupSrcAg.SelectedItem
	$tgt = Get-damAgFromItem $u.SetupTgtAg.SelectedItem
	# nur vorbelegen, solange der Benutzer nichts eigenes eingetragen hat
	if ($src -and $tgt -and (-not $u.SetupDagName.Text -or $u.SetupDagName.Text -eq $u.SetupDagNameAuto))
	{
		$u.SetupDagNameAuto = "DAG_$($src)_$($tgt)"; $u.SetupDagName.Text = $u.SetupDagNameAuto
	}
	$fa = Get-damListenerHost $u.Status.A $src
	if ($fa -and (-not $u.SetupFqdnA.Text -or $u.SetupFqdnA.Text -eq $u.SetupFqdnAAuto)) { $u.SetupFqdnAAuto = $fa; $u.SetupFqdnA.Text = $fa }
	$fb = Get-damListenerHost $u.Status.B $tgt
	if ($fb -and (-not $u.SetupFqdnB.Text -or $u.SetupFqdnB.Text -eq $u.SetupFqdnBAuto)) { $u.SetupFqdnBAuto = $fb; $u.SetupFqdnB.Text = $fb }
}

function Get-damSetupInput
{
	<#
	.SYNOPSIS
	    Liest und prueft die Felder des Reiters Einrichten. Liefert $null nach einer Meldung.
	#>
	$u = $script:damUi
	$v = @{
		SrcInstance = $u.SideA.Text.Trim(); TgtInstance = $u.SideB.Text.Trim()
		SrcAg = Get-damAgFromItem $u.SetupSrcAg.SelectedItem; TgtAg = Get-damAgFromItem $u.SetupTgtAg.SelectedItem
		Dag = $u.SetupDagName.Text.Trim(); FqdnA = $u.SetupFqdnA.Text.Trim(); FqdnB = $u.SetupFqdnB.Text.Trim()
		Port = $u.SetupPort.Text.Trim(); Endpoint = $u.SetupEndpoint.Text.Trim(); Seeding = [string]$u.SetupSeeding.SelectedItem
		Backup = $u.SetupBackup.Text.Trim(); Svc = $u.SetupSvc.Text.Trim()
	}
	$checks = @(
		@('Instance', $v.SrcInstance, 'Seite A'), @('Instance', $v.TgtInstance, 'Seite B'),
		@('AgName', $v.SrcAg, 'Quell-AG'), @('AgName', $v.TgtAg, 'Ziel-AG'), @('AgName', $v.Dag, 'Name der Distributed AG'),
		@('Fqdn', $v.FqdnA, 'LISTENER_URL Host A'), @('Fqdn', $v.FqdnB, 'LISTENER_URL Host B'), @('Port', $v.Port, 'Endpoint-Port')
	)
	if ($v.Seeding -eq 'Manual') { $checks += , @('Path', $v.Backup, 'Backup-Pfad') }
	foreach ($c in $checks)
	{
		$err = Test-damName -Kind $c[0] -Value $c[1]
		if ($err) { Show-damMessage "$($c[2]): $err" -Kind Warning; return $null }
	}
	if ($v.SrcAg -eq $v.Dag -or $v.TgtAg -eq $v.Dag) { Show-damMessage 'Der Name der Distributed AG muss sich von den Mitglieds-AGs unterscheiden.' -Kind Warning; return $null }
	return $v
}

function Show-damSetupPreview
{
	$u = $script:damUi
	$v = Get-damSetupInput
	if (-not $v) { return }
	$seed = $v.Seeding.ToUpperInvariant()
	$members = "    $(ConvertTo-damSqlString $v.SrcAg) WITH (LISTENER_URL = $(ConvertTo-damSqlString "TCP://$($v.FqdnA):$($v.Port)"), AVAILABILITY_MODE = ASYNCHRONOUS_COMMIT, FAILOVER_MODE = MANUAL, SEEDING_MODE = $seed),`r`n" +
	"    $(ConvertTo-damSqlString $v.TgtAg) WITH (LISTENER_URL = $(ConvertTo-damSqlString "TCP://$($v.FqdnB):$($v.Port)"), AVAILABILITY_MODE = ASYNCHRONOUS_COMMIT, FAILOVER_MODE = MANUAL, SEEDING_MODE = $seed)"
	$a = "CREATE AVAILABILITY GROUP $(ConvertTo-damSqlName $v.Dag)`r`nWITH (DISTRIBUTED)`r`nAVAILABILITY GROUP ON`r`n$members;"
	$b = "ALTER AVAILABILITY GROUP $(ConvertTo-damSqlName $v.Dag) JOIN`r`nAVAILABILITY GROUP ON`r`n$members;"
	if ($seed -eq 'AUTOMATIC') { $b = "ALTER AVAILABILITY GROUP $(ConvertTo-damSqlName $v.TgtAg) GRANT CREATE ANY DATABASE;`r`n" + $b }
	if ($v.Svc)
	{
		$g = "IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = $(ConvertTo-damSqlString $v.Svc)) CREATE LOGIN $(ConvertTo-damSqlName $v.Svc) FROM WINDOWS;`r`nGRANT CONNECT ON ENDPOINT::$(ConvertTo-damSqlName $v.Endpoint) TO $(ConvertTo-damSqlName $v.Svc);`r`n"
		$a = $g + $a; $b = $g + $b
	}
	$scripts = [ordered]@{ "$($v.SrcInstance) (Seite A, globaler Primary)" = $a; "$($v.TgtInstance) (Seite B, Forwarder)" = $b }
	Show-damScript -Box $u.SetupScript -Scripts $scripts -Header "Distributed AG $($v.Dag) - Vorschau, ausgefuehrt wird New-sqmDistributedAvailabilityGroup"
}

function Invoke-damPrerequisite
{
	$v = Get-damSetupInput
	if (-not $v) { return }
	$p = @{
		SourceInstance = $v.SrcInstance; SourceAgName = $v.SrcAg; TargetInstance = $v.TgtInstance; TargetAgName = $v.TgtAg
		DistributedAgName = $v.Dag; SourceFqdn = $v.FqdnA; TargetFqdn = $v.FqdnB; EndpointPort = [int]$v.Port; SeedingMode = $v.Seeding
	}
	if ($v.Backup) { $p['BackupPath'] = $v.Backup }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	Invoke-damAction -Name 'Voraussetzungen pruefen' -Exclusive -Code 'param($p) Test-sqmDistributedAgMigrationPrerequisite @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		$uu = $script:damUi
		if ($res.Failed) { Complete-damResult $res 'Voraussetzungspruefung' -NoRefresh | Out-Null; return }
		$o = $res.Output | Select-Object -Last 1
		$rows = @($o.Checks | ForEach-Object { , @($_.Status, $_.Category, $_.Name, $_.Severity, $_.MessageDe, $_.RemedyDe) })
		Set-damGridRows $uu.GridPrereq $rows {
			param ($r)
			switch ($r[0]) { 'Pass' { $script:damColors.Ok } 'Warn' { $script:damColors.Warning } 'Fail' { $script:damColors.Critical } default { $null } }
		}
		$msg = "Voraussetzungen: $($o.Passed) bestanden, $(@($o.Warnings).Count) Warnungen, $(@($o.Blockers).Count) Blocker."
		Write-damLog $msg $(if ($o.CanProceed) { 'Ok' } else { 'Error' })
	} | Out-Null
}

function Invoke-damCreateDag
{
	$u = $script:damUi
	$v = Get-damSetupInput
	if (-not $v) { return }
	$text = "Distributed AG [$($v.Dag)] anlegen:`r`n`r`n" +
	"  Quelle (globaler Primary): $($v.SrcInstance) / AG $($v.SrcAg)  ->  TCP://$($v.FqdnA):$($v.Port)`r`n" +
	"  Ziel (Forwarder):          $($v.TgtInstance) / AG $($v.TgtAg)  ->  TCP://$($v.FqdnB):$($v.Port)`r`n" +
	"  Seeding: $($v.Seeding), Modus ASYNCHRONOUS_COMMIT`r`n`r`n" +
	"Bei automatischem Seeding beginnt danach sofort die Uebertragung aller Datenbanken der Quell-AG ueber das Netz. " +
	"Groesse der Datenbanken und Netzlast bedenken.$(if ($u.DryRun.Checked) { "`r`n`r`nTROCKENLAUF: es wird nichts geaendert." })"
	if (-not (Confirm-damAction -Title 'Distributed AG anlegen' -Text $text -OkText 'Anlegen')) { return }
	$p = @{
		PrimaryInstance = $v.SrcInstance; PrimaryAgName = $v.SrcAg; SecondaryInstance = $v.TgtInstance; SecondaryAgName = $v.TgtAg
		PrimaryFqdn = $v.FqdnA; SecondaryFqdn = $v.FqdnB; DistributedAgName = $v.Dag; EndpointPort = [int]$v.Port
		SeedingMode = $v.Seeding; EndpointName = $v.Endpoint; EnableException = $true
	}
	if ($v.Svc) { $p['ServiceAccount'] = $v.Svc }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	$p += Get-damWhatIfSplat
	$u.PendingDagSelect = $v.Dag
	Invoke-damAction -Name "Distributed AG $($v.Dag) anlegen" -Exclusive -Code 'param($p) New-sqmDistributedAvailabilityGroup @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		[void](Complete-damResult $res 'Anlegen der Distributed AG')
	} | Out-Null
}

# =============================================================================================
# Datenbanken
# =============================================================================================

function New-damDatabaseTab
{
	$u = $script:damUi
	$page = New-damTabPage 'Datenbanken'
	$sp = New-damTwoPane $page 480
	$p = $sp.Panel1
	$y = 6
	$y = Add-damHint $p -Text 'Nimmt Datenbanken in die Distributed AG auf (Add-sqmDatabaseToDistributedAg). Ist eine Datenbank noch nicht in der AG des globalen Primary, wird sie zuerst dort aufgenommen. Bei automatischem Seeding uebertraegt SQL Server die Datenbank selbst, bei manuellem Seeding per Backup/Restore ueber den Backup-Pfad.' -X 8 -Y $y -W 450 -H 72
	$p.Controls.Add((New-damLabel -Text 'Datenbanken (globaler Primary)' -X 8 -Y $y -W 300)); $y += 22
	$u.DbList = New-Object System.Windows.Forms.CheckedListBox
	$u.DbList.Location = New-Object System.Drawing.Point(8, $y); $u.DbList.Size = New-Object System.Drawing.Size(450, 200); $u.DbList.CheckOnClick = $true
	$p.Controls.Add($u.DbList); $y += 208
	$p.Controls.Add((New-damLabel -Text 'Seeding' -X 8 -Y $y -W 150)); $u.DbSeeding = New-damCombo -X 170 -Y $y -W 140 -Items @('Automatic', 'Manual'); $p.Controls.Add($u.DbSeeding); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Backup-Pfad (manuell)' -X 8 -Y $y -W 160)); $u.DbBackup = New-damTextBox -X 170 -Y $y -W 288; $p.Controls.Add($u.DbBackup); $y += 34
	$u.BtnAddDb = Add-damActionButton (New-damButton -Text 'Ausgewaehlte aufnehmen' -X 8 -Y $y -W 190 -Primary)
	$p.Controls.Add($u.BtnAddDb); $y += 44
	$y = Add-damHint $p -Text 'Datenbewegung: Auswahl rechts in der Tabelle. Auf dem Forwarder stoppt Unterbrechen nur den Fluss in den neuen Cluster, auf dem globalen Primary zu allen Secondaries. Waehrend der Unterbrechung waechst das Log auf dem Primary.' -X 8 -Y $y -W 450 -H 58
	$btnSusF = Add-damActionButton (New-damButton -Text 'Unterbrechen (Forwarder)' -X 8 -Y $y -W 220)
	$btnResF = Add-damActionButton (New-damButton -Text 'Fortsetzen (Forwarder)' -X 238 -Y $y -W 220 -Primary); $y += 34
	$btnSusP = Add-damActionButton (New-damButton -Text 'Unterbrechen (globaler Primary)' -X 8 -Y $y -W 220 -Danger)
	$btnResP = Add-damActionButton (New-damButton -Text 'Fortsetzen (globaler Primary)' -X 238 -Y $y -W 220)
	foreach ($b in $btnSusF, $btnResF, $btnSusP, $btnResP) { $p.Controls.Add($b) }
	$btnSusF.Tag = @{ Where = 'F'; Action = 'Suspend'; Style = 'none' }; $btnResF.Tag = @{ Where = 'F'; Action = 'Resume'; Style = 'primary' }
	$btnSusP.Tag = @{ Where = 'P'; Action = 'Suspend'; Style = 'danger' }; $btnResP.Tag = @{ Where = 'P'; Action = 'Resume'; Style = 'none' }

	$u.GridDagDbs = New-damGrid @('Datenbank', 'Zustand Primary->Forwarder', 'Unterbrochen (Primary)', 'Zustand Forwarder lokal', 'Unterbrochen (Forwarder)', 'Redo-Queue KB', 'Verzoegerung s')
	$wrap = New-Object System.Windows.Forms.TableLayoutPanel
	$wrap.Dock = 'Fill'; $wrap.ColumnCount = 1; $wrap.RowCount = 2
	[void]$wrap.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
	New-damSection $wrap 'Datenbanken der Distributed AG' $u.GridDagDbs 0
	$sp.Panel2.Controls.Add($wrap)

	$u.BtnAddDb.Add_Click({ Invoke-damAddDatabase })
	$u.DbSeeding.Add_SelectionChangeCommitted({ $script:damUi.DbSeedingTouched = $true })
	foreach ($b in $btnSusF, $btnResF, $btnSusP, $btnResP)
	{
		$b.Add_Click({ Invoke-damDataMovement -Where $this.Tag.Where -Action $this.Tag.Action })
	}
	# Tag wird fuer die Aktion gebraucht - Akzentfarbe deshalb direkt setzen
	$u.DataMoveButtons = @($btnSusF, $btnResF, $btnSusP, $btnResP)
}

function Update-damDatabaseTab
{
	$u = $script:damUi
	$ctx = $u.Ctx
	$items = @()
	$inDag = @()
	if ($ctx -and $ctx.PrimaryEntry) { $inDag = @($ctx.PrimaryEntry.Databases | ForEach-Object { $_.DatabaseName } | Sort-Object -Unique) }
	$pst = if ($ctx -and $ctx.PrimarySide) { $u.Status[$ctx.PrimarySide] } else { $null }
	if ($pst)
	{
		foreach ($d in $pst.UserDatabases)
		{
			if ($inDag -contains $d.DatabaseName) { continue }
			if ($d.AgName -and $d.AgName -ne $ctx.PrimaryAg) { continue }   # in einer anderen AG -> nicht anbieten
			$suffix = if ($d.AgName) { "in $($d.AgName)" } else { "noch in keiner AG, $($d.RecoveryModel)" }
			$items += "$($d.DatabaseName)  ($suffix)"
		}
	}
	$checked = @($u.DbList.CheckedItems | ForEach-Object { Get-damAgFromItem $_ })
	$cur = @($u.DbList.Items | ForEach-Object { [string]$_ })
	if (($cur -join '|') -ne ($items -join '|'))
	{
		$u.DbList.Items.Clear()
		foreach ($i in $items) { $idx = $u.DbList.Items.Add($i); if ($checked -contains (Get-damAgFromItem $i)) { $u.DbList.SetItemChecked($idx, $true) } }
	}
	if ($ctx -and $ctx.PrimaryEntry)
	{
		$m = $ctx.PrimaryEntry.Members | Where-Object IsLocal | Select-Object -First 1
		if ($m -and -not $u.DbSeedingTouched) { $u.DbSeeding.SelectedItem = $(if ($m.SeedingMode -eq 'MANUAL') { 'Manual' } else { 'Automatic' }) }
	}
	$rows = @()
	if ($ctx -and ($ctx.PrimaryEntry -or $ctx.ForwarderEntry))
	{
		$names = @()
		if ($ctx.PrimaryEntry) { $names += @($ctx.PrimaryEntry.Databases | ForEach-Object { $_.DatabaseName }) }
		if ($ctx.ForwarderEntry) { $names += @($ctx.ForwarderEntry.Databases | ForEach-Object { $_.DatabaseName }) }
		foreach ($n in ($names | Sort-Object -Unique))
		{
			$pr = if ($ctx.PrimaryEntry) { $ctx.PrimaryEntry.Databases | Where-Object { $_.DatabaseName -eq $n -and -not $_.IsLocal } | Select-Object -First 1 } else { $null }
			$pl = if ($ctx.PrimaryEntry) { $ctx.PrimaryEntry.Databases | Where-Object { $_.DatabaseName -eq $n -and $_.IsLocal } | Select-Object -First 1 } else { $null }
			$fl = if ($ctx.ForwarderEntry) { $ctx.ForwarderEntry.Databases | Where-Object { $_.DatabaseName -eq $n -and $_.IsLocal } | Select-Object -First 1 } else { $null }
			$rows += , @($n, $(if ($pr) { $pr.SyncState } else { '' }), $(if ($pl -and $pl.Suspended) { 'ja' } else { '' }),
				$(if ($fl) { $fl.SyncState } else { '' }), $(if ($fl -and $fl.Suspended) { "ja ($($fl.SuspendReason))" } else { '' }),
				$(if ($fl) { $fl.RedoQueueKB } else { '' }), $(if ($pr) { $pr.LagSeconds } else { '' }))
		}
	}
	Set-damGridRows $u.GridDagDbs $rows { param ($r) if ($r[2] -or $r[4]) { $script:damColors.Critical } else { Get-damStateColor -State $r[1] } }
}

function Invoke-damAddDatabase
{
	$u = $script:damUi
	$ctx = $u.Ctx
	$dbs = @($u.DbList.CheckedItems | ForEach-Object { Get-damAgFromItem $_ })
	if ($dbs.Count -eq 0) { Show-damMessage 'Bitte mindestens eine Datenbank anhaken.' -Kind Warning; return }
	if (-not $ctx.PrimaryInstance -or -not $ctx.ForwarderInstance -or -not $ctx.ForwarderAg) { Show-damMessage 'Globaler Primary und Forwarder muessen verbunden sein.' -Kind Warning; return }
	$seed = [string]$u.DbSeeding.SelectedItem
	$bak = $u.DbBackup.Text.Trim()
	if ($seed -eq 'Manual') { $err = Test-damName -Kind Path -Value $bak; if ($err) { Show-damMessage "Backup-Pfad: $err" -Kind Warning; return } }
	$text = "Datenbanken in die Distributed AG [$($ctx.Dag)] aufnehmen:`r`n`r`n  $($dbs -join ', ')`r`n`r`n" +
	"Globaler Primary: $($ctx.PrimaryInstance) (AG $($ctx.PrimaryAg))`r`nForwarder: $($ctx.ForwarderInstance) (AG $($ctx.ForwarderAg))`r`nSeeding: $seed$(if ($seed -eq 'Manual') { " ueber $bak" })" +
	"$(if ($u.DryRun.Checked) { "`r`n`r`nTROCKENLAUF: es wird nichts geaendert." })"
	if (-not (Confirm-damAction -Title 'Datenbanken aufnehmen' -Text $text -OkText 'Aufnehmen')) { return }
	$base = @{
		SqlInstance = $ctx.PrimaryInstance; AvailabilityGroupName = $ctx.Dag; SecondaryInstance = $ctx.ForwarderInstance
		SourceAvailabilityGroupName = $ctx.PrimaryAg; TargetAvailabilityGroupName = $ctx.ForwarderAg; SeedingMode = $seed
	}
	if ($bak) { $base['BackupPath'] = $bak }
	$cred = Get-damCredential
	if ($cred) { $base['SqlCredential'] = $cred }
	$base += Get-damWhatIfSplat
	$code = @'
param($Base, $Dbs)
foreach ($d in $Dbs) {
    Write-Information -MessageData ([PSCustomObject]@{ Step = "Datenbank $d"; Status = 'START' }) -Tags 'sqmStep'
    $p = $Base.Clone(); $p['DatabaseName'] = $d
    $r = Add-sqmDatabaseToDistributedAg @p
    if ($r.Status -eq 'FAILED') { $r; return }
    $r
}
'@
	Invoke-damAction -Name "Datenbanken aufnehmen ($($dbs.Count))" -Exclusive -Code $code -Arguments @{ Base = $base; Dbs = $dbs } -OnDone {
		param ($res)
		[void](Complete-damResult $res 'Aufnehmen der Datenbanken')
	} | Out-Null
}

function Invoke-damDataMovement
{
	param ([string]$Where, [string]$Action)
	$u = $script:damUi
	$ctx = $u.Ctx
	$inst = if ($Where -eq 'P') { $ctx.PrimaryInstance } else { $ctx.ForwarderInstance }
	$role = if ($Where -eq 'P') { 'globaler Primary' } else { 'Forwarder' }
	if (-not $inst) { Show-damMessage "$role ist nicht verbunden." -Kind Warning; return }
	$dbs = @($u.GridDagDbs.SelectedRows | ForEach-Object { [string]$_.Cells[0].Value } | Where-Object { $_ })
	if ($dbs.Count -eq 0) { Show-damMessage 'Bitte rechts mindestens eine Datenbank auswaehlen.' -Kind Warning; return }
	$verb = if ($Action -eq 'Suspend') { 'unterbrechen' } else { 'fortsetzen' }
	$text = "Datenbewegung $verb auf $inst ($role):`r`n`r`n  $($dbs -join ', ')$(if ($Action -eq 'Suspend' -and $Where -eq 'P') { "`r`n`r`nACHTUNG: Auf dem globalen Primary betrifft das ALLE Secondaries, auch die lokalen HA-Replikate." })$(if ($u.DryRun.Checked) { "`r`n`r`nTROCKENLAUF: es wird nichts geaendert." })"
	if (-not (Confirm-damAction -Title "Datenbewegung $verb" -Text $text -OkText ($verb.Substring(0, 1).ToUpper() + $verb.Substring(1)))) { return }
	$p = @{ SqlInstance = $inst; DatabaseName = $dbs; Action = $Action }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	$p += Get-damWhatIfSplat
	Invoke-damAction -Name "Datenbewegung $verb ($inst)" -Exclusive -Code 'param($p) Set-sqmDagDataMovement @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		[void](Complete-damResult $res 'Datenbewegung')
	} | Out-Null
}

# =============================================================================================
# Failover
# =============================================================================================

function New-damFailoverTab
{
	$u = $script:damUi
	$page = New-damTabPage 'Failover'
	$sp = New-damTwoPane $page 520
	$p = $sp.Panel1
	$y = 6
	$u.FoDirection = New-damLabel -Text 'Keine Distributed AG gewaehlt.' -X 8 -Y $y -W 490 -H 44 -Bold
	$u.FoDirection.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
	$p.Controls.Add($u.FoDirection); $y += 52
	$foHint = (New-damHint -Text ("Geplanter Failover ohne Datenverlust (Invoke-sqmDistributedFailover):`r`n" +
				"1. Bereitschaft pruefen (synchron, nicht unterbrochen, Queues klein)`r`n" +
				"2. beide Seiten auf SYNCHRONOUS_COMMIT`r`n" +
				"3. warten, bis alle Datenbanken SYNCHRONIZED sind (Zeitlimit)`r`n" +
				"4. bisheriger Primary: SET (ROLE = SECONDARY)`r`n" +
				"5. Forwarder: FORCE_FAILOVER_ALLOW_DATA_LOSS (ohne Verlust, da synchron)`r`n" +
				"Scheitert Schritt 2 oder 3, wird auf ASYNCHRONOUS_COMMIT zurueckgesetzt und nichts umgeschaltet. " +
				"Danach bleiben beide Seiten SYNCHRONOUS_COMMIT, damit ein Rollback jederzeit moeglich ist. " +
				"Anwendungen schreiben erst nach dem Listener-Schritt in den neuen Primary.") -X 8 -Y $y -W 490 -H 150)
	$p.Controls.Add($foHint)
	$y += $foHint.Height + 6
	$p.Controls.Add((New-damLabel -Text 'Zeitlimit Synchronisation (s)' -X 8 -Y $y -W 200))
	$u.FoTimeout = New-Object System.Windows.Forms.NumericUpDown
	$u.FoTimeout.Location = New-Object System.Drawing.Point(214, $y); $u.FoTimeout.Width = 90
	$u.FoTimeout.Minimum = 30; $u.FoTimeout.Maximum = 7200; $u.FoTimeout.Value = 600
	$p.Controls.Add($u.FoTimeout); $y += 32
	$u.FoRollback = New-Object System.Windows.Forms.CheckBox
	$u.FoRollback.Text = 'Rollback-Modus: Bereitschaftspruefung ueberspringen (Zurueckschwenken nach einem Failover)'
	$u.FoRollback.Location = New-Object System.Drawing.Point(8, $y); $u.FoRollback.Size = New-Object System.Drawing.Size(490, 36)
	$p.Controls.Add($u.FoRollback); $y += 44
	$btnCheck = New-damButton -Text 'Bereitschaft aktualisieren' -X 8 -Y $y -W 180
	$u.BtnFailover = Add-damActionButton (New-damButton -Text 'Failover ausfuehren' -X 196 -Y $y -W 150 -Danger)
	$p.Controls.Add($btnCheck); $p.Controls.Add($u.BtnFailover); $y += 44
	$asyncHint = New-damHint -Text 'Nach Abschluss der Migration (kein Rollback mehr geplant) beide Seiten wieder auf ASYNCHRONOUS_COMMIT setzen, damit der neue Primary nicht auf die Gegenseite warten muss:' -X 8 -Y $y -W 490 -H 44
	$p.Controls.Add($asyncHint)
	$y += $asyncHint.Height + 4
	$u.BtnAsync = Add-damActionButton (New-damButton -Text 'Beide Seiten ASYNCHRONOUS_COMMIT' -X 8 -Y $y -W 250)
	$p.Controls.Add($u.BtnAsync)

	$u.GridReady = New-damGrid @('Ergebnis', 'Pruefung')
	$u.GridReady.Columns[0].FillWeight = 18
	$wrap = New-Object System.Windows.Forms.TableLayoutPanel
	$wrap.Dock = 'Fill'; $wrap.ColumnCount = 1; $wrap.RowCount = 2
	[void]$wrap.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
	New-damSection $wrap 'Failover-Bereitschaft (letzter Stand)' $u.GridReady 0
	$sp.Panel2.Controls.Add($wrap)

	$btnCheck.Add_Click({ Invoke-damRefresh })
	$u.BtnFailover.Add_Click({ Invoke-damFailover })
	$u.BtnAsync.Add_Click({ Invoke-damSetMode -AvailabilityMode AsynchronousCommit -Label 'Beide Seiten ASYNCHRONOUS_COMMIT' })
}

function Update-damFailoverTab
{
	$u = $script:damUi
	$ctx = $u.Ctx
	if ($ctx -and $ctx.HasDag -and $ctx.PrimaryInstance)
	{
		$fwd = if ($ctx.ForwarderInstance) { "$($ctx.ForwarderInstance) ($($ctx.ForwarderAg))" } else { "Seite nicht verbunden ($($ctx.ForwarderAg))" }
		$u.FoDirection.Text = "Von:  $($ctx.PrimaryInstance) ($($ctx.PrimaryAg))`r`nNach: $fwd"
	}
	else { $u.FoDirection.Text = 'Keine Distributed AG gewaehlt oder globaler Primary nicht verbunden.' }
	$items = Get-damReadiness -Ctx $ctx
	$rows = @($items | ForEach-Object { , @($(if ($_.Ok) { 'OK' } else { 'NEIN' }), $_.Text) })
	Set-damGridRows $u.GridReady $rows { param ($r) if ($r[0] -eq 'OK') { $script:damColors.Ok } else { $script:damColors.Critical } }
	$u.Ready = (@($items | Where-Object { -not $_.Ok }).Count -eq 0)
}

function Invoke-damFailover
{
	$u = $script:damUi
	$ctx = $u.Ctx
	if (-not $ctx.PrimaryInstance -or -not $ctx.ForwarderInstance) { Show-damMessage 'Globaler Primary und Forwarder muessen verbunden sein.' -Kind Warning; return }
	$rollback = $u.FoRollback.Checked
	if (-not $u.Ready -and -not $rollback)
	{
		Show-damMessage "Die Bereitschaftspruefung ist nicht bestanden (siehe Tabelle rechts). Failover wird nicht gestartet.`r`n`r`nNur fuer ein Zurueckschwenken: Rollback-Modus anhaken." -Kind Warning
		return
	}
	$text = "$(if ($rollback) { 'ROLLBACK' } else { 'FAILOVER' }) der Distributed AG [$($ctx.Dag)]`r`n`r`n" +
	"  Bisheriger globaler Primary: $($ctx.PrimaryInstance) (AG $($ctx.PrimaryAg))`r`n" +
	"  Neuer globaler Primary:      $($ctx.ForwarderInstance) (AG $($ctx.ForwarderAg))`r`n`r`n" +
	"Waehrend der Umschaltung sind die Datenbanken kurz nicht beschreibbar. Laufende Transaktionen auf dem bisherigen Primary werden abgebrochen. " +
	"Anwendungen vorher stoppen bzw. Wartungsfenster sicherstellen.$(if ($rollback) { "`r`n`r`nRollback-Modus: die Bereitschaftspruefung wird uebersprungen, die Synchronisation wird trotzdem abgewartet." })" +
	"$(if ($u.DryRun.Checked) { "`r`n`r`nTROCKENLAUF: es wird nichts geaendert." })"
	if (-not (Confirm-damAction -Title 'Failover Distributed AG' -Text $text -TypeToConfirm $ctx.Dag -OkText 'Failover')) { return }
	$p = @{
		SqlInstance = $ctx.PrimaryInstance; TargetInstance = $ctx.ForwarderInstance; AvailabilityGroupName = $ctx.Dag
		SyncTimeoutSeconds = [int]$u.FoTimeout.Value; Force = $true; EnableException = $true
	}
	if ($rollback) { $p['Rollback'] = $true }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	$p += Get-damWhatIfSplat
	Invoke-damAction -Name "Failover $($ctx.Dag)" -Exclusive -Code 'param($p) Invoke-sqmDistributedFailover @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		$st = Complete-damResult $res 'Failover'
		if ($st -and $st.Status -eq 'OK') { $script:damUi.FoRollback.Checked = $false }
	} | Out-Null
}

function Invoke-damSetMode
{
	param ([string]$AvailabilityMode, [string]$SeedingMode, [string]$Label = 'Modus aendern', [switch]$ScriptOnly, $ScriptBox)
	$u = $script:damUi
	$ctx = $u.Ctx
	if (-not $ctx -or -not $ctx.HasDag) { Show-damMessage 'Keine Distributed AG gewaehlt.' -Kind Warning; return }
	$inst = if ($ctx.PrimaryInstance) { $ctx.PrimaryInstance } else { $ctx.ForwarderInstance }
	$partner = if ($inst -eq $ctx.PrimaryInstance) { $ctx.ForwarderInstance } else { $null }
	$p = @{ SqlInstance = $inst; DistributedAgName = $ctx.Dag }
	if ($partner) { $p['PartnerInstance'] = $partner }
	if ($AvailabilityMode) { $p['AvailabilityMode'] = $AvailabilityMode }
	if ($SeedingMode) { $p['SeedingMode'] = $SeedingMode }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	if ($ScriptOnly)
	{
		$p['ScriptOnly'] = $true
		Invoke-damAction -Name 'T-SQL erzeugen' -Quiet -Code 'param($p) Set-sqmDistributedAvailabilityGroup @p' -Arguments @{ p = $p } -OnDone {
			param ($res)
			$o = $res.Output | Select-Object -Last 1
			if ($res.Failed -or -not $o -or $o.Status -eq 'FAILED') { Show-damMessage "T-SQL konnte nicht erzeugt werden: $($res.Error)$(if ($o) { $o.Error })" -Kind Error; return }
			Show-damScript -Box $script:damUi.MaintScript -Scripts $o.Scripts -Header 'Modus aendern (Set-sqmDistributedAvailabilityGroup)'
		} | Out-Null
		return
	}
	$what = @()
	if ($AvailabilityMode) { $what += "Verfuegbarkeit: $AvailabilityMode" }
	if ($SeedingMode) { $what += "Seeding: $SeedingMode" }
	$text = "Distributed AG [$($ctx.Dag)] aendern:`r`n`r`n  $($what -join "`r`n  ")`r`n`r`nAusgefuehrt auf: $inst$(if ($partner) { " und $partner" } else { "`r`n`r`nACHTUNG: Die Gegenseite ist nicht verbunden und wird NICHT geaendert. Microsoft verlangt die Aenderung auf beiden Seiten." })" +
	"$(if ($u.DryRun.Checked) { "`r`n`r`nTROCKENLAUF: es wird nichts geaendert." })"
	if (-not (Confirm-damAction -Title $Label -Text $text -OkText 'Aendern')) { return }
	$p += Get-damWhatIfSplat
	Invoke-damAction -Name $Label -Exclusive -Code 'param($p) Set-sqmDistributedAvailabilityGroup @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		[void](Complete-damResult $res 'Modusaenderung')
	} | Out-Null
}

# =============================================================================================
# Listener
# =============================================================================================

function New-damListenerTab
{
	$u = $script:damUi
	$page = New-damTabPage 'Listener'
	$sp = New-damTwoPane $page 520
	$p = $sp.Panel1
	$y = 6
	$y = Add-damHint $p -Text 'Damit Anwendungen ohne Konfigurationsaenderung auf den neuen Cluster zeigen, zieht der Listener-Name mit um. Die Richtung ist mit den Mitglieds-AGs der Distributed AG vorbelegt.' -X 8 -Y $y -W 490 -H 44
	$p.Controls.Add((New-damLabel -Text 'Von AG (hat den Listener)' -X 8 -Y $y -W 170)); $u.LsnFrom = New-damCombo -X 186 -Y $y -W 240; $p.Controls.Add($u.LsnFrom)
	$btnLsnSwap = New-damButton -Text 'Tauschen' -X 432 -Y ($y - 2) -W 70 -H 26; $p.Controls.Add($btnLsnSwap); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Nach AG' -X 8 -Y $y -W 170)); $u.LsnTo = New-damCombo -X 186 -Y $y -W 240; $p.Controls.Add($u.LsnTo); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Listener-Name' -X 8 -Y $y -W 170)); $u.LsnName = New-damCombo -X 186 -Y $y -W 240 -Editable; $p.Controls.Add($u.LsnName); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Port' -X 8 -Y $y -W 170)); $u.LsnPort = New-damTextBox -X 186 -Y $y -W 80 -Text '1433'; $p.Controls.Add($u.LsnPort); $y += 40

	$p.Controls.Add((New-damLabel -Text 'Weg 1: mit Cluster-/AD-Team (Listener-Ressource wird neu angelegt)' -X 8 -Y $y -W 490 -Bold)); $y += 24
	$y = Add-damHint $p -Text 'a) Listener-Konfiguration dokumentieren und aus der Quell-AG entfernen (Datenbanken bleiben ONLINE). Danach loescht das Cluster-Team die alte Ressource und legt sie im neuen Cluster mit gleichem DNS-Namen an.' -X 8 -Y $y -W 490 -H 44
	$u.BtnLsnPrep = Add-damActionButton (New-damButton -Text 'a) Sichern und entfernen' -X 8 -Y $y -W 220 -Danger); $p.Controls.Add($u.BtnLsnPrep); $y += 36
	$y = Add-damHint $p -Text 'b) Nachdem das Cluster-Team fertig ist: Listener auf der Ziel-AG registrieren und pruefen, dass alle Datenbanken ONLINE sind.' -X 8 -Y $y -W 490 -H 32
	$u.BtnLsnComplete = Add-damActionButton (New-damButton -Text 'b) Auf Ziel-AG registrieren' -X 8 -Y $y -W 220 -Primary); $p.Controls.Add($u.BtnLsnComplete); $y += 46

	$p.Controls.Add((New-damLabel -Text 'Weg 2: direkt verschieben (gleiche IP, Netz erreichbar)' -X 8 -Y $y -W 490 -Bold)); $y += 24
	$y = Add-damHint $p -Text 'Entfernt den Listener aus der Quell-AG und legt ihn mit gleicher IP/Port/Maske auf der Ziel-AG an (Move-sqmAlwaysOnListener). DNS-Eintrag danach pruefen.' -X 8 -Y $y -W 490 -H 32
	$u.BtnLsnMove = Add-damActionButton (New-damButton -Text 'Listener verschieben' -X 8 -Y $y -W 220 -Danger); $p.Controls.Add($u.BtnLsnMove)

	$u.GridListeners = New-damGrid @('Seite', 'AG', 'Rolle', 'Listener', 'Port', 'IP-Adressen')
	$wrap = New-Object System.Windows.Forms.TableLayoutPanel
	$wrap.Dock = 'Fill'; $wrap.ColumnCount = 1; $wrap.RowCount = 2
	[void]$wrap.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
	New-damSection $wrap 'AGs und Listener beider Seiten' $u.GridListeners 0
	$sp.Panel2.Controls.Add($wrap)

	$btnLsnSwap.Add_Click({
			$uu = $script:damUi
			$from = [string]$uu.LsnFrom.SelectedItem; $to = [string]$uu.LsnTo.SelectedItem
			if ($uu.LsnFrom.Items.Contains($to)) { $uu.LsnFrom.SelectedItem = $to }
			if ($uu.LsnTo.Items.Contains($from)) { $uu.LsnTo.SelectedItem = $from }
			$uu.LsnUserSwapped = $true
		})
	$u.LsnFrom.Add_SelectedIndexChanged({ Update-damListenerNames })
	$u.BtnLsnPrep.Add_Click({ Invoke-damListener -Mode Prep })
	$u.BtnLsnComplete.Add_Click({ Invoke-damListener -Mode Complete })
	$u.BtnLsnMove.Add_Click({ Invoke-damListener -Mode Move })
}

function Get-damAgSideItems
{
	# "A: AG" fuer beide Seiten
	$u = $script:damUi
	$items = @()
	foreach ($side in 'A', 'B') { if ($u.Status[$side]) { $items += @($u.Status[$side].AvailabilityGroups | ForEach-Object { "${side}: $($_.AgName)" }) } }
	return $items
}

function Resolve-damAgSideItem
{
	param ([string]$Item)
	$u = $script:damUi
	if ($Item -notmatch '^([AB]):\s*(.+)$') { return $null }
	$side = $Matches[1]; $ag = $Matches[2].Trim()
	$st = $u.Status[$side]
	if (-not $st) { return $null }
	return [PSCustomObject]@{ Side = $side; Instance = $st.SqlInstance; Ag = $ag; Entry = ($st.AvailabilityGroups | Where-Object { $_.AgName -eq $ag } | Select-Object -First 1) }
}

function Update-damListenerTab
{
	$u = $script:damUi
	$ctx = $u.Ctx
	$items = Get-damAgSideItems
	Set-damComboItems $u.LsnFrom $items
	Set-damComboItems $u.LsnTo $items
	# Richtung aus der Distributed AG vorbelegen: von der Seite A-Mitglieds-AG zur Seite B-Mitglieds-AG
	if ($ctx -and $ctx.HasDag -and -not $u.LsnUserSwapped)
	{
		$agBySide = @{}
		if ($ctx.PrimarySide) { $agBySide[$ctx.PrimarySide] = $ctx.PrimaryAg }
		if ($ctx.ForwarderSide) { $agBySide[$ctx.ForwarderSide] = $ctx.ForwarderAg }
		if ($agBySide['A'] -and $u.LsnFrom.Items.Contains("A: $($agBySide['A'])")) { $u.LsnFrom.SelectedItem = "A: $($agBySide['A'])" }
		if ($agBySide['B'] -and $u.LsnTo.Items.Contains("B: $($agBySide['B'])")) { $u.LsnTo.SelectedItem = "B: $($agBySide['B'])" }
	}
	$rows = @()
	foreach ($side in 'A', 'B')
	{
		$st = $u.Status[$side]
		if (-not $st) { continue }
		foreach ($ag in $st.AvailabilityGroups)
		{
			if (@($ag.Listeners).Count -eq 0) { $rows += , @($side, $ag.AgName, $ag.Role, '(kein Listener)', '', '') }
			foreach ($l in $ag.Listeners) { $rows += , @($side, $ag.AgName, $ag.Role, $l.Name, $l.Port, $l.IpAddresses) }
		}
	}
	Set-damGridRows $u.GridListeners $rows { param ($r) if ($r[3] -eq '(kein Listener)') { $script:damColors.Subtle } else { $null } }
	Update-damListenerNames
}

function Update-damListenerNames
{
	$u = $script:damUi
	$from = Resolve-damAgSideItem ([string]$u.LsnFrom.SelectedItem)
	$names = @()
	if ($from -and $from.Entry) { $names = @($from.Entry.Listeners | ForEach-Object { [string]$_.Name }) }
	$typed = $u.LsnName.Text
	$cur = @($u.LsnName.Items | ForEach-Object { [string]$_ })
	if (($cur -join '|') -ne ($names -join '|'))
	{
		$u.LsnName.Items.Clear()
		foreach ($n in $names) { [void]$u.LsnName.Items.Add($n) }
		if ($names.Count -gt 0 -and (-not $typed -or $cur -contains $typed))
		{
			$u.LsnName.SelectedIndex = 0
			$l = $from.Entry.Listeners | Select-Object -First 1
			if ($l.Port) { $u.LsnPort.Text = [string]$l.Port }
		}
	}
}

function Invoke-damListener
{
	param ([ValidateSet('Prep', 'Complete', 'Move')][string]$Mode)
	$u = $script:damUi
	$from = Resolve-damAgSideItem ([string]$u.LsnFrom.SelectedItem)
	$to = Resolve-damAgSideItem ([string]$u.LsnTo.SelectedItem)
	$name = $u.LsnName.Text.Trim()
	$port = $u.LsnPort.Text.Trim()
	if ($Mode -in 'Prep', 'Move' -and -not $from) { Show-damMessage 'Bitte die Quell-AG waehlen.' -Kind Warning; return }
	if ($Mode -in 'Complete', 'Move' -and -not $to) { Show-damMessage 'Bitte die Ziel-AG waehlen.' -Kind Warning; return }
	if ($Mode -eq 'Move' -and $from.Side -eq $to.Side -and $from.Ag -eq $to.Ag) { Show-damMessage 'Quell- und Ziel-AG sind identisch.' -Kind Warning; return }
	$err = Test-damName -Kind Listener -Value $name
	if ($err) { Show-damMessage "Listener-Name: $err" -Kind Warning; return }
	if ($Mode -eq 'Complete') { $err = Test-damName -Kind Port -Value $port; if ($err) { Show-damMessage "Port: $err" -Kind Warning; return } }
	$cred = Get-damCredential
	$dry = if ($u.DryRun.Checked) { "`r`n`r`nTROCKENLAUF: es wird nichts geaendert." } else { '' }
	switch ($Mode)
	{
		'Prep'
		{
			$text = "Listener [$name] von AG [$($from.Ag)] auf $($from.Instance) entfernen und Konfiguration dokumentieren.`r`n`r`nAb jetzt erreichen Anwendungen die Datenbanken NICHT mehr ueber den Listener-Namen, bis Schritt b) ausgefuehrt ist. Die Datenbanken bleiben ONLINE.$dry"
			$p = @{ SqlInstance = $from.Instance; AvailabilityGroupName = $from.Ag; ListenerName = $name; EnableException = $true }
			$code = 'param($p) Invoke-sqmListenerMigrationPrep @p'; $label = 'Listener sichern und entfernen'; $confirmName = $name
		}
		'Complete'
		{
			$text = "Listener [$name] (Port $port) auf AG [$($to.Ag)] auf $($to.Instance) registrieren.`r`n`r`nVoraussetzung: Das Cluster-Team hat die Listener-Ressource im Zielcluster mit diesem DNS-Namen angelegt.$dry"
			$p = @{ SqlInstance = $to.Instance; AvailabilityGroupName = $to.Ag; ListenerName = $name; ListenerPort = [int]$port; EnableException = $true }
			$code = 'param($p) Complete-sqmListenerMigration @p'; $label = 'Listener registrieren'; $confirmName = $null
		}
		'Move'
		{
			$text = "Listener [$name] von [$($from.Ag)] ($($from.Instance)) nach [$($to.Ag)] ($($to.Instance)) verschieben.`r`n`r`nDer Listener wird zuerst entfernt und dann neu angelegt; dazwischen sind Verbindungen ueber den Listener nicht moeglich. DNS danach pruefen.$dry"
			$p = @{ SqlInstance = $from.Instance; SourceAgName = $from.Ag; TargetAgName = $to.Ag; TargetInstance = $to.Instance; ListenerName = $name; EnableException = $true }
			$code = 'param($p) Move-sqmAlwaysOnListener @p'; $label = 'Listener verschieben'; $confirmName = $name
		}
	}
	if (-not (Confirm-damAction -Title $label -Text $text -TypeToConfirm $confirmName -OkText 'Ausfuehren')) { return }
	if ($cred) { $p['SqlCredential'] = $cred }
	$p += Get-damWhatIfSplat
	$u.LastListenerLabel = $label
	Invoke-damAction -Name $label -Exclusive -Code $code -Arguments @{ p = $p } -OnDone {
		param ($res)
		[void](Complete-damResult $res $script:damUi.LastListenerLabel)
	} | Out-Null
}

# =============================================================================================
# Wartung
# =============================================================================================

function New-damMaintenanceTab
{
	$u = $script:damUi
	$page = New-damTabPage 'Wartung'
	$sp = New-damTwoPane $page 480
	$p = $sp.Panel1
	$y = 6
	$p.Controls.Add((New-damLabel -Text 'Verfuegbarkeits- und Seeding-Modus' -X 8 -Y $y -W 450 -Bold)); $y += 26
	$y = Add-damHint $p -Text 'Wird auf beiden Seiten fuer beide Mitglieds-AGs gesetzt (Set-sqmDistributedAvailabilityGroup). SYNCHRONOUS_COMMIT nur fuer den Failover oder bei kurzer Distanz, sonst bremst es den Primary.' -X 8 -Y $y -W 450 -H 44
	$p.Controls.Add((New-damLabel -Text 'Verfuegbarkeit' -X 8 -Y $y -W 120)); $u.MaintAvail = New-damCombo -X 140 -Y $y -W 200 -Items @('(unveraendert)', 'AsynchronousCommit', 'SynchronousCommit'); $p.Controls.Add($u.MaintAvail); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Seeding' -X 8 -Y $y -W 120)); $u.MaintSeed = New-damCombo -X 140 -Y $y -W 200 -Items @('(unveraendert)', 'Automatic', 'Manual'); $p.Controls.Add($u.MaintSeed); $y += 36
	$btnModeScript = New-damButton -Text 'T-SQL anzeigen' -X 8 -Y $y -W 140
	$u.BtnModeApply = Add-damActionButton (New-damButton -Text 'Aendern' -X 156 -Y $y -W 140 -Primary)
	$p.Controls.Add($btnModeScript); $p.Controls.Add($u.BtnModeApply); $y += 54

	$p.Controls.Add((New-damLabel -Text 'Distributed AG entfernen' -X 8 -Y $y -W 450 -Bold)); $y += 26
	$y = Add-damHint $p -Text ("DROP AVAILABILITY GROUP auf beiden Seiten (erst globaler Primary, dann Forwarder). Die Mitglieds-AGs bleiben bestehen. " +
				"Auf dem Forwarder bleiben die Datenbanken danach RESTORING/NOT SYNCHRONIZING in dessen AG und muessen bewusst weiterbehandelt werden. " +
				"Typisch nach abgeschlossener Migration, wenn der alte Cluster abgebaut wird.") -X 8 -Y $y -W 450 -H 74
	$btnDropScript = New-damButton -Text 'T-SQL anzeigen' -X 8 -Y $y -W 140
	$u.BtnRemove = Add-damActionButton (New-damButton -Text 'Distributed AG entfernen' -X 156 -Y $y -W 190 -Danger)
	$p.Controls.Add($btnDropScript); $p.Controls.Add($u.BtnRemove)

	$u.MaintScript = New-damScriptBox
	$wrap = New-Object System.Windows.Forms.TableLayoutPanel
	$wrap.Dock = 'Fill'; $wrap.ColumnCount = 1; $wrap.RowCount = 2
	[void]$wrap.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
	New-damSection $wrap 'T-SQL' $u.MaintScript 0
	$sp.Panel2.Controls.Add($wrap)

	$btnModeScript.Add_Click({ Invoke-damMaintMode -ScriptOnly })
	$u.BtnModeApply.Add_Click({ Invoke-damMaintMode })
	$btnDropScript.Add_Click({ Invoke-damRemoveDag -ScriptOnly })
	$u.BtnRemove.Add_Click({ Invoke-damRemoveDag })
}

function Invoke-damMaintMode
{
	param ([switch]$ScriptOnly)
	$u = $script:damUi
	$avail = if ($u.MaintAvail.SelectedIndex -gt 0) { [string]$u.MaintAvail.SelectedItem } else { $null }
	$seed = if ($u.MaintSeed.SelectedIndex -gt 0) { [string]$u.MaintSeed.SelectedItem } else { $null }
	if (-not $avail -and -not $seed) { Show-damMessage 'Bitte Verfuegbarkeit und/oder Seeding waehlen.' -Kind Warning; return }
	Invoke-damSetMode -AvailabilityMode $avail -SeedingMode $seed -Label 'Distributed AG aendern' -ScriptOnly:$ScriptOnly
}

function Get-damRemoveTargets
{
	# erst globaler Primary, dann Forwarder
	$ctx = $script:damUi.Ctx
	$list = @()
	if ($ctx.PrimaryInstance -and $ctx.PrimaryEntry) { $list += $ctx.PrimaryInstance }
	if ($ctx.ForwarderInstance -and $ctx.ForwarderEntry) { $list += $ctx.ForwarderInstance }
	return $list
}

function Invoke-damRemoveDag
{
	param ([switch]$ScriptOnly)
	$u = $script:damUi
	$ctx = $u.Ctx
	if (-not $ctx -or -not $ctx.HasDag) { Show-damMessage 'Keine Distributed AG gewaehlt.' -Kind Warning; return }
	$targets = @(Get-damRemoveTargets)
	if ($targets.Count -eq 0) { Show-damMessage 'Die Distributed AG ist auf keiner verbundenen Seite vorhanden.' -Kind Warning; return }
	$p = @{ SqlInstance = $targets; DistributedAgName = $ctx.Dag }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	if ($ScriptOnly)
	{
		$p['ScriptOnly'] = $true
		Invoke-damAction -Name 'T-SQL erzeugen' -Quiet -Code 'param($p) Remove-sqmDistributedAvailabilityGroup @p' -Arguments @{ p = $p } -OnDone {
			param ($res)
			$o = $res.Output | Select-Object -Last 1
			if ($res.Failed -or -not $o) { Show-damMessage "T-SQL konnte nicht erzeugt werden: $($res.Error)" -Kind Error; return }
			Show-damScript -Box $script:damUi.MaintScript -Scripts $o.Scripts -Header 'Distributed AG entfernen (Remove-sqmDistributedAvailabilityGroup)'
		} | Out-Null
		return
	}
	$missing = if ($targets.Count -lt 2) { "`r`n`r`nACHTUNG: Nur auf $($targets -join ', ') vorhanden bzw. verbunden. Die Gegenseite muss gesondert bereinigt werden." } else { '' }
	$text = "Distributed AG [$($ctx.Dag)] ENTFERNEN auf: $($targets -join ', ')`r`n`r`nDie Replikation zwischen den Clustern endet sofort. Die Mitglieds-AGs bleiben bestehen." +
	"$missing$(if ($u.DryRun.Checked) { "`r`n`r`nTROCKENLAUF: es wird nichts geaendert." })"
	if (-not (Confirm-damAction -Title 'Distributed AG entfernen' -Text $text -TypeToConfirm $ctx.Dag -OkText 'Entfernen')) { return }
	$p['EnableException'] = $true
	$p += Get-damWhatIfSplat
	Invoke-damAction -Name "Distributed AG $($ctx.Dag) entfernen" -Exclusive -Code 'param($p) Remove-sqmDistributedAvailabilityGroup @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		[void](Complete-damResult $res 'Entfernen der Distributed AG')
	} | Out-Null
}

# =============================================================================================
# Berichte
# =============================================================================================

function New-damReportTab
{
	$u = $script:damUi
	$page = New-damTabPage 'Berichte'
	$sp = New-damTwoPane $page 330
	$p = $sp.Panel1
	$y = 6
	$y = Add-damHint $p -Text 'Berichte aus sqmSQLTool. Sie landen im Ausgabeordner von sqmSQLTool (Set-sqmConfig -OutputPath).' -X 8 -Y $y -W 300 -H 44
	$btnHealth = Add-damActionButton (New-damButton -Text 'Health-Report beider Seiten (HTML)' -X 8 -Y $y -W 300); $y += 36
	$btnHistory = Add-damActionButton (New-damButton -Text 'Failover-Historie (30 Tage)' -X 8 -Y $y -W 300); $y += 36
	$btnJson = New-damButton -Text 'Status als JSON speichern' -X 8 -Y $y -W 300; $y += 36
	$btnOut = New-damButton -Text 'Ausgabeordner oeffnen' -X 8 -Y $y -W 300; $y += 36
	foreach ($b in $btnHealth, $btnHistory, $btnJson, $btnOut) { $p.Controls.Add($b) }
	$u.ReportText = New-damScriptBox
	$wrap = New-Object System.Windows.Forms.TableLayoutPanel
	$wrap.Dock = 'Fill'; $wrap.ColumnCount = 1; $wrap.RowCount = 2
	[void]$wrap.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
	New-damSection $wrap 'Ergebnis' $u.ReportText 0
	$sp.Panel2.Controls.Add($wrap)

	$btnHealth.Add_Click({ Invoke-damHealthReport })
	$btnHistory.Add_Click({ Invoke-damFailoverHistory })
	$btnJson.Add_Click({ Save-damStatusJson })
	$btnOut.Add_Click({
			Invoke-damAction -Name 'Ausgabeordner' -Quiet -Code '& (Get-Module sqmSQLTool) { Get-sqmDefaultOutputPath }' -OnDone {
				param ($res)
				$dir = [string]($res.Output | Select-Object -Last 1)
				if ($dir -and (Test-Path -LiteralPath $dir)) { Start-Process explorer.exe -ArgumentList "`"$dir`"" }
				else { Show-damMessage "Ausgabeordner nicht gefunden: $dir" -Kind Warning }
			} | Out-Null
		})
}

function Get-damConnectedInstances
{
	$u = $script:damUi
	return @(foreach ($side in 'A', 'B') { if ($u.Status[$side]) { $u.Status[$side].SqlInstance } })
}

function Invoke-damHealthReport
{
	$inst = Get-damConnectedInstances
	if ($inst.Count -eq 0) { Show-damMessage 'Zuerst verbinden.' -Kind Warning; return }
	$p = @{ SqlInstance = $inst; ContinueOnError = $true; NoOpen = $true }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	Invoke-damAction -Name 'Health-Report' -Exclusive -Code 'param($p) Get-sqmDistributedAgHealth @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		$uu = $script:damUi
		if ($res.Failed) { [void](Complete-damResult $res 'Health-Report' -NoRefresh); return }
		$sb = New-Object System.Text.StringBuilder
		foreach ($r in @($res.Output | Where-Object { $_ -and $_.PSObject.Properties['SqlInstance'] }))
		{
			[void]$sb.AppendLine("$($r.SqlInstance): $($r.Status)  DAGs $($r.DistributedAgCount), Replikate $($r.ReplicaCount), Datenbanken $($r.DatabaseCount)")
			if ($r.HtmlFile) { [void]$sb.AppendLine("   HTML: $($r.HtmlFile)"); if (-not $uu.NoDialogs -and (Test-Path -LiteralPath $r.HtmlFile)) { Start-Process $r.HtmlFile } }
			if ($r.TxtFile) { [void]$sb.AppendLine("   TXT:  $($r.TxtFile)") }
			if ($r.PSObject.Properties['Error'] -and $r.Error) { [void]$sb.AppendLine("   Fehler: $($r.Error)") }
		}
		$uu.ReportText.Text = $sb.ToString()
		Write-damLog 'Health-Report erstellt.' 'Ok'
	} | Out-Null
}

function Invoke-damFailoverHistory
{
	$inst = Get-damConnectedInstances
	if ($inst.Count -eq 0) { Show-damMessage 'Zuerst verbinden.' -Kind Warning; return }
	$cred = Get-damCredential
	$code = @'
param($Instances, $Cred, $Ag)
foreach ($i in $Instances) {
    $p = @{ SqlInstance = $i; ComputerName = (($i -split '[\\,]')[0]); ContinueOnError = $true; NoOpen = $true }
    if ($Cred) { $p.SqlCredential = $Cred }
    if ($Ag) { $p.AvailabilityGroup = $Ag }
    try { Get-sqmAlwaysOnFailoverHistory @p } catch { Write-Warning "${i}: $($_.Exception.Message)" }
}
'@
	Invoke-damAction -Name 'Failover-Historie' -Exclusive -Code $code -Arguments @{ Instances = $inst; Cred = $cred; Ag = $null } -OnDone {
		param ($res)
		$uu = $script:damUi
		if ($res.Failed) { [void](Complete-damResult $res 'Failover-Historie' -NoRefresh); return }
		$rows = @($res.Output | Where-Object { $_ })
		$uu.ReportText.Text = if ($rows.Count -gt 0) { ($rows | Format-Table -AutoSize | Out-String -Width 220) } else { 'Keine Failover-Ereignisse gefunden (oder Fehlerprotokoll nicht lesbar, siehe Protokoll).' }
		Write-damLog "Failover-Historie: $($rows.Count) Eintraege." 'Ok'
	} | Out-Null
}

function Save-damStatusJson
{
	$u = $script:damUi
	if (-not $u.Status.A -and -not $u.Status.B) { Show-damMessage 'Zuerst verbinden.' -Kind Warning; return }
	$dlg = New-Object System.Windows.Forms.SaveFileDialog
	$dlg.Filter = 'JSON (*.json)|*.json'; $dlg.FileName = "DAG-Status-$(Get-Date -Format 'yyyyMMdd-HHmm').json"
	if ($dlg.ShowDialog($u.Form) -ne 'OK') { return }
	$o = [PSCustomObject]@{ CreatedAt = (Get-Date).ToString('s'); SideA = $u.Status.A; SideB = $u.Status.B }
	[System.IO.File]::WriteAllText($dlg.FileName, ($o | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
	Write-damLog "Status gespeichert: $($dlg.FileName)" 'Ok'
	$u.ReportText.Text = "Status gespeichert: $($dlg.FileName)"
}
