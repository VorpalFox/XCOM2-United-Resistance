<p align="center">
  <img src="media/splash.png" alt="United Resistance: XCOM 2 War of the Chosen co-op" width="100%">
</p>

<p align="center"><b>XCOM 2: War of the Chosen, in co-op. 2 to 4 players, one campaign, one Avenger.</b></p>

<p align="center">
  <img src="https://img.shields.io/badge/IM2AG-Seal%20of%20Quality-blue" alt="IM2AG">
  <a href="https://store.steampowered.com/app/593380/XCOM_2_War_of_the_Chosen/"><img src="https://img.shields.io/badge/XCOM%202-War%20of%20the%20Chosen-1f6f8b" alt="XCOM 2: War of the Chosen"></a>
  <img src="https://img.shields.io/badge/version-4.3-blue" alt="Version 4.3">
  <img src="https://img.shields.io/badge/players-2%20to%204-brightgreen" alt="2 to 4 players">
  <img src="https://img.shields.io/badge/language-UnrealScript-orange" alt="UnrealScript">
  <a href="https://github.com/VorpalFox/XCOM2-United-Resistance/commits/main"><img src="https://img.shields.io/github/last-commit/VorpalFox/XCOM2-United-Resistance" alt="Last commit"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/VorpalFox/XCOM2-United-Resistance" alt="License: MIT"></a>
</p>

<p align="center">
  <a href="https://steamcommunity.com/sharedfiles/filedetails/?id=3849609568"><b>🎮 Steam Workshop</b></a> ·
  <a href="#-how-to-play"><b>How to play</b></a> ·
  <a href="https://github.com/VorpalFox/XCOM2-United-Resistance/issues"><b>Issues</b></a> ·
  <a href="ARCHITECTURE.md"><b>Architecture</b></a> /
  <a href="CONTRIBUTING.md"><b>Contribute</b></a>
</p>

## ⚔️ Features

Play a whole campaign or a skirmish with **2 to 4 friends**: everybody controls their own soldiers, everybody plays at the same time, and the whole squad shares one Avenger.

| | |
|---|---|
| 🪖 **Co-op missions** | Each player commands their own soldiers with the normal interface. The XCOM turn ends when everyone has pressed End turn. |
| 🛸 **A shared campaign** | The whole team is on the host's Avenger. Each player equips, promotes and customizes their own soldiers. |
| 🤝 **Shared campaign decisions** | Every player starts research and proving ground projects, builds, trades at the black market, staffs rooms, recruits, prepares covert actions and moves resistance orders. |
| ✅ **A shared squad screen** | Fill your slots with your soldiers, press **READY**, and the Skyranger leaves when everyone is ready. |
| 🔌 **Drop in, drop out** | Players can join at any time during the game session. A player who loses the connection rejoins by themselves and gets their soldiers back. Meanwhile the host plays them. |
| 🧭 **See where everyone is** | On the Avenger, each player's room glows in their colour, and a list shows who is where, doing what. In missions, a disc in their player's colour sits under every soldier. |

## 🗺️ Roadmap

- 📋 **Full Steam integration** (invitations from Steam), when a second tester is available
- 🚧 **4.X — Mod compatibility**: started with 4.0 (Community Highlander, Long War of the Chosen), more mods and fixes to come

The full plan: [milestones](https://github.com/VorpalFox/XCOM2-United-Resistance/milestones).

<details>
<summary><b>📜 Changelog</b></summary>

- **4.3**: lighter long campaigns. The game keeps every enemy of every past mission in the campaign for good: after 62 missions, more than 2,000 of them, written again at each save and each send to the players. Back on the Avenger, solo or as the host, the mod now removes the ordinary enemies and civilians of the missions before the last one, and what they carried. Soldiers, crew, captured soldiers, the Chosen, the rulers and the memorial stay. On that campaign, the freeze at each Avenger change went from 0.74 s to 0.29 s for the host and from 1.8 s to 0.8 s for a player, and a save from 4.4 MB to 2 MB. The effect shows after the next mission. **It is permanent in the campaign**: before the first time, the mod saves the game under the name `UR_BeforeCleaning_` and a number; load it to go back. Nothing is removed in Ironman, nor with a mod that adds its own objects to the campaign, such as Long War of the Chosen.
- **4.2**: small fixes. In a mission, a player's combat interface no longer stays hidden for a whole turn after the enemies' (nothing could be aimed); a soldier whose move the host refuses no longer stays frozen on its player's screen. With the Community Highlander, a fleeing civilian's yell no longer closes the other players' game. The Resistance militia no longer arrives where it cannot walk to the squad when a soldier is boxed in by the others. When a mod is uninstalled, its experimental ammo, grenades and other rewards no longer stay among those the Proving Ground can draw.
- **4.1**: everyday mods and the Steam join. Tested with cosmetic mods, Hack Plus, Use My Class, map mods and more; a player who lacks the mission's map goes back to the menu with its name instead of hanging; with Hack Plus, a player's hack gives the reward they chose. An enemy slowed down by reaction fire no longer stays short of its real place on a player's screen. Hosting through Steam shows the session's code to copy and INVITE once it is ready, and a player joining a session without a code is told what to ask the host.
- **4.0**: mod compatibility. The co-op session adapts to other mods, none known by name: their squad screens, soldier lists, recruitment, windows and squad sizes, squads that infiltrate a mission for days, a journal of the conflicts in the bug reports. Tested with the Community Highlander, robojumper's Squad Select and Long War of the Chosen. Without mods too: a game crash after a map change once a player has connected, players dropped during the host's long movies, a frozen player who lost part of the campaign, a mission summary missing on a player's screen, a shot greyed out with enemies in view, a militia without a free tile.
- **3.8**: bug reports. A player's report carries the host's and the other players' logs, as the host's does; a report tells where a connection fails (each join attempt, the connections the host received, mode and Steam state); a player arriving on the squad screen gets its slots emptied of the host's soldiers.
- **3.7**: fixes. On a client's squad screen, the soldiers' boxes no longer go empty after picking a soldier; at the final mission's departure the client plays the host's movie and keeps its connection; a client's loadout screen is no longer redrawn at every sync; a faction emblem no longer stays on another soldier's slot; with 8 slots, the squad screen is centered on every player's screen; a player who joins while the others are still opening the Avenger no longer makes them lose the host. A player whose game closed on the Avenger no longer holds the squad screen's READY. An enemy becoming Outflanked no longer adds XCOM's whole headquarters to the next move sent to the players. A host's bug report also carries the connected players' last log lines.
- **3.6**: bigger missions. Squad Size 0 and III in the Guerrilla Tactics School (up to 8 soldiers, each player's slots side by side), in a co-op campaign enemies with 10% more HP and kills worth 90% of their XP; Flanking (more damage on an enemy caught between two players' soldiers); a Resistance militia for a player who lost their whole squad; the campaign's reception shown in percent after JOIN; a watcher that copies the Steam server id by itself; fixes from the playtests (the host's combat interface hidden after a load, a dead connection on the Avenger, a client frozen on the squad screen).
- **3.5**: co-op extras. Specialists help the hacks next to them (Pair Programming in the GTS) and every hack teaches +1 hacking; a text chat; pings that say what they point at; a mission debrief with each player's highlights and statistics, campaign records, a career sheet for each soldier (the game's numbers, its highlights), and leaderboards of the highlights and careers in the Command room; a co-op poster of each player's best soldiers; the host switches the optional tweaks on or off.
- **3.4**: bonds between soldiers of two players (the other player's confirmation opens by itself, bonds grow faster), the Avenger's slow screens measured, and a fix for endless skipped turns after a mind control.
- **3.3**: in missions, a disc in each player's colour under their soldiers, pings, shared kills, and steadier games (a player who falls out of sync, or whose mission gets lost on the way, joins again by themselves; long missions with many shots stay smooth).
- **3.1**: polish from the playtests (take back End turn, clearer refusals naming the action and the soldier's player, players' colours on shared slots and selected rows, each player's own to-do notices, a class cinematic seen once per campaign, a richer transfer screen).
- **3.0**: the players act on the Avenger. Research, proving ground, engineering, black market, facilities, staff, recruitment, soldier slots, covert actions and resistance orders, for everyone, under rights the host sets.
- **2.2**: fixes from the playtests (READY locks the squad, no automatic squad photo, the geoscape and the players' list).
- **2.1**: a lighter Avenger and mission for the players.
- **2.0**: parallel loading. Friends load each mission and the Avenger at the same time as the host, and only what changed is sent to them.

</details>

## 🖼️ Screenshots

<p align="center">
  <img src="media/screenshot_mission_allyloading.png" alt="Friends joining a mission in progress" width="100%">
  <br><i>In a mission: friends join while it is in progress, each player's soldiers in their colour</i>
</p>

<details>
<summary><b>More screenshots</b></summary>

<table>
  <tr>
    <td width="50%"><img src="media/screenshot_avenger_main.png" alt="The Avenger: each player's room in their colour, and the players' list"></td>
    <td width="50%"><img src="media/screenshot_mission_allyping.png" alt="Pings in a mission, in each player's colour"></td>
  </tr>
  <tr>
    <td align="center"><i>The Avenger: each player's room in their colour, and who is doing what</i></td>
    <td align="center"><i>Alt + click: point at a place or an enemy for everyone</i></td>
  </tr>
  <tr>
    <td width="50%"><img src="media/screenshot_avenger_squad.png" alt="The shared squad screen"></td>
    <td width="50%"><img src="media/screenshot_mission_coopmenu.png" alt="The Co-op screen in a mission"></td>
  </tr>
  <tr>
    <td align="center"><i>The squad leaves when every player is ready</i></td>
    <td align="center"><i>In a mission: the players, and who commands each soldier</i></td>
  </tr>
  <tr>
    <td width="50%"><img src="media/screenshot_menu_box.png" alt="The co-op box on the main menu"></td>
    <td width="50%"><img src="media/screenshot_soldier_list.png" alt="Soldier list in the players' colours"></td>
  </tr>
  <tr>
    <td align="center"><i>Host, join, see who is in the session</i></td>
    <td align="center"><i>Everyone's soldiers, in their player's colour</i></td>
  </tr>
</table>

</details>

## 🎮 How to play

1. Everyone subscribes on the [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3849609568) and enables the mod in the **Mod Launcher**.
2. On the main menu, the **United Resistance** box sits at the top right.
   - **Host**: with the small button under **HOST**, pick **STEAM** (experimental, see below) or **DIRECT IP** (port 7777 open, or a VPN like Tailscale), then click **HOST**.
   - **Friends**: click **JOIN** and paste the host's session code or IP.
3. **Host**: load your campaign or start a skirmish as usual. Every mission is shared automatically.
4. Give soldiers to your friends: in a mission from the pause menu (**Co-op**), on the Avenger from a soldier's page (**PLAYER**).

> **Steam (experimental)**: after **HOST**, the box says "Creating the server..." for a few seconds, then shows **INVITE** and the session's code (click it to copy it): friends join by the Steam invite, or by pasting the code in **JOIN**. The mod cannot read that code itself (it changes at each game launch), a small watcher copies it: in Steam, the game's Properties, Launch options: `"<the mod's folder>\SteamServerIdWatch.bat" -WithGame & %command%` (it stops with the game). Or put a shortcut to it in the Startup folder (Win+R, shell:startup) to run it with Windows. Without the watcher, the box asks after 12 s to run `SteamServerId.bat` by hand: **COPY SCRIPT PATH**, paste it in the Explorer.

<details>
<summary><b>📋 Requirements and good to know</b></summary>

- XCOM 2: **War of the Chosen**.
- Every player needs the **same version of the mod** and the **same gameplay DLCs** (Alien Hunters, Shen's Last Gift, Tactical Legacy Pack). Cosmetic DLCs may differ.
- **No Highlander or other mod needed.**
- **Other mods**: use the same ones on every side. A window lists the differences when a player joins. A mission on a map from a mod a player lacks: they leave the session with a message, and the host plays their soldiers until they are back with the mod.
  - Tested by automated games for two on one PC, not in a long real campaign yet: the **Community Highlander**, **robojumper's Squad Select** and **Long War of the Chosen** (Avenger, recruitment, infiltration, missions, most class abilities). Keep a copy of your save, and please report what goes wrong.
  - A screen that a mod adds from scratch (Long War's Resistance management) shows on the host only.
  - A mod that sets the squad size leaves our Squad Size 0 and III out; the rest of **Bigger missions** stays.
- **Campaign rules, not multiplayer rules**: the host runs XCOM 2's own rules, AI and randomness. Nothing is simplified.
- **The campaign belongs to the host**: the host saves it, flies the Avenger on the geoscape and launches the missions. Anything that spends time stays the host's. What the others may do is set with **PLAYERS' RIGHTS**, in the co-op box once hosting.
- **Past enemies leave the campaign** (4.3, solo too): permanent, after a save named `UR_BeforeCleaning_` and a number (see the changelog). Not in Ironman. Long War of the Chosen already does its own cleaning.
- **No pause** during a co-op session.
- **Crashes in a mission or when the map changes**, once a player has connected: most likely a bug of the game itself, worked around since version 4.0 ([#146](https://github.com/VorpalFox/XCOM2-United-Resistance/issues/146)). This page used to blame the Steam overlay: it was not loaded in the crashes of December 23 and 24, 2026 that we examined, so turning it off is not a known fix. If your game still crashes, please send a bug report.

</details>

## 🧩 Side features

- 🤝 **Assists**: XP is shared among the soldiers taking part in the kill that turn.
- 🪖 **Bigger missions**: the Guerrilla Tactics School sells Squad Size 0 and III. In a co-op campaign, enemies have more HP and give less XP. A player with no soldier left gets one Resistance militia, once per mission.
- 🗜️ **Flanking**: bought in the Guerrilla Tactics School, an enemy caught between two players' soldiers is flanked (20% more damage).
- 💻 **Pair Programming**: a hacker gets part of the hacking skill of any Specialist standing next to them. A hack gives +1 hacking to the hacker and the helpers.

The host switches Pair Programming, Flanking, cross-player bonds (soldiers of different players bond 20% faster) and Bigger missions (everything in its line above) on or off with **TWEAKS**, next to PLAYERS' RIGHTS in the co-op box once hosting. They are all on by default.

## 🐞 Found a bug?

Click **REPORT A BUG** (main menu box, or the **Co-op** screen of the pause menu), write a line if you like, confirm. The report carries every connected player's mod log, whoever sends it. If the game crashed during a co-op session, the mod offers a report at the next launch. For a connection problem, the game's own log helps too: `Documents\My Games\XCOM2 War of the Chosen\XComGame\Logs\Launch.log`, attached to an issue once the game is closed. You can also open an [issue](https://github.com/VorpalFox/XCOM2-United-Resistance/issues).


If you want to help: how the mod works in **[ARCHITECTURE.md](ARCHITECTURE.md)**, how to build and help in **[CONTRIBUTING.md](CONTRIBUTING.md)**.

## 🙏 Credits

- Inspired by the **XCOM 2: Tactical Co-Op** mod, which no longer works.
- Firaxis Games, for XCOM 2 and its SDK.
- [X2ModBuildCommon](https://github.com/X2CommunityCore/X2ModBuildCommon) (X2CommunityCore): the build tool.

## License

[MIT](LICENSE). XCOM 2 and its content belong to Firaxis Games and 2K: this repository only contains the mod's code. X2ModBuildCommon (`.scripts/X2ModBuildCommon/`) keeps its own MIT license.
