# (dev) Automated co-op test: runs a host game and 1 to 3 client games (one Sandboxie box each) on
# this PC, lets the mod play the test scenario (UR_AutoTest), then prints the results of every log.
#
#   powershell -ExecutionPolicy Bypass -File tools\autotest.ps1 [-Clients 1] [-Latecomer] [-HostInMission] [-MissionEnd] [-LoadInMission] [-CampaignEnd] [-FromAvenger] [-ContentDiff] [-SaveFile save_UR_Test] [-TimeoutMinutes 15]
#
# Requirements: the mod built and deployed (build.cmd), Steam running, every game closed,
# one Sandboxie box per client (default "XCOM", then "XCOM2", "XCOM3") able to run the game, and a
# tactical save made at the start of an XCOM turn (default "save_UR_Test", in the host's SaveData folder).
# See docs/DEVELOPMENT.md.

param(
    [string]$SaveFile = "save_UR_Test",
    [int]$TimeoutMinutes = 15,
    [int]$Clients = 1,
    [switch]$Latecomer,
    [switch]$HostInMission,
    [switch]$MissionEnd,
    [switch]$LoadInMission,
    [switch]$CampaignEnd,
    [switch]$FromAvenger,
    [switch]$ContentDiff,
    [string]$GamePath = "C:\Program Files (x86)\Steam\steamapps\common\XCOM 2\XCom2-WarOfTheChosen",
    [string[]]$BoxNames = @("XCOM", "XCOM2", "XCOM3"),
    [string]$SandboxBase = "",
    [string]$SandboxieStart = "C:\Program Files\Sandboxie-Plus\Start.exe",
    [string]$GameArgs = "-allowconsole -log -review -noRedscreens",
    [string]$ScreenshotDir = "",
    [int]$ScreenshotSeconds = 20
)

$ErrorActionPreference = "Stop"

if ($Clients -lt 1 -or $Clients -gt 3) { throw "-Clients must be 1, 2 or 3 (4 players at most)." }
$numBoxes = $Clients + $(if ($Latecomer) { 1 } else { 0 })
if ($BoxNames.Count -lt $numBoxes) { throw "Not enough Sandboxie boxes in -BoxNames for $numBoxes clients." }
$userGameDir = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "My Games\XCOM2 War of the Chosen\XComGame"
if ($SandboxBase -eq "") { $SandboxBase = "C:\Sandbox\$env:USERNAME" }

$exe = Join-Path $GamePath "Binaries\Win64\XCom2.exe"
$testIniName = "XComUnitedResistanceTest.ini"
$hostTestIni = Join-Path $GamePath "XComGame\Mods\UnitedResistance\Config\$testIniName"
$hostLog = Join-Path $userGameDir "Logs\Launch.log"
$generatedInis = @(Join-Path $userGameDir "Config\$testIniName")

# One entry per client. Sandboxie keeps, per box, its own copy of the user's Documents and of any file
# written in the box: each client reads its own test config and writes its own log.
# -Latecomer: one more client, in the next box, started once the host has shared the mission (it joins it during the mission).
$clientBoxes = @()
for ($i = 0; $i -lt $numBoxes; $i++) {
    $root = Join-Path $SandboxBase $BoxNames[$i]
    $boxUserGameDir = Join-Path $root "user\current\Documents\My Games\XCOM2 War of the Chosen\XComGame"
    $gamePathInBox = Join-Path $root ("drive\" + $GamePath.Substring(0, 1) + $GamePath.Substring(2))
    $clientBoxes += [pscustomobject]@{
        Name    = $BoxNames[$i]
        Role    = $(if ($i -lt $Clients) { "client" } else { "latecomer" })
        TestIni = Join-Path $gamePathInBox "XComGame\Mods\UnitedResistance\Config\$testIniName"
        Log     = Join-Path $boxUserGameDir "Logs\Launch.log"
    }
    $generatedInis += Join-Path $boxUserGameDir "Config\$testIniName"
}

function Remove-TestConfig {
    foreach ($f in @($hostTestIni) + @($clientBoxes | ForEach-Object { $_.TestIni }) + $generatedInis) {
        if (Test-Path $f) { Remove-Item $f -Force }
    }
}

function Write-TestConfig([string]$Path, [string]$Role, [string]$ValidUntil) {
    New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null
    @(
        "[UnitedResistance.UR_AutoTest]",
        "Role=$Role",
        "SaveFile=$SaveFile",
        "ValidUntil=$ValidUntil",
        "HostAddress=127.0.0.1",
        "MaxSeconds=$($TimeoutMinutes * 60 - 30)",
        "NumClients=$Clients",
        "NumLatecomers=$(if ($Latecomer) { 1 } else { 0 })",
        "HostInMission=$(if ($HostInMission) { 'True' } else { 'False' })",
        "MissionEnd=$(if ($MissionEnd -or $LoadInMission -or $CampaignEnd -or $FromAvenger) { 'True' } else { 'False' })",
        "CampaignEnd=$(if ($CampaignEnd -or $FromAvenger) { 'True' } else { 'False' })",
        "FromAvenger=$(if ($FromAvenger) { 'True' } else { 'False' })",
        "LoadInMission=$(if ($LoadInMission) { 'True' } else { 'False' })",
        "FakeContentDiff=$(if ($ContentDiff) { 'True' } else { 'False' })"
    ) | Set-Content -Path $Path -Encoding ASCII
}

function Save-Screenshot([string]$Path) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bitmap = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.CopyFromScreen($bounds.Left, $bounds.Top, 0, 0, $bitmap.Size)
    $bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Jpeg)
    $graphics.Dispose(); $bitmap.Dispose()
}

# --- Checks ---
if (Get-Process XCom2 -ErrorAction SilentlyContinue) { throw "XCOM 2 is already running: close every game first." }
if (-not (Test-Path $exe)) { throw "Game not found: $exe" }
if (-not (Test-Path $SandboxieStart)) { throw "Sandboxie Start.exe not found: $SandboxieStart" }
if (-not (Test-Path (Join-Path $userGameDir "SaveData\$SaveFile"))) { throw "Save not found: $SaveFile (in $userGameDir\SaveData)" }

# --- Test config (the host and each client get different files thanks to the sandbox overlay) ---
$validUntil = (Get-Date).AddMinutes($TimeoutMinutes + 5).ToString("yyyyMMddHHmm")
Remove-TestConfig
Write-TestConfig $hostTestIni "host" $validUntil
foreach ($box in $clientBoxes) { Write-TestConfig $box.TestIni $box.Role $validUntil }

$hostProc = $null
try {
    Write-Host "Starting the host..."
    $hostProc = Start-Process -FilePath $exe -ArgumentList $GameArgs -PassThru
    foreach ($box in ($clientBoxes | Where-Object { $_.Role -eq "client" })) {
        Start-Sleep -Seconds 5
        Write-Host "Starting a client in the '$($box.Name)' sandbox..."
        Start-Process -FilePath $SandboxieStart -ArgumentList "/box:$($box.Name) `"$exe`" $GameArgs" | Out-Null
    }

    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    $nextShot = (Get-Date).AddSeconds(60)
    $shot = 0
    $lateBox = $clientBoxes | Where-Object { $_.Role -eq "latecomer" } | Select-Object -First 1
    Start-Sleep -Seconds 20
    while ((Get-Date) -lt $deadline) {
        if (-not (Get-Process XCom2 -ErrorAction SilentlyContinue)) { break }
        # The latecomer starts once the host has shared the mission.
        if ($null -ne $lateBox -and (Test-Path $hostLog) -and
            (Select-String -Path $hostLog -Pattern "shared automatically" -SimpleMatch -Quiet)) {
            Write-Host "Mission launched: starting the latecomer in the '$($lateBox.Name)' sandbox..."
            Start-Process -FilePath $SandboxieStart -ArgumentList "/box:$($lateBox.Name) `"$exe`" $GameArgs" | Out-Null
            $lateBox = $null
        }
        if ($ScreenshotDir -ne "" -and (Get-Date) -ge $nextShot) {
            New-Item -ItemType Directory -Force $ScreenshotDir | Out-Null
            $shot++
            try { Save-Screenshot (Join-Path $ScreenshotDir ("shot_{0:D3}.jpg" -f $shot)) } catch { Write-Host "Screenshot failed: $_" }
            $nextShot = (Get-Date).AddSeconds($ScreenshotSeconds)
        }
        Start-Sleep -Seconds 2
    }
    if (Get-Process XCom2 -ErrorAction SilentlyContinue) {
        Write-Host "TIMEOUT: killing the games."
        Get-Process XCom2 -ErrorAction SilentlyContinue | Stop-Process -Force
        Start-Sleep -Seconds 3
    }
}
finally {
    Remove-TestConfig
}

# --- Results ---
$logs = @(, @("HOST", $hostLog))
foreach ($box in $clientBoxes) { $logs += , @("$($box.Role.ToUpper()) $($box.Name)", $box.Log) }
foreach ($pair in $logs) {
    Write-Host ""
    Write-Host "===== $($pair[0]) ($($pair[1])) ====="
    if (Test-Path $pair[1]) {
        # Camera lines ("AUTOTEST CAMERA t=...") are many: only their summary is printed, read the log for details.
        Select-String -Path $pair[1] -Pattern "AUTOTEST (?!CAMERA t=)|Client action|Client end turn|Host: |WARNING|ERROR: " -Encoding Default |
            ForEach-Object { $_.Line }
    } else {
        Write-Host "(no log)"
    }
}
