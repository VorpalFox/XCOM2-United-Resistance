# Roadmap

| Level | Content | Status |
|---|---|---|
| 1 | Co-op in a standalone mission (skirmish, saved mission): 2 to 4 players, simultaneous turn, reconnection | ✅ |
| 2 | Campaign missions shared with the players | ✅ |
| 3 | The shared Avenger: each player manages their own soldiers, shared squad screen, after-mission screens, geoscape (read only), pop-ups, bonds | ✅ automated tests. To do: the test between two PCs through Steam, before the public release |
| 3.5 | Smoother transitions | Studied |
| 4 | The players act on the shared campaign | Studied |
| — | Steam invitations | Studied |

## 3.5: smoother transitions

Today a client starts loading once the host has finished. The host only shares a map once it is ready. The host's server also goes down while it creates a mission or goes back to the Avenger, so the client reconnects through the main menu (hidden by the transfer screen). On top of that, the full campaign history (about 7 MB, 14 s) is sent at each mission ↔ Avenger transfer.

In this order:

1. **History throughput**: `UR_HistorySender` is set cautiously (300 KB/s). Try faster.
2. **Load the map in advance** (Avenger → mission, a save loaded by the host, the first mission of a new campaign): the client opens the map while the host creates the mission, then waits for the history before building the battle. Today the battle starts with the map load.
   - The mission's map is known as soon as the mission appears on the geoscape (`XComGameState_MissionSite.GeneratedMission.Plot.MapName`).
   - The map of a save can be read from its header without loading it (`SaveGameHeader.MapCommand`).
   - A full-screen movie stops the host's network: whatever the client needs during one (the first mission's map during the intro) has to leave **before** it.
3. **Mission → Avenger, the map first**: the Avenger's map is always `Avenger_Root`. The client opens it as soon as the mission ends, and `UR_HQGame` waits for the campaign before building the strategy layer.
4. **History delta**: the client already has the campaign from before the mission, so the host only needs to send what changed.
5. **Reactive customization**: a soldier's look changed by another player, updated live on an open screen.

## 4: the players act on the shared campaign

At level 3 a client sends the game state it changed (`UR_StrategyChanges`), refused if the host changed the same objects since. That works for a player's own soldiers. It does not for the campaign: everything goes through the Avenger's headquarters object, which the host and the geoscape's time change all the time.

**Intents, not states.** The client sends what it wants to do: "start research X", "build 1 item Y", "build facility Z in room 7". The host checks it is possible now and runs it with the game's own code, then everybody gets the result with the history. The game's rules and costs apply as they are; a refusal says why.

Decided so far: rights are decided action by action, and an action runs as soon as it is allowed. The time and the missions stay the host's.

| # | Step | Delicate points |
|---|---|---|
| 1 | The intent framework: a generic command, an answer with the reason, a notice to everyone ("Player 2 started …"), rights per category | Keep the level 3 blocking |
| 2 | Research, proving ground projects | One research at a time |
| 3 | Engineering, black market | Costs checked when the host runs it |
| 4 | Facilities: build, upgrade, clear rooms | Power, engineers, rooms |
| 5 | Staff slots (bond training, infirmary, training center) | The same staff member asked for by two players |
| 6 | Covert actions | Soldiers of several players |
| 7 | Resistance orders | Once a month: who decides |
| 8 | Geoscape proposals: mark a place, visible to the host | Visual only |

Risks: each screen has its own logic (costs, events, narration), so the host must call the game's functions rather than copy them. Strategy mods that replace these screens would not be caught.

## Steam invitations

The game provides Steam lobbies (`OnlineGameInterfaceXCom`): `CreateLobby`, `InviteToLobby`, `OnLobbyInvite`, `GetLobbyFromCommandline`, `ShowInviteUI`. The plan:

- In Steam mode, HOST also creates a friends-only lobby, with the host's Steam id and build in its data.
- An INVITE button opens the Steam overlay.
- An accepted invitation joins the lobby, reads the host's id and joins it.

To check: that the game's own multiplayer invitation handling does not catch these invitations, and that a game launched from an invitation loads the mods.
