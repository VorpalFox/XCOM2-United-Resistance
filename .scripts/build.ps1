Param(
    [string] $srcDirectory, # the path that contains the mod's .XCOM_sln
    [string] $sdkPath,      # the path to the SDK installation ending in "XCOM 2 War of the Chosen SDK"
    [string] $gamePath,     # the path to the XCOM 2 installation ending in "XCom2-WarOfTheChosen"
    [string] $config        # build configuration
)

$ScriptDirectory = Split-Path $MyInvocation.MyCommand.Path
$common = Join-Path -Path $ScriptDirectory "X2ModBuildCommon\build_common.ps1"
Write-Host "Sourcing $common"
. ($common)

$builder = [BuildProject]::new("UnitedResistance", $srcDirectory, $sdkPath, $gamePath)

# Compile against the Community Highlander sources (uncomment when we start using CHL hooks):
# $builder.IncludeSrc("$srcDirectory\reference\X2WOTCCommunityHighlander\X2WOTCCommunityHighlander\Src")

switch ($config)
{
    "debug" {
        $builder.EnableDebug()
    }
    "default" {
        # Nothing special
    }
    "" { ThrowFailure "Missing build configuration" }
    default { ThrowFailure "Unknown build configuration $config" }
}

# Build id of this build (UR_BuildInfo.uc, not in git): the host refuses a player running another build. Here rather
# than in build.cmd so that ModBuddy's builds (Tools > Publish) get it too.
& (Join-Path $srcDirectory "tools\write_build_info.ps1") -Root $srcDirectory

$builder.InvokeBuild()
