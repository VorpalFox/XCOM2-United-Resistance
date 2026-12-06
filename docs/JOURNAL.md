# Journal

The main steps of the project. The details are in the git history.

## Level 1: co-op in a tactical mission (2026-11-30 to 2026-12-02)

- **Study**: the old *Tactical Co-Op* mod no longer works. It played a campaign in alternating turns and copied the game's ruleset. We rewrote the mod instead, with an authoritative host and the game's own multiplayer layer.
- **Technical spike**: direct IP connection between two games, messages through the game's "remote commands". The client loads the host's mission from its history, like a save, and replays every new frame. The client moves soldiers through the host.
- **Client interface**: the client plays with the normal interface. Its actions are caught by its ruleset and run by the host, which rebuilds them.
- **What it took**:
  - overriding the exact multiplayer controller class;
  - forcing the input state during the replay;
  - forcing the XCOM player as the local player.
- **Solo rules kept in a session**: with a connection open, `IsMultiplayerGame()` is true and the game applies multiplayer rules, even on the host. The overrides cover crits, suppression, Stasis Lance, Shadowbind, units that appear during a mission, cameras, flyovers and F5.
- **Player features**: area abilities (the host computes the targets), hacking, soldier ownership, simultaneous XCOM turn, menus (the co-op box on the main menu, automatic sharing, the Co-op screen of the pause menu), disconnection and reconnection.
- **Up to 4 players**, and players joining during a mission.
- **Automated test** (`tools/autotest.ps1`): host and clients on one PC through Sandboxie.
- **Version check**: the build id is sent when joining, and a different build is refused.
- **Steam mode** (experimental): Steam sockets instead of direct IP.
- **First Workshop release**, friends only.

## Level 2: campaign missions (2026-12-02 to 2026-12-03)

- **Campaign history**: about 7 MB, and it was lost on the way. `UR_HistorySender` now throttles it.
- **Whole campaign loop tested**: Avenger, mission, way back.
- **Mission creation**: the host closes its server while it creates a mission. With a connection open, the game skipped the solo steps: no aliens, and the first mission stuck on its loading screen.
- **Different content**: different gameplay DLCs are refused; different cosmetic DLCs and mods get a warning window.
- **Host crash on the way back to the Avenger after a long mission**: the network manager kept a context per action, which held on to the mission's actors. Fixed.

## Level 3: the shared Avenger (2026-12-03 to 2026-12-06)

- **Read-only Avenger**: the client opens the host's Avenger from the received history, read only, and every action control is greyed.
- **Ownership in the campaign**: who plays which soldier is stored in the campaign, on the soldiers.
- **Each player manages their own soldiers**: changes go to the host, which checks and applies them. Dismissing and giving a soldier.
- **Shared screens**:
  - the after-mission screens;
  - the squad screen, with slots per player and READY;
  - the geoscape: the host's time, read only for the clients;
  - the host's alerts and pop-ups;
  - its narrative moments;
  - the Skyranger departure.
- **Window rule**: opening a window follows the host; closing one is never shared.
- **Reactive screens**: open screens are rebuilt when the other side changes something.
- **Player colours**: in the soldier lists, with a legend.
- **Transfer screen**: a black screen hides the client's main menu between the Avenger and a mission.
- **Solo behaviours restored**: first-time tutorial windows, rare enemies' visualizations, achievements shared with the players.
- **Soldier bonds**: decided by the soldiers' players.
- **Mission summary on the client**: with no combat interface under it.
- **Five playtests** drove these fixes. Automated test `-FromAvenger`: host 61/0, client 104/0.

Next: the test between two PCs through Steam, then the public release. Then the [roadmap](ROADMAP.md).
