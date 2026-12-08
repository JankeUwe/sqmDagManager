# sqmDagManager

Part of the [powershelldba.de](https://www.powershelldba.de) SQL Server toolset by [Uwe Janke](https://www.powershelldba.de).

WinForms GUI for **Distributed Availability Groups** (DAG) in SQL Server. It covers the whole
life cycle in one window: check prerequisites, create the DAG, add databases, watch
synchronization, fail over (and back), move the listener, change availability and seeding
mode, remove the DAG and write health reports.

sqmDagManager does not bring its own DAG logic. Every action calls the tested routines of
[sqmSQLTool](https://github.com/JankeUwe/sqmSQLTool) (`New-sqmDistributedAvailabilityGroup`,
`Invoke-sqmDistributedFailover`, `Move-sqmAlwaysOnListener`, `Get-sqmDistributedAgHealth` and
others). The GUI adds the overview, plausibility checks, confirmations and a dry run on top.

Works in Windows PowerShell 5.1 (and PowerShell 7). Requires sqmSQLTool 1.9.254.0 or newer
and dbatools.

![sqmDagManager overview](docs/sqmDagManager-uebersicht.png)

**Handbook (German):** [docs/AdminHandbuch.md](docs/AdminHandbuch.md), as
[PDF](https://www.powershelldba.de/sqmdagmanager/downloads/sqmDagManager-Handbuch.pdf) ·
**Project page:** [powershelldba.de/sqmdagmanager](https://www.powershelldba.de/sqmdagmanager/)

## Start

```powershell
.\Start-sqmDagManager.cmd                        # straight from the folder, no install
Show-sqmDagManager                               # after Install.cmd (also adds a Start menu entry for all users, asks for UAC)
Show-sqmDagManager -SideA SQL01 -SideB SQL02     # with both sides prefilled
```

sqmSQLTool is searched in this order: `-SqmSQLToolPath`, environment variable
`SQMDAG_SQMSQLTOOL_PATH`, an already loaded module, the installed module, a sibling folder
`..\sqmSQLTool`. Versions older than 1.9.254.0 are skipped.

## What the GUI does

- **Two sides, one view.** Connect side A and side B (Windows or SQL authentication, the
  password is never stored). The tool works out which side is the global primary and which
  is the forwarder, for every DAG it finds, so the buttons always act on the right instance.
- **Overview**: DAG members with role, mode, connection and health; databases with
  synchronization state, log send and redo queue, lag in seconds; seeding progress.
  Optional auto refresh.
- **Setup**: prerequisite check through `Test-sqmDistributedAgMigrationPrerequisite`, T-SQL
  preview, then creation with automatic or manual seeding.
- **Databases**: add a database to the local AG and the DAG, suspend and resume data
  movement on the primary or the forwarder.
- **Failover**: readiness check (both members reachable, connection state, every database
  synchronizing and not suspended, send and redo queue below a limit), planned
  failover through `Invoke-sqmDistributedFailover` with optional automatic rollback and
  timeout (since sqmSQLTool 1.9.250.0 the function also waits until `last_commit_lsn` is
  equal on both sides, before and after the role change, and takes the old primary back if
  it is not), and a button to set both sides back to asynchronous commit.
- **Listener**: preparation, completion and move of the listener between the two clusters,
  with the direction prefilled from the current DAG roles.
- **Maintenance**: change availability mode and seeding mode on both members (script preview
  first), remove the DAG with a type-to-confirm dialog. Normal AGs are refused.
- **Reports**: DAG health report (TXT and HTML), AlwaysOn failover history, JSON export of
  the current status.
- **Dry run**: every action can run with `-WhatIf` first. Actions run in the background,
  progress and results go to the log panel and to `%APPDATA%\sqmDagManager\logs`.

## Script use

The module also exports the building blocks the GUI uses that are not part of sqmSQLTool:

| Function | Purpose |
|---|---|
| `Get-sqmDagStatus` | Server, AG, DAG, database and seeding status of one instance as an object |
| `Set-sqmDistributedAvailabilityGroup` | Availability mode and/or seeding mode for both DAG members |
| `Remove-sqmDistributedAvailabilityGroup` | Drop a DAG on both sides, refuses normal AGs |
| `Set-sqmDagDataMovement` | `SET HADR SUSPEND / RESUME` for one database |

The three changing functions support `-WhatIf` and `-Confirm`; `Set-sqmDistributedAvailabilityGroup`
and `Remove-sqmDistributedAvailabilityGroup` also have `-ScriptOnly` to return the T-SQL only.

## Tests

`Tests\Test-sqmDagManager.ps1` runs offline checks and, with `-SqlInstanceA/-SqlInstanceB`,
the full life cycle against a lab: create, add database, data flow, mode change, failover and
failback, suspend and resume, reports, removal, plus a GUI run that drives every tab.
`Tests\Lab` holds a Docker Compose file and `New-DagLab.ps1` for two SQL Server 2022
containers with clusterless AGs (CLUSTER_TYPE=NONE).

What the lab cannot show: a clusterless DAG never reports SYNCHRONIZED, so the success path
of `Invoke-sqmDistributedFailover` is covered only up to its own safety abort; the role
switch itself is tested with the equivalent T-SQL, and the commit-LSN check including its
revert path (`SET ROLE`, then `FORCE_FAILOVER` on the old primary) was tested live. The listener functions need a Windows
Server Failover Cluster and were tested only for input validation and UI flow.

## License

MIT, see [LICENSE](LICENSE).
