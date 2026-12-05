function Set-sqmDagDataMovement
{
	<#
	.SYNOPSIS
	    Unterbricht oder setzt die Datenbewegung einer AG-Datenbank fort (SET HADR SUSPEND/RESUME).

	.DESCRIPTION
	    Auf dem Forwarder unterbricht SUSPEND den Datenfluss der Distributed AG fuer diese Datenbank,
	    auf dem globalen Primary den Fluss zu allen Secondaries. Die Datenbank muss auf der Instanz
	    Teil einer AG sein; das wird vorher geprueft.
	    Achtung: Waehrend der Unterbrechung waechst das Transaktionsprotokoll auf dem Primary.

	.PARAMETER Action
	    Suspend oder Resume.

	.EXAMPLE
	    Set-sqmDagDataMovement -SqlInstance SQLC2N1 -DatabaseName Sales -Action Resume

	.NOTES
	    Teil von sqmDagManager.
	#>
	[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
	[OutputType([PSCustomObject])]
	param (
		[Parameter(Mandatory = $true)][string]$SqlInstance,
		[Parameter(Mandatory = $true)][string[]]$DatabaseName,
		[Parameter(Mandatory = $true)][ValidateSet('Suspend', 'Resume')][string]$Action,
		[System.Management.Automation.PSCredential]$SqlCredential,
		[switch]$ScriptOnly,
		[switch]$EnableException
	)
	$steps = New-Object System.Collections.Generic.List[object]
	$verb = $Action.ToUpperInvariant()
	$scripts = [ordered]@{ $SqlInstance = (($DatabaseName | ForEach-Object { "ALTER DATABASE $(ConvertTo-damSqlName $_) SET HADR $verb;" }) -join "`r`n") }
	if ($ScriptOnly) { return [PSCustomObject]@{ Status = 'SCRIPT'; Scripts = $scripts; Steps = $steps } }
	Initialize-damDependency
	try
	{
		$cp = Get-damConnParam -SqlInstance $SqlInstance -SqlCredential $SqlCredential
		foreach ($db in $DatabaseName)
		{
			$inAg = Invoke-DbaQuery @cp -SqlParameters @{ d = $db } -Query 'SELECT COUNT(*) AS C FROM sys.dm_hadr_database_replica_states WHERE is_local = 1 AND database_id = DB_ID(@d)' | Select-Object -First 1
			if ([int]$inAg.C -eq 0) { throw "[$db] ist auf [$SqlInstance] nicht Teil einer AG." }
			if (-not $PSCmdlet.ShouldProcess("$db auf $SqlInstance", "SET HADR $verb"))
			{
				$steps.Add([PSCustomObject]@{ Step = "$verb $db"; Status = 'WHATIF'; Details = '' }); continue
			}
			Invoke-DbaQuery @cp -Query "ALTER DATABASE $(ConvertTo-damSqlName $db) SET HADR $verb;" | Out-Null
			$steps.Add([PSCustomObject]@{ Step = "$verb $db"; Status = 'OK'; Details = $SqlInstance })
			Write-Information -MessageData ([PSCustomObject]@{ Step = "$verb $db"; Status = 'OK' }) -Tags 'sqmStep'
		}
		$st = if (@($steps | Where-Object Status -EQ 'WHATIF').Count -gt 0) { 'WHATIF' } else { 'SUCCESS' }
		return [PSCustomObject]@{ Status = $st; Scripts = $scripts; Steps = $steps }
	}
	catch
	{
		$msg = "SET HADR $verb fehlgeschlagen: $($_.Exception.Message)"
		if ($EnableException) { throw $msg }
		Write-Warning $msg
		return [PSCustomObject]@{ Status = 'FAILED'; Error = $msg; Scripts = $scripts; Steps = $steps }
	}
}
