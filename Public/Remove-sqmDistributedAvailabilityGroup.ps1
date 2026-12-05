function Remove-sqmDistributedAvailabilityGroup
{
	<#
	.SYNOPSIS
	    Removes a Distributed AG (DROP AVAILABILITY GROUP) on one or both sides.

	.DESCRIPTION
	    Before each DROP it checks that the name on that instance really is a Distributed AG
	    (is_distributed = 1); a regular AG is never removed. The member AGs and their databases
	    stay untouched. On the former forwarder the databases then stay RESTORING/NOT SYNCHRONIZING
	    in its AG and need a deliberate next step (for example RESTORE ... WITH RECOVERY or
	    removing them from the AG).
	    Order recommended by Microsoft: first on the global primary, then on the forwarder.

	.PARAMETER SqlInstance
	    Instances on which the Distributed AG is removed (in this order).

	.PARAMETER DistributedAgName
	    Name of the Distributed AG.

	.PARAMETER ScriptOnly
	    Return only the T-SQL per instance.

	.EXAMPLE
	    Remove-sqmDistributedAvailabilityGroup -SqlInstance SQLC1N1, SQLC2N1 -DistributedAgName DAG_Migration -WhatIf

	.NOTES
	    Part of sqmDagManager.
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
				$steps.Add([PSCustomObject]@{ Step = "DROP on $inst"; Status = 'SKIPPED'; Details = 'not present' })
				Write-Information -MessageData ([PSCustomObject]@{ Step = "DROP on $inst"; Status = 'SKIPPED' }) -Tags 'sqmStep'
				continue
			}
			if ($kind.IsDistributed -ne 1) { throw "[$DistributedAgName] on [$inst] is a regular AG, not a Distributed AG. Aborted, nothing is removed." }
			if (-not $PSCmdlet.ShouldProcess("$DistributedAgName on $inst", 'Remove Distributed AG (DROP AVAILABILITY GROUP)'))
			{
				$steps.Add([PSCustomObject]@{ Step = "DROP on $inst"; Status = 'WHATIF'; Details = '' })
				continue
			}
			Invoke-DbaQuery @cp -Query $drop | Out-Null
			$steps.Add([PSCustomObject]@{ Step = "DROP on $inst"; Status = 'OK'; Details = '' })
			Write-Information -MessageData ([PSCustomObject]@{ Step = "DROP on $inst"; Status = 'OK' }) -Tags 'sqmStep'
		}
		$st = if (@($steps | Where-Object Status -EQ 'WHATIF').Count -gt 0) { 'WHATIF' } else { 'SUCCESS' }
		return [PSCustomObject]@{ Status = $st; DistributedAgName = $DistributedAgName; Scripts = $scripts; Steps = $steps }
	}
	catch
	{
		$msg = "Removing the Distributed AG [$DistributedAgName] failed: $($_.Exception.Message)"
		if ($EnableException) { throw $msg }
		Write-Warning $msg
		return [PSCustomObject]@{ Status = 'FAILED'; DistributedAgName = $DistributedAgName; Error = $msg; Steps = $steps }
	}
}
