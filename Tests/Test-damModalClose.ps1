<#
.SYNOPSIS
    Hilfsskript fuer Test-sqmDagManager.ps1: oeffnet das Fenster modal (ShowDialog, wie beim Anwender),
    fuellt die Datenbankliste, wechselt auf den Reiter Databases und schliesst das Fenster wieder.

.DESCRIPTION
    Regressionstest (behoben in 0.1.4.0): DarkMode_Explorer auf der CheckedListBox liess ShowDialog bei gefuellter
    Liste nie zurueckkehren. Laeuft in einem eigenen Prozess (STA); ein Waechter beendet ihn mit Exit-Code 3,
    falls ShowDialog nicht innerhalb von 30 Sekunden zurueckkehrt. Exit 0 = Fenster liess sich schliessen.
    Die Konfiguration des Anwenders bleibt unberuehrt (eigener Konfigurationspfad im TEMP-Verzeichnis).
#>
param ([Parameter(Mandatory)][string]$ModuleRoot)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$mod = Import-Module (Join-Path $ModuleRoot 'sqmDagManager.psd1') -Force -PassThru
& $mod { $script:damConfigPath = Join-Path $env:TEMP "damModalClose-$PID.json" }
if (-not ('DamModalCloseWatchdog' -as [type]))
{
	Add-Type 'public static class DamModalCloseWatchdog { static volatile bool armed; public static void Start(int ms) { armed = true; var t = new System.Threading.Thread(() => { System.Threading.Thread.Sleep(ms); if (armed) { System.Console.Out.WriteLine("HANG: ShowDialog did not return"); System.Console.Out.Flush(); System.Environment.Exit(3); } }); t.IsBackground = true; t.Start(); } public static void Stop() { armed = false; } }'
}
$global:damModalStep = 0
$global:damModalMod = $mod
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 1500
$timer.Add_Tick({
		$global:damModalStep++
		if ($global:damModalStep -eq 1)
		{
			& $global:damModalMod {
				$u = $script:damUi
				$u.NoDialogs = $true
				$walk = { param ($c) if ($c -is [System.Windows.Forms.TabControl]) { $c }; foreach ($k in $c.Controls) { & $walk $k } }
				$tc = @(& $walk $u.Form)[0]
				foreach ($pg in $tc.TabPages) { if ($pg.Text -eq 'Databases') { $tc.SelectedTab = $pg } }
				foreach ($n in 1..15) { [void]$u.DbList.Items.Add("Db$n  (AG AG1)") }
				$u.DbList.SetItemChecked(1, $true)
				$u.DbList.TopIndex = 5
				[Console]::Out.WriteLine("filled: $($u.DbList.Items.Count)")
			}
		}
		elseif ($global:damModalStep -eq 3)
		{
			$this.Stop()
			& $global:damModalMod { $script:damUi.Form.Close() }
		}
	})
[DamModalCloseWatchdog]::Start(30000)
$timer.Start()
Show-sqmDagManager -SideA 'modaltest-a' -SideB 'modaltest-b'
[DamModalCloseWatchdog]::Stop()
Remove-Item -LiteralPath (Join-Path $env:TEMP "damModalClose-$PID.json") -ErrorAction SilentlyContinue
[Console]::Out.WriteLine('RETURNED')
exit 0
