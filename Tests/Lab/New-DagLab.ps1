<#
.SYNOPSIS
    Baut das Testlabor fuer sqmDagManager auf: zwei SQL-2022-Container mit je einer AG (CLUSTER_TYPE = NONE).

.DESCRIPTION
    agnode1 (localhost,14341): AG1 mit DagDb1 (in der AG) und DagDb2 (FULL, noch in keiner AG)
    agnode2 (localhost,14342): AG2 ohne Datenbanken (Ziel der Distributed AG)
    Endpoints 5022 mit Zertifikat-Authentifizierung (ein gemeinsames Zertifikat), Namensaufloesung
    ueber das Docker-Netz (agnode1/agnode2). Die Distributed AG selbst legt der Test bzw. die GUI an.
    Benoetigt Docker Desktop und dbatools. Abbau: docker compose -p daglab down -v

.EXAMPLE
    .\New-DagLab.ps1
#>
[CmdletBinding()]
param ([switch]$Recreate)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$env:MSYS_NO_PATHCONV = '1'
if ($Recreate) { docker compose -p daglab -f (Join-Path $here 'docker-compose.yml') down -v | Out-Null }
docker compose -p daglab -f (Join-Path $here 'docker-compose.yml') up -d | Out-Null

Import-Module dbatools -ErrorAction Stop
Set-DbatoolsConfig -FullName sql.connection.trustcert -Value $true
Set-DbatoolsConfig -FullName sql.connection.encrypt -Value $false
$cred = New-Object System.Management.Automation.PSCredential('sa', (ConvertTo-SecureString 'TestPassword123!' -AsPlainText -Force))
$n1 = 'localhost,14341'; $n2 = 'localhost,14342'

foreach ($n in $n1, $n2)
{
	$deadline = (Get-Date).AddMinutes(3)
	while ($true)
	{
		try { Invoke-DbaQuery -SqlInstance $n -SqlCredential $cred -Query 'SELECT 1' -EnableException | Out-Null; break }
		catch { if ((Get-Date) -gt $deadline) { throw "$n startet nicht: $($_.Exception.Message)" }; Start-Sleep -Seconds 3 }
	}
}
Write-Host 'Beide Instanzen erreichbar.'

$q = { param ($i, $sql) Invoke-DbaQuery -SqlInstance $i -SqlCredential $cred -Query $sql -EnableException }

# Zertifikat auf node1, nach node2 kopieren
& $q $n1 @"
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'dbm_login') CREATE LOGIN dbm_login WITH PASSWORD = 'Dbm#Login2026!';
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'dbm_user') CREATE USER dbm_user FOR LOGIN dbm_login;
IF NOT EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE name = '##MS_DatabaseMasterKey##') CREATE MASTER KEY ENCRYPTION BY PASSWORD = 'Master#Key2026!';
IF NOT EXISTS (SELECT 1 FROM sys.certificates WHERE name = 'dbm_cert') CREATE CERTIFICATE dbm_cert WITH SUBJECT = 'daglab endpoint', EXPIRY_DATE = '20351231';
"@
docker exec -u root daglab-agnode1 bash -c 'rm -f /var/opt/mssql/data/dbm_cert.cer /var/opt/mssql/data/dbm_cert.pvk' | Out-Null
& $q $n1 "BACKUP CERTIFICATE dbm_cert TO FILE = '/var/opt/mssql/data/dbm_cert.cer' WITH PRIVATE KEY (FILE = '/var/opt/mssql/data/dbm_cert.pvk', ENCRYPTION BY PASSWORD = 'Cert#Pvk2026!');"
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) 'daglab-cert'
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
docker cp daglab-agnode1:/var/opt/mssql/data/dbm_cert.cer "$tmp\dbm_cert.cer"
docker cp daglab-agnode1:/var/opt/mssql/data/dbm_cert.pvk "$tmp\dbm_cert.pvk"
docker cp "$tmp\dbm_cert.cer" daglab-agnode2:/var/opt/mssql/data/dbm_cert.cer
docker cp "$tmp\dbm_cert.pvk" daglab-agnode2:/var/opt/mssql/data/dbm_cert.pvk
docker exec -u root daglab-agnode2 chown mssql:mssql /var/opt/mssql/data/dbm_cert.cer /var/opt/mssql/data/dbm_cert.pvk
Remove-Item -LiteralPath $tmp -Recurse -Force

& $q $n2 @"
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'dbm_login') CREATE LOGIN dbm_login WITH PASSWORD = 'Dbm#Login2026!';
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'dbm_user') CREATE USER dbm_user FOR LOGIN dbm_login;
IF NOT EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE name = '##MS_DatabaseMasterKey##') CREATE MASTER KEY ENCRYPTION BY PASSWORD = 'Master#Key2026!';
IF NOT EXISTS (SELECT 1 FROM sys.certificates WHERE name = 'dbm_cert')
    CREATE CERTIFICATE dbm_cert AUTHORIZATION dbm_user FROM FILE = '/var/opt/mssql/data/dbm_cert.cer'
    WITH PRIVATE KEY (FILE = '/var/opt/mssql/data/dbm_cert.pvk', DECRYPTION BY PASSWORD = 'Cert#Pvk2026!');
"@

foreach ($n in $n1, $n2)
{
	& $q $n @"
IF NOT EXISTS (SELECT 1 FROM sys.database_mirroring_endpoints)
    CREATE ENDPOINT hadr_endpoint STATE = STARTED AS TCP (LISTENER_PORT = 5022)
    FOR DATABASE_MIRRORING (ROLE = ALL, AUTHENTICATION = CERTIFICATE dbm_cert, ENCRYPTION = REQUIRED ALGORITHM AES);
GRANT CONNECT ON ENDPOINT::hadr_endpoint TO dbm_login;
"@
}

# node1: Datenbanken + AG1
& $q $n1 @"
IF DB_ID('DagDb1') IS NULL CREATE DATABASE DagDb1;
IF DB_ID('DagDb2') IS NULL CREATE DATABASE DagDb2;
ALTER DATABASE DagDb1 SET RECOVERY FULL; ALTER DATABASE DagDb2 SET RECOVERY FULL;
"@
& $q $n1 "IF OBJECT_ID('DagDb1.dbo.Ping') IS NULL EXEC DagDb1.sys.sp_executesql N'CREATE TABLE dbo.Ping (Id int IDENTITY PRIMARY KEY, At datetime2 DEFAULT SYSDATETIME(), Note nvarchar(100))';"
& $q $n1 "IF OBJECT_ID('DagDb2.dbo.Ping') IS NULL EXEC DagDb2.sys.sp_executesql N'CREATE TABLE dbo.Ping (Id int IDENTITY PRIMARY KEY, At datetime2 DEFAULT SYSDATETIME(), Note nvarchar(100))';"
& $q $n1 "BACKUP DATABASE DagDb1 TO DISK = '/var/opt/mssql/data/DagDb1.bak' WITH INIT; BACKUP DATABASE DagDb2 TO DISK = '/var/opt/mssql/data/DagDb2.bak' WITH INIT;"
& $q $n1 @"
IF NOT EXISTS (SELECT 1 FROM sys.availability_groups WHERE name = 'AG1')
    CREATE AVAILABILITY GROUP AG1 WITH (CLUSTER_TYPE = NONE) FOR DATABASE DagDb1
    REPLICA ON N'agnode1' WITH (ENDPOINT_URL = N'tcp://agnode1:5022', AVAILABILITY_MODE = ASYNCHRONOUS_COMMIT,
        FAILOVER_MODE = MANUAL, SEEDING_MODE = AUTOMATIC, SECONDARY_ROLE (ALLOW_CONNECTIONS = ALL));
"@
# node2: leere AG2
& $q $n2 @"
IF NOT EXISTS (SELECT 1 FROM sys.availability_groups WHERE name = 'AG2')
    CREATE AVAILABILITY GROUP AG2 WITH (CLUSTER_TYPE = NONE)
    FOR REPLICA ON N'agnode2' WITH (ENDPOINT_URL = N'tcp://agnode2:5022', AVAILABILITY_MODE = ASYNCHRONOUS_COMMIT,
        FAILOVER_MODE = MANUAL, SEEDING_MODE = AUTOMATIC, SECONDARY_ROLE (ALLOW_CONNECTIONS = ALL));
"@
Write-Host 'Labor bereit: AG1 auf localhost,14341 (agnode1), AG2 auf localhost,14342 (agnode2). sa / TestPassword123!'
