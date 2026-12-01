# (dev) Automated co-op test: runs a host game and a client game (Sandboxie) on this PC,
# lets the mod play the test scenario (UR_AutoTest), then prints the results of both logs.
#
#   powershell -ExecutionPolicy Bypass -File tools\autotest.ps1 [-SaveFile save_UR_Test] [-TimeoutMinutes 15]
#
# Requirements: the mod built and deployed (build.cmd), Steam running, both games closed,
# a Sandboxie box (default "XCOM") able to run the game, and a tactical save made at the
# start of an XCOM turn (default "save_UR_Test", in the host's SaveData folder).
# See docs/DEVELOPMENT.md.

param(
    [string]$SaveFile = "save_UR_Test",
    [int]$TimeoutMinutes = 15,
    [string]$GamePath = "C:\Program Files (x86)\Steam\steamapps\common\XCOM 2\XCom2-WarOfTheChosen",
    [string]$BoxName = "XCOM",
    [string]$SandboxRoot = "",
    [string]$SandboxieStart = "C:\Program Files\Sandboxie-Plus\Start.exe",
    [string]$GameArgs = "-allowconsole -log -review -noRedscreens",
    [string]$ScreenshotDir = "",
    [int]$ScreenshotSeconds = 20
)

$ErrorActionPreference = "Stop"

$userGameDir = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "My Games\XCOM2 War of the Chosen\XComGame"
if ($SandboxRoot -eq "") { $SandboxRoot = "C:\Sandbox\$env:USERNAME\$BoxName" }
# Sandboxie keeps its own copy of the user's Documents and of any file written in the box.
$sandboxUserGameDir = Join-Path $SandboxRoot "user\current\Documents\My Games\XCOM2 War of the Chosen\XComGame"
$gamePathInBox = Join-Path $SandboxRoot ("drive\" + $GamePath.Substring(0, 1) + $GamePath.Substring(2))

$exe = Join-Path $GamePath "Binaries\Win64\XCom2.exe"
$testIniName = "XComUnitedResistanceTest.ini"
$hostTestIni = Join-Path $GamePath "XComGame\Mods\UnitedResistance\Config\$testIniName"
$clientTestIni = Join-Path $gamePathInBox "XComGame\Mods\UnitedResistance\Config\$testIniName"
$generatedInis = @((Join-Path $userGameDir "Config\$testIniName"), (Join-Path $sandboxUserGameDir "Config\$testIniName"))
$hostLog = Join-Path $userGameDir "Logs\Launch.log"
$clientLog = Join-Path $sandboxUserGameDir "Logs\Launch.log"

function Remove-TestConfig {
    foreach ($f in @($hostTestIni, $clientTestIni) + $generatedInis) {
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
        "MaxSeconds=$($TimeoutMinutes * 60 - 30)"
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
if (Get-Process XCom2 -ErrorAction SilentlyContinue) { throw "XCOM 2 is already running: close both games first." }
if (-not (Test-Path $exe)) { throw "Game not found: $exe" }
if (-not (Test-Path $SandboxieStart)) { throw "Sandboxie Start.exe not found: $SandboxieStart" }
if (-not (Test-Path (Join-Path $userGameDir "SaveData\$SaveFile"))) { throw "Save not found: $SaveFile (in $userGameDir\SaveData)" }

# --- Test config (host and client get different files thanks to the sandbox overlay) ---
$validUntil = (Get-Date).AddMinutes($TimeoutMinutes + 5).ToString("yyyyMMddHHmm")
Remove-TestConfig
Write-TestConfig $hostTestIni "host" $validUntil
Write-TestConfig $clientTestIni "client" $validUntil

$hostProc = $null
try {
    Write-Host "Starting the host..."
    $hostProc = Start-Process -FilePath $exe -ArgumentList $GameArgs -PassThru
    Start-Sleep -Seconds 5
    Write-Host "Starting the client in the '$BoxName' sandbox..."
    Start-Process -FilePath $SandboxieStart -ArgumentList "/box:$BoxName `"$exe`" $GameArgs" | Out-Null

    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    $nextShot = (Get-Date).AddSeconds(60)
    $shot = 0
    Start-Sleep -Seconds 20
    while ((Get-Date) -lt $deadline) {
        if (-not (Get-Process XCom2 -ErrorAction SilentlyContinue)) { break }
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
foreach ($pair in @(@("HOST", $hostLog), @("CLIENT", $clientLog))) {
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
