# Contributing

Help is welcome: code, tests, bug reports. How the mod is built: [ARCHITECTURE.md](ARCHITECTURE.md).

## Getting started

New to XCOM 2 modding? The r/xcom2mods guide [Making your first mod](https://www.reddit.com/r/xcom2mods/wiki/wotc_modding/guides/firstmod/) covers the SDK, ModBuddy and the game's sources (`Development/SrcOrig` in the SDK).

**Build**:

1. Check the SDK and game paths in `build.cmd`.
2. Run `build.cmd`, or build from ModBuddy.

`build.cmd` calls X2ModBuildCommon. It copies the SDK's sources, adds the mod's, compiles (about 25 s after the first time) and deploys the mod to the game's `XComGame\Mods\UnitedResistance\`. The remaining 8 warnings come from the game's DLCs.

**What to work on**: the [issues](https://github.com/VorpalFox/XCOM2-United-Resistance/issues), grouped by level in the [milestones](https://github.com/VorpalFox/XCOM2-United-Resistance/milestones). Bug reports with every player's `Launch.log` help a lot.

## Running the game for development

- **Two games on one PC**: the game refuses a second instance, so run it in a [Sandboxie-Plus](https://sandboxie-plus.com/) box. Each box has its own config, hence its own player id. Launch options: `-allowconsole -log -review -noRedscreens -noStartUpMovies`.
- **Logs**: everything the mod does goes to the `UnitedResistance` channel of `Launch.log`, which is complete only after a normal quit. The game hides its own network logs. To see them, comment out the `Suppress=XCom_Net`, `XCom_NetDebug`, `XCom_Online`, `DevNet` and `DevOnline` lines in the `XComEngine.ini` of your `Documents\My Games\…\Config`.
- **Console commands** (with `-allowconsole`):
  - `URHost [port]`, `URJoin "address" [port]`, `URLeave`;
  - `URStatus`: the connection state;
  - `URUnits`: soldiers, owners, control;
  - `URTestSetup` (host, on the Avenger): makes a campaign ready to test the players' actions by hand. Like the autotest, it gives resources, frees one room and puts rubble in another, takes back an upgrade, makes four researches and a Shadow Chamber project available again, and opens the black market (fly there to use it). It then hires two engineers and two scientists, completes the researches the proving ground and the guerrilla school need, adds the power these and the training center take, clears a room to build in if there is none, and logs the facilities the build list then shows. It changes only the game in progress; save to keep it. `save_UR_Test_Geoscape`, the `-FromAvenger` save, suits it.

  The address takes quotes: the console cuts an IP address without quotes at the first dot.

## Testing

`tools/autotest.ps1` plays a whole co-op session without anybody at the keyboard: the host and 1 to 3 clients on the same PC. It prints the results of every log at the end. Without its config file, the test code in the mod does nothing.

When to run what:

- **Before a commit**: the scenarios of the area the change touches (a mission change: the default run; the way to or from a mission: `-MissionEnd` and its variants; the Avenger: `-FromAvenger`).
- **Before a release**: every scenario, with `tools/autotest_all.ps1` (below).

**Requirements**:

- the mod built and deployed (`build.cmd`), Steam running, every game closed;
- [Sandboxie-Plus](https://sandboxie-plus.com/) with one box per client (`XCOM`, then `XCOM2`, `XCOM3`), each able to run the game. The host runs normally;
- a save in the host's `SaveData` folder: a tactical save made at the start of an XCOM turn for the mission tests (default `save_UR_Test`, a skirmish on turn 1), a save on the Avenger for `-FromAvenger`.

```powershell
powershell -ExecutionPolicy Bypass -File tools\autotest.ps1 [-Clients 1] [-SaveFile save_UR_Test] [-TimeoutMinutes 15] [-ScreenshotDir <folder>]
```

| Option | Test |
|---|---|
| *(none)* | A shared mission: hosting from the main menu, joining, automatic sharing, giving soldiers, the client's scenario (moves, abilities, grenades, shots, end turn, enemy turn, hacking with a hacking save), disconnection and reconnection. |
| `-Clients 2` or `3` | 3 or 4 players. Players 3 and 4 play a short scenario. |
| `-Latecomer` | One more client joins during the mission. |
| `-AvengerLatecomer` | With `-FromAvenger`: one more client joins while the others open the host's Avenger. Its campaign waits for their Avengers to open, and nobody loses the host. The scenario ends there. |
| `-HostInMission` | The host loads the save first, then hosts from the mission (`URHost`) with a help window open: the players get the mission without waiting for its click, and see it once loaded. |
| `-MissionEnd` | The host leaves the mission; the clients go back to the menu, still in the session; the host loads the save again, the clients open its map meanwhile. |
| `-LoadInMission` | Like `-MissionEnd`, but the host loads the save again from the mission; the clients open its map from theirs. The host's loads of these scenarios go through the load screen, like a player. |
| `-HostQuits` | The host quits the game from its pause menu during the mission; the clients go back to the main menu, out of the session, told why, and do not join again. |
| `-TransferCancel` | Like `-MissionEnd`, but the last client presses Cancel on its transfer screen on the way back: it leaves the session, the host still hosts it, and the other clients go on with the second mission. |
| `-CampaignEnd` | Like `-MissionEnd`, with a campaign mission save (`-SaveFile`; `save_UR_Test` is a skirmish): the host wins it and goes back to the Avenger, and the clients follow. Before the victory, the host gives a soldier to each client that has none, for the co-op poster; the poster, the debrief and a client's chat message are checked on both sides. Back on the Avenger, the history cleaning: a past enemy nothing refers to goes, one the campaign refers to stays, every soldier stays, the safety save is there. |
| `-FromAvenger` | The whole campaign loop, starting on the Avenger: the clients on the host's Avenger, the level 3 checks, research and proving ground intents, the squad screen, a mission, the way back. |
| `-SquadSlots 10` | With `-FromAvenger`: that many squad slots on the mission, as with a mod that changes the squad size (#28), a soldier in each. The whole squad must be on the mission's map, on both sides. |
| `-FormedSquad` | With `-FromAvenger`: a squad formed by a mod (#28). A mod's squad editor, then the squad screen with the squad already formed (uneven owners, one of them not there), another squad picked on the open screen, READY, the squad left on the spot at the Skyranger's arrival, a day or two of game time, the launch from the mission's window: given up once, then everyone's READY. It also saves the campaign while the squad is away (`save_UR_Test_Infiltration`): run it again on that save, the log lists the soldiers' players at the loading. With Long War of the Chosen running, its own screens; else the test's. With `-AvengerLatecomer -SquadLatecomer`: the squad stays whole when the latecomer joins, then leaves. Its soldiers and slots are shared between the host and one client: with a second one, the checks on the free slots and on that player's soldiers fail without anything wrong. |
| `-TwoSquads` | With `-FormedSquad`: a second squad sent to another mission while the first one is away; the first one's mission is launched. |
| `-LeaveAtReady` | With `-FormedSquad`: the player leaves the session instead of its last READY; the mission starts without it, every soldier the host's. The test ends there. |
| `-ModAbilities` | Another mod's abilities, weapons and enemies in a mission for two (#28). Needs the mod active (Long War of the Chosen and its required mods) and a mission save made with it; the test fails at once, saying so, when no active mod adds soldier classes. Before hosting, the soldiers get the mod's classes with every ability, its weapons and items. Then the client, then the host use each ability that comes from the mod, through its button, and both games describe every unit after each one: the descriptions must be the same. An enemy turn now and then, soldiers on overwatch. The `AUTOTEST ABILITY` lines name every ability and what became of it, the ones not tried too. `-ModClasses A,B`: only these classes; `-ModSkip A,B`: without these abilities (done in another run). `-ModEnemies A,B`: these enemies instead of the mod's (an alien ruler: `ViperKing`); without a mod that adds classes, the soldiers stay as they are and use all their attacks. About 30 seconds per use, more than two hours for all of Long War: run it a few classes at a time (`-TimeoutMinutes 80`); the list is written at the time limit too. Not in the pre-release series. With `-EnemyTurns <N>`: no ability, N enemy turns in a row, both games compared after each. |
| `-RandomPlay <N>` | On a mission save: N actions drawn at random (moves, abilities, soldiers given, ends of turn), by the host and the client, often at the same moment, to find what no written scenario does. Both games are compared after each round; every action is logged before it is played, so a crash's last `random:` lines say what led to it. Soldiers are healed and enemies replaced at each turn, so that the mission goes on. `-RandomSeed <S>` draws the same way again (the game's own dice and the network's delays still differ). `-TimeoutMinutes 60` for 150 actions or so. Not in the pre-release series. |
| `-MindControl` | During the scenario, the host mind-controls one of its soldiers the way the Community Highlander does in multiplayer (#127): no XCOM turn may be skipped, and the soldier is back in the XCOM group once the control ends. |
| `-ContentDiff` | The client pretends to have other DLCs and mods: the "different content" window. |
| `-SquadLatecomer` | With `-AvengerLatecomer`: the latecomer joins later, once the host is on its 8-slot squad screen filled with its soldiers. The latecomer's slots must no longer hold them. |
| `-PlotMap <map>` | With `-FromAvenger`: the mission is on that map (another mod's, #28), of the first kind the map allows. A client without that map leaves the session, and a popup on its main menu says why. |
| `-ModLooks` | With `-FromAvenger`: the squad wears the accessories, face paints and voices of the mods that run, and some soldiers an outfit only the host's game knows: on the client, every soldier still has a body. |
| `-LongMovie` | With `-FromAvenger`, instead of its checks: a movie of 98 s that holds the game, on both games, on the host's alone, then on the client's alone: nobody is dropped. Then on the host's without telling the client: cut, it must come back by itself. Last, the script kills the host's game: the client must notice within 40 s. |
| `-PincerFlank` | With `-HostInMission`: Flanking bought, then the host puts a soldier of each player on both sides of a visible enemy. The enemy must be Outflanked on both machines, its flyover must add no game state to the history, and the client must keep running. At the end, the Bigger missions tweak off, then on: the enemies' HP sitrep, the XP of a kill, the militia of a client whose soldiers are all dead. |
| `-ClientLogReport` | Once the clients are synchronized in the mission, the host sends a bug report to the test server, which the script starts and stops. The report must carry each client's whole log. Then a client sends one, which must carry the host's and the other clients' logs, gathered by the host. |
| `-NewCampaign` | The host's game alone: a new campaign from the game's difficulty screen, its first mission won, then the Avenger saved as `-SaveFile` (a new name: an existing save is never overwritten). For a mod that needs its own campaign, like Long War of the Chosen. |
| `-ReportSpike` | Bug reports, the host's game alone. It needs the test server `tools/reports/test_server.py` started first; with `-ReportToWorker`, the real report server instead. Checks: the question after a crash, the history serialized and sent, the consent, the form, the report sent, and the game reopened from the history. |

The script's header (`tools/autotest.ps1`) describes every option, and `UR_AutoTest.uc` the steps and their checks.

**The pre-release series**, `tools/autotest_all.ps1`, runs one scenario after the other (12 scenarios, about 65 minutes; some combine options: the fourth player joins late, in a mission and on the Avenger, the last of 3 players cancels its transfer, the host quits at the end of the content check, the hacking mission is hosted from the mission) and prints one report: each scenario's status, its counts, and its failures. It keeps, per scenario, the script's output and every game's whole `Launch.log` (`-OutDir`, a new folder in `%TEMP%` by default), and exits with 1 if anything failed. `-Only Standard,FromAvenger` runs some of them. Standard and FromAvenger run only with `-Only`: player 2 already plays their whole scenario in FourPlayers and ContentDiff, and in AvengerThreePlayers. `-Area Tactical` (the missions and the way to and from them) or `-Area Strategy` (the Avenger and the way to and from a mission) runs only the scenarios of one part of the game, to check a change that touches only that part; before a release, the whole series. It needs these saves in the host's `SaveData` folder (other names with `-Saves`):

| Save | Scenarios |
|---|---|
| `save_UR_Test` | a skirmish at the start of turn 1: the default run, 4 players, latecomer, host in mission, every mission end but the campaign one, content difference |
| `save_UR_Test_Piratage_1` | a mission with a hackable object near a soldier |
| `save_UR_Test_CMissionSauvetage` | a campaign mission at the start of an XCOM turn: `-CampaignEnd` |
| `save_UR_Test_CMission` | the same in the final mission (no end-of-mission or after-action screen): `-CampaignEnd` |
| `save_UR_Test_Geoscape` | the Avenger: `-FromAvenger`, with 2 and 3 players |

How it works:

1. The script writes a config file with a role and a time limit (`XComUnitedResistanceTest.ini`) to the deployed mod, and the client's own version into each Sandboxie box.
2. It starts the games. The mod (`UR_AutoTest`) plays each role through the same functions as the interface (buttons, cursor, ability bar), and writes `AUTOTEST PASS / FAIL / INFO` lines.
3. The script deletes the config files, then prints each game's `AUTOTEST` lines and its `AUTOTEST RESULT: n passed, m failed`.

Limits:

- **It checks the game's state, not the image.** `-ScreenshotDir` captures the whole screen, your desktop included. Look, feel and fluidity need a manual test.
- **Do not move the mouse** over a game window during a test: it moves the cursor and breaks the path preview steps.
- **The clients run without Steam** in Sandboxie and cannot load the content of the "Day 0" DLC (Resistance Warrior Pack): they crash on it. During a test only, the client replaces DLC appearance parts with base game ones (`UR_DlcParts`).
- **One save per scenario**: the same map and squad every time. Other cases need other saves.
- **No Steam connection**: every game runs on one PC through the IP route. Steam's sockets need a second Steam account on a second PC: a manual test.
- **No latency**: the shipped game ignores the engine's packet lag simulation (`net PktLag`, measured: transfers as fast with 150 ms). An Internet game is a manual test.

## Pitfalls

- **Global enum values**: the values of any enum of the game are visible everywhere, case-insensitively, and win over a constant of the same name. Our `STATE_READY` was worth 1 (`TcpLink.STATE_Ready`) inside its class. Before naming a constant, search for the name in the game's sources.
- **No actor reference in an object that outlives the map** (`UR_NetSpike`, the DLCInfo, every `UIScreenListener`): the old map can then not be freed, and the game crashes ("World … not cleaned up by garbage collection"). Find actors and screens again at each call (`DynamicActors`, which skips the static actors of the map, `GetFirstInstanceOf`, `GetChildByName`), and set timers on the screen itself.
- **`ModClassOverrides` apply to the exact class the game creates**, not to its subclasses. The multiplayer game creates `XComMPTacticalController`, so overriding `XComTacticalController` does not reach it. A comment after the `[Engine.Engine]` header silently disables every override.
- **`ScreenStack.GetScreen(class'X')` finds the exact class only.** An overridden screen is no longer found by the game code that looks it up this way. Search the game for `GetScreen(class'X')` before overriding a screen. In the mod, always use `GetFirstInstanceOf`.
- **Input during a replay**: `SetInputState` does nothing while `bInReplay` is true; the client forces it.
- **Roles**: `HasServerConnection()` is true on the host and `HasClientConnection()` on a client, the opposite of what the names suggest.
- **Connection closed**: without a delegate for `NotifyConnectionClosed`, the game sends everybody back to the main menu. Set `bIgnoreNetworkMessages` on the controller, or the game goes back to the title screen when a connection closes.
- **Remote commands and histories arrive in any order**: wait for both when both are needed.
- **Comparing delegates** recognises a function only if it was bound the same way. When replacing a template's function, also list the template names.
- **UnrealScript**: no `foreach` over the array a function returns; no dynamic array element passed as `out`.

## Code style

- English comments.
- Every class starts with a header that says what it does and why.
- A decision is explained where it is made, in the code.
