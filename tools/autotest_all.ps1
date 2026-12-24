# (dev) Pre-release series: runs tools\autotest.ps1 once per scenario, one after the other, and prints one report.
#
#   powershell -ExecutionPolicy Bypass -File tools\autotest_all.ps1 [-Only Standard,FromAvenger] [-OutDir <folder>]
#
# Requirements: those of autotest.ps1 (CONTRIBUTING.md, "Testing"), and the saves each scenario names below, in the
# host's SaveData folder. About 5 minutes per scenario, 12 for an Avenger one. Do not build while it runs: the build deploys the mod the games use.
#
# Options:
#   -Only     the scenarios to run, by name (the default: all of them but Standard and FromAvenger, whose whole scenario
#             player 2 already plays in FourPlayers / ContentDiff and AvengerThreePlayers; -Only runs them too).
#   -Area     Tactical or Strategy: only the scenarios that cover that part of the game (a mission; the Avenger), the
#             way to and from a mission belonging to both. To check a change that touches one part only: before a
#             release, the whole series.
#   -OutDir   where each run's output goes (per scenario: the script's output and every game's whole Launch.log; the
#             report). Default: a new folder in %TEMP%.
#   -Saves    the saves, by kind: Skirmish (a tactical save at the start of an XCOM turn), Hacking (the same, a soldier
#             next to a hackable object), CampaignMission (a campaign mission, at the start of an XCOM turn), FinalMission
#             (the same in a final mission: no end-of-mission or after-action screen), Avenger.
#
# A scenario passes when every game wrote its "AUTOTEST RESULT" line with 0 failed. A game without it (crash, timeout)
# fails the scenario. Exit code: 0 if all passed, 1 otherwise.

param(
    [string[]]$Only = @(),
    [ValidateSet("", "Tactical", "Strategy")][string]$Area = "",
    [string]$OutDir = "",
    [hashtable]$Saves = @{},
    [string[]]$BoxNames = @("XCOM", "XCOM2", "XCOM3"),
    [string]$SandboxBase = ""
)

$ErrorActionPreference = "Stop"

$saveNames = @{
    Skirmish        = "save_UR_Test"
    Hacking         = "save_UR_Test_Piratage_1"
    CampaignMission = "save_UR_Test_CMissionSauvetage"
    FinalMission = "save_UR_Test_CMission"
    Avenger         = "save_UR_Test_Geoscape"
}
foreach ($key in $Saves.Keys) { $saveNames[$key] = $Saves[$key] }

# Name, arguments of autotest.ps1, number of games expected to report (host + clients + latecomer); the parts of the game it
# covers (-Area); Extra: only with -Only (its scenario is already played by player 2 of a bigger one).
$scenarios = @(
    @{ Name = "Standard";      Args = @("-SaveFile", $saveNames.Skirmish);                         Games = 2; Areas = @("Tactical"); Extra = $true },
    @{ Name = "Hacking";       Args = @("-SaveFile", $saveNames.Hacking, "-HostInMission", "-ClientLogReport");       Games = 2; Areas = @("Tactical") },
    @{ Name = "FourPlayers";   Args = @("-SaveFile", $saveNames.Skirmish, "-Clients", "2", "-Latecomer"); Games = 4; Areas = @("Tactical") },
    @{ Name = "MissionEnd";    Args = @("-SaveFile", $saveNames.Skirmish, "-MissionEnd", "-Clients", "2", "-TransferCancel"); Games = 3; Areas = @("Tactical", "Strategy") },
    @{ Name = "LoadInMission"; Args = @("-SaveFile", $saveNames.Skirmish, "-LoadInMission");       Games = 2; Areas = @("Tactical", "Strategy") },
    @{ Name = "CampaignEnd";   Args = @("-SaveFile", $saveNames.CampaignMission, "-CampaignEnd");  Games = 2; Areas = @("Tactical", "Strategy") },
    @{ Name = "PincerFlank";   Args = @("-SaveFile", $saveNames.FinalMission, "-HostInMission", "-PincerFlank"); Games = 2; Areas = @("Tactical") },
    @{ Name = "CampaignEndFinal"; Args = @("-SaveFile", $saveNames.FinalMission, "-CampaignEnd");  Games = 2; Areas = @("Tactical", "Strategy") },
    @{ Name = "FromAvenger";   Args = @("-SaveFile", $saveNames.Avenger, "-FromAvenger", "-TimeoutMinutes", "20");          Games = 2; Areas = @("Strategy"); Extra = $true },
    @{ Name = "AvengerThreePlayers"; Args = @("-SaveFile", $saveNames.Avenger, "-FromAvenger", "-Clients", "2", "-TimeoutMinutes", "20"); Games = 3; Areas = @("Strategy") },
    @{ Name = "AvengerLatecomer"; Args = @("-SaveFile", $saveNames.Avenger, "-FromAvenger", "-Clients", "2", "-AvengerLatecomer", "-TimeoutMinutes", "12"); Games = 4; Areas = @("Strategy") },
    @{ Name = "SquadLatecomer"; Args = @("-SaveFile", $saveNames.Avenger, "-FromAvenger", "-Clients", "2", "-AvengerLatecomer", "-SquadLatecomer", "-TimeoutMinutes", "14"); Games = 4; Areas = @("Strategy") },
    @{ Name = "ContentDiff";   Args = @("-SaveFile", $saveNames.Skirmish, "-ContentDiff", "-HostQuits"); Games = 2; Areas = @("Tactical") },
    @{ Name = "MindControl";   Args = @("-SaveFile", $saveNames.Skirmish, "-MindControl");         Games = 2; Areas = @("Tactical") }
)
if ($Only.Count -gt 0) {
    $Only = @($Only | ForEach-Object { $_ -split "," } | Where-Object { $_ -ne "" }) # "-Only A,B" through powershell -File: one string
    $unknown = $Only | Where-Object { $_ -notin ($scenarios | ForEach-Object { $_.Name }) }
    if ($unknown) { throw "Unknown scenario(s): $($unknown -join ', '). Known: $(($scenarios | ForEach-Object { $_.Name }) -join ', ')" }
    $scenarios = $scenarios | Where-Object { $_.Name -in $Only }
} else {
    $scenarios = $scenarios | Where-Object { -not $_.Extra }
}
if ($Area -ne "") { $scenarios = @($scenarios | Where-Object { $Area -in $_.Areas }) }
if ($OutDir -eq "") { $OutDir = Join-Path $env:TEMP ("UR_autotest_" + (Get-Date -Format "yyyyMMdd_HHmm")) }
New-Item -ItemType Directory -Force $OutDir | Out-Null

$autotest = Join-Path $PSScriptRoot "autotest.ps1"
if ($SandboxBase -eq "") { $SandboxBase = "C:\Sandbox\$env:USERNAME" }
$logPath = "My Games\XCOM2 War of the Chosen\XComGame\Logs\Launch.log"
$gameLogs = @{ host = Join-Path ([Environment]::GetFolderPath("MyDocuments")) $logPath }
foreach ($box in $BoxNames) { $gameLogs[$box] = Join-Path $SandboxBase "$box\user\current\Documents\$logPath" }
$results = @()
$start = Get-Date
foreach ($scenario in $scenarios) {
    $outFile = Join-Path $OutDir "$($scenario.Name).log"
    Write-Host ("[{0:HH:mm}] {1}: autotest.ps1 {2}" -f (Get-Date), $scenario.Name, ($scenario.Args -join " "))
    $runStart = Get-Date
    & powershell -ExecutionPolicy Bypass -File $autotest @($scenario.Args) *> $outFile
    # every game's whole log written during this run (the next run overwrites them)
    foreach ($key in $gameLogs.Keys) {
        if ((Test-Path $gameLogs[$key]) -and (Get-Item $gameLogs[$key]).LastWriteTime -ge $runStart) {
            Copy-Item $gameLogs[$key] (Join-Path $OutDir "$($scenario.Name)_$($key)_Launch.log")
        }
    }
    $lines = Get-Content $outFile -Encoding Default
    $reports = @($lines | Select-String -Pattern "AUTOTEST RESULT \(([^)]*)\): (\d+) passed, (\d+) failed")
    $passed = ($reports | ForEach-Object { [int]$_.Matches[0].Groups[2].Value } | Measure-Object -Sum).Sum
    $failed = ($reports | ForEach-Object { [int]$_.Matches[0].Groups[3].Value } | Measure-Object -Sum).Sum
    $fails = @($lines | Select-String -Pattern "AUTOTEST FAIL: " | ForEach-Object { $_.Line -replace '^.*AUTOTEST FAIL: ', '' } | Select-Object -Unique)
    $missing = $scenario.Games - $reports.Count
    $results += [pscustomobject]@{
        Scenario = $scenario.Name
        Status   = $(if ($failed -eq 0 -and $missing -le 0) { "PASS" } else { "FAIL" })
        Passed   = [int]$passed
        Failed   = [int]$failed
        Missing  = [Math]::Max(0, $missing)
        Minutes  = [Math]::Round(((Get-Date) - $runStart).TotalMinutes, 1)
        Fails    = $fails
    }
    Write-Host ("          {0}: {1} passed, {2} failed, {3} game(s) without a result" -f $results[-1].Status, $passed, $failed, $results[-1].Missing)
}

# --- Report ---
$report = @()
$report += "United Resistance pre-release autotest, $(Get-Date -Format 'yyyy-MM-dd HH:mm'), commit $(git -C $PSScriptRoot rev-parse --short HEAD 2>$null)"
$report += "Total: $([Math]::Round(((Get-Date) - $start).TotalMinutes)) min. Outputs: $OutDir"
$report += ""
$report += ($results | Format-Table Scenario, Status, Passed, Failed, Missing, Minutes -AutoSize | Out-String).TrimEnd()
foreach ($r in ($results | Where-Object { $_.Status -eq "FAIL" })) {
    $report += ""
    $report += "$($r.Scenario):"
    if ($r.Missing -gt 0) { $report += "  - $($r.Missing) game(s) wrote no result (crash or timeout)" }
    foreach ($f in $r.Fails) { $report += "  - $f" }
}
$report | Set-Content -Path (Join-Path $OutDir "report.txt") -Encoding UTF8
Write-Host ""
$report | ForEach-Object { Write-Host $_ }
if ($results | Where-Object { $_.Status -eq "FAIL" }) { exit 1 }
exit 0
