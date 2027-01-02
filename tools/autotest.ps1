# (dev) Automated co-op test: runs a host game and 1 to 3 client games (one Sandboxie box each) on
# this PC, lets the mod play the test scenario (UR_AutoTest), then prints the results of every log.
#
#   powershell -ExecutionPolicy Bypass -File tools\autotest.ps1 [-Clients 1] [-Latecomer] [-AvengerLatecomer] [-HostInMission] [-MissionEnd] [-LoadInMission] [-HostQuits] [-TransferCancel] [-CampaignEnd] [-FromAvenger] [-FormedSquad] [-ModAbilities] [-NewCampaign] [-ContentDiff] [-MindControl] [-SaveFile save_UR_Test] [-TimeoutMinutes 15]
#
# Requirements: the mod built and deployed (build.cmd), Steam running, every game closed,
# one Sandboxie box per client (default "XCOM", then "XCOM2", "XCOM3") able to run the game, and a
# tactical save made at the start of an XCOM turn (default "save_UR_Test", in the host's SaveData folder).
# See CONTRIBUTING.md, "Testing".
#
# Options:
#   -SaveFile        the save the host loads.
#   -TimeoutMinutes  the games are killed after it; the mod's own watchdog quits 30 s before.
#   -Clients         1 to 3 clients, one Sandboxie box each (-BoxNames), started 5 s apart. The host waits for all of
#                    them in its session, on the main menu, before loading the save. Player 2 plays the full scenario;
#                    players 3 and 4 a short one.
#   -Latecomer       one more client, in the next box, started once the host's log shows the mission shared: it joins
#                    during the mission and must get it, with no soldier.
#   -AvengerLatecomer with -FromAvenger: one more client, in the next box, started with the others; it joins while they
#                    open the host's Avenger: its campaign waits for their Avengers to open (no connection lost), then it leaves.
#                    It leaves once it has the Avenger, and the host removes it (#138).
#   -SquadLatecomer  with -AvengerLatecomer: the latecomer joins later, once the host is on its squad screen (filled with
#                    the host's soldiers): its slots must no longer hold them.
#   -HostInMission   the host loads the save first, then hosts from the mission (URHost) instead of the HOST button, a help
#                    window open: the players get the mission without waiting for its click, and see it once loaded.
#   -MissionEnd      instead of the scenario: the host leaves the mission from the pause menu, the clients go back to the
#                    main menu and stay in the session (the host's server restarted if needed), the host loads the save
#                    again and the second mission is shared with every client.
#   -NoBigSquad      with -FromAvenger: Squad Size 0 and III not bought (the mission's own slots).
#   -SevenSlots      with -FromAvenger: Squad Size III only (one slot more than the mission's).
#   -SquadSlots 10   with -FromAvenger: a mod's squad size (#28), that many slots on the mission, a soldier in each; the
#                    whole squad must be on the map. Our bigger squads are blocked off then.
#   -FormedSquad     with -FromAvenger: a squad formed by a mod (#28; the test's own changes, or Long War of the Chosen's if it
#                    runs): edited, its slots by its soldiers' players, another one picked on the open screen, READY, left on
#                    the mission's spot at the Skyranger's arrival, a day or two pass, launched from its window: given up once,
#                    then everyone's READY.
#   -TwoSquads       with -FormedSquad: a second squad sent to another mission while the first one is away.
#   -LeaveAtReady    with -FormedSquad: the player leaves instead of its last READY: the mission starts without it.
#   -ModAbilities    on a mission save made with another mod that adds soldier classes (#28: Long War of the Chosen; the
#                    test fails at once, saying so, when no such mod is active). The soldiers get the mod's classes with every
#                    ability, its weapons and items; the client then the host use each of its abilities on the mod's enemies,
#                    both games compared after each one, with an enemy turn now and then. The "AUTOTEST ABILITY" lines
#                    name every ability and what became of it. About 30 s per use: a few classes at a time, -TimeoutMinutes 80.
#   -ModClasses A,B  with -ModAbilities: only these soldier classes.
#   -ModEnemies A,B  with -ModAbilities: these enemies (character templates, e.g. ViperKing) instead of the mod's. Without a mod that
#                    adds classes, the soldiers stay as they are and use all their attacks.
#   -EnemyTurns N    with -ModAbilities: no ability, N enemy turns in a row, our soldiers on overwatch, both games compared after each.
#   -ModSkip A,B     with -ModAbilities: without these abilities, done in another run ("attack with <item>" for an item).
#   -RandomPlay N    N actions drawn at random on a mission save (moves, abilities, soldiers given, ends of turn), by the host and
#                    the client, often at the same moment; both games compared after each round. -RandomSeed: the draws' seed
#                    (one of its own by default, written in the log). See UR_TestRandom.uc.
#   -FinalMission    with -FromAvenger: the squad screen of the save's final mission (its wounded soldiers warning).
#   -LoadInMission   with -MissionEnd: the host loads the save from the mission instead of leaving it. The host's loads
#                    of these scenarios go through the load screen, like a player (UR_UILoadGame).
#   -HostQuits       instead of the second mission: the host quits the game (pause menu, Quit game, Accept); the clients
#                    go back to their main menu, out of the session, told why, and do not join again.
#   -TransferCancel  the last client presses Cancel on its transfer screen on the way back; it leaves the session (out of
#                    it 10 s later), the host still hosts; the other clients go on with the second mission (one client: none).
#   -CampaignEnd     with -MissionEnd, on a campaign mission save: the host wins (EndBattle), confirms the mission summary
#                    (checked on the client too: shown with the host's, no combat interface under it), passes the
#                    Skyranger screen and the after-action report; the clients follow to the host's Avenger and must
#                    still be there 45 s later. A final mission ends the game instead: the test fails on it.
#   -FromAvenger     with -CampaignEnd, on an Avenger save: the clients get the host's Avenger and check it (read-only line,
#                    greyed controls on every strategy screen, a research and a proving ground project started by
#                    intents (notice, refusal), changes of their own soldiers applied by the host,
#                    reactive screens, dismissing and giving a soldier, bonds with one and two players, pop-ups opened
#                    with the host and closed freely); the host picks an ordinary mission on the geoscape (adds one if
#                    there is none), buys Squad Size III and IV and Pincer (#96: the GTS's squad sizes, then the squad's slots and
#                    the extra pawns checked on both sides), opens the squad screen, prepares the players' soldiers,
#                    everybody presses READY, the mission is shared (every enemy's HP bonus and Pincer rule checked on both sides, the militia's model and spawn tiles on the host); then
#                    as -CampaignEnd.
#                    With -Clients 2, first concurrency rounds: both players send conflicting intents at the same
#                    moment (two researches, the host's and a player's, one engineer or one slot, one black market
#                    item, one free room); the host's rules hold and every history ends the same.
#   -MindControl     during the scenario, the host mind-controls one of its soldiers the way the Community Highlander does
#                    it in multiplayer (#127): the soldier leaves the XCOM group, no XCOM turn is skipped, the next XCOM turn
#                    the control ends and the soldier is back in the XCOM group with its action points.
#   -ContentDiff     the client pretends one more mod and DLC, and one DLC less: the "different content" window shows
#                    once on each side.
#   -NewCampaign     the host's game alone: a new campaign from the game's difficulty screen, its first mission won, then the
#                    Avenger saved as -SaveFile (a name not used yet). For a mod that needs its own campaign (#28).
#   -SteamProbe      #108, the host's game alone, Steam logged on, UnitedResistance\SteamServerIdWatch running: HOST with
#                    Steam sockets, the box must wait (spinner), then show INVITE and the code without a manual step; the same
#                    hosting again; then without the code, the script asked for; then joining an account whose session has no
#                    code: the box waits for it, then says so. -ScreenshotDir shows each state of the box.
#   -ReportSpike     bug reports (issue #63), the host's game alone: in a mission, the history's bytes sent over raw TCP
#                    to a test server on 127.0.0.1:8099 (to start first), then opened again from them on the main menu;
#                    the real report (REPORT A BUG, consent, form, Confirm) to the same server, or with -ReportToWorker
#                    to the real report server (Config/XComGame.ini); the after-crash question at launch.
#   -PlotMap <map>   with -FromAvenger: the mission is on that map (another mod's, #28), of the first kind it allows.
#   -ModLooks        with -FromAvenger: the squad wears the accessories, face paints and voices of the mods that run and an
#                    outfit only the host's game knows: on the client, every soldier still has a body.
#   -LongMovie       with -FromAvenger, instead of its checks: a 98 s movie that holds the game, played on both games, then
#                    on the host's alone, then on the client's alone: nobody dropped. Then on the host's without telling
#                    the client: cut, it must come back by itself. Then the host's game is killed: noticed in 30 s or so.
#   -PincerFlank     #139, with -HostInMission: Flanking bought, the host puts a soldier of each player on both sides of
#                    a visible enemy; it must be Outflanked on both machines and the client keep running.
#                    At the end, the bigger missions tweak off then on: HP sitrep, XP of a kill, militia.
#   -ClientLogReport #63: once the clients are synchronized in the mission, the host sends a bug report to the test
#                    server (started and stopped here, its output printed at the end): it must carry each client's log.
#                    Then a client sends one: it must carry the host's and the other clients' logs, gathered by the host.
#   -ScreenshotDir   a full-screen screenshot every -ScreenshotSeconds (20 s). The whole desktop is captured.
#   -BoxNames, -GamePath, -SandboxBase, -SandboxieStart, -GameArgs   paths and launch options of this PC.
#
# Each game writes AUTOTEST PASS / FAIL / INFO lines and an "AUTOTEST RESULT" line to its Launch.log; the script prints
# them at the end. Camera changes are logged as AUTOTEST CAMERA lines on both sides (only their summary is printed).

param(
    [string]$SaveFile = "save_UR_Test",
    [int]$TimeoutMinutes = 15,
    [int]$Clients = 1,
    [switch]$Latecomer,
    [switch]$AvengerLatecomer,
    [switch]$SquadLatecomer,
    [switch]$HostInMission,
    [switch]$MissionEnd,
    [switch]$LoadInMission,
    [switch]$FinalMission,
    [switch]$NoBigSquad,
    [switch]$SevenSlots,
    [switch]$FormedSquad,
    [switch]$TwoSquads,
    [switch]$LeaveAtReady,
    [switch]$ModAbilities,
    [string]$ModClasses = "",
    [string]$ModSkip = "",
    [string]$ModEnemies = "",
    [int]$EnemyTurns = 0,
    [int]$RandomPlay = 0,
    [int]$RandomSeed = 0,
    [int]$SquadSlots = 0,
    [switch]$HostQuits,
    [switch]$TransferCancel,
    [switch]$CampaignEnd,
    [switch]$FromAvenger,
    [switch]$ContentDiff,
    [switch]$MindControl,
    [switch]$ReportSpike,
    [switch]$SteamProbe,
    [switch]$NewCampaign,
    [switch]$ReportToWorker,
    [switch]$ClientLogReport,
    [switch]$PincerFlank,
    [switch]$LongMovie,
    [string]$PlotMap = "",
    [switch]$ModLooks,
    [string]$GamePath = "C:\Program Files (x86)\Steam\steamapps\common\XCOM 2\XCom2-WarOfTheChosen",
    [string[]]$BoxNames = @("XCOM", "XCOM2", "XCOM3"),
    [string]$SandboxBase = "",
    [string]$SandboxieStart = "C:\Program Files\Sandboxie-Plus\Start.exe",
    [string]$GameArgs = "-allowconsole -log -review -noRedscreens -noStartUpMovies",
    [string]$ScreenshotDir = "",
    [int]$ScreenshotSeconds = 20
)

$ErrorActionPreference = "Stop"

if ($RandomPlay -gt 0) { $ModAbilities = $true }
if ($RandomPlay -gt 0 -and $RandomSeed -eq 0) { $RandomSeed = Get-Random -Minimum 1 -Maximum 1000000 }

if ($ReportSpike -or $SteamProbe -or $NewCampaign) { $Clients = 0 }
elseif ($Clients -lt 1 -or $Clients -gt 3) { throw "-Clients must be 1, 2 or 3 (4 players at most)." }
if ($AvengerLatecomer -and -not $FromAvenger) { throw "-AvengerLatecomer needs -FromAvenger." }
if ($LongMovie -and -not $FromAvenger) { throw "-LongMovie needs -FromAvenger." }
if ($SquadLatecomer -and -not $AvengerLatecomer) { throw "-SquadLatecomer needs -AvengerLatecomer." }
$numBoxes = $Clients + $(if ($Latecomer -or $AvengerLatecomer) { 1 } else { 0 })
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

function Write-TestConfig([string]$Path, [string]$Role, [string]$ValidUntil, [bool]$Cancels = $true) {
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
        "AvengerLatecomer=$(if ($AvengerLatecomer) { 'True' } else { 'False' })",
        "SquadLatecomer=$(if ($SquadLatecomer) { 'True' } else { 'False' })",
        "HostInMission=$(if ($HostInMission -or $ModAbilities) { 'True' } else { 'False' })",
        "MissionEnd=$(if ($MissionEnd -or $LoadInMission -or $HostQuits -or $TransferCancel -or $CampaignEnd -or $FromAvenger) { 'True' } else { 'False' })",
        "HostQuits=$(if ($HostQuits) { 'True' } else { 'False' })",
        "TransferCancel=$(if ($TransferCancel -and $Cancels) { 'True' } else { 'False' })",
        "CampaignEnd=$(if ($CampaignEnd -or $FromAvenger) { 'True' } else { 'False' })",
        "FromAvenger=$(if ($FromAvenger) { 'True' } else { 'False' })",
        "LoadInMission=$(if ($LoadInMission) { 'True' } else { 'False' })",
        "FinalMission=$(if ($FinalMission) { 'True' } else { 'False' })",
        "NoBigSquad=$(if ($NoBigSquad) { 'True' } else { 'False' })",
        "SquadSlots=$SquadSlots",
        "SevenSlots=$(if ($SevenSlots) { 'True' } else { 'False' })",
        "FormedSquad=$(if ($FormedSquad) { 'True' } else { 'False' })",
        "TwoSquads=$(if ($TwoSquads) { 'True' } else { 'False' })",
        "LeaveAtReady=$(if ($LeaveAtReady) { 'True' } else { 'False' })",
        "ModAbilities=$(if ($ModAbilities) { 'True' } else { 'False' })",
        "ModClasses=$ModClasses",
        "ModSkip=$ModSkip",
        "ModEnemies=$ModEnemies",
        "EnemyTurns=$EnemyTurns",
        "RandomPlay=$RandomPlay",
        "RandomSeed=$RandomSeed",
        "MindControl=$(if ($MindControl) { 'True' } else { 'False' })",
        "FakeContentDiff=$(if ($ContentDiff) { 'True' } else { 'False' })",
        "ReportToWorker=$(if ($ReportToWorker) { 'True' } else { 'False' })",
        "ClientLogReport=$(if ($ClientLogReport) { 'True' } else { 'False' })",
        "PlotMap=$PlotMap",
        "ModLooks=$(if ($ModLooks) { 'True' } else { 'False' })",
        "LongMovie=$(if ($LongMovie) { 'True' } else { 'False' })",
        "PincerFlank=$(if ($PincerFlank) { 'True' } else { 'False' })"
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
if ($NewCampaign -and (Test-Path (Join-Path $userGameDir "SaveData\$SaveFile"))) { throw "-NewCampaign never overwrites a save: $SaveFile exists." }
if (-not $NewCampaign -and -not (Test-Path (Join-Path $userGameDir "SaveData\$SaveFile"))) { throw "Save not found: $SaveFile (in $userGameDir\SaveData)" }

# --- Test config (the host and each client get different files thanks to the sandbox overlay) ---
$validUntil = (Get-Date).AddMinutes($TimeoutMinutes + 5).ToString("yyyyMMddHHmm")
Remove-TestConfig
Write-TestConfig $hostTestIni $(if ($ReportSpike) { "reportspike" } elseif ($SteamProbe) { "steamprobe" } elseif ($NewCampaign) { "newcampaign" } else { "host" }) $validUntil
# -TransferCancel: only the last client cancels; the others go on with the second mission
for ($i = 0; $i -lt $clientBoxes.Count; $i++) { Write-TestConfig $clientBoxes[$i].TestIni $clientBoxes[$i].Role $validUntil ($i -eq $Clients - 1) }

$hostProc = $null
$reportServer = $null
$reportServerLog = Join-Path $env:TEMP "ur_report_server.log"
if ($ClientLogReport) {
    # -ClientLogReport: the test report server, started for the host's report (stopped at the end)
    $reportServer = Start-Process -FilePath "python" -ArgumentList "-u", "`"$PSScriptRoot\reports\test_server.py`"", "`"$env:TEMP\ur_report`"" `
        -RedirectStandardOutput $reportServerLog -RedirectStandardError "$reportServerLog.err" -WindowStyle Hidden -PassThru
}
try {
    Write-Host "Starting the host..."
    $hostProc = Start-Process -FilePath $exe -ArgumentList $GameArgs -PassThru
    # -AvengerLatecomer: the latecomer starts with the clients (it joins later by itself)
    foreach ($box in ($clientBoxes | Where-Object { $_.Role -eq "client" -or $AvengerLatecomer })) {
        Start-Sleep -Seconds 5
        Write-Host "Starting a client in the '$($box.Name)' sandbox..."
        Start-Process -FilePath $SandboxieStart -ArgumentList "/box:$($box.Name) `"$exe`" $GameArgs" | Out-Null
    }

    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    $nextShot = (Get-Date).AddSeconds(60)
    $shot = 0
    $hostKilled = -not $LongMovie
    $lateBox = $clientBoxes | Where-Object { $_.Role -eq "latecomer" -and -not $AvengerLatecomer } | Select-Object -First 1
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
        # -LongMovie: the host's game (the first one started) killed once it says so.
        if (-not $hostKilled -and (Test-Path $hostLog) -and
            (Select-String -Path $hostLog -Pattern "AUTOTEST long movie: ready to be killed" -SimpleMatch -Quiet)) {
            Write-Host "Killing the host's game..."
            Get-Process XCom2 | Sort-Object StartTime | Select-Object -First 1 | Stop-Process -Force
            $hostKilled = $true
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
    if ($null -ne $reportServer) {
        Stop-Process -Id $reportServer.Id -Force -ErrorAction SilentlyContinue
        Write-Host ""
        Write-Host "===== TEST REPORT SERVER ====="
        Get-Content $reportServerLog -ErrorAction SilentlyContinue | Write-Host
    }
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
