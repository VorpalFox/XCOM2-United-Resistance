# United Resistance — co-op for XCOM 2 WOTC

![IM2AG](https://img.shields.io/badge/IM2AG-Seal%20of%20Quality-blue)
[![XCOM 2: War of the Chosen](https://img.shields.io/badge/XCOM%202-War%20of%20the%20Chosen-1f6f8b)](https://store.steampowered.com/app/593380/XCOM_2_War_of_the_Chosen/)
![UnrealScript](https://img.shields.io/badge/language-UnrealScript-orange)
[![Last commit](https://img.shields.io/github/last-commit/VorpalFox/XCOM2-United-Resistance)](https://github.com/VorpalFox/XCOM2-United-Resistance/commits/main)
[![License: MIT](https://img.shields.io/github/license/VorpalFox/XCOM2-United-Resistance)](LICENSE)

A free and open-source mod for **XCOM 2: War of the Chosen**: play a campaign or a skirmish **in co-op, 2 to 4 players**.

- The host plays the game normally: its rules, AI, randomness and campaign.
- Every player gets soldiers and plays them with the normal interface, everyone at the same time during the XCOM turn.
- In a campaign, everybody is on the host's Avenger: each player manages their own soldiers and the squad leaves when everyone is ready.

> 🚧 **Early version.** Expect bugs. Please report them (see below).

## How to play

1. **Everyone** subscribes to the mod on the [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3849609568) and enables it in 2K's **Original Mod Launcher** (the new launcher does not list it). The main menu then shows a **United Resistance** box at the top right.
2. **Host**: click **HOST** in that box. Choose the connection with **MODE**:
   - **Steam** (experimental): your friends join with your Steam id (**COPY STEAM ID**), nothing to open on the network;
   - **direct IP** (default): port 7777 must be reachable (same network, port forwarded, or a VPN such as Tailscale).
3. **Other players**: click **JOIN** and type the host's Steam id or IP address.
4. **Host**: start a skirmish or load a save (campaign or mission) the normal way. Each mission is shared with the players by itself.
5. **Soldiers**: they all belong to the host at first.
   - In a mission, the host gives them in the pause menu, **Co-op** entry.
   - On the Avenger, each player gives their own soldiers from the soldier's detail (**PLAYER** entry).
   - A player's soldiers are marked with their colour.
6. **XCOM turn**: everyone plays at the same time. The turn ends when every player has pressed **End turn**.
7. **LEAVE** in the box ends the session (host) or leaves it (other players).

Things to know:

- Everybody needs the **same version of the mod** (shown in the box) and the **same gameplay DLCs**: Alien Hunters, Shen's Last Gift, Tactical Legacy Pack. Cosmetic DLCs may differ. Other mods should be the same on every side: a window lists the differences when a player joins.
- **The campaign is the host's.** The host saves it and keeps the time, the geoscape, the missions and the shared decisions: research, building, staff, covert actions, resistance orders.
- **Leaving during a mission**: the host plays the soldiers of a player who left. That player gets them back when they join again.
- **No pause** during a session.

**Bugs**: click **REPORT A BUG** (main menu box, or the pause menu's **Co-op** screen), write a line if you like, and confirm. If you are still in the game where the problem happened, tick the box: the report then carries this game's state, which lets us reopen it. After a crash during a co-op game, the mod offers a report at the next launch. You can also open an [issue](https://github.com/VorpalFox/XCOM2-United-Resistance/issues).

## Not yet, planned

| Version | Content |
|---|---|
| **Smoother transitions** | Between the Avenger and a mission, the players load after the host instead of at the same time, and they wait on a black screen. Planned: load together, smaller transfers. |
| **Shared campaign decisions** | The players act on the campaign too: research, building, staff, covert actions, resistance orders. |
| **Steam invitations** | Invite a friend from Steam instead of typing a Steam id or an address. |
| **Polish** | Smaller details noticed in playtests. |
| **Other mods** | Not tested yet with other mods (Community Highlander, Long War of the Chosen, class or weapon mods...): use the same mods on every side, at your own risk. |

The plan, level by level: [milestones](https://github.com/VorpalFox/XCOM2-United-Resistance/milestones).

## How it works

- **The host is authoritative**: only its game runs the rules.
- **A player joins like loading a save**: they receive the host's game history, then every new change, and watch them play live.
- **A player's actions go through the host**, which checks them and runs them itself.
- **UnrealScript only**, on top of the game's own multiplayer network layer: no native code, no Highlander, no other mod needed.

Details: **[ARCHITECTURE.md](ARCHITECTURE.md)**. How to help: **[CONTRIBUTING.md](CONTRIBUTING.md)**.

## Credits

- Inspired by the **XCOM 2: Tactical Co-Op** mod, which no longer works.
- Firaxis Games: XCOM 2 and its SDK.
- [X2ModBuildCommon](https://github.com/X2CommunityCore/X2ModBuildCommon) (X2CommunityCore): build tool.

## License

[MIT](LICENSE). XCOM 2 and its content belong to Firaxis Games and 2K: this repository only contains the mod's code. X2ModBuildCommon (`.scripts/X2ModBuildCommon/`) keeps its own MIT license.
