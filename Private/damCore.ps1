<#
	Kern von sqmDagManager ohne GUI-Abhaengigkeit:
	- sqmSQLTool finden und laden (die eigentlichen DAG-Routinen kommen von dort)
	- Runspace-Pool fuer Hintergrundaktionen, damit die GUI bedienbar bleibt
	- Fehlermeldungen in Ursache + Loesung uebersetzen
	- Eingabepruefung und T-SQL-Bausteine
#>

$script:damMinSqmVersion = [version]'1.9.257.0'   # 1.9.257.0: Ports/Dienstkonten je Seite, Repair-sqmDagEndpointAccess; 1.9.228.0: Failover korrekt (SET ROLE + FORCE_FAILOVER); 1.9.249.0: DAG-Health-Bericht funktioniert; 1.9.250.0: Commit-LSN-Pruefung vor dem Rollentausch; 1.9.251.0: DAG-Meldungen englisch; 1.9.254.0: PreCheck blockiert nicht mehr bei leerer Ziel-AG

function Find-damSqmSQLTool
{
	<#
	.SYNOPSIS
	    Liefert den Pfad zur sqmSQLTool.psd1, die verwendet werden soll.
	.DESCRIPTION
	    Reihenfolge: expliziter Pfad, Umgebungsvariable SQMDAG_SQMSQLTOOL_PATH, bereits geladenes Modul,
	    hoechste installierte Version, Nachbarordner ..\sqmSQLTool (Entwicklungsablage).
	    Wirft, wenn nichts Passendes (>= Mindestversion) gefunden wird.
	#>
	[CmdletBinding()]
	[OutputType([string])]
	param ([string]$Path)

	$candidates = New-Object System.Collections.Generic.List[string]
	if ($Path) { $candidates.Add($Path) }
	if ($env:SQMDAG_SQMSQLTOOL_PATH) { $candidates.Add($env:SQMDAG_SQMSQLTOOL_PATH) }
	$loaded = Get-Module -Name sqmSQLTool | Sort-Object Version -Descending | Select-Object -First 1
	if ($loaded) { $candidates.Add((Join-Path $loaded.ModuleBase 'sqmSQLTool.psd1')) }
	$installed = Get-Module -Name sqmSQLTool -ListAvailable -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
	if ($installed) { $candidates.Add($installed.Path) }
	$sibling = Join-Path (Split-Path $script:damModuleRoot -Parent) 'sqmSQLTool\sqmSQLTool.psd1'
	$candidates.Add($sibling)

	$tooOld = @()
	foreach ($c in $candidates)
	{
		$p = $c
		if ((Test-Path -LiteralPath $p -PathType Container)) { $p = Join-Path $p 'sqmSQLTool.psd1' }
		if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { continue }
		try { $v = [version](Import-PowerShellDataFile -LiteralPath $p).ModuleVersion } catch { continue }
		if ($v -ge $script:damMinSqmVersion) { return (Resolve-Path -LiteralPath $p).ProviderPath }
		$tooOld += "$p ($v)"
	}
	$hint = if ($tooOld) { " Found, but too old: $($tooOld -join ', ')." } else { '' }
	throw "sqmSQLTool $($script:damMinSqmVersion) or newer was not found.$hint Install it (Install.cmd from github.com/JankeUwe/sqmSQLTool or Install-Module sqmSQLTool) or pass its path with -SqmSQLToolPath."
}

function Initialize-damDependency
{
	<#
	.SYNOPSIS
	    Laedt sqmSQLTool (und damit dbatools inkl. TrustServerCertificate-Voreinstellung), falls noch nicht geladen.
	#>
	if (Get-Module -Name sqmSQLTool) { return }
	$env:MSSQLTOOLS_SKIP_AUTO_UPDATE = '1'
	Import-Module (Find-damSqmSQLTool) -DisableNameChecking -Global -ErrorAction Stop
}

function Resolve-damError
{
	<#
	.SYNOPSIS
	    Uebersetzt eine Fehlermeldung in Kategorie, Ursache und Loesung (nie $null).
	.DESCRIPTION
	    Nutzt die Regeln von sqmSQLTool (Resolve-sqmDagError), wenn das Modul im aktuellen Runspace
	    geladen ist; sonst eine knappe eigene Fassung. Unbekannte Fehler behalten den Originaltext.
	#>
	[CmdletBinding()]
	[OutputType([PSCustomObject])]
	param ([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message)

	$mod = Get-Module -Name sqmSQLTool | Select-Object -First 1
	if ($mod)
	{
		try
		{
			$r = & $mod { param ($m) if (Get-Command Resolve-sqmDagError -ErrorAction SilentlyContinue) { Resolve-sqmDagError -Message $m } } $Message
			if ($r) { return [PSCustomObject]@{ Category = $r.Category; Cause = $r.CauseEn; Fix = $r.FixEn; Retryable = $r.Retryable; Raw = $Message } }
		}
		catch { Write-Verbose $_.Exception.Message }
	}
	$rules = @(
		@{ P = 'Login failed|18456'; C = 'Auth'; Cause = 'The SQL Server login was rejected.'; Fix = 'Check user and password, or the Windows account.' }
		@{ P = 'network-related|server was not found|Could not open a connection|TCP Provider'; C = 'Unreachable'; Cause = 'The SQL Server cannot be reached.'; Fix = 'Check server name, port and firewall.' }
		@{ P = 'permission|\b229\b|\b297\b'; C = 'Permission'; Cause = 'The account lacks permissions.'; Fix = 'Use sysadmin on both sides.' }
		@{ P = '\b35250\b|\b35206\b|\b35201\b'; C = 'EndpointConnection'; Cause = 'The endpoint connection is not established.'; Fix = 'Check endpoint port, firewall, CONNECT permission and LISTENER_URL.' }
		@{ P = 'timeout|timed out|Zeitlimit'; C = 'Timeout'; Cause = 'Timeout exceeded.'; Fix = 'Check the load; the step can be repeated.' }
		@{ P = '\b19471\b|cluster could not be contacted'; C = 'Cluster'; Cause = 'The Windows cluster cannot be reached.'; Fix = 'Check the cluster service and quorum.' }
		@{ P = 'HADR is not enabled|\b35220\b'; C = 'HadrDisabled'; Cause = 'Always On is not enabled.'; Fix = 'Enable HADR and restart the service.' }
		@{ P = 'Cannot open backup device|operating system error 5|\b3201\b'; C = 'BackupPath'; Cause = 'The backup path is not reachable for a SQL service account.'; Fix = 'Use a UNC path with permissions for both service accounts.' }
		@{ P = 'already exists|\b1801\b|already a member'; C = 'AlreadyExists'; Cause = 'The object already exists.'; Fix = 'Check the state; skip the step if appropriate.' }
		@{ P = 'transaction log.*full|\b9002\b'; C = 'LogFull'; Cause = 'The transaction log is full.'; Fix = 'Run a log backup or grow the log.' }
	)
	foreach ($r in $rules)
	{
		if ($Message -match $r.P) { return [PSCustomObject]@{ Category = $r.C; Cause = $r.Cause; Fix = $r.Fix; Retryable = $false; Raw = $Message } }
	}
	return [PSCustomObject]@{ Category = 'Unknown'; Cause = 'Unexpected error.'; Fix = 'Check the message and the log.'; Retryable = $false; Raw = $Message }
}

function Test-damName
{
	<#
	.SYNOPSIS
	    Prueft Eingaben. Liefert $null bei Erfolg, sonst den Fehlertext.
	#>
	[CmdletBinding()]
	[OutputType([string])]
	param (
		[Parameter(Mandatory = $true)][ValidateSet('Instance', 'AgName', 'Database', 'Fqdn', 'Port', 'Path', 'Listener')][string]$Kind,
		[AllowEmptyString()][AllowNull()][string]$Value
	)
	$v = if ($null -eq $Value) { '' } else { $Value.Trim() }
	if (-not $v) { return 'Required.' }
	switch ($Kind)
	{
		'Instance'
		{
			if ($v -notmatch '^[A-Za-z0-9_\-\.]+(\\[A-Za-z0-9_\-\$#@]+)?(,\d{1,5})?$') { return 'Invalid instance name (SERVER, SERVER\INSTANCE or SERVER,port).' }
		}
		{ $_ -in 'AgName', 'Database', 'Listener' }
		{
			if ($v.Length -gt 128) { return 'At most 128 characters.' }
			if ($v -match '[\[\]''";\r\n\\/]') { return 'Invalid characters ([ ] '' " ; \ /).' }
		}
		'Fqdn'
		{
			if ($v -notmatch '^[A-Za-z0-9]([A-Za-z0-9\-\.]{0,251}[A-Za-z0-9])?$') { return 'Not a valid host name or FQDN.' }
		}
		'Port'
		{
			$p = 0
			if (-not [int]::TryParse($v, [ref]$p) -or $p -lt 1 -or $p -gt 65535) { return 'Port must be between 1 and 65535.' }
		}
		'Path'
		{
			if ($v -notmatch '^(\\\\[^\\/:*?"<>|]+\\[^\\/:*?"<>|]+(\\[^\\/:*?"<>|]+)*\\?|[A-Za-z]:\\([^\\/:*?"<>|]+\\?)*|/.+)$') { return 'Invalid path (UNC, drive path or Linux path).' }
		}
	}
	return $null
}

function ConvertTo-damSqlName
{
	# [Name] mit verdoppelter schliessender Klammer
	param ([Parameter(Mandatory = $true)][string]$Name)
	return '[' + $Name.Replace(']', ']]') + ']'
}

function ConvertTo-damSqlString
{
	# N'...' mit verdoppelten Hochkommas
	param ([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value)
	return "N'" + $Value.Replace("'", "''") + "'"
}

function Get-damConnParam
{
	param ([Parameter(Mandatory = $true)][string]$SqlInstance, [System.Management.Automation.PSCredential]$SqlCredential)
	$p = @{ SqlInstance = $SqlInstance; EnableException = $true }
	if ($SqlCredential) { $p['SqlCredential'] = $SqlCredential }
	return $p
}

# ---------------------------------------------------------------------------------------------
# Hintergrundausfuehrung: ein Runspace-Pool, in dem sqmSQLTool und sqmDagManager einmal geladen
# werden. Jede Aktion ist ein Skripttext + Argumente; Fortschritt kommt ueber den Information-
# Stream (Tag sqmStep, wie ihn die sqmSQLTool-Funktionen schreiben) und Write-Warning.
# ---------------------------------------------------------------------------------------------

function New-damRunspacePool
{
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Mandatory = $true)][string]$SqmSQLToolPath,
		[int]$MaxRunspaces = 3
	)
	if (-not $PSCmdlet.ShouldProcess('Runspace pool', 'Create')) { return $null }
	# Kein automatisches Update-Angebot von sqmSQLTool im Hintergrund
	$env:MSSQLTOOLS_SKIP_AUTO_UPDATE = '1'
	$iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
	try { $iss.ExecutionPolicy = [Microsoft.PowerShell.ExecutionPolicy]::Bypass } catch { Write-Verbose $_.Exception.Message }
	$iss.ImportPSModule(@($SqmSQLToolPath, (Join-Path $script:damModuleRoot 'sqmDagManager.psd1')))
	$pool = [runspacefactory]::CreateRunspacePool(1, $MaxRunspaces, $iss, $Host)
	$pool.ApartmentState = 'MTA'
	$handle = $pool.BeginOpen($null, $null)
	return [PSCustomObject]@{ Pool = $pool; OpenHandle = $handle; Path = $SqmSQLToolPath }
}

function Start-damJob
{
	<#
	.SYNOPSIS
	    Startet Skripttext im Runspace-Pool. Liefert ein Job-Objekt fuer Receive-damJob.
	#>
	[CmdletBinding(SupportsShouldProcess = $true)]
	param (
		[Parameter(Mandatory = $true)]$PoolInfo,
		[Parameter(Mandatory = $true)][string]$Code,
		[hashtable]$Arguments = @{},
		[string]$Name = 'Action'
	)
	if (-not $PSCmdlet.ShouldProcess($Name, 'Start')) { return $null }
	$ps = [powershell]::Create()
	$ps.RunspacePool = $PoolInfo.Pool
	[void]$ps.AddScript({
			param ($Src, $ArgTable)
			$ErrorActionPreference = 'Stop'
			$sb = [scriptblock]::Create($Src)
			& $sb @ArgTable
		}).AddArgument($Code).AddArgument($Arguments)
	$h = $ps.BeginInvoke()
	return [PSCustomObject]@{ Name = $Name; PowerShell = $ps; Handle = $h; InfoRead = 0; WarnRead = 0; ErrRead = 0; Started = Get-Date }
}

function Receive-damJob
{
	<#
	.SYNOPSIS
	    Holt neue Meldungen eines Jobs. Messages: Objekte mit Kind (Step/Info/Warning/Error) und Text.
	#>
	[CmdletBinding()]
	param ([Parameter(Mandatory = $true)]$Job)
	$ps = $Job.PowerShell
	$msgs = New-Object System.Collections.Generic.List[object]
	$info = $ps.Streams.Information
	while ($Job.InfoRead -lt $info.Count)
	{
		$rec = $info[$Job.InfoRead]; $Job.InfoRead++
		$d = $rec.MessageData
		if ($rec.Tags -contains 'sqmStep' -and $d.PSObject.Properties['Step'])
		{
			$msgs.Add([PSCustomObject]@{ Kind = 'Step'; Text = "$($d.Step): $($d.Status)"; Status = [string]$d.Status })
		}
		elseif ($d -is [string] -or $rec.Tags -contains 'damInfo')
		{
			$msgs.Add([PSCustomObject]@{ Kind = 'Info'; Text = [string]$d; Status = '' })
		}
	}
	$w = $ps.Streams.Warning
	while ($Job.WarnRead -lt $w.Count) { $msgs.Add([PSCustomObject]@{ Kind = 'Warning'; Text = [string]$w[$Job.WarnRead].Message; Status = '' }); $Job.WarnRead++ }
	$e = $ps.Streams.Error
	while ($Job.ErrRead -lt $e.Count) { $msgs.Add([PSCustomObject]@{ Kind = 'Error'; Text = [string]$e[$Job.ErrRead].Exception.Message; Status = '' }); $Job.ErrRead++ }

	$done = $Job.Handle.IsCompleted
	$out = $null; $failed = $false; $err = $null
	if ($done)
	{
		try { $out = @($ps.EndInvoke($Job.Handle)) }
		catch
		{
			$failed = $true
			$ex = $_.Exception
			while ($ex.InnerException -and $ex -is [System.Management.Automation.MethodInvocationException]) { $ex = $ex.InnerException }
			$err = $ex.Message
		}
		# EndInvoke wirft nicht immer: terminierender Fehler steht dann nur im Error-Stream
		if (-not $failed -and $ps.InvocationStateInfo.State -eq 'Failed')
		{
			$failed = $true; $err = [string]$ps.InvocationStateInfo.Reason.Message
		}
		try { $ps.Dispose() } catch { Write-Verbose $_.Exception.Message }
	}
	return [PSCustomObject]@{ Messages = $msgs.ToArray(); Done = $done; Output = $out; Failed = $failed; Error = $err }
}

function Get-damResultStatus
{
	<#
	.SYNOPSIS
	    Wertet die Rueckgabe einer sqmSQLTool-Funktion aus: OK, WHATIF, CANCELLED oder FAILED + Text.
	#>
	param ([object[]]$Output)
	$r = @($Output | Where-Object { $_ -and $_.PSObject.Properties['Status'] }) | Select-Object -Last 1
	if (-not $r) { return [PSCustomObject]@{ Status = 'OK'; Text = ''; Result = ($Output | Select-Object -Last 1) } }
	$st = [string]$r.Status
	$txt = ''
	if ($r.PSObject.Properties['Error'] -and $r.Error) { $txt = [string]$r.Error }
	elseif ($r.PSObject.Properties['Message'] -and $r.Message) { $txt = [string]$r.Message }
	$norm = switch -Regex ($st)
	{
		'^(SUCCESS|OK|COMPLETED|PASS|PASSED|READY)$' { 'OK'; break }
		'^WHATIF$' { 'WHATIF'; break }
		'^CANCELLED$' { 'CANCELLED'; break }
		'^(FAILED|ERROR|FAIL)$' { 'FAILED'; break }
		default { $st }
	}
	return [PSCustomObject]@{ Status = $norm; Text = $txt; Result = $r }
}
