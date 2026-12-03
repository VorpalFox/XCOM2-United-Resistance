# (dev) Working from another PC: brings the branch up to date, builds the mod, pushes the build log to the
# "results" branch (folder build/). See remote_build.cmd.
#
#   remote_build.cmd [branch] [debug]

param(
    [string]$Branch = "",
    [string]$Config = "default"
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "remote_common.ps1")

$commit = Update-Branch $Branch
$outDir = New-OutDir "build"
$code = Invoke-Build $outDir $Config
Publish-Results $outDir "build" "Build $(Get-CurrentBranch) @ $commit : exit $code"
exit $code
