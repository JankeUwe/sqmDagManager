function Remove-sqmDistributedAvailabilityGroup
{
	<#
	.SYNOPSIS
	    Entfernt eine Distributed AG (DROP AVAILABILITY GROUP) auf einer oder beiden Seiten.

	.DESCRIPTION
	    Prueft vor jedem DROP, dass der Name auf der jeweiligen Instanz wirklich eine Distributed AG ist
	    (is_distributed = 1) - eine normale AG wird nie entfernt. Die Mitglieds-AGs und ihre Datenbanken
	    bleiben unberuehrt. Auf dem ehemaligen Forwarder bleiben die Datenbanken danach im Zustand
	    RESTORING/NOT SYNCHRONIZING in dessen AG und muessen bewusst weiterbehandelt werden
	    (z. B. RESTORE ... WITH RECOVERY oder aus der AG entfernen).
	    Empfohlene Reihenfolge laut Microsoft: zuerst auf dem globalen Primary, dann auf dem Forwarder.

	.PARAMETER SqlInstance
	    Instanzen, auf denen die Distributed AG entfernt wird (in dieser Reihenfolge).

	.PARAMETER DistributedAgName
	    Name der Distributed AG.

	.PARAMETER ScriptOnly
	    Nur das T-SQL je Instanz zurueckgeben.

	.EXAMPLE
	    Remove-sqmDistributedAvailabilityGroup -SqlInstance SQLC1N1, SQLC2N1 -DistributedAgName DAG_Migration -WhatIf

	.NOTES
	    Teil von sqmDagManager.
	#>
	[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
	[OutputType([PSCustomObject])]
	param (
		[Parameter(Mandatory = $true)][string[]]$SqlInstance,
		[Parameter(Mandatory = $true)][string]$DistributedAgName,
		[System.Management.Automation.PSCredential]$SqlCredential,
		[switch]$ScriptOnly,
		[switch]$EnableException
	)

	if (-not $ScriptOnly) { Initialize-damDependency }
	$steps = New-Object System.Collections.Generic.List[object]
	$drop = @"
IF EXISTS (SELECT 1 FROM sys.availability_groups WHERE name = $(ConvertTo-damSqlString $DistributedAgName) AND is_distributed = 1)
    DROP AVAILABILITY GROUP $(ConvertTo-damSqlName $DistributedAgName);
"@
	$scripts = [ordered]@{}
	foreach ($i in $SqlInstance) { $scripts[$i] = $drop }
	if ($ScriptOnly) { return [PSCustomObject]@{ Status = 'SCRIPT'; DistributedAgName = $DistributedAgName; Scripts = $scripts; Steps = $steps } }

	try
	{
		foreach ($inst in $SqlInstance)
		{
			$cp = Get-damConnParam -SqlInstance $inst -SqlCredential $SqlCredential
			$kind = Invoke-DbaQuery @cp -SqlParameters @{ n = $DistributedAgName } -Query 'SELECT CAST(is_distributed AS int) AS IsDistributed FROM sys.availability_groups WHERE name = @n' | Select-Object -First 1
			if (-not $kind)
			{
				$steps.Add([PSCustomObject]@{ Step = "DROP auf $inst"; Status = 'SKIPPED'; Details = 'nicht vorhanden' })
				Write-Information -MessageData ([PSCustomObject]@{ Step = "DROP auf $inst"; Status = 'SKIPPED' }) -Tags 'sqmStep'
				continue
			}
			if ($kind.IsDistributed -ne 1) { throw "[$DistributedAgName] auf [$inst] ist eine normale AG, keine Distributed AG. Abbruch, es wird nichts entfernt." }
			if (-not $PSCmdlet.ShouldProcess("$DistributedAgName auf $inst", 'Distributed AG entfernen (DROP AVAILABILITY GROUP)'))
			{
				$steps.Add([PSCustomObject]@{ Step = "DROP auf $inst"; Status = 'WHATIF'; Details = '' })
				continue
			}
			Invoke-DbaQuery @cp -Query $drop | Out-Null
			$steps.Add([PSCustomObject]@{ Step = "DROP auf $inst"; Status = 'OK'; Details = '' })
			Write-Information -MessageData ([PSCustomObject]@{ Step = "DROP auf $inst"; Status = 'OK' }) -Tags 'sqmStep'
		}
		$st = if (@($steps | Where-Object Status -EQ 'WHATIF').Count -gt 0) { 'WHATIF' } else { 'SUCCESS' }
		return [PSCustomObject]@{ Status = $st; DistributedAgName = $DistributedAgName; Scripts = $scripts; Steps = $steps }
	}
	catch
	{
		$msg = "Entfernen der Distributed AG [$DistributedAgName] fehlgeschlagen: $($_.Exception.Message)"
		if ($EnableException) { throw $msg }
		Write-Warning $msg
		return [PSCustomObject]@{ Status = 'FAILED'; DistributedAgName = $DistributedAgName; Error = $msg; Steps = $steps }
	}
}
