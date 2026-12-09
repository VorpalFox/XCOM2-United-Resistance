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

- **Two games on one PC**: the game refuses a second instance, so run it in a [Sandboxie-Plus](https://sandboxie-plus.com/) box. Each box has its own config, hence its own player id. Launch options: `-allowconsole -log -review -noRedscreens`.
- **Logs**: everything the mod does goes to the `UnitedResistance` channel of `Launch.log`, which is complete only after a normal quit. The game hides its own network logs. To see them, comment out the `Suppress=XCom_Net`, `XCom_NetDebug`, `XCom_Online`, `DevNet` and `DevOnline` lines in the `XComEngine.ini` of your `Documents\My Games\…\Config`.
- **Console commands** (with `-allowconsole`):
  - `URHost [port]`, `URJoin "address" [port]`, `URLeave`;
  - `URStatus`: the connection state;
  - `URUnits`: soldiers, owners, control.

  The address takes quotes: the console cuts an IP address without quotes at the first dot.

## Testing

`tools/autotest.ps1` plays a whole co-op session without anybody at the keyboard: the host and 1 to 3 clients on the same PC. It prints the results of every log at the end. Run it before a pull request. Without its config file, the test code in the mod does nothing.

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
| `-HostInMission` | The host loads the save first, then hosts from the mission (`URHost`) with a help window open: the players get the mission without waiting for its click, and see it once loaded. |
| `-MissionEnd` | The host leaves the mission; the clients go back to the menu, still in the session; the host loads the save again, the clients open its map meanwhile. |
| `-LoadInMission` | Like `-MissionEnd`, but the host loads the save again from the mission; the clients open its map from theirs. |
| `-CampaignEnd` | Like `-MissionEnd`, with a campaign mission save (`-SaveFile`; `save_UR_Test` is a skirmish): the host wins it and goes back to the Avenger, and the clients follow. |
| `-FromAvenger` | The whole campaign loop, starting on the Avenger: the clients on the host's Avenger, the level 3 checks, the squad screen, a mission, the way back. |
| `-ContentDiff` | The client pretends to have other DLCs and mods: the "different content" window. |
| `-ReportSpike` | Bug reports, the host's game alone. It needs the test server `tools/reports/test_server.py` started first; with `-ReportToWorker`, the real report server instead. Checks: the question after a crash, the history serialized and sent, the consent, the form, the report sent, and the game reopened from the history. |

The script's header (`tools/autotest.ps1`) describes every option, and `UR_AutoTest.uc` the steps and their checks.

How it works:

1. The script writes a config file with a role and a time limit (`XComUnitedResistanceTest.ini`) to the deployed mod, and the client's own version into each Sandboxie box.
2. It starts the games. The mod (`UR_AutoTest`) plays each role through the same functions as the interface (buttons, cursor, ability bar), and writes `AUTOTEST PASS / FAIL / INFO` lines.
3. The script deletes the config files, then prints each game's `AUTOTEST` lines and its `AUTOTEST RESULT: n passed, m failed`.

Limits:

- **It checks the game's state, not the image.** `-ScreenshotDir` captures the whole screen, your desktop included. Look, feel and fluidity need a manual test.
- **Do not move the mouse** over a game window during a test: it moves the cursor and breaks the path preview steps.
- **The clients run without Steam** in Sandboxie and cannot load the content of the "Day 0" DLC (Resistance Warrior Pack): they crash on it. During a test only, the client replaces DLC appearance parts with base game ones (`UR_DlcParts`).
- **One save per scenario**: the same map and squad every time. Other cases need other saves.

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
