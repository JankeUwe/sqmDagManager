<#
	===========================================================================
	 Module Manifest
	-------------------------------------------------------------------------
	 Module Name: sqmDagManager
	===========================================================================
#>

@{
	RootModule			   = 'sqmDagManager.psm1'
	ModuleVersion		   = '0.1.6.0'
	GUID				   = '4f0c7d3e-9b61-4a8e-a5d2-2e7c1b9f6a34'
	Author				   = 'Uwe Janke'
	CompanyName		       = 'dtcSoftware'
	Copyright			   = '(c) 2026 Uwe Janke. MIT License.'
	Description		       = 'WinForms console for all Distributed AlwaysOn Availability Group operations: live status of both sides, prerequisite check, create, add databases, suspend/resume, planned failover and rollback without data loss, listener migration, availability/seeding mode, removal and reports. Uses the Distributed AG routines of sqmSQLTool.'
	PowerShellVersion	   = '5.1'
	DotNetFrameworkVersion = '4.5'
	CLRVersion			   = '4.0'
	ProcessorArchitecture  = 'None'

	FunctionsToExport	   = @(
		'Show-sqmDagManager'
		'Get-sqmDagStatus'
		'Set-sqmDistributedAvailabilityGroup'
		'Remove-sqmDistributedAvailabilityGroup'
		'Set-sqmDagDataMovement'
	)
	CmdletsToExport	       = @()
	VariablesToExport	   = @()
	AliasesToExport	       = @()

	PrivateData		       = @{
		PSData = @{
			Tags	   = @('SQLServer', 'AlwaysOn', 'AvailabilityGroup', 'DistributedAvailabilityGroup', 'DAG', 'Failover', 'Migration', 'WinForms', 'sqmSQLTool')
			LicenseUri = 'https://github.com/JankeUwe/sqmDagManager/blob/main/LICENSE'
			ProjectUri = 'https://github.com/JankeUwe/sqmDagManager'
		}
	}
}
