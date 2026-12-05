function Set-sqmDistributedAvailabilityGroup
{
	<#
	.SYNOPSIS
	    Changes the availability and seeding mode of a Distributed AG on both sides.

	.DESCRIPTION
	    Builds ALTER AVAILABILITY GROUP [dag] MODIFY AVAILABILITY GROUP ON ... for both member AGs
	    and runs it on the global primary and, if given, on the forwarder; Microsoft requires the
	    change on both sides. The member AGs are read from the Distributed AG metadata; a regular
	    AG is rejected.
	    With SeedingMode Automatic, GRANT CREATE ANY DATABASE is also set for the AG on the
	    partner side.
	    -ScriptOnly returns only the T-SQL per instance without changing anything.

	.PARAMETER SqlInstance
	    An instance on which the Distributed AG exists (typically the global primary).

	.PARAMETER PartnerInstance
	    Instance of the other side (forwarder or global primary). If omitted, only SqlInstance is changed.

	.PARAMETER DistributedAgName
	    Name of the Distributed AG.

	.PARAMETER AvailabilityMode
	    SynchronousCommit or AsynchronousCommit (for both members). Unchanged if omitted.

	.PARAMETER SeedingMode
	    Automatic or Manual (for both members). Unchanged if omitted.

	.PARAMETER ScriptOnly
	    Return only the T-SQL.

	.EXAMPLE
	    Set-sqmDistributedAvailabilityGroup -SqlInstance SQLC1N1 -PartnerInstance SQLC2N1 -DistributedAgName DAG_Migration -AvailabilityMode SynchronousCommit

	.NOTES
	    Part of sqmDagManager.
	#>
	[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
	[OutputType([PSCustomObject])]
	param (
		[Parameter(Mandatory = $true)][string]$SqlInstance,
		[string]$PartnerInstance,
		[Parameter(Mandatory = $true)][string]$DistributedAgName,
		[ValidateSet('SynchronousCommit', 'AsynchronousCommit')][string]$AvailabilityMode,
		[ValidateSet('Automatic', 'Manual')][string]$SeedingMode,
		[System.Management.Automation.PSCredential]$SqlCredential,
		[switch]$ScriptOnly,
		[switch]$EnableException
	)

	$steps = New-Object System.Collections.Generic.List[object]
	$note = {
		param ($Step, $Status, $Details)
		$steps.Add([PSCustomObject]@{ Step = $Step; Status = $Status; Details = $Details })
		Write-Information -MessageData ([PSCustomObject]@{ Step = $Step; Status = $Status }) -Tags 'sqmStep'
	}
	Initialize-damDependency
	try
	{
		if (-not $AvailabilityMode -and -not $SeedingMode) { throw 'Neither AvailabilityMode nor SeedingMode given, nothing to change.' }
		$cp = Get-damConnParam -SqlInstance $SqlInstance -SqlCredential $SqlCredential
		$members = @(Invoke-DbaQuery @cp -SqlParameters @{ n = $DistributedAgName } -Query @"
SELECT ar.replica_server_name AS MemberAg, CAST(ISNULL(ars.is_local, 0) AS int) AS IsLocal
FROM sys.availability_groups ag
JOIN sys.availability_replicas ar ON ar.group_id = ag.group_id
LEFT JOIN sys.dm_hadr_availability_replica_states ars ON ars.replica_id = ar.replica_id
WHERE ag.name = @n AND ag.is_distributed = 1
"@)
		if ($members.Count -ne 2) { throw "Distributed AG [$DistributedAgName] on [$SqlInstance] not found or incomplete ($($members.Count) members)." }

		$opts = @()
		if ($AvailabilityMode) { $opts += 'AVAILABILITY_MODE = ' + $(if ($AvailabilityMode -eq 'SynchronousCommit') { 'SYNCHRONOUS_COMMIT' } else { 'ASYNCHRONOUS_COMMIT' }) }
		if ($SeedingMode) { $opts += 'SEEDING_MODE = ' + $SeedingMode.ToUpperInvariant() }
		$optText = $opts -join ', '
		$on = ($members | ForEach-Object { "    $(ConvertTo-damSqlString $_.MemberAg) WITH ($optText)" }) -join ",`r`n"
		$alter = "ALTER AVAILABILITY GROUP $(ConvertTo-damSqlName $DistributedAgName)`r`nMODIFY AVAILABILITY GROUP ON`r`n$on;"

		$localAg = ($members | Where-Object { $_.IsLocal -eq 1 } | Select-Object -First 1).MemberAg
		$remoteAg = ($members | Where-Object { $_.MemberAg -ne $localAg } | Select-Object -First 1).MemberAg

		$scripts = [ordered]@{ $SqlInstance = $alter }
		if ($PartnerInstance)
		{
			$partnerSql = $alter
			if ($SeedingMode -eq 'Automatic' -and $remoteAg)
			{
				$partnerSql += "`r`nALTER AVAILABILITY GROUP $(ConvertTo-damSqlName $remoteAg) GRANT CREATE ANY DATABASE;"
			}
			$scripts[$PartnerInstance] = $partnerSql
		}

		if ($ScriptOnly)
		{
			return [PSCustomObject]@{ Status = 'SCRIPT'; DistributedAgName = $DistributedAgName; Scripts = $scripts; Steps = $steps }
		}
		if (-not $PSCmdlet.ShouldProcess("$DistributedAgName ($($scripts.Keys -join ', '))", "Change Distributed AG: $optText"))
		{
			return [PSCustomObject]@{ Status = 'WHATIF'; DistributedAgName = $DistributedAgName; Scripts = $scripts; Steps = $steps }
		}
		foreach ($inst in $scripts.Keys)
		{
			$icp = Get-damConnParam -SqlInstance $inst -SqlCredential $SqlCredential
			Invoke-DbaQuery @icp -Query $scripts[$inst] | Out-Null
			& $note "Change on $inst" 'OK' $optText
		}
		return [PSCustomObject]@{ Status = 'SUCCESS'; DistributedAgName = $DistributedAgName; Scripts = $scripts; Steps = $steps }
	}
	catch
	{
		$msg = "Changing the Distributed AG [$DistributedAgName] failed: $($_.Exception.Message)"
		if ($steps.Count -gt 0) { $msg += ' Warning: the change was applied only partly, check both sides.' }
		if ($EnableException) { throw $msg }
		Write-Warning $msg
		return [PSCustomObject]@{ Status = 'FAILED'; DistributedAgName = $DistributedAgName; Error = $msg; Steps = $steps }
	}
}
