<#
	===========================================================================
	 Module Name: sqmDagManager
	 GUI fuer alle Vorgaenge rund um Distributed AlwaysOn Availability Groups.
	 Die DAG-Routinen selbst kommen aus sqmSQLTool.
	===========================================================================
#>

$script:damModuleVersion = '0.1.0.0'
$script:damModuleRoot    = $PSScriptRoot
# Letzte Verbindungsangaben der GUI (ohne Kennwort)
$script:damConfigPath    = Join-Path $env:APPDATA 'sqmDagManager\config.json'
# Zustand der (einen) offenen GUI-Instanz - Event-Handler laufen im Modul-Kontext
$script:damUi            = $null

# Farbpalette (Private\damTheme.ps1) braucht die Typen schon beim Laden
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$PublicPath  = Join-Path $PSScriptRoot 'Public'
$PrivatePath = Join-Path $PSScriptRoot 'Private'

Get-ChildItem -Path $PrivatePath -Filter *.ps1 -ErrorAction SilentlyContinue | ForEach-Object { . $_.FullName }
Get-ChildItem -Path $PublicPath -Filter *.ps1 -ErrorAction SilentlyContinue | ForEach-Object { . $_.FullName }

# sqmSQLTool (und damit dbatools) wird NICHT beim Import geladen, damit die GUI sofort erscheint:
# die GUI laedt es in ihren Hintergrund-Runspaces, die Kommandozeilen-Funktionen per
# Initialize-damDependency beim ersten Aufruf.

# Export wird ausschliesslich durch FunctionsToExport in sqmDagManager.psd1 gesteuert.
