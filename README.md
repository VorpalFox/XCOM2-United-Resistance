<p align="center">
  <img src="media/splash.png" alt="United Resistance: XCOM 2 War of the Chosen co-op" width="100%">
</p>

<p align="center"><b>XCOM 2: War of the Chosen, in co-op. 2 to 4 players, one campaign, one Avenger.</b></p>

<p align="center">
  <img src="https://img.shields.io/badge/IM2AG-Seal%20of%20Quality-blue" alt="IM2AG">
  <a href="https://store.steampowered.com/app/593380/XCOM_2_War_of_the_Chosen/"><img src="https://img.shields.io/badge/XCOM%202-War%20of%20the%20Chosen-1f6f8b" alt="XCOM 2: War of the Chosen"></a>
  <img src="https://img.shields.io/badge/version-3.7-blue" alt="Version 3.7">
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
- 📋 **4.X — Mod compatibility** (Community Highlander, Long War of the Chosen, class or weapon mods)

The full plan: [milestones](https://github.com/VorpalFox/XCOM2-United-Resistance/milestones).

<details>
<summary><b>📜 Changelog</b></summary>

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
   - **Friends**: click **JOIN** and paste the host's Steam id or IP.
3. **Host**: load your campaign or start a skirmish as usual. Every mission is shared automatically.
4. Give soldiers to your friends: in a mission from the pause menu (**Co-op**), on the Avenger from a soldier's page (**PLAYER**).

> **Steam (experimental)**: friends join with your game's Steam server id, which only the mod's `SteamServerId.bat` can read: **COPY SCRIPT PATH**, paste it in the Explorer, the id is in the clipboard (it changes at each game launch). To skip that step, let SteamServerIdWatch.bat (same folder) copy the id by itself whenever you host: in Steam, the game's Properties, Launch options: `"<that folder>\SteamServerIdWatch.bat" -WithGame & %command%` (it stops with the game). Or put a shortcut to it in the Startup folder (Win+R, shell:startup) to run it with Windows.

<details>
<summary><b>📋 Requirements and good to know</b></summary>

- XCOM 2: **War of the Chosen**.
- Every player needs the **same version of the mod** and the **same gameplay DLCs** (Alien Hunters, Shen's Last Gift, Tactical Legacy Pack). Cosmetic DLCs may differ.
- **No Highlander or other mod needed.**
- Other mods: use the same ones on every side. A window lists the differences when a player joins. Not tested with big overhauls yet.
- **Campaign rules, not multiplayer rules**: the host runs XCOM 2's own rules, AI and randomness. Nothing is simplified.
- **The campaign belongs to the host**: the host saves it, flies the Avenger on the geoscape and launches the missions. Anything that spends time stays the host's. What the others may do is set with **PLAYERS' RIGHTS**, in the co-op box once hosting.
- **No pause** during a co-op session.

</details>

## 🧩 Side features

- 🤝 **Assists**: XP is shared among the soldiers who took part in the kill that turn (half a kill, split between the helpers; the killer keeps the kill).
- 🪖 **Bigger missions**: the Guerrilla Tactics School sells Squad Size 0 (Corporal, 25 supplies) and III (Major, 100), twice the cost on Legend as the game's I and II: up to 8 soldiers, the slots shared between the players. In return, in a co-op campaign (a hosted game, the host alone too): enemies have 10% more HP and a kill gives 90% of its XP. Squad Size 0 and III are sold in solo campaigns too, without that cost.
- 🗜️ **Flanking**: bought in the Guerrilla Tactics School (Sergeant, 75 supplies), an enemy caught between two players' soldiers (both see it and have it in range, over 120 degrees apart seen from the enemy, cover ignored) is Outflanked: XCOM's attacks deal +20% base damage to it. A short flyover and a debuff on the enemy show it. One of the host's tweaks; not offered in a plain solo game (not hosted).
- 🛡️ **Resistance militia**: a player whose soldiers are all dead, unconscious or evacuated gets one Resistance militia at the start of the next XCOM turn, once per mission, near the other players' soldiers on the arrival point's side, with a banner, concealed if the squad hasn't been spotted yet. Its model follows the Volunteer Army's (better after Magnetic and Plasma weapons). Not after the player chose to evacuate their whole squad; no XP or loot, it leaves with the Resistance.
- 💞 **Cross-player bonds**: soldiers of different players bond 20% faster. A soldier given to another player loses their bond progress with that player's soldiers.

Optional tweaks are switched on or off by the host with **TWEAKS**, next to PLAYERS' RIGHTS in the co-op box once hosting. They are all on by default. A tweak switched off stops giving, but what it already gave stays.

## 🐞 Found a bug?

Click **REPORT A BUG** (main menu box, or the **Co-op** screen of the pause menu), write a line if you like, confirm. If the game crashed during a co-op session, the mod offers a report at the next launch. You can also open an [issue](https://github.com/VorpalFox/XCOM2-United-Resistance/issues).

> **The game crashes in a mission** (often the host, while another player loads the map): disable the Steam overlay for XCOM 2 (in Steam, the game's **Properties**, **General**). Since a Steam client update of December 2026, the overlay can crash the game there, whatever the mod's version.


If you want to help: how the mod works in **[ARCHITECTURE.md](ARCHITECTURE.md)**, how to build and help in **[CONTRIBUTING.md](CONTRIBUTING.md)**.

## 🙏 Credits

- Inspired by the **XCOM 2: Tactical Co-Op** mod, which no longer works.
- Firaxis Games, for XCOM 2 and its SDK.
- [X2ModBuildCommon](https://github.com/X2CommunityCore/X2ModBuildCommon) (X2CommunityCore): the build tool.

## License

[MIT](LICENSE). XCOM 2 and its content belong to Firaxis Games and 2K: this repository only contains the mod's code. X2ModBuildCommon (`.scripts/X2ModBuildCommon/`) keeps its own MIT license.
