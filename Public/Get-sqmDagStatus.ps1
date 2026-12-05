function Get-sqmDagStatus
{
	<#
	.SYNOPSIS
	    Liest den kompletten Distributed-AG-Zustand einer Instanz in einem Aufruf (nur lesend).

	.DESCRIPTION
	    Liefert ein Objekt mit:
	    - Server: Version, Edition, HADR aktiv, sysadmin, Endpoint (Name, Port, Zustand)
	    - AvailabilityGroups: normale AGs mit lokaler Rolle, Datenbanken und Listenern
	    - DistributedAgs: je Distributed AG die beiden Mitglieds-AGs (Rolle, Modus, Seeding, URL,
	      Verbindungs- und Synchronisationszustand) und die globale Rolle dieser Instanz
	      (PRIMARY = globaler Primary, SECONDARY = Forwarder)
	    - Databases: Replikationszustand je Datenbank und Mitglied, inkl. Queues und Verzoegerung
	    - Seeding: laufendes/letztes automatisches Seeding mit Fortschritt
	    Die Abfrage ist reine Metadaten-/DMV-Lektuere und belastet den Server nicht.

	.PARAMETER SqlInstance
	    Instanz (globaler Primary oder Forwarder).

	.PARAMETER SqlCredential
	    SQL-Anmeldung; ohne Angabe Windows-Authentifizierung.

	.EXAMPLE
	    Get-sqmDagStatus -SqlInstance SQLC1N1 | Select-Object -ExpandProperty DistributedAgs

	.NOTES
	    Teil von sqmDagManager. Aktionen (Anlegen, Failover, Listener) kommen aus sqmSQLTool.
	#>
	[CmdletBinding()]
	[OutputType([PSCustomObject])]
	param (
		[Parameter(Mandatory = $true)][string]$SqlInstance,
		[System.Management.Automation.PSCredential]$SqlCredential
	)

	Initialize-damDependency
	$cp = Get-damConnParam -SqlInstance $SqlInstance -SqlCredential $SqlCredential

	$server = Invoke-DbaQuery @cp -Query @"
SELECT CAST(SERVERPROPERTY('ServerName') AS nvarchar(256)) AS ServerName,
       CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(32)) AS ProductVersion,
       CAST(SERVERPROPERTY('Edition') AS nvarchar(128)) AS Edition,
       CAST(ISNULL(SERVERPROPERTY('IsHadrEnabled'), 0) AS int) AS IsHadrEnabled,
       IS_SRVROLEMEMBER('sysadmin') AS IsSysadmin,
       (SELECT TOP (1) e.name FROM sys.database_mirroring_endpoints e) AS EndpointName,
       (SELECT TOP (1) t.port FROM sys.database_mirroring_endpoints e JOIN sys.tcp_endpoints t ON t.endpoint_id = e.endpoint_id) AS EndpointPort,
       (SELECT TOP (1) e.state_desc FROM sys.database_mirroring_endpoints e) AS EndpointState
"@ | Select-Object -First 1

	$ags = @(); $dagMembers = @(); $dbs = @(); $seed = @(); $listeners = @(); $agDbs = @()
	if ($server.IsHadrEnabled -eq 1)
	{
		# cluster_type_desc gibt es erst ab SQL Server 2017 (14.x); 2016 kennt nur WSFC
		$major = 0
		[void][int]::TryParse((([string]$server.ProductVersion) -split '\.')[0], [ref]$major)
		$clusterCol = if ($major -ge 14) { "ISNULL(ag.cluster_type_desc, 'wsfc')" } else { "'wsfc'" }
		$ags = @(Invoke-DbaQuery @cp -Query @"
SELECT ag.name AS AgName, ISNULL(ars.role_desc, 'UNKNOWN') AS Role, ISNULL(ars.synchronization_health_desc, '') AS Health,
       $clusterCol AS ClusterType,
       (SELECT COUNT(*) FROM sys.availability_replicas r WHERE r.group_id = ag.group_id) AS ReplicaCount
FROM sys.availability_groups ag
LEFT JOIN sys.dm_hadr_availability_replica_states ars ON ars.group_id = ag.group_id AND ars.is_local = 1
WHERE ag.is_distributed = 0
ORDER BY ag.name
"@)
		$agDbs = @(Invoke-DbaQuery @cp -Query @"
SELECT ag.name AS AgName, adc.database_name AS DatabaseName
FROM sys.availability_databases_cluster adc
JOIN sys.availability_groups ag ON ag.group_id = adc.group_id
WHERE ag.is_distributed = 0
"@)
		$listeners = @(Invoke-DbaQuery @cp -Query @"
SELECT ag.name AS AgName, l.dns_name AS ListenerName, l.port AS Port,
       STUFF((SELECT ', ' + ip.ip_address FROM sys.availability_group_listener_ip_addresses ip WHERE ip.listener_id = l.listener_id FOR XML PATH('')), 1, 2, '') AS IpAddresses
FROM sys.availability_group_listeners l
JOIN sys.availability_groups ag ON ag.group_id = l.group_id
"@)
		$dagMembers = @(Invoke-DbaQuery @cp -Query @"
SELECT ag.name AS DagName, ar.replica_server_name AS MemberAg, ar.endpoint_url AS EndpointUrl,
       ar.availability_mode_desc AS AvailabilityMode, ar.failover_mode_desc AS FailoverMode,
       ar.seeding_mode_desc AS SeedingMode,
       CAST(ISNULL(ars.is_local, 0) AS int) AS IsLocal, ISNULL(ars.role_desc, '') AS Role,
       ISNULL(ars.connected_state_desc, '') AS ConnectedState, ISNULL(ars.synchronization_health_desc, '') AS Health,
       ISNULL(ars.last_connect_error_description, '') AS LastConnectError
FROM sys.availability_groups ag
JOIN sys.availability_replicas ar ON ar.group_id = ag.group_id
LEFT JOIN sys.dm_hadr_availability_replica_states ars ON ars.replica_id = ar.replica_id AND ars.group_id = ag.group_id
WHERE ag.is_distributed = 1
ORDER BY ag.name, ar.replica_server_name
"@)
		# Alle Replikatzeilen, auch die der normalen AGs: Die DAG-Gruppe liefert auf dem globalen Primary nur
		# die Zeile der Gegenseite, auf dem Forwarder gar keine. Den lokalen Zustand liefert die lokale
		# Mitglieds-AG (im Labor mit zwei Containern so beobachtet).
		$dbs = @(Invoke-DbaQuery @cp -Query @"
SELECT ag.name AS GroupName, CAST(ag.is_distributed AS int) AS IsDistributed, DB_NAME(drs.database_id) AS DatabaseName, ar.replica_server_name AS MemberAg,
       CAST(drs.is_local AS int) AS IsLocal, drs.synchronization_state_desc AS SyncState,
       drs.synchronization_health_desc AS Health, CAST(drs.is_suspended AS int) AS Suspended,
       ISNULL(drs.suspend_reason_desc, '') AS SuspendReason,
       ISNULL(drs.log_send_queue_size, 0) AS SendQueueKB, ISNULL(drs.log_send_rate, 0) AS SendRateKBs,
       ISNULL(drs.redo_queue_size, 0) AS RedoQueueKB, ISNULL(drs.redo_rate, 0) AS RedoRateKBs,
       drs.last_commit_time AS LastCommit, drs.last_hardened_time AS LastHardened,
       CAST(drs.last_hardened_lsn AS nvarchar(40)) AS LastHardenedLsn
FROM sys.dm_hadr_database_replica_states drs
JOIN sys.availability_replicas ar ON ar.replica_id = drs.replica_id AND ar.group_id = drs.group_id
JOIN sys.availability_groups ag ON ag.group_id = drs.group_id
WHERE ag.is_distributed = 1 OR drs.is_local = 1
ORDER BY ag.name, DB_NAME(drs.database_id), drs.is_local DESC
"@)
		try
		{
			$seed = @(Invoke-DbaQuery @cp -Query @"
SELECT s.local_database_name AS DatabaseName, s.role_desc AS Role, s.internal_state_desc AS State,
       s.remote_machine_name AS Remote, s.transferred_size_bytes AS TransferredBytes, s.database_size_bytes AS DatabaseBytes,
       s.transfer_rate_bytes_per_second AS RateBytesPerSec, s.start_time_utc AS StartUtc, s.end_time_utc AS EndUtc,
       s.estimate_time_complete_utc AS EtaUtc, ISNULL(s.failure_message, '') AS Failure
FROM sys.dm_hadr_physical_seeding_stats s
ORDER BY s.start_time_utc DESC
"@)
		}
		catch { Write-Verbose "physical_seeding_stats nicht lesbar: $($_.Exception.Message)" }
	}

	# Benutzerdatenbanken mit AG-Zugehoerigkeit (fuer die Auswahl "Datenbank hinzufuegen")
	$userDbs = @(Invoke-DbaQuery @cp -Query @"
SELECT d.name AS DatabaseName, d.recovery_model_desc AS RecoveryModel, d.state_desc AS State,
       ISNULL(x.AgName, '') AS AgName
FROM sys.databases d
OUTER APPLY (SELECT TOP (1) ag.name AS AgName
             FROM sys.dm_hadr_database_replica_states drs
             JOIN sys.availability_groups ag ON ag.group_id = drs.group_id
             WHERE drs.database_id = d.database_id AND drs.is_local = 1 AND ag.is_distributed = 0) x
WHERE d.database_id > 4
ORDER BY d.name
"@)

	# FQDN des Hosts aus Sicht dieses Rechners (Vorschlag fuer LISTENER_URL)
	$hostFqdn = $null
	try
	{
		$hostPart = ([string]$server.ServerName -split '\\')[0]
		if ($hostPart) { $hostFqdn = [System.Net.Dns]::GetHostEntry($hostPart).HostName }
	}
	catch { $hostFqdn = $null }

	$dagOut = foreach ($g in ($dagMembers | Group-Object DagName))
	{
		$localMember = ($g.Group | Where-Object { $_.IsLocal -eq 1 } | Select-Object -First 1).MemberAg
		# Zeilen dieser DAG: Gegenseite aus der DAG-Gruppe + lokale Zeilen der lokalen Mitglieds-AG
		$rows = @($dbs | Where-Object { ($_.IsDistributed -eq 1 -and $_.GroupName -eq $g.Name) -or
				($_.IsDistributed -eq 0 -and $localMember -and $_.GroupName -eq $localMember -and $_.IsLocal -eq 1) })
		$dbRowsOut = foreach ($d in $rows)
		{
			$isLocalRow = ($d.IsDistributed -eq 0)
			# Verzoegerung: Commit-Zeit lokal minus Commit-Zeit der Gegenseite (nur auf dem globalen Primary aussagekraeftig)
			$lag = $null
			if (-not $isLocalRow -and $d.LastCommit -isnot [System.DBNull] -and $d.LastCommit)
			{
				$loc = $rows | Where-Object { $_.IsDistributed -eq 0 -and $_.DatabaseName -eq $d.DatabaseName } | Select-Object -First 1
				if ($loc -and $loc.LastCommit -isnot [System.DBNull] -and $loc.LastCommit)
				{
					$lag = [math]::Max(0, [int](([datetime]$loc.LastCommit) - ([datetime]$d.LastCommit)).TotalSeconds)
				}
			}
			[PSCustomObject]@{
				DagName = $g.Name; DatabaseName = $d.DatabaseName
				MemberAg = $(if ($isLocalRow) { $localMember } else { $d.MemberAg }); IsLocal = $isLocalRow
				SyncState = $d.SyncState; Health = $d.Health; Suspended = ($d.Suspended -eq 1); SuspendReason = $d.SuspendReason
				SendQueueKB = [int64]$d.SendQueueKB; SendRateKBs = [int64]$d.SendRateKBs; RedoQueueKB = [int64]$d.RedoQueueKB; RedoRateKBs = [int64]$d.RedoRateKBs
				LastCommit = $(if ($d.LastCommit -is [System.DBNull]) { $null } else { $d.LastCommit }); LagSeconds = $lag
				LastHardenedLsn = [string]$d.LastHardenedLsn
			}
		}
		$members = @($g.Group | ForEach-Object {
				[PSCustomObject]@{
					MemberAg = $_.MemberAg; IsLocal = ($_.IsLocal -eq 1); Role = $_.Role; EndpointUrl = $_.EndpointUrl
					AvailabilityMode = $_.AvailabilityMode; FailoverMode = $_.FailoverMode; SeedingMode = $_.SeedingMode
					ConnectedState = $_.ConnectedState; Health = $_.Health; LastConnectError = $_.LastConnectError
				}
			})
		$local = $members | Where-Object IsLocal | Select-Object -First 1
		$remote = $members | Where-Object { -not $_.IsLocal } | Select-Object -First 1
		$globalRole = if ($local) { $local.Role } else { 'UNKNOWN' }
		[PSCustomObject]@{
			DagName = $g.Name
			LocalAg = $(if ($local) { $local.MemberAg } else { $null })
			RemoteAg = $(if ($remote) { $remote.MemberAg } else { $null })
			GlobalRole = $globalRole
			IsGlobalPrimary = ($globalRole -eq 'PRIMARY')
			Members = $members
			Databases = @($dbRowsOut | Sort-Object DatabaseName, @{ Expression = 'IsLocal'; Descending = $true })
		}
	}

	$agOut = foreach ($a in $ags)
	{
		[PSCustomObject]@{
			AgName = $a.AgName; Role = $a.Role; Health = $a.Health; ClusterType = $a.ClusterType; ReplicaCount = [int]$a.ReplicaCount
			Databases = @($agDbs | Where-Object { $_.AgName -eq $a.AgName } | ForEach-Object { $_.DatabaseName })
			Listeners = @($listeners | Where-Object { $_.AgName -eq $a.AgName } | ForEach-Object { [PSCustomObject]@{ Name = $_.ListenerName; Port = $_.Port; IpAddresses = $_.IpAddresses } })
		}
	}

	[PSCustomObject]@{
		PSTypeName         = 'sqmDagManager.Status'
		SqlInstance        = $SqlInstance
		ServerName         = $server.ServerName
		ProductVersion     = $server.ProductVersion
		Edition            = $server.Edition
		HadrEnabled        = ($server.IsHadrEnabled -eq 1)
		IsSysadmin         = ($server.IsSysadmin -eq 1)
		EndpointName       = $(if ($server.EndpointName -is [System.DBNull]) { $null } else { $server.EndpointName })
		EndpointPort       = $(if ($server.EndpointPort -is [System.DBNull]) { $null } else { [int]$server.EndpointPort })
		EndpointState      = $(if ($server.EndpointState -is [System.DBNull]) { $null } else { $server.EndpointState })
		HostFqdn           = $hostFqdn
		AvailabilityGroups = @($agOut)
		UserDatabases      = @($userDbs | ForEach-Object { [PSCustomObject]@{ DatabaseName = $_.DatabaseName; RecoveryModel = $_.RecoveryModel; State = $_.State; AgName = $_.AgName } })
		DistributedAgs     = @($dagOut)
		Seeding            = @($seed)
		CollectedAt        = Get-Date
	}
}
