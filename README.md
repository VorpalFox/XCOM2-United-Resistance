# United Resistance — co-op for XCOM 2 WOTC

![IM2AG](https://img.shields.io/badge/IM2AG-Seal%20of%20Quality-blue)
[![XCOM 2: War of the Chosen](https://img.shields.io/badge/XCOM%202-War%20of%20the%20Chosen-1f6f8b)](https://store.steampowered.com/app/593380/XCOM_2_War_of_the_Chosen/)
![UnrealScript](https://img.shields.io/badge/language-UnrealScript-orange)
[![Last commit](https://img.shields.io/github/last-commit/VorpalFox/XCOM2-United-Resistance)](https://github.com/VorpalFox/XCOM2-United-Resistance/commits/main)
[![License: MIT](https://img.shields.io/github/license/VorpalFox/XCOM2-United-Resistance)](LICENSE)

A free and open-source mod for **XCOM 2: War of the Chosen** that lets you play tactical missions **in co-op**.

> ⚠️ **Work in progress.** Not playable by the public yet: testing is currently done through the game console.

---

## Goal

Two players (more later) control the XCOM squad together during a tactical mission.

| Level | Content | Status |
|---|---|---|
| **1** | Co-op on a standalone mission (Skirmish, Challenge) | 🚧 In progress |
| **2** | Co-op launched from a campaign: the host manages the Avenger, the guest joins for missions | Planned |
| **3** | Full strategy-layer co-op (two players on the Avenger) | ❌ Out of scope |

## How it works

- **The host is authoritative.** They play the mission normally, with the game's own rules, AI and randomness.
- **The guest joins the mission like loading a save**: they receive the host's game history, then every new action, which they watch play out in real time.
- **The guest's actions go through the host**: the guest uses the normal interface; their click is sent to the host, which validates and executes it.
- **UnrealScript only**, on top of the game's multiplayer network layer: no native code, no dependency on other mods.

Full technical details: **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)** (in French).

## Current status

| Step | Status |
|---|---|
| Direct IP connection between two games | ✅ |
| The guest loads the host's mission | ✅ |
| The guest sees everything happening on the host live (actions, enemy turn) | ✅ |
| The guest acts with the normal interface (move, shoot, abilities) | ✅ Move, abilities, unit switching |
| End turn, grenades and other special cases | ✅ End turn, area abilities, hacking |
| Each player controls their own soldiers | ✅ The host gives the soldiers with a panel in the mission (before the start and during it), coloured player marker; campaign squad screen to do |
| Simultaneous XCOM turn for both players | ✅ Turn ends when everybody is ready; a ready player's soldiers are done; on-screen status |
| Launch without the console (menus) | ✅ Skirmish: Host / Join buttons, list of the players on both sides |
| Disconnection / reconnection | ✅ The host takes over the absent player's soldiers; the guest rejoins automatically and gets them back |
| Up to 4 players | ✅ Automated test with 2, 3 and 4 players, manual play with 2 (player list locked at mission start, "Start co-op" button) |

Detailed history: [docs/JOURNAL.md](docs/JOURNAL.md) (in French).

---

## Build and install

Requirements: XCOM 2 + War of the Chosen, and the **XCOM 2 War of the Chosen SDK** (Steam > Library > Tools).

1. Check the SDK and game paths in `build.cmd`.
2. Run `build.cmd`. The mod is compiled and deployed to `…\XCom2-WarOfTheChosen\XComGame\Mods\UnitedResistance\`.
3. Enable **United Resistance (WOTC Co-Op)** in 2K's "Original Mod Launcher".
4. Launch the game. The main menu shows **United Resistance … loaded** at the bottom left: if it is missing, the mod is not active.

Tools, paths and testing tips (two instances on one PC, network logs…): [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) (in French).

## Testing a co-op mission

1. **Host**: set up a Skirmish, then click **HOST (CO-OP)** instead of the start button. The mission starts and shows *waiting for players (port 7777)*.
2. **Guest**: in the main menu, click **Join (co-op)** and type the host's address (`IP` or `IP:port`; the last one is remembered).
3. Once the guests are connected (up to 3), the host clicks **START CO-OP** on the tactical HUD: the mission is shared and the guests load it.
4. The squad is split between the players (the soldiers of another player are marked **PARTNER**, or **PLAYER n** with 3 or more players). The XCOM turn ends when every player has pressed End turn.

The host's port 7777 must be reachable (same network, or port forwarded). The console commands below still work (`-allowconsole`).

## Console commands

| Command | Effect |
|---|---|
| `URHost [port]` | Hosts: listens on the port (default 7777). In a mission (e.g. loaded from a save), the mission then waits for the players like one started with "Host (co-op)": list of players, soldiers panel, "Start co-op" button |
| `URJoin ["address"] [port]` | Joins a host. The address must be **in quotes**; no address: `127.0.0.1` |
| `URShare` | (Host, in a mission) Sends the mission to the guests, who load it (same as the "Start co-op" button) |
| `URStatus` | Writes the connection state to the log |
| `URLeave` | Closes the connection |
| `URResendHistory` | (Debug, host in a mission) Sends the full history again to the guests |
| `URSend "text"` | (Debug) Sends a message to the other game |
| `URPing` | (Debug) Measures the round-trip time |
| `URReplay` | (Debug, guest in a mission) Manually restarts replay mode |
| `URUnits` | (Debug, in a mission) Lists the numbered XCOM soldiers with their tile, action points, owner and who controls them |
| `URMove n dx dy` | (Debug, guest) Asks the host to move soldier n by dx, dy tiles |
| `URForward 0/1` | (Debug, guest) 1 (default): interface actions are sent to the host. 0: they are only logged |
| `URClientGame "class"` | (Debug, guest) Game class for the shared mission. Default: `XComGame.XComMPTacticalGame`, the only one that works |

Everything is written to `Launch.log` (`UnitedResistance` channel). Important messages are also shown in the console, prefixed with `[UR]`.

## Documentation

The technical documentation is in French for now.

| Document | Content |
|---|---|
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | Complete mod structure: files, classes, network protocol, flows, rules |
| [DEVELOPMENT.md](docs/DEVELOPMENT.md) | Tools, paths, building, testing method |
| [TESTING.md](docs/TESTING.md) | Automated co-op test (development tool) |
| [JOURNAL.md](docs/JOURNAL.md) | Progress log |
| [old_mod_analysis.md](docs/old_mod_analysis.md) | Analysis of the old Tactical Co-Op mod |
| [wotc_mp_internals.md](docs/wotc_mp_internals.md) | How WOTC multiplayer works |
| [multiplayer_plan.md](docs/multiplayer_plan.md) | Plan: 3 or 4 players |
| [spike2_plan.md](docs/spike2_plan.md) | Technical spike: shared mission |
| [proto1_client_ui_plan.md](docs/proto1_client_ui_plan.md) | Prototype: the guest plays with the normal interface |

---

## Credits

- Inspired by the **XCOM 2: Tactical Co-Op** mod, which no longer works today.
- Firaxis Games: XCOM 2 and its SDK.
- [X2ModBuildCommon](https://github.com/X2CommunityCore/X2ModBuildCommon) (X2CommunityCore): build tool.
- The X2WOTCCommunityHighlander community.

## License

[MIT](LICENSE): you are free to use, modify and redistribute the code, as long as you keep the author and license notice.

XCOM 2 and its content belong to Firaxis Games and 2K; this repository only contains the mod's code. X2ModBuildCommon (`.scripts/X2ModBuildCommon/`) keeps its own MIT license.
