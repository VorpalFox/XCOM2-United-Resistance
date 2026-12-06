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
| **1** | Co-op on a standalone mission (Skirmish, Challenge) | ✅ Playable (testing) |
| **2** | Co-op launched from a campaign: the host manages the Avenger, the guest joins for missions | 🚧 Works in automated tests |
| **3** | Strategy-layer co-op: the players see the host's Avenger (read only), manage their own soldiers (loadout, promotions, customization), see the host's squad screen and the screens after a mission | 🚧 Works in automated tests ([plan](docs/level3_plan.md), in French) |
| **3.5** | Smoother transitions: the players load at the same time as the host (the mission's map, the Avenger's) instead of after it, smaller history transfers | 📝 Studied ([study](docs/chargements_anticipes.md), in French) |
| **4** | The players act on the shared campaign too (research, building, staff, covert actions...) | 📝 Under study ([plan](docs/level4_plan.md), in French) |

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
| Each player controls their own soldiers | ✅ Every soldier is the host's at the start; the host gives them from the pause menu's Co-op screen, during the mission; coloured player marker; campaign squad screen to do |
| Simultaneous XCOM turn for both players | ✅ Turn ends when everybody is ready; a ready player's soldiers are done; on-screen status |
| Launch without the console (menus) | ✅ Co-op session on the main menu (Host / Join / Leave, list of the players); the host then plays a skirmish or a save normally, the mission is shared by itself |
| Disconnection / reconnection | ✅ The host takes over the absent player's soldiers; the guest rejoins automatically and gets them back |
| Up to 4 players | ✅ Automated test with 2, 3 and 4 players, manual play with 2; a player can also join during a mission |

Detailed history: [docs/JOURNAL.md](docs/JOURNAL.md) (in French).

---

## Build and install

Requirements: XCOM 2 + War of the Chosen, and the **XCOM 2 War of the Chosen SDK** (Steam > Library > Tools).

1. Check the SDK and game paths in `build.cmd`.
2. Run `build.cmd`. The mod is compiled and deployed to `…\XCom2-WarOfTheChosen\XComGame\Mods\UnitedResistance\`.
3. Enable **UnitedResistance** in 2K's "Original Mod Launcher".
4. Launch the game. The main menu shows a **United Resistance** box at the top right: if it is missing, the mod is not active.

Tools, paths and testing tips (two instances on one PC, network logs…): [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) (in French).

## Testing a co-op mission

1. **Host**: in the main menu's co-op box (top right), click **HOST**. The box shows the players of the session.
2. **Guests** (up to 3): click **JOIN** and type the host's address (`IP` or `IP:port`; the last one is remembered).
3. The host starts a Skirmish or loads a save the normal way: the mission is shared with the guests by itself, and the host waits until they have loaded it (or clicks **PLAY WITHOUT WAITING**). A guest can also join later, during the mission.
4. Every soldier is the host's at first: the host gives them from the pause menu, **Co-op** entry (a click on a soldier gives it to the next player). The soldiers of another player are marked **PARTNER**, or **PLAYER n** with 3 or more players. The XCOM turn ends when every player has pressed End turn.
5. **LEAVE** in the box ends the session (host) or leaves it (guest).

By default the host listens on the direct IP: its port 7777 must be reachable (same network, port forwarded, or a VPN such as Tailscale). With Steam running, the box's **MODE** button switches the host to Steam (experimental): the guests then join with the host's Steam id, nothing to open. Both games must run the same build of the mod (shown in the box), otherwise the host refuses the guest. The console commands below still work (`-allowconsole`).

## Console commands

| Command | Effect |
|---|---|
| `URHost [port]` | Opens a co-op session like the HOST button: listens on the port (default 7777). Also works in a mission (e.g. loaded from a save): it is shared with the players as they join |
| `URJoin ["address"] [port]` | Joins a host. The address must be **in quotes**; no address: `127.0.0.1` |
| `URShare` | (Debug, host in a mission) Sends the mission now to the guests not in it (normally automatic) |
| `URStatus` | Writes the connection state to the log |
| `URLeave` | Leaves the co-op session, like the LEAVE button |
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
| [PUBLICATION.md](docs/PUBLICATION.md) | Publishing a test version on the Steam Workshop (friends only) |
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
