<#
	Bausteine der GUI: Steuerelement-Fabriken, Protokoll, Bestaetigungsdialog, Job-Steuerung.
	Alle Handler lesen den Zustand aus $script:damUi (Modulbereich), nie aus lokalen Variablen,
	damit Show-sqmDagManager -PassThru auch programmgesteuert getestet werden kann.
#>

function New-damLabel
{
	param ([string]$Text, [int]$X, [int]$Y, [int]$W = 120, [int]$H = 20, [switch]$Subtle, [switch]$Bold)
	$l = New-Object System.Windows.Forms.Label
	$l.Text = $Text; $l.Location = New-Object System.Drawing.Point($X, $Y); $l.Size = New-Object System.Drawing.Size($W, $H)
	$l.TextAlign = 'MiddleLeft'
	if ($Subtle) { $l.ForeColor = [System.Drawing.Color]::DimGray }
	if ($Bold) { $l.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold) }
	return $l
}

function New-damTextBox
{
	param ([int]$X, [int]$Y, [int]$W = 160, [string]$Text = '', [switch]$Password)
	$t = New-Object System.Windows.Forms.TextBox
	$t.Location = New-Object System.Drawing.Point($X, $Y); $t.Width = $W; $t.Text = $Text
	if ($Password) { $t.UseSystemPasswordChar = $true }
	return $t
}

function New-damCombo
{
	param ([int]$X, [int]$Y, [int]$W = 160, [string[]]$Items = @(), [switch]$Editable)
	$c = New-Object System.Windows.Forms.ComboBox
	$c.Location = New-Object System.Drawing.Point($X, $Y); $c.Width = $W
	$c.DropDownStyle = if ($Editable) { 'DropDown' } else { 'DropDownList' }
	foreach ($i in $Items) { [void]$c.Items.Add($i) }
	if ($c.Items.Count -gt 0 -and -not $Editable) { $c.SelectedIndex = 0 }
	return $c
}

function New-damButton
{
	param ([string]$Text, [int]$X, [int]$Y, [int]$W = 150, [int]$H = 28, [switch]$Danger, [switch]$Primary)
	$b = New-Object System.Windows.Forms.Button
	$b.Text = $Text; $b.Location = New-Object System.Drawing.Point($X, $Y); $b.Size = New-Object System.Drawing.Size($W, $H)
	if ($Danger) { $b.Tag = 'danger' } elseif ($Primary) { $b.Tag = 'primary' }
	return $b
}

function New-damGrid
{
	param ([string[]]$Columns)
	$g = New-Object System.Windows.Forms.DataGridView
	$g.ReadOnly = $true; $g.AllowUserToAddRows = $false; $g.AllowUserToDeleteRows = $false; $g.AllowUserToResizeRows = $false
	$g.RowHeadersVisible = $false; $g.SelectionMode = 'FullRowSelect'; $g.MultiSelect = $true
	$g.AutoSizeColumnsMode = 'Fill'; $g.Dock = 'Fill'
	$g.ColumnHeadersHeightSizeMode = 'DisableResizing'; $g.ColumnHeadersHeight = 26
	$g.ColumnHeadersDefaultCellStyle.WrapMode = 'False'   # einzeilig; zu lange Koepfe enden mit ...
	foreach ($c in $Columns) { [void]$g.Columns.Add(($c -replace '\W', ''), $c) }
	return $g
}

function New-damHint
{
	# mehrzeiliger, gedimmter Erklaertext
	param ([string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H)
	$l = New-Object System.Windows.Forms.Label
	# Hoehe waechst mit dem Text, damit nichts abgeschnitten wird (Aufrufer rechnen mit .Height weiter)
	$need = [System.Windows.Forms.TextRenderer]::MeasureText($Text, (New-Object System.Drawing.Font('Segoe UI', 9)),
		(New-Object System.Drawing.Size(($W - 16), 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak).Height + 10
	if ($need -gt $H) { $H = $need }
	$l.Text = $Text; $l.Location = New-Object System.Drawing.Point($X, $Y); $l.Size = New-Object System.Drawing.Size($W, $H)
	$l.ForeColor = [System.Drawing.Color]::DimGray
	return $l
}

function Add-damHint
{
	# Erklaertext anlegen und die naechste freie Y-Position zurueckgeben (Hoehe richtet sich nach dem Text)
	param ($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H, [int]$Gap = 4)
	$l = New-damHint -Text $Text -X $X -Y $Y -W $W -H $H
	$Parent.Controls.Add($l)
	return ($l.Bottom + $Gap)
}

function Set-damButtonAccent
{
	# nach Set-damTheme: Gefahr-/Haupt-Knoepfe farblich absetzen
	param ($Root)
	foreach ($ctl in @($Root.Controls))
	{
		if ($ctl -is [System.Windows.Forms.Button])
		{
			$style = if ($ctl.Tag -is [hashtable]) { [string]$ctl.Tag.Style } else { [string]$ctl.Tag }
			if ($style -eq 'danger') { $ctl.FlatAppearance.BorderColor = $script:damColors.Critical; $ctl.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(140, 40, 40) }
			elseif ($style -eq 'primary') { $ctl.FlatAppearance.BorderColor = $script:damColors.Accent }
		}
		Set-damButtonAccent $ctl
	}
}

function Write-damLog
{
	<#
	.SYNOPSIS
	    Schreibt eine Zeile ins Protokollfenster und in die Tagesdatei (%APPDATA%\sqmDagManager\logs).
	#>
	param ([string]$Text, [ValidateSet('Info', 'Step', 'Ok', 'Warning', 'Error', 'Head')][string]$Kind = 'Info')
	$line = '{0}  {1}' -f (Get-Date -Format 'HH:mm:ss'), $Text
	try
	{
		$dir = Join-Path $env:APPDATA 'sqmDagManager\logs'
		if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
		[System.IO.File]::AppendAllText((Join-Path $dir ("{0:yyyy-MM-dd}.log" -f (Get-Date))), "$(Get-Date -Format 's') [$Kind] $Text`r`n", (New-Object System.Text.UTF8Encoding($false)))
	}
	catch { Write-Verbose $_.Exception.Message }
	$ui = $script:damUi
	if (-not $ui -or -not $ui.Log) { return }
	$box = $ui.Log
	$c = $script:damColors
	$color = switch ($Kind)
	{
		'Ok' { $c.Ok }
		'Warning' { $c.Warning }
		'Error' { $c.Critical }
		'Step' { $c.Info }
		'Head' { $c.Accent }
		default { $c.Text }
	}
	$box.SelectionStart = $box.TextLength; $box.SelectionLength = 0
	$box.SelectionColor = $color
	$box.AppendText($line + "`r`n")
	$box.SelectionColor = $box.ForeColor
	$box.ScrollToCaret()
}

function Show-damMessage
{
	param ([string]$Text, [string]$Title = 'sqmDagManager', [ValidateSet('Info', 'Warning', 'Error')][string]$Kind = 'Info')
	$icon = switch ($Kind) { 'Warning' { 'Warning' } 'Error' { 'Error' } default { 'Information' } }
	$owner = if ($script:damUi) { $script:damUi.Form } else { $null }
	if ($script:damUi -and $script:damUi.NoDialogs) { Write-damLog "[$Kind] $Text" $(if ($Kind -eq 'Info') { 'Info' } else { $Kind }); return }
	[void][System.Windows.Forms.MessageBox]::Show($owner, $Text, $Title, 'OK', $icon)
}

function Confirm-damAction
{
	<#
	.SYNOPSIS
	    Dunkler Bestaetigungsdialog. Mit -TypeToConfirm muss der Benutzer den Namen abtippen.
	    Liefert $true nur bei ausdruecklicher Bestaetigung.
	#>
	param (
		[Parameter(Mandatory = $true)][string]$Title,
		[Parameter(Mandatory = $true)][string]$Text,
		[string]$TypeToConfirm,
		[string]$OkText = 'Run'
	)
	$ui = $script:damUi
	if ($ui -and $ui.AutoConfirm) { return $true }   # nur fuer automatisierte Tests
	$dlg = New-Object System.Windows.Forms.Form
	$dlg.Text = $Title; $dlg.StartPosition = 'CenterParent'; $dlg.FormBorderStyle = 'FixedDialog'
	$dlg.MinimizeBox = $false; $dlg.MaximizeBox = $false; $dlg.ShowInTaskbar = $false
	$dlg.Font = New-Object System.Drawing.Font('Segoe UI', 9)
	$h = if ($TypeToConfirm) { 330 } else { 270 }
	$dlg.ClientSize = New-Object System.Drawing.Size(560, $h)
	$msg = New-Object System.Windows.Forms.TextBox
	$msg.Multiline = $true; $msg.ReadOnly = $true; $msg.ScrollBars = 'Vertical'; $msg.Text = $Text
	$msg.Location = New-Object System.Drawing.Point(14, 14); $msg.Size = New-Object System.Drawing.Size(532, 190)
	$dlg.Controls.Add($msg)
	$typed = $null
	$y = 216
	if ($TypeToConfirm)
	{
		$dlg.Controls.Add((New-damLabel -Text "Type the name to confirm: $TypeToConfirm" -X 14 -Y $y -W 532))
		$typed = New-damTextBox -X 14 -Y ($y + 24) -W 532
		$dlg.Controls.Add($typed)
		$y += 60
	}
	$ok = New-damButton -Text $OkText -X 330 -Y ($y + 6) -W 104 -Danger
	$ok.DialogResult = 'OK'
	$cancel = New-damButton -Text 'Cancel' -X 442 -Y ($y + 6) -W 104
	$cancel.DialogResult = 'Cancel'
	$dlg.Controls.Add($ok); $dlg.Controls.Add($cancel)
	$dlg.AcceptButton = $ok; $dlg.CancelButton = $cancel
	if ($typed)
	{
		$ok.Enabled = $false
		$typed.Tag = @{ Expect = $TypeToConfirm; Ok = $ok }
		$typed.Add_TextChanged({ $this.Tag.Ok.Enabled = ($this.Text -ceq $this.Tag.Expect) })
	}
	Set-damTheme $dlg
	Set-damButtonAccent $dlg
	$owner = if ($ui) { $ui.Form } else { $null }
	$res = $dlg.ShowDialog($owner)
	$dlg.Dispose()
	return ($res -eq [System.Windows.Forms.DialogResult]::OK)
}

function Show-damScript
{
	# T-SQL-Vorschau im Skriptfenster des aktuellen Reiters
	param ($Box, [System.Collections.IDictionary]$Scripts, [string]$Header)
	$sb = New-Object System.Text.StringBuilder
	if ($Header) { [void]$sb.AppendLine("-- $Header") }
	foreach ($k in $Scripts.Keys)
	{
		[void]$sb.AppendLine("-- ---- on $k ----")
		[void]$sb.AppendLine([string]$Scripts[$k])
		[void]$sb.AppendLine('GO')
		[void]$sb.AppendLine()
	}
	$Box.Text = $sb.ToString()
	Set-damSyntaxColor -Box $Box -Language Sql
}

# ---------------------------------------------------------------------------------------------
# Jobs
# ---------------------------------------------------------------------------------------------

function Get-damCredential
{
	$ui = $script:damUi
	if ($ui.Auth.SelectedIndex -ne 1) { return $null }
	$user = $ui.User.Text.Trim()
	if (-not $user) { return $null }
	$sec = New-Object System.Security.SecureString
	foreach ($ch in $ui.Password.Text.ToCharArray()) { $sec.AppendChar($ch) }
	$sec.MakeReadOnly()
	return New-Object System.Management.Automation.PSCredential($user, $sec)
}

function Invoke-damAction
{
	<#
	.SYNOPSIS
	    Startet eine Aktion im Hintergrund. OnDone erhaelt das Ergebnis von Receive-damJob.
	    -Exclusive: nur eine aendernde Aktion gleichzeitig, Aktionsknoepfe werden gesperrt.
	#>
	param (
		[Parameter(Mandatory = $true)][string]$Name,
		[Parameter(Mandatory = $true)][string]$Code,
		[hashtable]$Arguments = @{},
		[scriptblock]$OnDone,
		[switch]$Exclusive,
		[switch]$Quiet
	)
	$ui = $script:damUi
	if (-not $ui.PoolReady)
	{
		Show-damMessage 'The modules are still loading. Please wait a moment.' -Kind Warning
		return
	}
	if ($Exclusive -and $ui.Busy)
	{
		Show-damMessage "An action is already running ($($ui.BusyName)). Wait until it has finished." -Kind Warning
		return
	}
	$job = Start-damJob -PoolInfo $ui.PoolInfo -Code $Code -Arguments $Arguments -Name $Name
	if (-not $job) { return }
	$job | Add-Member -NotePropertyName OnDone -NotePropertyValue $OnDone
	$job | Add-Member -NotePropertyName Exclusive -NotePropertyValue ([bool]$Exclusive)
	$job | Add-Member -NotePropertyName Quiet -NotePropertyValue ([bool]$Quiet)
	$ui.Jobs.Add($job)
	if ($Exclusive)
	{
		$ui.Busy = $true; $ui.BusyName = $Name
		Set-damBusy $true
		Write-damLog "> $Name" 'Head'
	}
	return $job
}

function Set-damBusy
{
	param ([bool]$On)
	$ui = $script:damUi
	foreach ($b in $ui.ActionButtons) { $b.Enabled = -not $On }
	$ui.Progress.Visible = $On
	$ui.StatusText.Text = if ($On) { "Running: $($ui.BusyName) ..." } else { 'Ready.' }
	if (-not $On) { Update-damActionState }
}

function Invoke-damJobPoll
{
	# vom Formular-Timer aufgerufen: Meldungen abholen, fertige Jobs abschliessen
	$ui = $script:damUi
	if (-not $ui) { return }
	if (-not $ui.PoolReady -and $ui.PoolInfo -and $ui.PoolInfo.OpenHandle.IsCompleted)
	{
		try
		{
			$ui.PoolInfo.Pool.EndOpen($ui.PoolInfo.OpenHandle)
			$ui.PoolReady = $true
			$ui.StatusText.Text = 'Ready.'
			$ui.Progress.Visible = $false
			Write-damLog "Modules loaded (sqmSQLTool: $($ui.PoolInfo.Path))." 'Ok'
			Invoke-damModuleCheck
		}
		catch
		{
			$ui.PoolInfo = $null
			$ui.StatusText.Text = 'The modules could not be loaded.'
			Write-damLog "Loading the modules failed: $($_.Exception.Message)" 'Error'
		}
	}
	foreach ($job in @($ui.Jobs))
	{
		$r = Receive-damJob -Job $job
		if (-not $job.Quiet)
		{
			foreach ($m in $r.Messages)
			{
				$kind = switch ($m.Kind)
				{
					'Step' { if ($m.Status -match 'FAIL|ERROR') { 'Error' } elseif ($m.Status -match 'WARN') { 'Warning' } else { 'Step' } }
					'Warning' { 'Warning' }
					'Error' { 'Error' }
					default { 'Info' }
				}
				Write-damLog "   $($m.Text)" $kind
			}
		}
		if ($r.Done)
		{
			[void]$ui.Jobs.Remove($job)
			if ($job.Exclusive)
			{
				$ui.Busy = $false; $ui.BusyName = ''
				Set-damBusy $false
			}
			if ($r.Failed)
			{
				$e = Resolve-damError -Message ([string]$r.Error)
				if (-not $job.Quiet -or $job.Exclusive)
				{
					Write-damLog "ERROR in '$($job.Name)': $($r.Error)" 'Error'
					Write-damLog "   Cause: $($e.Cause)  Fix: $($e.Fix)" 'Warning'
				}
			}
			if ($job.OnDone)
			{
				try { & $job.OnDone $r }
				catch { Write-damLog "Processing the result of '$($job.Name)' failed: $($_.Exception.Message)" 'Error' }
			}
		}
	}
}

function Invoke-damModuleCheck
{
	Invoke-damAction -Name 'Module check' -Quiet -Code @'
$m = Get-Module sqmSQLTool
$need = 'New-sqmDistributedAvailabilityGroup','Add-sqmDatabaseToDistributedAg','Invoke-sqmDistributedFailover','Invoke-sqmListenerMigrationPrep','Move-sqmAlwaysOnListener','Complete-sqmListenerMigration','Test-sqmDistributedAgMigrationPrerequisite','Get-sqmDistributedAgHealth','Get-sqmDagStatus','Repair-sqmDagEndpointAccess'
[PSCustomObject]@{ Version = "$($m.Version)"; Missing = @($need | Where-Object { -not (Get-Command $_ -ErrorAction SilentlyContinue) }) }
'@ -OnDone {
		param ($res)
		$o = $res.Output | Select-Object -Last 1
		if ($res.Failed -or -not $o) { Write-damLog 'Module check failed.' 'Error'; return }
		$script:damUi.SqmVersion = $o.Version
		$script:damUi.Form.Text = "sqmDagManager $($script:damModuleVersion)  -  Distributed AlwaysOn  (sqmSQLTool $($o.Version))"
		if (@($o.Missing).Count -gt 0) { Write-damLog "Missing functions: $($o.Missing -join ', ')" 'Error' }
	} | Out-Null
}
