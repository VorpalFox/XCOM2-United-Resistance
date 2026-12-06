# Automated test

A development tool: it plays a whole co-op session without anybody at the keyboard. The host and 1 to 3 clients run on the same PC, and the results of every log are printed at the end. It is not part of the mod's behaviour: without its config file, the test code does nothing.

## Requirements

- The mod built and deployed (`build.cmd`), Steam running, every game closed.
- [Sandboxie-Plus](https://sandboxie-plus.com/) with one box per client (`XCOM`, then `XCOM2`, `XCOM3`), each able to run the game. The host runs normally.
- A save in the host's `SaveData` folder:
  - **missions**: a tactical save made at the start of an XCOM turn (default `save_UR_Test`, a skirmish on turn 1);
  - **`-FromAvenger`**: a save on the Avenger.

## Running it

```powershell
powershell -ExecutionPolicy Bypass -File tools\autotest.ps1 [-Clients 1] [-SaveFile save_UR_Test] [-TimeoutMinutes 15] [-ScreenshotDir <folder>]
```

| Option | Test |
|---|---|
| *(none)* | A shared mission: hosting from the main menu, joining, automatic sharing, giving soldiers, the client's scenario (moves, abilities, grenades, shots, end turn, enemy turn, hacking with a hacking save), disconnection and reconnection. |
| `-Clients 2` or `3` | 3 or 4 players. Players 3 and 4 play a short scenario. |
| `-Latecomer` | One more client joins during the mission. |
| `-HostInMission` | The host loads the save first, then hosts from the mission (`URHost`). |
| `-MissionEnd` | The host leaves the mission; the clients go back to the menu, still in the session; a second mission is shared. |
| `-LoadInMission` | Like `-MissionEnd`, but the host loads the save again from the mission. |
| `-CampaignEnd` | Like `-MissionEnd`, with a campaign mission: the host wins it and goes back to the Avenger, and the clients follow. |
| `-FromAvenger` | The whole campaign loop, starting on the Avenger: the clients on the host's Avenger, the level 3 checks, the squad screen, a mission, the way back. |
| `-ContentDiff` | The client pretends to have other DLCs and mods: the "different content" window. |

The script's header (`tools/autotest.ps1`) describes every option, and `UR_AutoTest.uc` the steps and their checks.

**How it works**:

1. The script writes a config file (`XComUnitedResistanceTest.ini`, with a role and a time limit) to the deployed mod, and the client's own version into each Sandboxie box.
2. It starts the games. The mod (`UR_AutoTest`) plays each role through the same functions as the interface (buttons, cursor, ability bar), and writes `AUTOTEST PASS / FAIL / INFO` lines.
3. The script deletes the config files and prints each game's `AUTOTEST` lines and its `AUTOTEST RESULT: n passed, m failed`.

## Limits

- **It checks the game's state, not the image.** `-ScreenshotDir` takes screenshots of the whole screen (your desktop too). Look, feel and fluidity are for a manual test.
- **Do not move the mouse** over a game window during a test: it moves the cursor and breaks the path preview steps.
- **The clients run without Steam** in Sandboxie, and cannot load the content of the "Day 0" DLC (Resistance Warrior Pack): they crash on it. During a test only, the client replaces DLC appearance parts with base game ones (`UR_DlcParts`).
- **One save per scenario**: the same map and squad every time. Other cases need other saves.
