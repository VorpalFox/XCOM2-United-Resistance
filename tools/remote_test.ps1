# (dev) Working from another PC: brings the branch up to date, builds the mod if this commit was not built yet,
# runs the automated test(s), pushes the results to the "results" branch (folder test/): the output of autotest.ps1
# and the useful lines of every game's Launch.log (host and Sandboxie clients). See remote_test.cmd.
#
#   remote_test.cmd [branch]    the runs listed in tools\remote_test_args.txt (one per line, autotest.ps1 arguments)

param(
    [string]$Branch = ""
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "remote_common.ps1")

# Lines kept from a Launch.log: the mod's channel, script warnings and errors.
$LogPattern = "UnitedResistance|ScriptWarning|Error|Critical|Crash|Assert"

$commit = Update-Branch $Branch
$outDir = New-OutDir "test"

# Not built yet (or built from another commit): build first, the test must run this code.
$lastBuild = if (Test-Path $LastBuildFile) { (Get-Content $LastBuildFile -TotalCount 1).Trim() } else { "" }
if ($lastBuild -ne $commit) {
    $code = Invoke-Build $outDir "default"
    if ($code -ne 0) {
        Publish-Results $outDir "test" "Test $(Get-CurrentBranch) @ $commit : build failed ($code)"
        exit $code
    }
}

# The runs: the lines of remote_test_args.txt ("standard" = no argument).
$runs = @()
foreach ($line in Get-Content (Join-Path $PSScriptRoot "remote_test_args.txt")) {
    $line = $line.Trim()
    if ($line -eq "" -or $line.StartsWith("#")) { continue }
    if ($line -eq "standard") { $line = "" }
    $runs += $line
}

$userGameDir = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "My Games\XCOM2 War of the Chosen\XComGame"
$sandboxBase = "C:\Sandbox\$env:USERNAME"
$summary = @("branch=$(Get-CurrentBranch)", "commit=$commit")

for ($i = 0; $i -lt $runs.Count; $i++) {
    $run = $i + 1
    $runArgs = $runs[$i]
    Write-Host ""
    Write-Host "=== Run $run / $($runs.Count): autotest.ps1 $runArgs (several minutes, the games open by themselves) ==="
    $start = Get-Date
    $log = Join-Path $outDir ("run{0}_autotest.log" -f $run)
    $code = Invoke-Logged "powershell -NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\autotest.ps1`" $runArgs" $log

    # Useful lines of the Launch.log written by this run (host, then each Sandboxie box).
    $logs = @([pscustomobject]@{ Name = "host"; Path = Join-Path $userGameDir "Logs\Launch.log" })
    if (Test-Path $sandboxBase) {
        foreach ($box in Get-ChildItem $sandboxBase -Directory) {
            $logs += [pscustomobject]@{
                Name = "client_" + $box.Name
                Path = Join-Path $box.FullName "user\current\Documents\My Games\XCOM2 War of the Chosen\XComGame\Logs\Launch.log"
            }
        }
    }
    foreach ($entry in $logs) {
        if ((Test-Path $entry.Path) -and (Get-Item $entry.Path).LastWriteTime -ge $start) {
            Select-String -Path $entry.Path -Pattern $LogPattern | ForEach-Object { $_.Line } |
                Set-Content -Encoding UTF8 (Join-Path $outDir ("run{0}_{1}_launch.log" -f $run, $entry.Name))
        }
    }

    $results = @(Select-String -Path $log -Pattern "AUTOTEST RESULT" | ForEach-Object { $_.Line.Trim() })
    Write-Host ("Run $run exit code $code. " + ($results -join " | "))
    $summary += "run$run args=$runArgs exitcode=$code minutes=$([math]::Round(((Get-Date) - $start).TotalMinutes, 1))"
    $summary += $results | ForEach-Object { "run$run $_" }
}

$summary | Set-Content -Encoding UTF8 (Join-Path $outDir "test_info.txt")
Publish-Results $outDir "test" "Test $(Get-CurrentBranch) @ $commit : $($runs.Count) run(s)"
