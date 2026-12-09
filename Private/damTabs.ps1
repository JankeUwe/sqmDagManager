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
	$page = New-damTabPage 'Overview'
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
	$u.GridMembers = New-damGrid @('Seen from', 'Member AG', 'Local', 'DAG role', 'Availability', 'Seeding', 'Connection', 'Health', 'LISTENER_URL', 'Last connect error')
	$u.GridDbs = New-damGrid @('Seen from', 'Database', 'Member AG', 'Local', 'Synchronization', 'Health', 'Suspended', 'Send queue KB', 'Send rate KB/s', 'Redo queue KB', 'Lag s', 'Last commit')
	$u.GridSeed = New-damGrid @('Side', 'Database', 'Role', 'State', 'Progress %', 'MB/s', 'Remote', 'Start (UTC)', 'End/ETA (UTC)', 'Error')
	New-damSection $tbl 'Member AGs of the Distributed AG (as seen from both sides)' $u.GridMembers 0
	New-damSection $tbl 'Databases and replication' $u.GridDbs 2
	New-damSection $tbl 'Automatic seeding (sys.dm_hadr_physical_seeding_stats)' $u.GridSeed 4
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
		$info += "$side $($st.ServerName): $($st.Edition), Endpoint $(if ($st.EndpointName) { "$($st.EndpointName):$($st.EndpointPort) $($st.EndpointState)" } else { 'MISSING' })"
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
			$memberRows += , @($side, $m.MemberAg, $(if ($m.IsLocal) { 'yes' } else { '' }), $(if ($m.IsLocal) { $m.Role } else { '' }), $m.AvailabilityMode, $m.SeedingMode, $m.ConnectedState, $m.Health, $m.EndpointUrl, $m.LastConnectError)
		}
		foreach ($d in $entry.Databases)
		{
			$dbRows += , @($side, $d.DatabaseName, $d.MemberAg, $(if ($d.IsLocal) { 'yes' } else { '' }), $d.SyncState, $d.Health, $(if ($d.Suspended) { "yes ($($d.SuspendReason))" } else { '' }), $d.SendQueueKB, $d.SendRateKBs, $d.RedoQueueKB, $d.LagSeconds, $d.LastCommit)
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
	$page = New-damTabPage 'Setup'
	$sp = New-damTwoPane $page 480
	$p = $sp.Panel1
	$y = 6
	$y = Add-damHint $p -Text 'Creates a Distributed AG between the AG on side A (source, becomes the global primary) and the AG on side B (target, becomes the forwarder). Both AGs must exist, the target AG without databases. The endpoints must run on both sides and reach each other.' -X 8 -Y $y -W 450 -H 58
	$p.Controls.Add((New-damLabel -Text 'Source AG (side A)' -X 8 -Y $y -W 150)); $u.SetupSrcAg = New-damCombo -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupSrcAg); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Target AG (side B)' -X 8 -Y $y -W 150)); $u.SetupTgtAg = New-damCombo -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupTgtAg); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Distributed AG name' -X 8 -Y $y -W 160)); $u.SetupDagName = New-damTextBox -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupDagName); $y += 30
	$p.Controls.Add((New-damLabel -Text 'LISTENER_URL Host A' -X 8 -Y $y -W 160)); $u.SetupFqdnA = New-damTextBox -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupFqdnA); $y += 30
	$p.Controls.Add((New-damLabel -Text 'LISTENER_URL Host B' -X 8 -Y $y -W 160)); $u.SetupFqdnB = New-damTextBox -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupFqdnB); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Endpoint port side A' -X 8 -Y $y -W 160)); $u.SetupPort = New-damTextBox -X 170 -Y $y -W 80 -Text '5022'; $p.Controls.Add($u.SetupPort)
	$p.Controls.Add((New-damLabel -Text 'Name' -X 262 -Y $y -W 40)); $u.SetupEndpoint = New-damTextBox -X 304 -Y $y -W 146 -Text 'Hadr_endpoint'; $p.Controls.Add($u.SetupEndpoint); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Endpoint port side B' -X 8 -Y $y -W 160)); $u.SetupPortB = New-damTextBox -X 170 -Y $y -W 80 -Text '5022'; $p.Controls.Add($u.SetupPortB); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Seeding' -X 8 -Y $y -W 160)); $u.SetupSeeding = New-damCombo -X 170 -Y $y -W 140 -Items @('Automatic', 'Manual'); $p.Controls.Add($u.SetupSeeding); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Backup path (manual)' -X 8 -Y $y -W 160)); $u.SetupBackup = New-damTextBox -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupBackup); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Service account (optional)' -X 8 -Y $y -W 160)); $u.SetupSvc = New-damTextBox -X 170 -Y $y -W 280; $p.Controls.Add($u.SetupSvc); $y += 26
	$y = Add-damHint $p -Text 'LISTENER_URL: for WSFC AGs the FQDN of the AG listener, otherwise of the primary node. The sides may use different endpoint ports. CONNECT on the endpoints is granted automatically for the service accounts of all replicas of the other side; the optional account is granted in addition.' -X 8 -Y $y -W 450 -H 44
	$u.BtnPrereq = Add-damActionButton (New-damButton -Text 'Check prerequisites' -X 8 -Y $y -W 170)
	$btnPreview = New-damButton -Text 'T-SQL preview' -X 186 -Y $y -W 120
	$u.BtnCreate = Add-damActionButton (New-damButton -Text 'Create Distributed AG' -X 314 -Y $y -W 150 -Danger)
	$p.Controls.Add($u.BtnPrereq); $p.Controls.Add($btnPreview); $p.Controls.Add($u.BtnCreate)
	$y += 36
	$u.BtnRepair = Add-damActionButton (New-damButton -Text 'Repair endpoint access and ports' -X 8 -Y $y -W 456)
	$p.Controls.Add($u.BtnRepair)

	$right = New-Object System.Windows.Forms.TableLayoutPanel
	$right.Dock = 'Fill'; $right.ColumnCount = 1; $right.RowCount = 4
	[void]$right.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$right.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$right.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 60)))
	[void]$right.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 26)))
	[void]$right.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 40)))
	$u.GridPrereq = New-damGrid @('Result', 'Area', 'Check', 'Severity', 'Message', 'Remedy')
	$u.GridPrereq.Columns[0].FillWeight = 40; $u.GridPrereq.Columns[3].FillWeight = 50
	$u.GridPrereq.Columns[4].FillWeight = 180; $u.GridPrereq.Columns[5].FillWeight = 160
	$u.SetupScript = New-damScriptBox
	New-damSection $right 'Prerequisites (Test-sqmDistributedAgMigrationPrerequisite)' $u.GridPrereq 0
	New-damSection $right 'T-SQL (equivalent to New-sqmDistributedAvailabilityGroup)' $u.SetupScript 2
	$sp.Panel2.Controls.Add($right)

	$u.SetupSrcAg.Add_SelectedIndexChanged({ Update-damSetupDefaults })
	$u.SetupTgtAg.Add_SelectedIndexChanged({ Update-damSetupDefaults })
	$btnPreview.Add_Click({ Show-damSetupPreview })
	$u.BtnPrereq.Add_Click({ Invoke-damPrerequisite })
	$u.BtnCreate.Add_Click({ Invoke-damCreateDag })
	$u.BtnRepair.Add_Click({ Invoke-damRepairEndpoint })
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
	if ($u.Status.B -and $u.Status.B.EndpointPort) { $u.SetupPortB.Text = [string]$u.Status.B.EndpointPort }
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
		Port = $u.SetupPort.Text.Trim(); PortB = $u.SetupPortB.Text.Trim(); Endpoint = $u.SetupEndpoint.Text.Trim(); Seeding = [string]$u.SetupSeeding.SelectedItem
		Backup = $u.SetupBackup.Text.Trim(); Svc = $u.SetupSvc.Text.Trim()
	}
	$checks = @(
		@('Instance', $v.SrcInstance, 'Side A'), @('Instance', $v.TgtInstance, 'Side B'),
		@('AgName', $v.SrcAg, 'Source AG'), @('AgName', $v.TgtAg, 'Target AG'), @('AgName', $v.Dag, 'Distributed AG name'),
		@('Fqdn', $v.FqdnA, 'LISTENER_URL Host A'), @('Fqdn', $v.FqdnB, 'LISTENER_URL Host B'), @('Port', $v.Port, 'Endpoint port side A'), @('Port', $v.PortB, 'Endpoint port side B')
	)
	if ($v.Seeding -eq 'Manual') { $checks += , @('Path', $v.Backup, 'Backup path') }
	foreach ($c in $checks)
	{
		$err = Test-damName -Kind $c[0] -Value $c[1]
		if ($err) { Show-damMessage "$($c[2]): $err" -Kind Warning; return $null }
	}
	if ($v.SrcAg -eq $v.Dag -or $v.TgtAg -eq $v.Dag) { Show-damMessage 'The Distributed AG name must differ from the member AG names.' -Kind Warning; return $null }
	return $v
}

function Show-damSetupPreview
{
	$u = $script:damUi
	$v = Get-damSetupInput
	if (-not $v) { return }
	$seed = $v.Seeding.ToUpperInvariant()
	$members = "    $(ConvertTo-damSqlString $v.SrcAg) WITH (LISTENER_URL = $(ConvertTo-damSqlString "TCP://$($v.FqdnA):$($v.Port)"), AVAILABILITY_MODE = ASYNCHRONOUS_COMMIT, FAILOVER_MODE = MANUAL, SEEDING_MODE = $seed),`r`n" +
	"    $(ConvertTo-damSqlString $v.TgtAg) WITH (LISTENER_URL = $(ConvertTo-damSqlString "TCP://$($v.FqdnB):$($v.PortB)"), AVAILABILITY_MODE = ASYNCHRONOUS_COMMIT, FAILOVER_MODE = MANUAL, SEEDING_MODE = $seed)"
	$a = "CREATE AVAILABILITY GROUP $(ConvertTo-damSqlName $v.Dag)`r`nWITH (DISTRIBUTED)`r`nAVAILABILITY GROUP ON`r`n$members;"
	$b = "ALTER AVAILABILITY GROUP $(ConvertTo-damSqlName $v.Dag) JOIN`r`nAVAILABILITY GROUP ON`r`n$members;"
	if ($seed -eq 'AUTOMATIC') { $b = "ALTER AVAILABILITY GROUP $(ConvertTo-damSqlName $v.TgtAg) GRANT CREATE ANY DATABASE;`r`n" + $b }
	if ($v.Svc)
	{
		$g = "IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = $(ConvertTo-damSqlString $v.Svc)) CREATE LOGIN $(ConvertTo-damSqlName $v.Svc) FROM WINDOWS;`r`nGRANT CONNECT ON ENDPOINT::$(ConvertTo-damSqlName $v.Endpoint) TO $(ConvertTo-damSqlName $v.Svc);`r`n"
		$a = $g + $a; $b = $g + $b
	}
	$scripts = [ordered]@{ "$($v.SrcInstance) (side A, global primary)" = $a; "$($v.TgtInstance) (side B, forwarder)" = $b }
	Show-damScript -Box $u.SetupScript -Scripts $scripts -Header "Distributed AG $($v.Dag) - preview, the action runs New-sqmDistributedAvailabilityGroup"
}

function Invoke-damPrerequisite
{
	$v = Get-damSetupInput
	if (-not $v) { return }
	$p = @{
		SourceInstance = $v.SrcInstance; SourceAgName = $v.SrcAg; TargetInstance = $v.TgtInstance; TargetAgName = $v.TgtAg
		DistributedAgName = $v.Dag; SourceFqdn = $v.FqdnA; TargetFqdn = $v.FqdnB; EndpointPort = [int]$v.Port; SourceEndpointPort = [int]$v.Port; TargetEndpointPort = [int]$v.PortB; SeedingMode = $v.Seeding
	}
	if ($v.Backup) { $p['BackupPath'] = $v.Backup }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	Invoke-damAction -Name 'Check prerequisites' -Exclusive -Code 'param($p) Test-sqmDistributedAgMigrationPrerequisite @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		$uu = $script:damUi
		if ($res.Failed) { Complete-damResult $res 'Prerequisite check' -NoRefresh | Out-Null; return }
		$o = $res.Output | Select-Object -Last 1
		$rows = @($o.Checks | ForEach-Object { , @($_.Status, $_.CategoryEn, $_.NameEn, $_.Severity, $_.MessageEn, $_.RemedyEn) })
		Set-damGridRows $uu.GridPrereq $rows {
			param ($r)
			switch ($r[0]) { 'Pass' { $script:damColors.Ok } 'Warn' { $script:damColors.Warning } 'Fail' { $script:damColors.Critical } default { $null } }
		}
		foreach ($ck in @($o.Checks | Where-Object { $_.Status -ne 'Pass' }))
		{
			$tag = if ($ck.Status -eq 'Fail') { 'BLOCKER' } else { 'WARNING' }
			Write-damLog "$tag $($ck.NameEn): $($ck.MessageEn)" $(if ($ck.Status -eq 'Fail') { 'Error' } else { 'Warning' })
			if ($ck.RemedyEn) { Write-damLog "    Fix: $($ck.RemedyEn)" 'Info' }
		}
		$msg = "Prerequisites: $($o.Passed) passed, $(@($o.Warnings).Count) warnings, $(@($o.Blockers).Count) blockers."
		Write-damLog $msg $(if ($o.CanProceed) { 'Ok' } else { 'Error' })
	} | Out-Null
}

function Invoke-damRepairEndpoint
{
	$u = $script:damUi
	$v = Get-damSetupInput
	if (-not $v) { return }
	$existing = @($u.Status.A.DistributedAgs | Where-Object { $_.DagName -eq $v.Dag }).Count -gt 0
	$text = "Repair the endpoint connection between [$($v.SrcInstance)] / AG $($v.SrcAg) and [$($v.TgtInstance)] / AG $($v.TgtAg):`r`n`r`n" +
	"  - Login and GRANT CONNECT on the endpoint of every replica for the service accounts of all replicas of the other side (missing ones only)`r`n" +
	"  - GRANT CREATE ANY DATABASE on every replica of the target AG (automatic seeding)`r`n" +
	"$(if ($existing) { "  - LISTENER_URL ports of Distributed AG [$($v.Dag)] set to the actual endpoint port of each side`r`n" } else { "  - Distributed AG [$($v.Dag)] does not exist yet: LISTENER_URL is not touched`r`n" })" +
	"$(if ($u.DryRun.Checked) { "`r`nDRY RUN: nothing is changed." })"
	if (-not (Confirm-damAction -Title 'Repair endpoint access' -Text $text -OkText 'Repair')) { return }
	$p = @{ SourceInstance = $v.SrcInstance; SourceAgName = $v.SrcAg; TargetInstance = $v.TgtInstance; TargetAgName = $v.TgtAg; EnableException = $true }
	if ($existing) { $p['DistributedAgName'] = $v.Dag }
	if ($v.Svc) { $p['AdditionalAccount'] = @($v.Svc) }
	if ($v.Seeding -eq 'Manual') { $p['SkipCreateAnyDatabase'] = $true }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	$p += Get-damWhatIfSplat
	Invoke-damAction -Name 'Repair endpoint access' -Exclusive -Code 'param($p) Repair-sqmDagEndpointAccess @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		if (-not $res.Failed)
		{
			$o = $res.Output | Select-Object -Last 1
			foreach ($st in @($o.Steps | Where-Object { $_.Status -ne 'Present' }))
			{
				Write-damLog "$($st.Status)  $($st.Action)  $($st.Node)  $($st.Account)  $($st.Detail)" $(if ($st.Status -eq 'FAILED') { 'Warning' } else { 'Info' })
			}
			Write-damLog "Repair: status $($o.Status), source port $($o.SourcePort), target port $($o.TargetPort), $($o.Failed) failed step(s)." $(if ($o.Failed -gt 0) { 'Warning' } else { 'Ok' })
		}
		[void](Complete-damResult $res 'Repairing the endpoint access')
	} | Out-Null
}

function Invoke-damCreateDag
{
	$u = $script:damUi
	$v = Get-damSetupInput
	if (-not $v) { return }
	$text = "Create Distributed AG [$($v.Dag)]:`r`n`r`n" +
	"  Source (global primary): $($v.SrcInstance) / AG $($v.SrcAg)  ->  TCP://$($v.FqdnA):$($v.Port)`r`n" +
	"  Target (forwarder):       $($v.TgtInstance) / AG $($v.TgtAg)  ->  TCP://$($v.FqdnB):$($v.PortB)`r`n" +
	"  Seeding: $($v.Seeding), mode ASYNCHRONOUS_COMMIT`r`n`r`n" +
	"With automatic seeding, all databases of the source AG start to transfer over the network right away. " +
	"Consider database size and network load.$(if ($u.DryRun.Checked) { "`r`n`r`nDRY RUN: nothing is changed." })"
	if (-not (Confirm-damAction -Title 'Create Distributed AG' -Text $text -OkText 'Create')) { return }
	$p = @{
		PrimaryInstance = $v.SrcInstance; PrimaryAgName = $v.SrcAg; SecondaryInstance = $v.TgtInstance; SecondaryAgName = $v.TgtAg
		PrimaryFqdn = $v.FqdnA; SecondaryFqdn = $v.FqdnB; DistributedAgName = $v.Dag; PrimaryEndpointPort = [int]$v.Port; SecondaryEndpointPort = [int]$v.PortB
		SeedingMode = $v.Seeding; EndpointName = $v.Endpoint; EnableException = $true
	}
	if ($v.Svc) { $p['ServiceAccount'] = $v.Svc }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	$p += Get-damWhatIfSplat
	$u.PendingDagSelect = $v.Dag
	Invoke-damAction -Name "Create Distributed AG $($v.Dag)" -Exclusive -Code 'param($p) New-sqmDistributedAvailabilityGroup @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		[void](Complete-damResult $res 'Creating the Distributed AG')
	} | Out-Null
}

# =============================================================================================
# Datenbanken
# =============================================================================================

function New-damDatabaseTab
{
	$u = $script:damUi
	$page = New-damTabPage 'Databases'
	$sp = New-damTwoPane $page 480
	$p = $sp.Panel1
	$y = 6
	$y = Add-damHint $p -Text 'Adds databases to the Distributed AG (Add-sqmDatabaseToDistributedAg). A database that is not yet in the AG of the global primary is added there first. With automatic seeding SQL Server transfers the database itself, with manual seeding by backup and restore through the backup path.' -X 8 -Y $y -W 450 -H 72
	$p.Controls.Add((New-damLabel -Text 'Databases (global primary)' -X 8 -Y $y -W 300)); $y += 22
	$u.DbList = New-Object System.Windows.Forms.CheckedListBox
	$u.DbList.Location = New-Object System.Drawing.Point(8, $y); $u.DbList.Size = New-Object System.Drawing.Size(450, 200); $u.DbList.CheckOnClick = $true
	$p.Controls.Add($u.DbList); $y += 208
	$p.Controls.Add((New-damLabel -Text 'Seeding' -X 8 -Y $y -W 150)); $u.DbSeeding = New-damCombo -X 170 -Y $y -W 140 -Items @('Automatic', 'Manual'); $p.Controls.Add($u.DbSeeding); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Backup path (manual)' -X 8 -Y $y -W 160)); $u.DbBackup = New-damTextBox -X 170 -Y $y -W 288; $p.Controls.Add($u.DbBackup); $y += 34
	$u.BtnAddDb = Add-damActionButton (New-damButton -Text 'Add selected' -X 8 -Y $y -W 190 -Primary)
	$p.Controls.Add($u.BtnAddDb); $y += 44
	$y = Add-damHint $p -Text 'Data movement: select databases in the table on the right. On the forwarder, suspend stops only the flow into the new cluster; on the global primary it stops the flow to all secondaries. While suspended, the log grows on the primary.' -X 8 -Y $y -W 450 -H 58
	$btnSusF = Add-damActionButton (New-damButton -Text 'Suspend (forwarder)' -X 8 -Y $y -W 220)
	$btnResF = Add-damActionButton (New-damButton -Text 'Resume (forwarder)' -X 238 -Y $y -W 220 -Primary); $y += 34
	$btnSusP = Add-damActionButton (New-damButton -Text 'Suspend (global primary)' -X 8 -Y $y -W 220 -Danger)
	$btnResP = Add-damActionButton (New-damButton -Text 'Resume (global primary)' -X 238 -Y $y -W 220)
	foreach ($b in $btnSusF, $btnResF, $btnSusP, $btnResP) { $p.Controls.Add($b) }
	$btnSusF.Tag = @{ Where = 'F'; Action = 'Suspend'; Style = 'none' }; $btnResF.Tag = @{ Where = 'F'; Action = 'Resume'; Style = 'primary' }
	$btnSusP.Tag = @{ Where = 'P'; Action = 'Suspend'; Style = 'danger' }; $btnResP.Tag = @{ Where = 'P'; Action = 'Resume'; Style = 'none' }

	$u.GridDagDbs = New-damGrid @('Database', 'Primary -> forwarder', 'Suspended (P)', 'Forwarder local', 'Suspended (F)', 'Redo queue KB', 'Lag s')
	$wrap = New-Object System.Windows.Forms.TableLayoutPanel
	$wrap.Dock = 'Fill'; $wrap.ColumnCount = 1; $wrap.RowCount = 2
	[void]$wrap.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
	New-damSection $wrap 'Databases of the Distributed AG' $u.GridDagDbs 0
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
			$suffix = if ($d.AgName) { "in $($d.AgName)" } else { "not in an AG yet, $($d.RecoveryModel)" }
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
			$rows += , @($n, $(if ($pr) { $pr.SyncState } else { '' }), $(if ($pl -and $pl.Suspended) { 'yes' } else { '' }),
				$(if ($fl) { $fl.SyncState } else { '' }), $(if ($fl -and $fl.Suspended) { "yes ($($fl.SuspendReason))" } else { '' }),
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
	if ($dbs.Count -eq 0) { Show-damMessage 'Check at least one database.' -Kind Warning; return }
	if (-not $ctx.PrimaryInstance -or -not $ctx.ForwarderInstance -or -not $ctx.ForwarderAg) { Show-damMessage 'The global primary and the forwarder must both be connected.' -Kind Warning; return }
	$seed = [string]$u.DbSeeding.SelectedItem
	$bak = $u.DbBackup.Text.Trim()
	if ($seed -eq 'Manual') { $err = Test-damName -Kind Path -Value $bak; if ($err) { Show-damMessage "Backup path: $err" -Kind Warning; return } }
	$text = "Add databases to the Distributed AG [$($ctx.Dag)]:`r`n`r`n  $($dbs -join ', ')`r`n`r`n" +
	"Global primary: $($ctx.PrimaryInstance) (AG $($ctx.PrimaryAg))`r`nForwarder: $($ctx.ForwarderInstance) (AG $($ctx.ForwarderAg))`r`nSeeding: $seed$(if ($seed -eq 'Manual') { " via $bak" })" +
	"$(if ($u.DryRun.Checked) { "`r`n`r`nDRY RUN: nothing is changed." })"
	if (-not (Confirm-damAction -Title 'Add databases' -Text $text -OkText 'Add')) { return }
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
    Write-Information -MessageData ([PSCustomObject]@{ Step = "Database $d"; Status = 'START' }) -Tags 'sqmStep'
    $p = $Base.Clone(); $p['DatabaseName'] = $d
    $r = Add-sqmDatabaseToDistributedAg @p
    if ($r.Status -eq 'FAILED') { $r; return }
    $r
}
'@
	Invoke-damAction -Name "Add databases ($($dbs.Count))" -Exclusive -Code $code -Arguments @{ Base = $base; Dbs = $dbs } -OnDone {
		param ($res)
		[void](Complete-damResult $res 'Adding the databases')
	} | Out-Null
}

function Invoke-damDataMovement
{
	param ([string]$Where, [string]$Action)
	$u = $script:damUi
	$ctx = $u.Ctx
	$inst = if ($Where -eq 'P') { $ctx.PrimaryInstance } else { $ctx.ForwarderInstance }
	$role = if ($Where -eq 'P') { 'global primary' } else { 'forwarder' }
	if (-not $inst) { Show-damMessage "The $role is not connected." -Kind Warning; return }
	$dbs = @($u.GridDagDbs.SelectedRows | ForEach-Object { [string]$_.Cells[0].Value } | Where-Object { $_ })
	if ($dbs.Count -eq 0) { Show-damMessage 'Select at least one database in the table on the right.' -Kind Warning; return }
	$verb = if ($Action -eq 'Suspend') { 'suspend' } else { 'resume' }
	$text = "Data movement: $verb on $inst ($role):`r`n`r`n  $($dbs -join ', ')$(if ($Action -eq 'Suspend' -and $Where -eq 'P') { "`r`n`r`nWARNING: On the global primary this affects ALL secondaries, including the local HA replicas." })$(if ($u.DryRun.Checked) { "`r`n`r`nDRY RUN: nothing is changed." })"
	if (-not (Confirm-damAction -Title "Data movement: $verb" -Text $text -OkText ($verb.Substring(0, 1).ToUpper() + $verb.Substring(1)))) { return }
	$p = @{ SqlInstance = $inst; DatabaseName = $dbs; Action = $Action }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	$p += Get-damWhatIfSplat
	Invoke-damAction -Name "Data movement: $verb ($inst)" -Exclusive -Code 'param($p) Set-sqmDagDataMovement @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		[void](Complete-damResult $res 'Data movement')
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
	$u.FoDirection = New-damLabel -Text 'No Distributed AG selected.' -X 8 -Y $y -W 490 -H 44 -Bold
	$u.FoDirection.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
	$p.Controls.Add($u.FoDirection); $y += 52
	$foHint = (New-damHint -Text ("Planned failover without data loss (Invoke-sqmDistributedFailover):`r`n" +
				"1. Check readiness (synchronizing, not suspended, small queues)`r`n" +
				"2. Both sides to SYNCHRONOUS_COMMIT`r`n" +
				"3. Wait until all databases are SYNCHRONIZED (timeout)`r`n" +
				"4. Wait until the commit LSN is equal on both sides`r`n" +
				"5. Current primary: SET (ROLE = SECONDARY), check the commit LSN again`r`n" +
				"6. Forwarder: FORCE_FAILOVER_ALLOW_DATA_LOSS (no loss, both sides are in sync)`r`n" +
				"If step 2, 3 or 4 fails, the mode goes back to ASYNCHRONOUS_COMMIT and nothing is switched. If the LSN differs in step 5, the old primary is taken back. " +
				"Afterwards both sides stay SYNCHRONOUS_COMMIT, so a rollback is possible at any time. " +
				"Applications write to the new primary only after the listener step.") -X 8 -Y $y -W 490 -H 150)
	$p.Controls.Add($foHint)
	$y += $foHint.Height + 6
	$p.Controls.Add((New-damLabel -Text 'Synchronization timeout (s)' -X 8 -Y $y -W 200))
	$u.FoTimeout = New-Object System.Windows.Forms.NumericUpDown
	$u.FoTimeout.Location = New-Object System.Drawing.Point(214, $y); $u.FoTimeout.Width = 90
	$u.FoTimeout.Minimum = 30; $u.FoTimeout.Maximum = 7200; $u.FoTimeout.Value = 600
	$p.Controls.Add($u.FoTimeout); $y += 32
	$u.FoRollback = New-Object System.Windows.Forms.CheckBox
	$u.FoRollback.Text = 'Rollback mode: skip the readiness check (fail back after a failover)'
	$u.FoRollback.Location = New-Object System.Drawing.Point(8, $y); $u.FoRollback.Size = New-Object System.Drawing.Size(490, 36)
	$p.Controls.Add($u.FoRollback); $y += 44
	$btnCheck = New-damButton -Text 'Refresh readiness' -X 8 -Y $y -W 180
	$u.BtnFailover = Add-damActionButton (New-damButton -Text 'Run failover' -X 196 -Y $y -W 150 -Danger)
	$p.Controls.Add($btnCheck); $p.Controls.Add($u.BtnFailover); $y += 44
	$asyncHint = New-damHint -Text 'Once the migration is complete (no rollback planned), set both sides back to ASYNCHRONOUS_COMMIT, so the new primary does not wait for the other side:' -X 8 -Y $y -W 490 -H 44
	$p.Controls.Add($asyncHint)
	$y += $asyncHint.Height + 4
	$u.BtnAsync = Add-damActionButton (New-damButton -Text 'Both sides ASYNCHRONOUS_COMMIT' -X 8 -Y $y -W 250)
	$p.Controls.Add($u.BtnAsync)

	$u.GridReady = New-damGrid @('Result', 'Check')
	$u.GridReady.Columns[0].FillWeight = 18
	$wrap = New-Object System.Windows.Forms.TableLayoutPanel
	$wrap.Dock = 'Fill'; $wrap.ColumnCount = 1; $wrap.RowCount = 2
	[void]$wrap.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
	New-damSection $wrap 'Failover readiness (last refresh)' $u.GridReady 0
	$sp.Panel2.Controls.Add($wrap)

	$btnCheck.Add_Click({ Invoke-damRefresh })
	$u.BtnFailover.Add_Click({ Invoke-damFailover })
	$u.BtnAsync.Add_Click({ Invoke-damSetMode -AvailabilityMode AsynchronousCommit -Label 'Both sides ASYNCHRONOUS_COMMIT' })
}

function Update-damFailoverTab
{
	$u = $script:damUi
	$ctx = $u.Ctx
	if ($ctx -and $ctx.HasDag -and $ctx.PrimaryInstance)
	{
		$fwd = if ($ctx.ForwarderInstance) { "$($ctx.ForwarderInstance) ($($ctx.ForwarderAg))" } else { "side not connected ($($ctx.ForwarderAg))" }
		$u.FoDirection.Text = "From: $($ctx.PrimaryInstance) ($($ctx.PrimaryAg))`r`nTo:   $fwd"
	}
	else { $u.FoDirection.Text = 'No Distributed AG selected, or the global primary is not connected.' }
	$items = Get-damReadiness -Ctx $ctx
	$rows = @($items | ForEach-Object { , @($(if ($_.Ok) { 'OK' } else { 'NO' }), $_.Text) })
	Set-damGridRows $u.GridReady $rows { param ($r) if ($r[0] -eq 'OK') { $script:damColors.Ok } else { $script:damColors.Critical } }
	$u.Ready = (@($items | Where-Object { -not $_.Ok }).Count -eq 0)
}

function Invoke-damFailover
{
	$u = $script:damUi
	$ctx = $u.Ctx
	if (-not $ctx.PrimaryInstance -or -not $ctx.ForwarderInstance) { Show-damMessage 'The global primary and the forwarder must both be connected.' -Kind Warning; return }
	$rollback = $u.FoRollback.Checked
	if (-not $u.Ready -and -not $rollback)
	{
		Show-damMessage "The readiness check did not pass (see the table on the right). The failover is not started.`r`n`r`nOnly to fail back: check rollback mode." -Kind Warning
		return
	}
	$text = "$(if ($rollback) { 'ROLLBACK' } else { 'FAILOVER' }) of the Distributed AG [$($ctx.Dag)]`r`n`r`n" +
	"  Current global primary: $($ctx.PrimaryInstance) (AG $($ctx.PrimaryAg))`r`n" +
	"  New global primary:     $($ctx.ForwarderInstance) (AG $($ctx.ForwarderAg))`r`n`r`n" +
	"During the switch the databases are briefly not writable. Open transactions on the current primary are rolled back. " +
	"Stop the applications first or make sure a maintenance window is in place.$(if ($rollback) { "`r`n`r`nRollback mode: the readiness check is skipped, but the function still waits for synchronization." })" +
	"$(if ($u.DryRun.Checked) { "`r`n`r`nDRY RUN: nothing is changed." })"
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
	param ([string]$AvailabilityMode, [string]$SeedingMode, [string]$Label = 'Change mode', [switch]$ScriptOnly, $ScriptBox)
	$u = $script:damUi
	$ctx = $u.Ctx
	if (-not $ctx -or -not $ctx.HasDag) { Show-damMessage 'No Distributed AG selected.' -Kind Warning; return }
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
		Invoke-damAction -Name 'Generate T-SQL' -Quiet -Code 'param($p) Set-sqmDistributedAvailabilityGroup @p' -Arguments @{ p = $p } -OnDone {
			param ($res)
			$o = $res.Output | Select-Object -Last 1
			if ($res.Failed -or -not $o -or $o.Status -eq 'FAILED') { Show-damMessage "Could not generate T-SQL: $($res.Error)$(if ($o) { $o.Error })" -Kind Error; return }
			Show-damScript -Box $script:damUi.MaintScript -Scripts $o.Scripts -Header 'Change mode (Set-sqmDistributedAvailabilityGroup)'
		} | Out-Null
		return
	}
	$what = @()
	if ($AvailabilityMode) { $what += "Availability: $AvailabilityMode" }
	if ($SeedingMode) { $what += "Seeding: $SeedingMode" }
	$text = "Change Distributed AG [$($ctx.Dag)]:`r`n`r`n  $($what -join "`r`n  ")`r`n`r`nRuns on: $inst$(if ($partner) { " and $partner" } else { "`r`n`r`nWARNING: The other side is not connected and is NOT changed. Microsoft requires the change on both sides." })" +
	"$(if ($u.DryRun.Checked) { "`r`n`r`nDRY RUN: nothing is changed." })"
	if (-not (Confirm-damAction -Title $Label -Text $text -OkText 'Change')) { return }
	$p += Get-damWhatIfSplat
	Invoke-damAction -Name $Label -Exclusive -Code 'param($p) Set-sqmDistributedAvailabilityGroup @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		[void](Complete-damResult $res 'Mode change')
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
	$y = Add-damHint $p -Text 'So that applications point to the new cluster without a configuration change, the listener name moves along. The direction is prefilled from the member AGs of the Distributed AG.' -X 8 -Y $y -W 490 -H 44
	$p.Controls.Add((New-damLabel -Text 'From AG (has the listener)' -X 8 -Y $y -W 170)); $u.LsnFrom = New-damCombo -X 186 -Y $y -W 240; $p.Controls.Add($u.LsnFrom)
	$btnLsnSwap = New-damButton -Text 'Swap' -X 432 -Y ($y - 2) -W 70 -H 26; $p.Controls.Add($btnLsnSwap); $y += 30
	$p.Controls.Add((New-damLabel -Text 'To AG' -X 8 -Y $y -W 170)); $u.LsnTo = New-damCombo -X 186 -Y $y -W 240; $p.Controls.Add($u.LsnTo); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Listener name' -X 8 -Y $y -W 170)); $u.LsnName = New-damCombo -X 186 -Y $y -W 240 -Editable; $p.Controls.Add($u.LsnName); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Port' -X 8 -Y $y -W 170)); $u.LsnPort = New-damTextBox -X 186 -Y $y -W 80 -Text '1433'; $p.Controls.Add($u.LsnPort); $y += 40

	$p.Controls.Add((New-damLabel -Text 'Option 1: with the cluster/AD team (listener resource is recreated)' -X 8 -Y $y -W 490 -Bold)); $y += 24
	$y = Add-damHint $p -Text 'a) Document the listener configuration and remove it from the source AG (databases stay ONLINE). Then the cluster team deletes the old resource and creates it in the new cluster with the same DNS name.' -X 8 -Y $y -W 490 -H 44
	$u.BtnLsnPrep = Add-damActionButton (New-damButton -Text 'a) Save and remove' -X 8 -Y $y -W 220 -Danger); $p.Controls.Add($u.BtnLsnPrep); $y += 36
	$y = Add-damHint $p -Text 'b) When the cluster team is done: register the listener on the target AG and check that all databases are ONLINE.' -X 8 -Y $y -W 490 -H 32
	$u.BtnLsnComplete = Add-damActionButton (New-damButton -Text 'b) Register on target AG' -X 8 -Y $y -W 220 -Primary); $p.Controls.Add($u.BtnLsnComplete); $y += 46

	$p.Controls.Add((New-damLabel -Text 'Option 2: move directly (same IP, network reachable)' -X 8 -Y $y -W 490 -Bold)); $y += 24
	$y = Add-damHint $p -Text 'Removes the listener from the source AG and creates it on the target AG with the same IP, port and mask (Move-sqmAlwaysOnListener). Check the DNS record afterwards.' -X 8 -Y $y -W 490 -H 32
	$u.BtnLsnMove = Add-damActionButton (New-damButton -Text 'Move listener' -X 8 -Y $y -W 220 -Danger); $p.Controls.Add($u.BtnLsnMove)

	$u.GridListeners = New-damGrid @('Side', 'AG', 'Role', 'Listener', 'Port', 'IP addresses')
	$wrap = New-Object System.Windows.Forms.TableLayoutPanel
	$wrap.Dock = 'Fill'; $wrap.ColumnCount = 1; $wrap.RowCount = 2
	[void]$wrap.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
	New-damSection $wrap 'AGs and listeners of both sides' $u.GridListeners 0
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
			if (@($ag.Listeners).Count -eq 0) { $rows += , @($side, $ag.AgName, $ag.Role, '(no listener)', '', '') }
			foreach ($l in $ag.Listeners) { $rows += , @($side, $ag.AgName, $ag.Role, $l.Name, $l.Port, $l.IpAddresses) }
		}
	}
	Set-damGridRows $u.GridListeners $rows { param ($r) if ($r[3] -eq '(no listener)') { $script:damColors.Subtle } else { $null } }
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
	if ($Mode -in 'Prep', 'Move' -and -not $from) { Show-damMessage 'Select the source AG.' -Kind Warning; return }
	if ($Mode -in 'Complete', 'Move' -and -not $to) { Show-damMessage 'Select the target AG.' -Kind Warning; return }
	if ($Mode -eq 'Move' -and $from.Side -eq $to.Side -and $from.Ag -eq $to.Ag) { Show-damMessage 'Source and target AG are the same.' -Kind Warning; return }
	$err = Test-damName -Kind Listener -Value $name
	if ($err) { Show-damMessage "Listener name: $err" -Kind Warning; return }
	if ($Mode -eq 'Complete') { $err = Test-damName -Kind Port -Value $port; if ($err) { Show-damMessage "Port: $err" -Kind Warning; return } }
	$cred = Get-damCredential
	$dry = if ($u.DryRun.Checked) { "`r`n`r`nDRY RUN: nothing is changed." } else { '' }
	switch ($Mode)
	{
		'Prep'
		{
			$text = "Remove listener [$name] from AG [$($from.Ag)] on $($from.Instance) and document its configuration.`r`n`r`nFrom now on applications can NOT reach the databases through the listener name until step b) is done. The databases stay ONLINE.$dry"
			$p = @{ SqlInstance = $from.Instance; AvailabilityGroupName = $from.Ag; ListenerName = $name; EnableException = $true }
			$code = 'param($p) Invoke-sqmListenerMigrationPrep @p'; $label = 'Save and remove listener'; $confirmName = $name
		}
		'Complete'
		{
			$text = "Register listener [$name] (port $port) on AG [$($to.Ag)] on $($to.Instance).`r`n`r`nPrerequisite: the cluster team has created the listener resource in the target cluster with this DNS name.$dry"
			$p = @{ SqlInstance = $to.Instance; AvailabilityGroupName = $to.Ag; ListenerName = $name; ListenerPort = [int]$port; EnableException = $true }
			$code = 'param($p) Complete-sqmListenerMigration @p'; $label = 'Register listener'; $confirmName = $null
		}
		'Move'
		{
			$text = "Move listener [$name] from [$($from.Ag)] ($($from.Instance)) to [$($to.Ag)] ($($to.Instance)).`r`n`r`nThe listener is removed first and then created again; in between, connections through the listener are not possible. Check DNS afterwards.$dry"
			$p = @{ SqlInstance = $from.Instance; SourceAgName = $from.Ag; TargetAgName = $to.Ag; TargetInstance = $to.Instance; ListenerName = $name; EnableException = $true }
			$code = 'param($p) Move-sqmAlwaysOnListener @p'; $label = 'Move listener'; $confirmName = $name
		}
	}
	if (-not (Confirm-damAction -Title $label -Text $text -TypeToConfirm $confirmName -OkText 'Run')) { return }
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
	$page = New-damTabPage 'Maintenance'
	$sp = New-damTwoPane $page 480
	$p = $sp.Panel1
	$y = 6
	$p.Controls.Add((New-damLabel -Text 'Availability and seeding mode' -X 8 -Y $y -W 450 -Bold)); $y += 26
	$y = Add-damHint $p -Text 'Set on both sides for both member AGs (Set-sqmDistributedAvailabilityGroup). Use SYNCHRONOUS_COMMIT only for the failover or over short distances, otherwise it slows down the primary.' -X 8 -Y $y -W 450 -H 44
	$p.Controls.Add((New-damLabel -Text 'Availability' -X 8 -Y $y -W 120)); $u.MaintAvail = New-damCombo -X 140 -Y $y -W 200 -Items @('(unchanged)', 'AsynchronousCommit', 'SynchronousCommit'); $p.Controls.Add($u.MaintAvail); $y += 30
	$p.Controls.Add((New-damLabel -Text 'Seeding' -X 8 -Y $y -W 120)); $u.MaintSeed = New-damCombo -X 140 -Y $y -W 200 -Items @('(unchanged)', 'Automatic', 'Manual'); $p.Controls.Add($u.MaintSeed); $y += 36
	$btnModeScript = New-damButton -Text 'Show T-SQL' -X 8 -Y $y -W 140
	$u.BtnModeApply = Add-damActionButton (New-damButton -Text 'Apply' -X 156 -Y $y -W 140 -Primary)
	$p.Controls.Add($btnModeScript); $p.Controls.Add($u.BtnModeApply); $y += 54

	$p.Controls.Add((New-damLabel -Text 'Remove Distributed AG' -X 8 -Y $y -W 450 -Bold)); $y += 26
	$y = Add-damHint $p -Text ("DROP AVAILABILITY GROUP on both sides (global primary first, then forwarder). The member AGs remain. " +
				"On the forwarder the databases then stay RESTORING/NOT SYNCHRONIZING in its AG and need a deliberate next step. " +
				"Typically after a completed migration, when the old cluster is decommissioned.") -X 8 -Y $y -W 450 -H 74
	$btnDropScript = New-damButton -Text 'Show T-SQL' -X 8 -Y $y -W 140
	$u.BtnRemove = Add-damActionButton (New-damButton -Text 'Remove Distributed AG' -X 156 -Y $y -W 190 -Danger)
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
	if (-not $avail -and -not $seed) { Show-damMessage 'Select availability and/or seeding.' -Kind Warning; return }
	Invoke-damSetMode -AvailabilityMode $avail -SeedingMode $seed -Label 'Change Distributed AG' -ScriptOnly:$ScriptOnly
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
	if (-not $ctx -or -not $ctx.HasDag) { Show-damMessage 'No Distributed AG selected.' -Kind Warning; return }
	$targets = @(Get-damRemoveTargets)
	if ($targets.Count -eq 0) { Show-damMessage 'The Distributed AG does not exist on any connected side.' -Kind Warning; return }
	$p = @{ SqlInstance = $targets; DistributedAgName = $ctx.Dag }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	if ($ScriptOnly)
	{
		$p['ScriptOnly'] = $true
		Invoke-damAction -Name 'Generate T-SQL' -Quiet -Code 'param($p) Remove-sqmDistributedAvailabilityGroup @p' -Arguments @{ p = $p } -OnDone {
			param ($res)
			$o = $res.Output | Select-Object -Last 1
			if ($res.Failed -or -not $o) { Show-damMessage "Could not generate T-SQL: $($res.Error)" -Kind Error; return }
			Show-damScript -Box $script:damUi.MaintScript -Scripts $o.Scripts -Header 'Remove Distributed AG (Remove-sqmDistributedAvailabilityGroup)'
		} | Out-Null
		return
	}
	$missing = if ($targets.Count -lt 2) { "`r`n`r`nWARNING: Present or connected only on $($targets -join ', '). The other side must be cleaned up separately." } else { '' }
	$text = "REMOVE Distributed AG [$($ctx.Dag)] on: $($targets -join ', ')`r`n`r`nReplication between the clusters stops immediately. The member AGs remain." +
	"$missing$(if ($u.DryRun.Checked) { "`r`n`r`nDRY RUN: nothing is changed." })"
	if (-not (Confirm-damAction -Title 'Remove Distributed AG' -Text $text -TypeToConfirm $ctx.Dag -OkText 'Remove')) { return }
	$p['EnableException'] = $true
	$p += Get-damWhatIfSplat
	Invoke-damAction -Name "Remove Distributed AG $($ctx.Dag)" -Exclusive -Code 'param($p) Remove-sqmDistributedAvailabilityGroup @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		[void](Complete-damResult $res 'Removing the Distributed AG')
	} | Out-Null
}

# =============================================================================================
# Berichte
# =============================================================================================

function New-damReportTab
{
	$u = $script:damUi
	$page = New-damTabPage 'Reports'
	$sp = New-damTwoPane $page 330
	$p = $sp.Panel1
	$y = 6
	$y = Add-damHint $p -Text 'Reports from sqmSQLTool. They are saved in the sqmSQLTool output folder (Set-sqmConfig -OutputPath).' -X 8 -Y $y -W 300 -H 44
	$btnHealth = Add-damActionButton (New-damButton -Text 'Health report of both sides (HTML)' -X 8 -Y $y -W 300); $y += 36
	$btnHistory = Add-damActionButton (New-damButton -Text 'Failover history (30 days)' -X 8 -Y $y -W 300); $y += 36
	$btnJson = New-damButton -Text 'Save status as JSON' -X 8 -Y $y -W 300; $y += 36
	$btnOut = New-damButton -Text 'Open output folder' -X 8 -Y $y -W 300; $y += 36
	foreach ($b in $btnHealth, $btnHistory, $btnJson, $btnOut) { $p.Controls.Add($b) }
	$u.ReportText = New-damScriptBox
	$wrap = New-Object System.Windows.Forms.TableLayoutPanel
	$wrap.Dock = 'Fill'; $wrap.ColumnCount = 1; $wrap.RowCount = 2
	[void]$wrap.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 24)))
	[void]$wrap.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent', 100)))
	New-damSection $wrap 'Result' $u.ReportText 0
	$sp.Panel2.Controls.Add($wrap)

	$btnHealth.Add_Click({ Invoke-damHealthReport })
	$btnHistory.Add_Click({ Invoke-damFailoverHistory })
	$btnJson.Add_Click({ Save-damStatusJson })
	$btnOut.Add_Click({
			Invoke-damAction -Name 'Output folder' -Quiet -Code '& (Get-Module sqmSQLTool) { Get-sqmDefaultOutputPath }' -OnDone {
				param ($res)
				$dir = [string]($res.Output | Select-Object -Last 1)
				if ($dir -and (Test-Path -LiteralPath $dir)) { Start-Process explorer.exe -ArgumentList "`"$dir`"" }
				else { Show-damMessage "Output folder not found: $dir" -Kind Warning }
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
	if ($inst.Count -eq 0) { Show-damMessage 'Connect first.' -Kind Warning; return }
	$p = @{ SqlInstance = $inst; ContinueOnError = $true; NoOpen = $true }
	$cred = Get-damCredential
	if ($cred) { $p['SqlCredential'] = $cred }
	Invoke-damAction -Name 'Health report' -Exclusive -Code 'param($p) Get-sqmDistributedAgHealth @p' -Arguments @{ p = $p } -OnDone {
		param ($res)
		$uu = $script:damUi
		if ($res.Failed) { [void](Complete-damResult $res 'Health report' -NoRefresh); return }
		$sb = New-Object System.Text.StringBuilder
		foreach ($r in @($res.Output | Where-Object { $_ -and $_.PSObject.Properties['SqlInstance'] }))
		{
			[void]$sb.AppendLine("$($r.SqlInstance): $($r.Status)  DAGs $($r.DistributedAgCount), replicas $($r.ReplicaCount), databases $($r.DatabaseCount)")
			if ($r.HtmlFile) { [void]$sb.AppendLine("   HTML: $($r.HtmlFile)"); if (-not $uu.NoDialogs -and (Test-Path -LiteralPath $r.HtmlFile)) { Start-Process $r.HtmlFile } }
			if ($r.TxtFile) { [void]$sb.AppendLine("   TXT:  $($r.TxtFile)") }
			if ($r.PSObject.Properties['Error'] -and $r.Error) { [void]$sb.AppendLine("   Error: $($r.Error)") }
		}
		$uu.ReportText.Text = $sb.ToString()
		Write-damLog 'Health report created.' 'Ok'
	} | Out-Null
}

function Invoke-damFailoverHistory
{
	$inst = Get-damConnectedInstances
	if ($inst.Count -eq 0) { Show-damMessage 'Connect first.' -Kind Warning; return }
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
	Invoke-damAction -Name 'Failover history' -Exclusive -Code $code -Arguments @{ Instances = $inst; Cred = $cred; Ag = $null } -OnDone {
		param ($res)
		$uu = $script:damUi
		if ($res.Failed) { [void](Complete-damResult $res 'Failover history' -NoRefresh); return }
		$rows = @($res.Output | Where-Object { $_ })
		$uu.ReportText.Text = if ($rows.Count -gt 0) { ($rows | Format-Table -AutoSize | Out-String -Width 220) } else { 'No failover events found (or the error log is not readable, see the log).' }
		Write-damLog "Failover history: $($rows.Count) entries." 'Ok'
	} | Out-Null
}

function Save-damStatusJson
{
	$u = $script:damUi
	if (-not $u.Status.A -and -not $u.Status.B) { Show-damMessage 'Connect first.' -Kind Warning; return }
	$dlg = New-Object System.Windows.Forms.SaveFileDialog
	$dlg.Filter = 'JSON (*.json)|*.json'; $dlg.FileName = "DAG-Status-$(Get-Date -Format 'yyyyMMdd-HHmm').json"
	if ($dlg.ShowDialog($u.Form) -ne 'OK') { return }
	$o = [PSCustomObject]@{ CreatedAt = (Get-Date).ToString('s'); SideA = $u.Status.A; SideB = $u.Status.B }
	[System.IO.File]::WriteAllText($dlg.FileName, ($o | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
	Write-damLog "Status saved: $($dlg.FileName)" 'Ok'
	$u.ReportText.Text = "Status saved: $($dlg.FileName)"
}
