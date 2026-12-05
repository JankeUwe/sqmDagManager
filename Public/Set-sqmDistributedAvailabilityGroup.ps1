function Set-sqmDistributedAvailabilityGroup
{
	<#
	.SYNOPSIS
	    Aendert Verfuegbarkeits- und Seeding-Modus einer Distributed AG auf beiden Seiten.

	.DESCRIPTION
	    Baut ALTER AVAILABILITY GROUP [dag] MODIFY AVAILABILITY GROUP ON ... fuer beide Mitglieds-AGs
	    und fuehrt es auf dem globalen Primary und (falls angegeben) auf dem Forwarder aus - Microsoft
	    verlangt die Aenderung auf beiden Seiten. Die Mitglieds-AGs werden aus den Metadaten der
	    Distributed AG gelesen, eine normale AG wird abgelehnt.
	    Bei SeedingMode Automatic wird auf der Partnerseite zusaetzlich GRANT CREATE ANY DATABASE
	    fuer die dortige AG gesetzt.
	    -ScriptOnly liefert nur das T-SQL je Instanz, ohne etwas zu aendern.

	.PARAMETER SqlInstance
	    Eine Instanz, auf der die Distributed AG existiert (typisch der globale Primary).

	.PARAMETER PartnerInstance
	    Instanz der Gegenseite (Forwarder bzw. globaler Primary). Ohne Angabe wird nur SqlInstance geaendert.

	.PARAMETER DistributedAgName
	    Name der Distributed AG.

	.PARAMETER AvailabilityMode
	    SynchronousCommit oder AsynchronousCommit (fuer beide Mitglieder). Ohne Angabe unveraendert.

	.PARAMETER SeedingMode
	    Automatic oder Manual (fuer beide Mitglieder). Ohne Angabe unveraendert.

	.PARAMETER ScriptOnly
	    Nur das T-SQL zurueckgeben.

	.EXAMPLE
	    Set-sqmDistributedAvailabilityGroup -SqlInstance SQLC1N1 -PartnerInstance SQLC2N1 -DistributedAgName DAG_Migration -AvailabilityMode SynchronousCommit

	.NOTES
	    Teil von sqmDagManager.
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
		if (-not $AvailabilityMode -and -not $SeedingMode) { throw 'Weder AvailabilityMode noch SeedingMode angegeben - nichts zu aendern.' }
		$cp = Get-damConnParam -SqlInstance $SqlInstance -SqlCredential $SqlCredential
		$members = @(Invoke-DbaQuery @cp -SqlParameters @{ n = $DistributedAgName } -Query @"
SELECT ar.replica_server_name AS MemberAg, CAST(ISNULL(ars.is_local, 0) AS int) AS IsLocal
FROM sys.availability_groups ag
JOIN sys.availability_replicas ar ON ar.group_id = ag.group_id
LEFT JOIN sys.dm_hadr_availability_replica_states ars ON ars.replica_id = ar.replica_id
WHERE ag.name = @n AND ag.is_distributed = 1
"@)
		if ($members.Count -ne 2) { throw "Distributed AG [$DistributedAgName] auf [$SqlInstance] nicht gefunden oder unvollstaendig ($($members.Count) Mitglieder)." }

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
		if (-not $PSCmdlet.ShouldProcess("$DistributedAgName ($($scripts.Keys -join ', '))", "Distributed AG aendern: $optText"))
		{
			return [PSCustomObject]@{ Status = 'WHATIF'; DistributedAgName = $DistributedAgName; Scripts = $scripts; Steps = $steps }
		}
		foreach ($inst in $scripts.Keys)
		{
			$icp = Get-damConnParam -SqlInstance $inst -SqlCredential $SqlCredential
			Invoke-DbaQuery @icp -Query $scripts[$inst] | Out-Null
			& $note "Aenderung auf $inst" 'OK' $optText
		}
		return [PSCustomObject]@{ Status = 'SUCCESS'; DistributedAgName = $DistributedAgName; Scripts = $scripts; Steps = $steps }
	}
	catch
	{
		$msg = "Aendern der Distributed AG [$DistributedAgName] fehlgeschlagen: $($_.Exception.Message)"
		if ($steps.Count -gt 0) { $msg += ' Achtung: Die Aenderung wurde nur teilweise ausgefuehrt, beide Seiten pruefen.' }
		if ($EnableException) { throw $msg }
		Write-Warning $msg
		return [PSCustomObject]@{ Status = 'FAILED'; DistributedAgName = $DistributedAgName; Error = $msg; Steps = $steps }
	}
}
