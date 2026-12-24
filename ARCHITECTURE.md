# United Resistance: architecture

How the mod is built. Players: see the [README](README.md); building, testing and pitfalls: [CONTRIBUTING.md](CONTRIBUTING.md). Each class also starts with a comment that explains its role and the decisions behind it.

## 1. Principles

| Principle | In the code |
|---|---|
| **The host is authoritative** | Only the host's game runs the rules (ruleset, AI, randomness, campaign). A client never adds anything to its own history. |
| **A client joins like loading a save** | The host sends its full game history. The client opens the same map from it: the game takes its "load a save" path and rebuilds everything from the history. |
| **The client stays in replay** | In a mission, the game's multiplayer replay (`XComMPReplayMgr`) plays the frames the host sends afterwards (partial histories). On the Avenger, the partial histories are simply added to the client's history. |
| **A client's actions go through the host** | The client's ruleset catches what its interface submits and sends it to the host. The host checks it, **rebuilds** the action and runs it. The result comes back with the next partial history. |
| **The game's network layer** | `XComGameStateNetworkManager`, the one the game uses for its own multiplayer: direct IP or Steam sockets, "remote commands", history transfers. No transport of our own. |
| **Official extension points only** | `X2DownloadableContentInfo`, `UIScreenListener`, `ModClassOverrides`, event listeners, delegates of the network manager. No native code, no Highlander. |
| **Saves stay readable without the mod** | Nothing of the mod is stored in the campaign except unit values of the base game (who plays which soldier). |

## 2. Repository

```
├── README.md, ARCHITECTURE.md, CONTRIBUTING.md, LICENSE
├── media/                       the README's images
├── build.cmd                    command-line build: build.cmd [default|debug]
├── UnitedResistance.XCOM_sln    ModBuddy solution
├── .scripts/                    build entry point (build.ps1) and X2ModBuildCommon v1.2.1
├── tools/
│   ├── autotest.ps1             automated co-op test (CONTRIBUTING.md)
│   ├── reports/                 bug reports: the Cloudflare Worker that receives them, the maintainer's script
│   └── write_build_info.ps1     writes UR_BuildInfo.uc (the build id) at each build
└── UnitedResistance/            the mod, as published on the Workshop
    ├── Config/                  XComEngine.ini (class overrides), XComGame.ini, XComEditor.ini
    ├── Localization/            UnitedResistance.int (English), .fra (French, UTF-16)
    └── Src/UnitedResistance/Classes/
```

## 3. A tactical mission

### Session and connection

The co-op session is not tied to a mission. The players join it on the main menu (`UR_ShellListener`: the box at the top right). The host then plays normally, and each mission it plays is shared with the players by itself.

- **Join**: `CreateClient` then `UR_Hello` (player id, build id, gameplay DLCs), repeated every 2 s until the host answers. A command sent before the host has accepted the connection is lost.
- **Accept or refuse**: the host answers `UR_Welcome` with a slot (0 the host, 1 to 3 the clients), or `UR_Refused` with a reason: different build, different gameplay DLC, game full.
- **Content check**: DLCs and mods of both sides are compared (`UR_ContentCheck`); a window lists the differences.
- **Player id**: drawn once and kept in the player's config (`UR_Settings`). The game has no reliable id of its own: a game without Steam is called `SteamworksNotInitialized#…`.
- **Players** (`UR_Players`): the list of players and their states, indexed by slot.
- **Latency** (`UR_Latency`): every 2 s the host sends a numbered measure to everyone, each client answers it at once; the time in between is that player's latency. The measure carries the latest values, so every player sees everyone's in the players' lists. Measured on the game's frames, so it is what the players feel rather than the network's raw ping.
- **Addressing**: every command goes to every connection. A client command starts with the sender's slot; a host command starts with the target slot (`-1`: everyone).

### Sharing a mission

1. **Host** (`UR_NetSpike.HostAutoShare`, then `ShareMission`): when players of the session are outside its mission, during the XCOM turn, it sends:
   - the soldier ownership table,
   - the full history,
   - `UR_LoadMission`.

   On the first share, the host waits for the players (`UR_UIWaitPlayers`).
2. **Client**: once it has both the history and the request, it opens the mission's map with `?game=XComGame.XComMPTacticalGame`.
   - Only the game classes listed in `XComGameInfo.SetGameType` are accepted there. So the client keeps the multiplayer game class, and the mod replaces the classes it uses: its ruleset (`UR_ClientRuleset`) and its player controller (`UR_MPTacticalController`).
   - `InitBattle` finds no start state at the top of the history and takes the "load a save" path.
3. **Client, once the map is loaded** (`UR_ClientTacticalListener` polls until it is):
   - the replay starts;
   - the client sends `UR_ClientReady`;
   - its ruleset becomes interactive.

### Broadcasting (host to clients)

`UR_HostSync`, an actor of the host's map, sends a partial history when all of these hold:

- the history has grown and stayed stable for 0.25 s;
- no player is loading: frames sent during a load would be lost;
- the previous send has been acknowledged (`HistoryReceived`, sent by the game's multiplayer ruleset).

An acknowledgement missing after 10 s no longer blocks the host: it sends the next frames, and the player who lost frames rejoins by itself. Each latency measure (`UR_Latency`) also carries the number of frames the host has sent. If a synchronized client is still behind that number 20 s later, it takes the lost-connection path: it goes back to the main menu, joins the host again, and the host shares the mission again with the full history. During a load or a paced transfer, the host sends no number, so a client behind for those reasons is not sent back. A synchronized client that gets no measure at all for 30 s takes the same path: the host closed its connection, and the game does not tell the client. The host's log lists every connection when an acknowledgement is missing, and whenever there are more connections than connected players.

Big histories go out through `UR_HistorySender`. The game puts all the pieces of a history in its network queue at once, and a campaign's history (about 7 MB) was lost on the way. `UR_HistorySender` hands the pieces to the queue little by little:

- it announces each big transfer to the clients (`UR_XferStart`: its number of pieces);
- each client counts the pieces received so far (`UR_HistoryReceiver`, the network manager's `InGameData`) and acknowledges them every frame (`UR_XferAck`);
- the host keeps at most `AckWindow` pieces (128, about 78 KB) given and not yet acknowledged, by the slowest client. The transfer goes as fast as the link allows;
- beyond the window, the pieces go on at 300 KB/s, the pace of version 1, up to 240 unacknowledged: slow acknowledgements never make a transfer slower than version 1;
- one transfer at a time: the next starts once every client has the previous one;
- without acknowledgements (a client loading a map, an unknown case), the transfer goes on at 300 KB/s, the pace of version 1;
- a client loading a map reads nothing: a history sent to every connection would overflow its connection, which the game then closes. So the host shares the mission with newcomers only once nobody is loading;
- one lost piece and the game drops all the next ones: the transfer never ends. A client on the main menu whose mission stops arriving for 30 s joins the host again, on a new connection.

The window and a ceiling are set in `Config/XComGame.ini` (`[UnitedResistance.UR_HistorySender]`).

### A client's action

1. **Client**: the interface submits an ability context (moves included). `UR_ClientRuleset` catches it, and `UR_Actions` encodes it into `UR_Action`: ability, source, target, positions, path.
2. **Host**: `UR_Actions.ExecuteOnHost` checks the action:
   - the soldier belongs to that player;
   - the action is available in the host's rules cache;
   - the target is one of the host's available targets;
   - an area ability is in range.

   The host then computes the units in the area itself, and calls `ActivateAbility`: it builds its own context, with its own random seed.
3. **Host to client**: `UR_ActionResult` (`OK`, `refused`, `failed`). The action comes back with the history.

Hacking takes two steps (`UR_UIHackingScreen`). The game reads the chosen reward on the open hacking screen. So the screen opens on both games, and the client's choice is applied on the host's screen (`UR_HackChoice`).

### Soldiers and turns

- **Ownership**: a table in `UR_NetSpike`, from a soldier's ObjectID to a player's slot. ObjectIDs are the same on every side.
  - Each player selects and plays only their own soldiers: `UR_TacticalController` on the host, `UR_MPTacticalController` and `UR_ClientRuleset` on the clients.
  - Their soldiers' flags show the player's colour (`UR_UIUnitFlag`).
  - A unit that appears during the mission goes to the owner of the soldier whose last ability targeted it.
- **Simultaneous turn** (`UR_TurnSync`): the XCOM turn ends when every player present has pressed End turn. A player who pressed it loses its soldiers' action points (kept by the host); pressed again before the turn ends, it is taken back and the points are given back (#24).
  - A player who is ready before the others loses their soldiers' action points, so the ready state cannot be taken back.
  - `UR_TurnStatusListener` shows who the turn waits for.
- **Disconnection** (`UR_Players`): a closed connection does not say which player left, so the host takes a roll call (`UR_RollCall`).
  - A player who does not answer is marked away: the host plays their soldiers.
  - A client that loses the connection goes back to the main menu, joins again by itself, gets the mission again and gets its soldiers back.

### End of a mission

- **Mission summary**: the client shows its own when the host's appears (`UR_Summary`). The client's replay never reaches the end rule of the game, so `UR_ClientRuleset` shows it and treats the game as over from then on.
- **The host's server goes down at two moments**, and the clients go back to the main menu and join again (`UR_NetSpike.StartReconnect`):
  - **Creating a mission**: with a connection open, the game thinks it is a multiplayer game and skips the solo steps (aliens, objectives, intro). So `UR_HostRuleset` closes the server during the creation and reopens it after the intro.
  - **Leaving a mission**: this goes through the game's `disconnect` command. On the new map, the host takes a roll call (`UR_ServerProbe`) and restarts its server if nobody answers.
- **Transfer screen**: while a client reconnects, a black screen (`UR_UITransfer`) hides its main menu. Its Cancel button leaves the session.
- **End of the session**: a host that quits the game (exit to desktop, from the pause menu or the main menu) first tells its players (`UR_Closed`), then quits half a second later. They go back to their main menu, which says the host closed the session.
- **The mission's map in advance** (2.0): when the host leaves its Avenger for the mission it launched, the client opens that mission's map at once instead of the main menu (the plot is chosen when the mission appears on the geoscape: `GeneratedMission.Plot`). Its GRI (`UR_MPTacticalGRI`) holds the battle until the host's history comes, the loading screen still up, while `UR_PreloadWaiter` joins the host again from there. The client keeps its history, which the main menu would empty. `UR_Settings.bNoMapPreload` gives back the main menu.
- **The Avenger in advance** (2.0): the same on the way back. When the host leaves a mission for its Avenger (its mission-end message says where it is now), the client opens `Avenger_Root` at once (with `game=`, since the tactical map's option carries over). `UR_HQGame` holds its start until the host's history comes, and `UR_PreloadWaiter` joins the host again. If the host goes to its main menu instead, the client drops the Avenger and goes there too.
- **A loaded save's map in advance** (2.0): once the host has read a save (`UR_UILoadGame`), it sends the save's map (`UR_SaveMap`). A client on its main menu, on the host's Avenger or in its mission opens it at once, the Avenger or a mission's map, as above, and gets the new history whole. The host does the same for the players on their main menu when it creates a mission (a new campaign's first one). While it waits there, `UR_PreloadWaiter` keeps the game's connection errors silent.
- **Only the history's changes** (2.0): a client that opened the map in advance kept its history, so the host sends it only what changed (`SendHistoryTo`), about 1 MB instead of 4–8 MB. A partial history is a binary delta from the last history sent (`BaseHistoryData`), and the client checks that base by hash. A map change empties that base on both sides, so each keeps a copy: the host the last three sends, the client the last one it received. Once welcomed, the client tells the host how many frames it kept (`UR_HistoryBase`). The host sends the delta from that send when every player concerned kept the same one, and the whole history otherwise. Its load request names the frame count to reach. If the delta does not fit, the client's game asks for the whole history by itself; the host paces that send. `UR_Settings.bNoHistoryDelta` always sends the whole history.
- **Crash fix**: on the host, `UR_HostRuleset` empties the network manager's list of contexts when the map ends. Otherwise it keeps references to the mission's actors and the game crashes on the next map.

## 4. The campaign: the shared Avenger

When the host is on its Avenger, the players of the session get its campaign:

- **Host** (`UR_NetSpike.HostStrategyTick`): sends the full history, then `UR_LoadStrategy`.
- **Client**: opens `Avenger_Root`. `UR_HQGame` replaces the Avenger's game class and rebuilds the base from the received history, like a loaded save without a file.
- **Afterwards**: every change of the host's history goes to the players as a partial history.

### What a client may do

- **Its own soldiers**: armory, loadout, promotions, customization, dismissal, giving a soldier to another player (`UR_UIGiveSoldier`).
- **The campaign, by intents** (3.0): research, Shadow Chamber and proving ground projects, engineering, the black market, facilities (build, upgrade, clear, remove, cancel), engineers and scientists in their slots, recruitment. The client sends what it wants ("start research X"), not a game state; the host checks it and runs it.
- **Everything else is the host's**: soldiers' slots (training, psionics...), resistance orders, covert actions, the Avenger's flights and scans, missions.

### Intents

A game state built on the client works for its own soldiers, which nobody else touches. The campaign goes through the Avenger HQ object, which the host and the geoscape's time change all the time: such a state would almost always be stale. So for the campaign the client sends an intent (`UR_Intents`): a category, a verb, an object.

1. **Client**: on a screen of an allowed category, the confirmation (the list's `OnItemDoubleClicked`: the entry's button, a double click, Enter) sends the intent instead of running the screen's code (`UR_StrategyClientListener.OnIntentConfirm`). Nothing of the game runs on the client. Switching the current research first asks with the game's own window. The proving ground's queue (`UIFacility_ProvingGround`): its up, down and cancel buttons send intents too, greyed as the rights say (`HookProvingQueue`); cancelling first asks with the game's window. Engineering (`UIInventory_BuildItems`) and the black market's purchases (`UIBlackMarket_Buy`, asked first with the game's window) go the same way; its sale (`UIBlackMarket_Sell`) sends the quantities chosen with its confirm button. The black market's entry in the Avenger's Command shortcuts (`UR_MarketShortcut`, host and clients, the list shown again when the game rebuilds it without the entry), and on a client its button on the geoscape, open its screen when the host's Avenger is landed at the open market (never a scan, nor a flight: what takes time stays the host's). Facilities: a free room's `UIChooseFacility` and a facility's upgrades (`UIChooseUpgrade`) send intents; a room's EXCAVATE, and the game's "begin excavation?" when leaving a staffed room, send one to clear it (`UR_UIRoom`, a class override; leaving without excavating sends the engineers' removal, and the room is left at once); on the Avenger's grid, a room's CANCEL (its construction or clearing) and a facility's REMOVE ask with the game's window and send one. Staff (`UIFacility`, `UIRoom`): the choice in a slot's drop-down list sends one (`OnStaffPicked`); the game's window after a unit is put in a slot is closed on the host and never sent, since the notice says it (`UR_AlertSync.IsStaffAlert`). Soldier slots (training, infirmary, psionics, the guerrilla school, bond training): each player puts and takes back its own soldiers, no right needed. The slot's list shows only the player's soldiers (`UR_UIPersonnel_DropDown`, a class override, host included); the game's window or screen that follows (start the training, the class, the psionic ability, the bond's confirmation in `UR_UISoldierBondConfirmScreen`) sends the intent with the choice, and a click on a slot holding another player's soldier is refused with that player's name (`OnSoldierSlotClick`). The end of the month's resistance orders (`UR_UIStrategyPolicy`, a class override) are a shared window: it opens on every player with the host's and only the host closes it (no CLOSE button, Escape and Continue refused on a client; closed with the host's). Every player drags the cards, no right needed: on a client each move sends one; every side shows the slots again as they change. Recruitment: `UR_UIRecruitSoldiers` (a class override) sends one for the recruit confirmed.
2. **Host**: checks it (the player on the Avenger, the category allowed, the project available, its requirements and cost) and runs it with the game's functions, the ones its screens call: `XComHQ.SetNewResearchProject` after pausing the current project (the last choice wins), `UIChooseProject.StartNewProvingGroundProject` on a screen never shown (`UR_UIChooseProject`), the queue's swap and `CancelProvingGroundProject` (refunded) as `UIFacility_ProvingGround` does them, an item built as `UIInventory_BuildItems.ManufactureItem` does it, `XComGameState_BlackMarket.BuyBlackMarketItem` and `TradingPostTransaction` at the market's prices, `XComHQ.AddFacilityProject`, an upgrade as `UIChooseUpgrade.StartUpgradeFacility` does it, `XComGameState_HeadquartersRoom.StartClearRoom`, `XComHQ.CancelFacilityProject` and `CancelClearRoomProject`, a facility removed as the grid's REMOVE does it (its staff out first), `XComGameState_StaffSlot.AssignStaffToSlot` and `EmptySlot`, the orders' slots as `UIStrategyPolicy` fills them (`PlaceCardInSlot`, `RemoveCardFromSlot`, a swap when the other card fits the slot left; the last move wins), only while the host's orders window is open, a soldier slot's `FillSlot` (with the class or psionic project as `UIChooseClass` and `UIChoosePsiAbility` make it) and `EmptySlotStopProject`, only for the player's own soldiers in a free slot (bond training of two players' soldiers once both players asked: `UR_SoldierBonds.AgreeTraining`), `XComGameState_HeadquartersResistance.GiveRecruit` (the recruit then planned for the player who recruited it). The game's events, narration and pop-ups happen on the host as usual.
3. **Answer**: the sender gets accepted or refused with a reason key, shown in its own language in the game's banner. Every player gets a notice in the same banner: the sentence on top ("Player 2 started a research"), what it is about under it in a larger font, then what it replaced, smaller (a black market purchase: its price; a sale: the supplies received, all at once). The banner is kept above the black market's screens while one is open (`KeepNoticesOnTop`: they covered it). What the host does itself on its screens gets the same notice on the players' side (`UR_HostNotices`: found in the history, compared with what it held; a proving ground project done at once, never queued, too). The change itself comes with the next partial history, seconds later: a client holds a notice until its history has the host's frame the notice names, so the notice and the screens' change show together, and sends one intent at a time: the next one is refused with "waiting for the host" until the last one's answer and change are in (at most 15 s, `IsWaitingHost`). A choice another player's action made pointless closes back to the room with why (`CloseOutdatedChoices`): a slot's class, psionic ability or bond screen whose slot was taken, a facility's upgrades with one bought meanwhile.

**Rights**: per category (`research`, `shadow`, `provingground`: start and reorder its queue, `provingcancel`, `marketsell`, `facilitybuild`: build and clear rooms, `facilitycancel`: a construction or a clearing, `facilityremove`, `staffassign`: a free engineer or scientist in an empty slot, `staffmove`: anyone taken out of a slot, emptied, replaced or moved from another one; the host decides which from its own state; `covertlaunch`: a covert action launched) and per currency (`spendsupplies`, `spendmaterials`: alloys, elerium, cores and corpses, `spendintel`): an action that costs something also needs the right of each currency it spends, from its template's cost (`UR_Intents.CheckSpending`). What only spends has no right of its own: recruiting, engineering, the black market's purchases, a facility's upgrade, chosen by the host with the RIGHTS button of the main menu's co-op box once it hosts (`UR_UIIntentRights`), kept in its settings (`UR_Settings.IntentRights`), everything allowed by default. The window shows one line per right, in three groups (research and development; construction, staff and covert actions; spending). Some lines have three levels, each including the previous one: research and Shadow Chamber (start, then replace the project in progress, which the game pauses first), the proving ground (start and reorder, then cancel too: `provingcancel`), construction (build, clear and cancel, then remove a facility too: `facilitycancel`, `facilityremove`), staff (assign, then move or take out too: `staffmove`). The others are allowed or not. The host sends them with the roster and at each change; the screens of a denied category stay greyed on the clients, and the host refuses anyway what the rights do not allow.

**Covert actions** (#17, `UR_CovertActions`, `UR_UICovertActions`): every player opens the covert actions' screen and prepares an action together, on the host's game state. A preparation lasts while someone looks at it: each screen tells the host which action it shows; a player who leaves an action takes its own soldiers back, and once nobody looks at it the host empties it as the game's screen does (slots and optional costs). Each player puts and takes back only its own soldiers, the host included (engineers and scientists: the staff rights). The optional costs follow the spending rights; launching needs the `covertlaunch` right (allowed or not: a launched action cannot be cancelled) and the spending rights of its costs. Rewards are the campaign's; a new faction soldier goes to the player with the most soldiers on the action, the one who launched it on a tie; a rescued soldier keeps its player.
- **Who owns a soldier is stored on the soldier**: the player's id, in four unit values of the base game (`UR_Ownership`). A player gets their soldiers back from one session to the next, even in another slot.

| Class | Role |
|---|---|
| `UR_StrategyClientRuleset` | The client's strategy ruleset. Every strategy screen changes the campaign through `SubmitGameState`. Here, a change that only touches the player's own soldiers goes to the host; any other change is blocked. |
| `UR_Intents` | The campaign's actions of a client (3.0): the intent sent, checked and run by the host with the game's functions, the answer and the notice to everyone, the rights per category. `UR_UIChooseProject`: the proving ground's screen, never shown, where the host builds a player's project. `UR_UIIntentRights`: the host's window of the players' rights, in groups. `UR_HostNotices`: the notices of the host's own actions. `UR_MarketShortcut`: the black market in the Command shortcuts, while the Avenger is there. `UR_CovertActions`, `UR_UICovertActions`: the covert actions prepared together (#17). |
| `UR_StrategyChanges` | The host receives a client's changed game state and checks it: only that player's soldiers and their items, and nothing the host changed since the client's history frame. If it passes, the host copies it into a game state of its own and submits it. Actions that are not game states go as commands: dismissal, giving a soldier, a squad slot. |
| `UR_StrategyClientListener` | On every strategy screen (every 0.25 s, because screens rebuild their controls): the action controls greyed (an action reserved to the host says so in the game's banner; on another player's soldier, reserved to that player), except on the player's own soldiers. The Avenger's to-do notices about soldiers show the player's own only (`UR_UIToDoWidget`, a class override). The screens of the allowed intent categories stay active. It also rebuilds the open screens when a change arrives (`RefreshOpenScreens`), including another player's soldier's look: its customization and its armory pawn. On the host, it greys the other players' soldiers. |
| `UR_PostMission` | The host's stage after a mission (after-action report, loot, squad screen, geoscape, departure) goes to the clients. A client opens the same screens: it loads the Avenger like a save, and the game skips these screens on a load. |
| `UR_UISquadSelect`, `UR_SquadReady` | The host's squad screen on the clients, with the slots split between the players: each player fills their own slots with their own soldiers. Every player has a READY button; the mission leaves when everybody is ready. A ready player's slots and buttons are locked until they take READY back. |
| `UR_GeoscapeSync` | The time is the host's. A client may look at the geoscape at any time, read only: its own time is paused, it shows the host's clock and flying aircraft, and the map items ignore its clicks. |
| `UR_AlertSync` | The host's alerts, mission windows and other pop-ups open on the clients. Closing is never shared: each player closes their own copy, except the end of the month's resistance orders, closed with the host's (#18). A window whose buttons are the host's gets a CLOSE button on the client. The final mission's window, closed on a client away from the geoscape, keeps the screens under it instead of going back to the Avenger (`UR_UIMission_GoldenPath`, a class override, #106). Promotion windows and a unit's staff info (the host's click on the "engineer unassigned" warning) are not shared. |
| `UR_NarrativeSync` | The host's narrative moments (first visit of a room, advisors' lines, movies) play on the clients too. They come from the campaign's objectives, which only run on the host. |
| `UR_SoldierBonds` | A first bond is confirmed by the players of the two soldiers: by both players when the soldiers belong to two different players. The host keeps the confirmations and forms the bond. The first to confirm waits on `UR_UIBondWaitScreen` (CANCEL withdraws), the other player's confirmation opens by itself (its cancel declines); both told. The next levels are trained once both players put the pair in the training slot. |
| `UR_CrossPlayerBonds` | #112: bonds grow faster between two players' soldiers. The game adds cohesion in a static function, so the host looks at the Avenger every 2 s and scales the gain it just recorded (`MostRecentCohesionGain`, the cohesion last seen kept on the soldier: once per gain; `CrossPlayerCohesionScale`, 1.2). A soldier given to another player loses its bond progress with that player's soldiers (a bond's level kept), the give screen says it first. |
| `UR_Tweaks`, `UR_UITweaks` | The optional tweaks (Pair Programming, cross-player bonds, Pincer), each switched on or off by the host with the TWEAKS button of the main menu's co-op box once hosting, all on by default. Kept in its settings (`UR_Settings.DisabledTweaks`), sent with the roster and at each change; the clients read it for what they show (the hacking chance, the give warning). Off, a tweak stops giving and its GTS unlock (Pair Programming, Pincer) leaves the GTS's list (`ApplyAcademy`); what it gave stays. |
| `UR_HackAssist`, `UR_AcademyUnlocks` | #111: Specialists help hacks. Once Pair Programming is bought in the GTS (a Specialist unlock, Corporal, 60 supplies, added to the GTS at startup), every Specialist next to the hacker or the target adds 20% of their hacking (`HackAssistShare`). The game reads the hacker's hacking once, on the hacking screen (`HackOffense`, read back by the FinalizeHack rule): `UR_UIHackingScreen` adds it there, so the chance shown is the one rolled. After each hack, the hacker gets +1 hacking for good (`UR_AbilityRules`), and the helping Specialists too. |
| `UR_BiggerMissions`, `UR_SitReps`, `UR_SitRepEffects`, `UR_EnemyAbilities`, `UR_Effect_HPBonus`, `UR_BigSquadListener` | #96: bigger missions; Squad Size 0 and III in solo campaigns too, the tougher enemies and the XP only in a hosted game (`UR_Session.IsHosted`: the network layer up, the host alone too). Around the game's Squad Size I and II, 0 and III (`UR_AcademyUnlocks`, Corporal 25, Major 100, a template per difficulty: twice the cost on Legend, set in `XComStrategyTuning.ini`) add a soldier each; 0 keeps the former Squad Size IV's template name, so the campaigns that bought IV keep their soldier. The game counts only I and II by name, so as the squad screen opens (`EnterSquadSelect`, heard at once, before the screen counts its slots) the host adds a hidden sitrep of ours to the mission (+1 or +2 soldiers, never drawn at random), none on a mission with a fixed or limited squad; the clients get it with the mission, and the slots' split follows the slot count. The squad screen is the game's own class on the host, so its 8 slots are set from outside: 8 displayed, the slots' order for 8 pawns, two pawn locations added to the scene (`UR_PawnLocation`) a step behind the line, the slot list scaled down to fit. In a hosted game, every mission leaving the Avenger gets the hidden sitrep `UR_TougherEnemies` (`OnPreMission`), whose ability gives the enemies `HPBonusPercent` (10) more HP, the fraction rolled with the synced random as the chance of one more HP; each kill credits `KillCreditScale` (0.9) of a kill (`UR_SharedKills`). |
| `UR_Pincer`, `UR_Effect_Pincer` | #123: Pincer (shown as Flanking, the enemy Outflanked; "Pris à revers" in French), a GTS unlock (`UR_AcademyUnlocks`, every class, Sergeant, 75 supplies, listed only in a hosted game: `ApplyAcademy`, again when a save is loaded on the Avenger) and a tweak. An enemy is Pincered when two soldiers of different players see it (a Squadsight soldier: a clear line of sight) and have it in their primary weapon's range (melee: the dash), more than `PincerAngle` (120) degrees apart seen from it, cover ignored; unconscious, bleeding out, panicked, suppressed or mind-controlled soldiers do not count. Every enemy carries the rule: each campaign mission gets the hidden sitrep `UR_PincerRule` (`OnPreMission`), whose ability puts `UR_Effect_Pincer` on the enemies. It checks the rule as an attack hits (`GetBaseDefendingDamageModifier`, the history's positions): XCOM's attacks deal `PincerDamageBonus` (0.2) more base damage, the fraction rolled with the synced random, so the clients replay the host's damage. The effect is a debuff shown while the rule holds (`IsEffectCurrentlyRelevant`), realized again twice a second on the enemies' flags (`UR_UIUnitFlag`), with a two-second flyover as an enemy becomes Outflanked (each machine from its history). |
| `UR_Militia` | #124: Resistance militia. Host, at the start of each XCOM turn (`PlayerTurnBegun`): a player whose squad soldiers are all out (one of them lost, not a voluntary evacuation of the whole squad), while another player still has one standing, gets a Volunteer Army militia once per mission (M1, M2 after Magnetized Weapons, M3 after Plasma Rifle). Added as the game adds a unit mid-mission (an `eGameRule_UnitAdded` game state, abilities, two actions for the turn), mission-provided and out of the squad (no XP, no loot), on a free tile a few steps from the other players' soldier closest to the arrival point, towards it. Concealed if XCOM's squad concealment still holds (the squad never spotted). Its player is set in the ownership table before the history leaves (sent at once); unit value `UR_MilitiaFor` marks it (once per mission, kept on reload). A second game state's visualization shows the banner on every machine. |
| `UR_UIPersonnel_SoldierListItem`, `UR_UISquadSelect_ListItem` | Soldier lists and squad slots in the colour of the soldier's player. |

A full-screen movie stops the host's game loop, so its network too. The connection timeout is raised to 150 s (`Config/XComEngine.ini`) so that the players are not dropped during one.

## 5. Solo rules kept in a session

`IsMultiplayerGame()` is native and becomes true as soon as a connection exists: on the host after `CreateServer`, on a client after `CreateClient`. It cannot be avoided with the game's network layer. The game then applies some multiplayer rules and visuals, even in the host's solo game.

The mod restores the solo behaviour during a co-op session only (`UR_Session.IsCoopSessionActive()`); everywhere else it calls the original code. Most of these overrides are `ModClassOverrides`:

| Area | Override |
|---|---|
| Rules | flank crits, Stasis Lance, suppression, Shadowbind (`UR_AbilityToHitCalc_*`, `UR_Effect_*`). Abilities of units that appear during a mission (`UR_HostRuleset`). A mind-controlled unit moved to its controller's group, which the Highlander does only in solo (`UR_MindControl`, an immediate listener: `UR_ImmediateEventListenerTemplate`). |
| Visuals | camera following a unit, flyovers, exit cover (`UR_Action_*`). Overwatch camera, sync visualizations of rare enemies, framing of hidden abilities on the client (`UR_Visualizations`). |
| Saving | F5 quicksave on the host (`UR_AutosaveMgr`). The clients never save, and F9 stays blocked: it would desync the clients. |
| Other | first-time tutorial windows (`UR_TacticalController`), the controller's EVAC button, the achievements (`UR_Achievements`: shared with the players). A base game leak fixed: the projectiles' particle effects given back to the emitter pool, as the Highlander does (`UR_EmitterPoolSweeper`, off with the Highlander). Measures: the Avenger's slow frames with the screen they follow, solo included (`UR_HitchLogger`, `UR_HitchListener`), our own screen redraws timed (`UR_StrategyClientListener.RefreshScreen`), both with the wall clock (the engine clamps a frame to 200 ms, `Actor.Clock` is off). |

Kept as in multiplayer, by choice: no pause during a session; free camera scrolling during the enemy turn on the client.

`ModClassOverrides` do not reach the sub-objects declared in `defaultproperties`, such as the aim calculation shared by the standard shots. The DLCInfo patches those directly in the ability templates at startup (`PatchStandardAimTemplates`, `PatchVisualizationTemplates`, `PatchAbilityRules`).

## 6. Bug reports

The players send reports from the game in one step (`UR_BugReport`): the game's own report form (`UIInputDialogue`, report type: a title, a text, a check box). Its box becomes "I'm still in the game of the bug". The first time, the player is told what is sent and agrees.

- **What a report holds** (format `URR1`): a summary in JSON (description, version, role, players, latency, connection mode, DLCs and mods, where in the game), the mod's last 400 log lines, and the game's history and a picture of the game when the box is ticked. It also carries the other connected players' last log lines.
  - **Log lines**: the mod cannot read `Launch.log`, so every log line of the mod goes through `UR_Log`, which writes it and keeps it in memory.
  - **Picture**: the engine gives the script no way to read the screen, and the console's `shot` writes a file the mod cannot read. `UR_ScreenCapture` does what the photobooth does: a scene capture renders the player's view into a texture when REPORT A BUG is clicked, and `X2Photobooth.StartReadingPixels` copies its pixels where the script reads them. Nothing is written on the player's disk. The capture sees the 3D scene only, without any interface.
  - **Players' logs**: a problem one player reports often happened in another's game. Before building its report, the host asks each connected player for its log lines (`UR_ClientLogs`) and waits for them, 8 s at most. Each player sends them in parts of 1000 characters, a few per frame (`UR_LogUploader`), so that the burst cannot overflow the connection. The players are only connected to the host, so a player's report asks the host, which sends its own log and forwards the others' parts.
  - **Connection**: the engine's Steam and network errors are in `Launch.log` only. `UR_ConnectionDiag` logs what the script can see: on a client each join attempt as it ends (how long, whether a connection came, the hellos left unanswered, the Steam session with the host), on the host each connection the game accepts and "no connection received for N min" while alone. The summary gets a `connection` line (mode, Steam id, relay, game server id, attempts) and the path of `Launch.log` to attach.
  - **History**: the mod cannot read a save either, but a save is mostly the history, and the game serializes it for the network. `UR_ReportHistory` takes its pieces out of the network queue (`SendHistory`, the base of the next partial histories kept as it was).
- **The way out**: the engine has no TLS, only raw TCP (`TcpLink`). `UR_ReportLink` sends an HTTP POST, built a slice per frame by `UR_ReportSender`, because a campaign's history is about 7 MB and UnrealScript stops a loop after a million iterations. It goes to a Cloudflare Worker that accepts plain HTTP (`tools/reports/worker.js`, address in `Config/XComGame.ini`).
- **The maintainer's side**: a script (`tools/reports/ur_reports.py`) fetches the reports over HTTPS with a secret token. A report becomes a GitHub issue only once approved, with the description, the summary and the picture (`picture.png`). The logs and the history stay on the maintainer's machine. A Discord bot (`tools/reports/bot`) posts each new report with Publish and Reject buttons, which run the script's `approve` and `reject`.
- **Reopening a reported game**: the history's pieces, given back to the network manager as received (`UR_ReportHistory.Inject`), open the game the way a client joins one.
- **After a crash**: the engine does not tell a mod when the game quits. `UR_Settings.SharedGameRunning` is set during a co-op mission or Avenger, and cleared on a normal way out (main menu, the pause menu's quit). Still set at the next launch, it means the game stopped in the middle, and the mod offers a report.

## 7. Classes at a glance

| Class | Role |
|---|---|
| `X2DownloadableContentInfo_UnitedResistance` | Entry point: console commands, template patches, holds `UR_NetSpike`. |
| `UR_NetSpike` | Lives for the whole game (it survives map changes): connection, the dispatch of every remote command (`OnRemoteCommand`), sharing missions and the campaign. |
| `UR_Players`, `UR_Latency`, `UR_Settings`, `UR_ContentCheck` | Players and slots, command addressing, roll call. Each player's latency. The player's own config. The DLC and mod comparison. |
| `UR_HostSync`, `UR_HistorySender`, `UR_HistoryReceiver` | Host: broadcasting the history, sending it at the pace of the clients' acknowledgements. Client: counting and acknowledging the pieces. |
| `UR_ClientRuleset`, `UR_MPTacticalController`, `UR_ClientTacticalListener` | Client in a mission: catches its actions, unlocks the interface during the replay, starts the replay. |
| `UR_MPTacticalGRI`, `UR_PreloadWaiter`, `UR_UILoadGame` | Client: the mission's map (or the Avenger, `UR_HQGame`) opened in advance, waiting for the host's history; the host's load screen, which tells the save's map. |
| `UR_Actions`, `UR_UIHackingScreen`, `UR_AbilityRules` | Client actions: network format, checks and execution on the host, hacking. |
| `UR_Ownership`, `UR_TacticalController`, `UR_UIUnitFlag`, `UR_UICoopScreen` | Who plays which soldier: the table, the stored owner, the selection rules, the flags, the Co-op screen of the pause menu. |
| `UR_TurnSync`, `UR_TurnStatusListener` | Simultaneous XCOM turn. |
| `UR_PlayerDiscs` | Player colours in a mission: a disc under every XCOM soldier in its player's colour, the game's disc mesh with a copy of its gold material recoloured; local and visual only. |
| `UR_Pings` | Pings: Alt (or any key: a button of the Co-op screen, then the key pressed, caught with `SetRawInputHandler` as the game's key bindings screen; `UR_Settings.PingKey`) + left click marks the place or unit under the cursor; the click is caught in the controllers, the host sends it to everybody, shown as the game's world message (as its flyovers). The marker says what it points at (#126: `KindOf`, decided by the host from the game state on the tile or next to it: attack, cover, objective, hack, breach, explosive, loot, evac; a second ping on the same tile within 1 s: Danger). |
| `UR_Chat`, `UR_ChatListener` | #99: text chat, on any map of a co-op session (lobby, Avenger, mission). Its key (T, set in the Co-op screen next to the ping's) opens the game's text input (`UIInputDialogue`: accents as typed, no game key meanwhile). A client sends its message to the host (`UR_ChatSend`), the host to everybody (`UR_ChatShow`), as character codes. A block on the left, halfway up, on the top screen: "Player: message", the name in its colour, each message 8 s then fading out, 4 at most (`MessageSeconds`, `MaxMessages`); the last ones again while typing. One actor per map (`UR_ChatListener`), the messages kept in `UR_NetSpike`. |
| `UR_DebriefStats`, `UR_Debrief`, `UR_DebriefListener` | #95: the mission debrief. The host counts each soldier's numbers itself during a co-op mission, from the game's events (shots and their hit chance, dodges, each damage result once: dealt, taken, absorbed, to allies; heals from the HP before and after, objectives: hacks, objective interactions, a unit carried to the evac; tiles, overwatch kills, the HP left), kills with our shared kills' fractions. Kept in `UR_NetSpike`, fixed at the end of the mission, sent to each player when its after-action screen opens (`UR_DebriefHere`, then one command per soldier). On the after-action screen, a semi-transparent panel the clicks go through: a line per feat (and the funny ones) in the colour of the best soldier's player, a column per player. The host's Continue stays greyed (its keys held) until every player is there, then 4 s more. |
| `UR_CampaignRecords` | #95: each player's campaign records (biggest hit, most kills by a soldier, deadliest mission, most damage in a mission, missions played), and each soldier's highlights (per unit and feat: times won, best score). Kept by the host in the game's own analytics (`XComGameState_Analytics`, a metric per player id and record: the save stays readable without the mod), worked out at the end of the mission, written on the after-action screen; the beaten ones sent with the debrief ("New records!"). The Co-op screen's records page reads them in the players' copy of the history. |
| `UR_CareerListener`, `UR_UICareer` | #95: a CAREER button on the soldier detail, solo or co-op, opens the soldier's career sheet: the game's own numbers over the campaign (per unit in `XComGameState_Analytics`: missions, kills, attacks, damage, days wounded and in service; the game shows them only in the memorial) and its co-op highlights (times won, best score). |
| `UR_UILeaderboard` | #95: two leaderboards in the Avenger's Command shortcuts (added by `UR_MarketShortcut`), every soldier of the campaign: the highlights (a line per highlight, its best soldier by times won or by best score) and the careers (the soldiers ranked by one career number, a button cycles them). |
| `UR_CoopPoster`, `UR_Photobooth_CoopAutoGen`, `UR_CoopPosterListener` | #125: the co-op poster. On its mission summary the host picks the best soldiers of each player from the debrief's numbers (most kills, then damage dealt; alive and fit for the photobooth: 2 each with 2-3 players, 1 each with 4, 6 at most) and a formation that holds them, and sends the choice with the text (the mission's name, the players' names). Every player takes the same poster at once on its own summary (a subclass of the game's tactical auto-gen, our soldiers and formation, our text set before the capture), in its gallery for the campaign; the game's poster is skipped. The host's Continue waits for every poster (15 s at most). Fewer than 2 players on it: the game's poster. |
| `UR_SharedKills`, `X2EventListener_UnitedResistance` | Co-op extras (README): the host splits half a kill between the soldiers of the other players who damaged an enemy during the turn it died (`AssistKillShare`, `XComGame.ini`); the fractions are kept on the soldier until they make a whole kill. In a hosted game (the host alone too, not a plain solo game), a kill credits its killer with 0.9 kill through the same fractions (`KillCreditScale`, #96). |
| `UR_ShellListener`, `UR_HostTacticalListener`, `UR_PauseMenuListener`, `UR_UIWaitPlayers`, `UR_UITransfer` | Menus: the co-op box, automatic sharing, the pause menu's Co-op entry, waiting for the players, the transfer screen. |
| `UR_StrategyListener`, `UR_StrategyMarker`, `UR_ServerProbe` | Host back on the Avenger: the end of the shared mission, and the server check. |
| `UR_HQGame` and section 4 | The shared Avenger. |
| `UR_Session`, `UR_HostRuleset`, section 5 | Solo rules kept in a session. |
| `UR_BugReport`, `UR_ReportSender`, `UR_ReportLink`, `UR_ReportHistory`, `UR_ScreenCapture`, `UR_ClientLogs`, `UR_LogUploader`, `UR_ConnectionDiag`, `UR_Log` | Bug reports (section 6). |
| `UR_AutoTest*`, `UR_DlcParts` | The automated test: inactive without its config file ([CONTRIBUTING.md](CONTRIBUTING.md#testing)). |
