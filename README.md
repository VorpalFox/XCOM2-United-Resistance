<p align="center">
  <img src="media/splash.png" alt="United Resistance: XCOM 2 War of the Chosen co-op" width="100%">
</p>

<p align="center"><b>XCOM 2: War of the Chosen, in co-op. 2 to 4 players, one campaign, one Avenger.</b></p>

<p align="center">
  <img src="https://img.shields.io/badge/IM2AG-Seal%20of%20Quality-blue" alt="IM2AG">
  <a href="https://store.steampowered.com/app/593380/XCOM_2_War_of_the_Chosen/"><img src="https://img.shields.io/badge/XCOM%202-War%20of%20the%20Chosen-1f6f8b" alt="XCOM 2: War of the Chosen"></a>
  <img src="https://img.shields.io/badge/version-3.3-blue" alt="Version 3.3">
  <img src="https://img.shields.io/badge/players-2%20to%204-brightgreen" alt="2 to 4 players">
  <img src="https://img.shields.io/badge/language-UnrealScript-orange" alt="UnrealScript">
  <a href="https://github.com/VorpalFox/XCOM2-United-Resistance/commits/main"><img src="https://img.shields.io/github/last-commit/VorpalFox/XCOM2-United-Resistance" alt="Last commit"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/VorpalFox/XCOM2-United-Resistance" alt="License: MIT"></a>
</p>

<p align="center">
  <a href="https://steamcommunity.com/sharedfiles/filedetails/?id=3849609568"><b>🎮 Steam Workshop</b></a> ·
  <a href="#-how-to-play"><b>How to play</b></a> ·
  <a href="https://github.com/VorpalFox/XCOM2-United-Resistance/issues"><b>Issues</b></a> ·
  <a href="CONTRIBUTING.md"><b>Contribute</b></a>
</p>

> 🎉 **Version 3.3**: in missions, a disc in each player's colour under their soldiers, shared kills, and steadier games (a player who falls out of sync, or whose mission gets lost on the way, joins again by themselves; long missions with many shots stay smooth). **Version 3.1**: polish from the playtests (take back End turn, clearer refusals naming the action and the soldier's player, players' colours on shared slots and selected rows, each player's own to-do notices, a class cinematic seen once per campaign, a richer transfer screen). **Version 3.0**: the players act on the Avenger. Research, proving ground, engineering, black market, facilities, staff, recruitment, soldier slots, covert actions and resistance orders, for everyone, under rights the host sets. **Version 2.2**: fixes from the playtests (READY locks the squad, no automatic squad photo, the geoscape and the players' list). **Version 2.1**: a lighter Avenger and mission for the players. **Version 2.0**: parallel loading. Friends load each mission and the Avenger at the same time as the host, and only what changed is sent to them. Found a bug? There is a button for that in the game.

## ⚔️ What you get

| | |
|---|---|
| 🪖 **Real co-op missions** | Each player commands their own soldiers with the normal interface. Everyone plays the XCOM turn at the same time. |
| 🛸 **A shared campaign** | The whole team is on the host's Avenger. Each player equips, promotes and customizes their own soldiers. |
| 🤝 **Shared campaign decisions** | Every player starts research and projects, builds, trades, staffs rooms, recruits and prepares covert actions. The host runs them with the game's own rules, and decides who may do what. |
| ✅ **A shared squad screen** | Fill your slots with your soldiers and press **READY**. The Skyranger leaves when everyone is ready. |
| 🎨 **Player colours** | Every soldier shows who commands them, in missions (a disc in their player's colour at their feet) and in the soldier lists. |
| 🧭 **See where everyone is** | On the Avenger, each player's room glows in their colour, and a list shows who is where, doing what. |
| 🔌 **Drop in, drop out** | A player who loses the connection rejoins by themselves and gets their soldiers back. |
| 🎲 **The real game** | The host runs XCOM 2's own rules, AI and randomness. Nothing is simplified. |

<p align="center">
  <img src="media/screenshot_avenger_main.png" alt="The Avenger: each player's room in their colour, and the players' list" width="100%">
  <br><i>The Avenger: each player's room in their colour, and who is doing what</i>
</p>

<table>
  <tr>
    <td width="50%"><img src="media/screenshot_menu_box.png" alt="The co-op box on the main menu"></td>
    <td width="50%"><img src="media/screenshot_soldier_list.png" alt="Soldier list in the players' colours"></td>
  </tr>
  <tr>
    <td align="center"><i>Host, join, see who is in the session</i></td>
    <td align="center"><i>Everyone's soldiers, in their player's colour</i></td>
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
    <td width="50%"><img src="media/screenshot_mission_allyping.png" alt="Pings in a mission, in each player's colour"></td>
    <td width="50%"><img src="media/screenshot_mission_allyloading.png" alt="Friends joining a mission in progress"></td>
  </tr>
  <tr>
    <td align="center"><i>Alt + click: point at a place or an enemy for everyone</i></td>
    <td align="center"><i>Friends join a mission in progress</i></td>
  </tr>
</table>

## 🎮 How to play

1. **Everyone** subscribes on the [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3849609568) and enables the mod in the game's launcher. A **United Resistance** box then shows at the top right of the main menu.
2. **Host**: with the small button under **HOST** (**DIRECT IP** or **STEAM**), choose how friends connect, then click **HOST**:
   - **Steam** (experimental): they join with your game's Steam server id, which only the mod's `SteamServerId.bat` can read: **COPY SCRIPT PATH**, paste it in the Explorer, the id is in the clipboard (it changes at each game launch);
   - **direct IP**: port 7777 must be reachable (same network, port forwarded, or a VPN such as Tailscale).
3. **Friends**: click **JOIN** and paste the host's Steam server id or IP address.
4. **Host**: load your campaign or start a skirmish as usual. Every mission is shared with your friends automatically.
5. **Give soldiers to your friends**:
   - in a mission: from the pause menu, **Co-op** entry;
   - on the Avenger: each player from their soldier's page, **PLAYER** entry.
6. **End turn**: the XCOM turn ends when every player has pressed it. Pressed again while waiting for the others, it is taken back and your soldiers get their actions back.

<details>
<summary><b>📋 Requirements and things to know</b></summary>

- **Everybody needs the same version of the mod** (shown in the box).
- **Everybody needs the same gameplay DLCs**: Alien Hunters, Shen's Last Gift, Tactical Legacy Pack. Cosmetic DLCs may differ.
- **Other mods**: use the same ones on every side. A window lists the differences when someone joins.
- **The campaign belongs to the host.** The host saves it and decides on building, the geoscape and missions. Every player may start research and proving ground projects, reorder or cancel the proving ground's queue, build items, buy and sell at the black market, build, upgrade and remove facilities, clear rooms or cancel a construction or a clearing, assign, move and unassign engineers and scientists, recruit soldiers (who then belong to them); the others are told. Flying the Avenger and scanning stay the host's. The host chooses what they may do with **PLAYERS' RIGHTS**, in the co-op box once hosting.
- **A player who leaves mid-mission**: the host plays their soldiers until they come back.
- **No pause** during a co-op session.

</details>

## ✨ Co-op extras

- 🤝 **Shared kills**: you damaged an enemy this turn and a friend's soldier finished it off? Your soldier gets half a kill toward their promotion, split if several of your friends' soldiers helped. The killer keeps the kill.

## 🐞 Found a bug?

Click **REPORT A BUG**, in the main menu box or in the pause menu's **Co-op** screen. Write a line if you like, then confirm. Still in the game where it happened? Tick the box: the report then carries this game's state, so we can reopen it, and a picture of the game's scene. If the game crashed during a co-op session, the mod offers a report at the next launch. You can also open an [issue](https://github.com/VorpalFox/XCOM2-United-Resistance/issues).

## 🗺️ Coming next

| | |
|---|---|
| ⏩ **Smoother transitions** | Friends load at the same time as the host between the Avenger and a mission, instead of after them. |
| 📨 **Steam invitations** | Invite a friend from Steam. |
| ✨ **Polish** | The small details noticed in playtests. |
| 🧩 **Other mods** | Not tested yet with big mods (Community Highlander, Long War of the Chosen, class or weapon mods). |

The full plan: [milestones](https://github.com/VorpalFox/XCOM2-United-Resistance/milestones).

## ⚙️ How it works

The host is authoritative: only its game runs the rules. A friend joins like loading a save: they receive the host's game history, then every new change, live. A friend's actions go to the host, which checks them and runs them. UnrealScript only, on top of the game's own multiplayer layer: no native code, no Highlander, no other mod needed.

Details: **[ARCHITECTURE.md](ARCHITECTURE.md)** · How to help: **[CONTRIBUTING.md](CONTRIBUTING.md)**

## 🙏 Credits

- Inspired by the **XCOM 2: Tactical Co-Op** mod, which no longer works.
- Firaxis Games, for XCOM 2 and its SDK.
- [X2ModBuildCommon](https://github.com/X2CommunityCore/X2ModBuildCommon) (X2CommunityCore): the build tool.

## License

[MIT](LICENSE). XCOM 2 and its content belong to Firaxis Games and 2K: this repository only contains the mod's code. X2ModBuildCommon (`.scripts/X2ModBuildCommon/`) keeps its own MIT license.
