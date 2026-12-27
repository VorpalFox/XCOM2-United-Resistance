//---------------------------------------------------------------------------------------
//  FILE:    UR_NetSpike.uc
//  PURPOSE: Technical spike.
//           Step 1: open a direct-IP connection and exchange our own messages through
//           XComGameStateNetworkManager's remote-command channel (as the MP lobby/chat do).
//           Step 2a: the host, in a tactical mission, shares it; the client receives the full
//           history and loads the same map like a saved game (LoadGame path), in replay mode.
//           Step 2b: the host streams the new history frames after each action (UR_HostSync),
//           the client's MP replay visualizes them.
//           Step 2c: the client asks the host to move one of the soldiers (URUnits / URMove);
//           the host validates and executes it, the result comes back through step 2b.
//
//  NOTE:    this object lives across map changes: never keep a reference to an Actor here
//           (it would prevent the old world from being garbage collected). Look actors up instead.
//
//           Driven by the console commands declared in X2DownloadableContentInfo_UnitedResistance.
//           Everything is logged under the 'UnitedResistance' channel in Launch.log.
//---------------------------------------------------------------------------------------

class UR_NetSpike extends Object;

const CMD_MSG  = "UR_Msg";
const CMD_PING = "UR_Ping";
const CMD_PONG = "UR_Pong";
const CMD_LOAD_MISSION = "UR_LoadMission";
const CMD_LOAD_STRATEGY = "UR_LoadStrategy"; // H -> C (slot): level 3, open the Avenger from the history just sent
const CMD_AVENGER_OPEN = "UR_AvengerOpen"; // C -> H: the host's Avenger is open here (a later player's campaign waited for it)
const CMD_CLIENT_READY = "UR_ClientReady";
const CMD_MOVE_REQUEST = "UR_MoveRequest";
const CMD_MOVE_RESULT = "UR_MoveResult";
const CMD_SAVE_MAP = "UR_SaveMap"; // H -> C (all): string the map of the save the host loads: the players open it in advance
const CMD_HISTORY_BASE = "UR_HistoryBase"; // C -> H: int our history's size, kept from the host's last send (2.0 #9); -1: send the whole history
const MAX_BASE_SNAPSHOTS = 3;              // host: copies of the bases of the last sends kept (a player may have missed the last one)
const HISTORY_DELTA_TIMEOUT = 60.0;          // client: seconds to wait for the changes the host announced before asking for the whole history
                                             // (a delta that does not fit: the game asks for it by itself, OnSendError_RequestNewHistory)
const CMD_REQUEST_NEW_HISTORY = "OnSendError_RequestNewHistory"; // the game, C -> H: a partial history did not fit our base, the host's game sends the whole history
const CMD_MP_HISTORY_RECEIVED = "HistoryReceived"; // sent by X2TacticalMPGameRuleset on the client after each received history

const DEFAULT_PORT = 7777;
const DEFAULT_ADDRESS = "127.0.0.1";

var bool bListening;          // our remote-command delegate is registered
var array<X2EventManager> KeptEventManagers; // each connection's own event manager, never destroyed (KeepConnectionEventManagers, #146)
var int NextPingId;
var array<float> PingSentTimes; // indexed by ping id

// Step 2a - client side
var string ClientGameClass;           // game class used by the client to load the shared mission
var bool bLoadMissionRequested;       // the host asked us to load its mission
var bool bHistoryReceived;            // the host's full history has arrived
var bool bIsSharedMissionClient;      // we loaded (or are loading) a mission shared by the host
var bool bForwardActions;             // client: send the UI actions to the host (URForward 0 = log only)
var string LastActionResult;          // client: last UR_ActionResult received from the host
var int NumActionResults;             // client: number of UR_ActionResult received (used by UR_AutoTest)

// Work item 2: unit ownership (see UR_Ownership). Parallel arrays: unit ObjectID, owner (EUROwner as int).
var array<int> OwnedUnitIDs;
var array<int> OwnedUnitOwners;
// The soldiers' players planned for the next missions are stored on the soldiers, in the campaign (UR_Ownership.
// GetStoredPlayerId). Host: what was given during a mission, written back on the Avenger (UR_Ownership.FlushPendingPlans).
var array<int> PendingPlanUnitIDs;
var array<string> PendingPlanPlayerIds;
var string PendingPlanCampaign;       // the campaign of those changes (UR_Ownership.GetCampaignId)
var string MyPlannedSoldiers;         // client: names of the soldiers planned for us (UR_Plan), shown on the main menu

// Co-op session (UR_ShellListener: Host / Join on the main menu). The host shares each mission it plays by itself
// (HostAutoShare); at the first share of a mission it waits for the players to load (bWaitForPlayers, UR_UIWaitPlayers).
var bool bWaitForPlayers;             // host: the wait screen should be shown until nobody is loading
var float AutoShareElapsed;           // host: seconds a player has been waiting for the mission
var bool bShareWaitLogged;            // host: "a player is still loading" logged for the share waiting (HostAutoShare)
var int NumLateJoins;                 // host: players who got the mission while it was already shared (automated test)
var bool bMissionEnded;               // client: the host left the shared mission (UR_MissionEnd), back to the main menu
var int HostPort;                     // host: port of the session (RestartServer)
var int NumServerRestarts;            // host: RestartServer calls (automated test)
var int NumServerProbesAlive;         // host: map changes the server survived, players answering (automated test)
var string MissingMap;                // client: the map of the host's mission that this game does not have (another mod's, #28), told on the main menu
var int NumMissingMaps;               // (automated test)
var string LastSessionMessage;        // why the session ended or failed, shown on the main menu box ("" if none)

// Work item 4: joining from the main menu (UR_ShellListener only displays this state). No Actor here.
var bool bJoining;                    // a join is in progress (retries until connected or timed out)
var bool bJoinAttemptClosed;          // client: the connection of the join attempt closed before the welcome: try again at once
var float LastJoinTime;               // client: RealTimeSeconds of the last Join (closes right after it are our own Leave's)
var bool bOwnLeave;                   // client: inside our own Disconnect (its close notification is not a failed attempt)
// Level 3, step 1: the players on the Avenger with the host, read only
var bool bLoadStrategyRequested;      // client: UR_LoadStrategy received, the Avenger opens once the history is there
var bool bIsStrategyClient;           // client: on the host's Avenger (UR_HQGame)
var int NumStrategyShares;            // host: strategy histories sent (automated test)
// 2.0 #9: only the history's changes to a player that kept one of the host's last sends (a map opened in advance)
struct HistoryBaseSnapshot
{
	var int NumStates;                 // history size at that send
	var array<byte> Data;              // the network manager's BaseHistoryData right after it
};
var array<HistoryBaseSnapshot> BaseSnapshots; // host: the last sends' bases, the oldest first (the map changes empty BaseHistoryData)
var int HostHistoryBase;              // host: history size at the last send to the players (the base of the next partial send), 0 unknown
var array<int> ClientHistoryBases;    // host, per slot: the size of the history the player kept from our sends, -1 unknown
var int NumDeltaSends, NumFullSends;  // host: histories sent to players opening a map (automated test)
var int ExpectedHistoryStates;        // client: the size the host's changes bring our history to (0: a full history comes)
var float DeltaWaitStart;             // client: RealTimeSeconds when the load request announcing the changes came
var array<byte> ReceivedBaseData;     // client: BaseHistoryData after the last history received (the base of the host's next delta,
                                      // checked by hash; the map changes empty it)
var int HelpBoxesFromFrame;           // client: the host's help windows still open or waiting from this history frame (0: none)
var int ReceivedBaseStates;           // client: the history size then
var int NumDeltasUsed, NumDeltaFallbacks; // client: histories brought up to date by the changes alone; those that needed the whole one
var int StrategySentStates;           // host: history size at the last strategy send
var int StrategySeenStates;           // host: history size at the last check
var float StrategySettle, StrategyShareWait;
var array<byte> AvengerOpening;        // host, per slot: 1 from the campaign sent until the player's Avenger is open (CMD_AVENGER_OPEN)
var float AvengerOpenWait;             // host: seconds a later player's campaign has waited for those Avengers
var int NumAvengerOpenWaits;           // host: campaigns that waited for them (automated test)
var int NumAvengerSilences;            // client: host silences on its Avenger (automated test)
var array<float> AvengerSilence;       // host, per slot: seconds on the Avenger without a latency answer (#138)
var int NumAvengerGone;                // host: players removed from the Avenger that way (automated test)
var int NumStrategyPartials;          // client: partial histories received on the Avenger
var int NumScreenRefreshes;           // both: open strategy screens refreshed after a change of the other side (UR_StrategyClientListener.RefreshOpenScreens)
var float StrategyWarningUntil;        // client: RealTimeSeconds until which "reserved to the host" shows (UR_StrategyClientListener)
var int NumStrategyBlocked;           // client: game state submissions blocked on the Avenger (UR_StrategyClientRuleset)
var string StrategyForwardedWhat;       // client: the soldier of the last change sent to the host (named if it is refused)
var int NumStrategyForwarded, NumStrategyAccepted; // client: changes of our soldiers sent to the host, applied by it (UR_StrategyChanges)
var array<string> CompatNotes;        // what another mod may have lost in a co-op game (UR_ModCompat), for the bug reports
var array<int> CompatCounts;          // how many times, same places
var int CompatGameBlocked;            // client: the game's own changes blocked, no mod had a part in them (UR_ModCompat.NoteBlocked)
var int CompatLocalStates;            // client: history size at the last check that found frames not from the host
var array<string> RecentLog;          // the mod's last log lines (UR_Log), for the bug reports
var UR_BugReport ReportFlow;          // the bug report being made (its dialogs only hold delegates to it)
var UR_ClientLogs ReportClientLogs;   // the other players' logs a report being built waits for (#63)
var array<int> LogRelayIds, LogRelaySlots; // host: the players' reports asking for everyone's log (request id, reporter; UR_ClientLogs.OnAsk)
var bool bLastGameChecked;            // the first main menu checked whether the last co-op game stopped in the middle
var string LastGameStopped;           // where it stopped, "" if it did not (UR_BugReport.CheckLastGame)
var float QuitClickTime;              // the pause menu's quit was clicked (UR_BugReport.QuitClicked)
var string LastReportResult;          // (automated test) the last report's outcome
var string LastReportPicture;         // (automated test) the last report's picture ("960x540", "failed: ...", "no")
var array<string> BondConfirms;      // host: first-bond confirmations, "soldier|soldier|player slot" (UR_SoldierBonds)
var int NumBondsFormed;               // host: bonds formed through UR_SoldierBonds
var int NumBondNotices;               // client: bond notices received from the host
var float CohesionScanWait;           // host: seconds before the next look at two players' bonds (UR_CrossPlayerBonds, #112)
var int NumStrategyRefused;           // client: our changes the host refused; host: changes of clients refused
var int NumStrategyApplied;           // host: changes of clients applied (UR_StrategyChanges)
var string HostIntentRights;          // client: the host's rights per intent category (UR_Intents.ReceiveRights)
var string HostDisabledTweaks;        // client: the host's tweaks switched off (UR_Tweaks.ReceiveTweaks)
struct UR_HeldNotice                 // client: a notice whose change is not here yet (UR_Intents.ReceiveNotice)
{
	var int Slot, ObjectID, ReplacedID;
	var int Frame;                    // the host's history size once the change was made
	var string Category, Verb, Detail;
	var float Time;                   // RealTimeSeconds when received
};
var array<UR_HeldNotice> HeldNotices; // client: shown with the host's history that holds their change (playtest of 2026-12-14)
var int PendingIntentFrame;           // client: our intent's change, the host's history size awaited (-1: its answer awaited)
var float PendingIntentTime;          // client: RealTimeSeconds when it was sent (0: none in flight)
var int NumIntentsSent, NumIntentsAccepted, NumIntentNotices; // client: intents sent, run by the host; notices received (UR_Intents)
var int NumIntentsRefused, NumIntentsApplied; // client: our intents the host refused; host: intents of clients refused, run
var string LastIntentRefusal;         // client: the reason key of the host's last refusal (automated test)
var int LastIntentObjectID;           // host: the object of the last intent run (automated test: the last one wins)
var int NumHostNotices;               // client: notices of the host's own actions received (automated test)
var int NumHostNoticesSent;           // host: notices of its own actions sent (automated test)
var array<int> CovertViewing;         // host: #17, the covert action each player's screen shows, by slot (0: none; UR_CovertActions)
var int CovertViewSent;               // client: the covert action our screen showed last, told to the host
var int CovertLaunchID, CovertLaunchSlot; // host: the covert action launched last, and by whom (its new soldier on a tie)
var int CovertRewardedID;             // host: the covert action whose new soldiers were given last
var int CovertStartedID, CovertCheckFrame; // host: the covert action seen running; the history read last (UR_CovertActions.HostTick)
var bool bCovertRead;                 // host: the running covert action read once (none told at the start)
var int NumCovertLeft;                // host: soldiers taken back from covert actions their players left (automated test)
var UR_MarketShortcut MarketShortcut; // the black market in the Avenger's Command shortcuts (GetMarketShortcut)
var UR_HostNotices HostNotices;       // host: what it does itself, told to the players (GetHostNotices)
var UR_SteamSession SteamSession;     // #108: the Steam online session, the game's own way (GetSteamSession)
var string HostNoticeLabel;           // host: a player who could not load the mission (its coloured label), see UR_HostTacticalListener
var float HostNoticeTime;             // host: RealTimeSeconds when it happened
var UR_ConnectionDiag ConnectionDiag; // #108 (GetConnectionDiag)
var bool bServerSuspended;            // host: server closed while the game creates a new mission (SuspendServer)
var int NumServerSuspends;            // host: SuspendServer calls (automated test)
var bool bLostHost;                   // client: welcomed, then the connection closed on the main menu: reconnect (PollJoin)
var bool bReconnecting;               // client: joining again the session we were in (longer delay, RECONNECT_TIMEOUT)
var bool bHostClosedSession;          // client: the host said it ended the session (UR_Closed): do not reconnect
var bool bHeardFromClient;            // host: a command came from a client since the server check started (OnHostLeftMission)
var string JoinAddress;
var int JoinPort;
var float JoinElapsed, JoinRetryElapsed;

// Work item 3: simultaneous XCOM turn (see UR_TurnSync)
var array<int> EndTurnReadySlots;     // slots of the players who pressed End turn this XCOM turn (host; copy on the clients)
var int ReadyTurnIndex;               // host: history index of the XCOM turn begin these flags belong to
var array<int> TakenPointsUnits;      // host: soldiers whose action points a player's End turn removed (#24: given back if taken back)
var array<int> EndTurnLockedSlots;    // host: of EndTurnReadySlots, the players made ready because none of their soldiers could act (UR_TurnSync.AutoReady)
var array<int> TakenPointsSlots;      // host: the player of each (its slot)
var array<string> TakenPointsNames;   // host: the points removed, their names joined by ","

// Several players (see UR_Players). Parallel arrays indexed by slot (0 = host).
var array<string> PlayerIds;
var array<string> PlayerTokens;       // host: token of the connection each player said hello on (UR_Players.OnHello)
var string HelloToken;                // client: drawn for each connection, sent in UR_Hello
var float HelloElapsed;               // client: seconds since the last UR_Hello
var bool bHostingServer;
var bool bOwnershipSet;               // host: the table of UR_Ownership is complete (first share done)
var int NumTablesSent;                // host: UR_Ownership tables sent (automated test)
// Framing of the abilities of units the client does not see (UR_Visualizations.WrapFramingTemplates): original
// visualization of each wrapped ability template, found by name.
var array<name> FramingTemplateNames;
var array<UR_VisualizationHolder> FramingHolders;
var array<name> HackRuleNames;        // another mod's rules for the end of a hack, by ability template (UR_AbilityRules)
var array<UR_HackRuleHolder> HackRuleHolders;
var int NumFramingLookAts;            // client: look-ats added by UR_Visualizations.AddSoloSourceLookAt

// UR_ContentCheck: the DLCs and mods of each side
var array<string> ContentPlayerIds, ContentDlcs, ContentMods; // host: the lists of each client, by player id
var array<string> ContentWarnedIds;   // host: players whose popup was shown (once per player)
var string HostContentDlcs, HostContentMods; // client: the host's lists
var bool bHostContentReceived;        // client: they arrived (before UR_Welcome / UR_Refused)
var string ContentCheckedHost;        // client: address:port of the host whose lists were compared (popup once per host)
var int NumContentPopups;             // client: popups shown (automated test)
var string LastRefusal;               // host: the reason of the last UR_Refused (UR_Players.Refuse)
var int HostPostMissionStage;         // host: UR_PostMission stage sent last (after-action, loot, none)
var string HostSquadKey, ClientSquadKey;  // the host's squad on its squad screen, sent last / received (UR_PostMission)
var string HostSquadSlotsKey;             // host: its squad screen's slots sent last (UR_PostMission.HostSlotsKey)
var int ClientSquadSlots;                 // client: how many slots the host's squad screen has (0: not told)
var name SquadOrderScreen;                // host: the squad screen SquadSlotOrder is about
var array<int> SquadSlotOrder;            // both: the slots from the left to the right on the host's squad screen (empty: the game's order)
var array<int> SquadOwners;               // both: each slot's player on the host's squad screen, a squad formed by a mod (empty: the even split)
var int SquadMissionID;                   // host: the mission everyone was ready for on the squad screen (0: none, or its squad left on the spot): UR_MissionReady does not hold it
var name FormedSquadScreen;               // host: UR_FormedSquad, the squad screen followed
var int FormedCheckedFrame;               // host: UR_FormedSquad, the changes looked at so far
var array<int> FormedUnits;               // host: the soldiers of the squad a mod formed (empty: the game's squad)
var string FormedPlayers;                 // host: the players the slots were shared between
var name GearCheckScreen;                 // host: UR_SquadGear, the squad screen watched
var int GearCheckedFrame;                 // host: UR_SquadGear, the last change looked at
var string HostArrivalKey, ClientArrivalKey; // the choices of the host's Skyranger arrival screen, sent last / received (UR_PostMission)
var string HostLootKey, ClientLootKey;    // the host's loot screen items, sent last / received (UR_PostMission)
var string HostTimeKey;                 // host: geoscape clock sent last (UR_PostMission.HostTimeTick)
var float HostTimeSentAt;
var X2StrategyGameRulesetDataStructures.TDateTime ClientHostTime; // client: the host's geoscape clock
var bool bClientHostTime;
var int NumHostTimes;                   // client: host clocks received (automated test)
// UR_GeoscapeSync: the time waits for every player on the geoscape
var array<string> HostMissionKeys;       // host: its mission windows' missions sent ("screen:mission")
var name SquadReadyScreen;               // both: the squad screen the READY state is about (a new one: nobody ready)
var array<int> SquadReadySlots;          // host: the players ready on its squad screen (UR_SquadReady)
var string SquadReadySent;               // host: the READY state last sent
var bool bHostNavHidden;                 // host: its squad screen's navigation help hidden while it is ready (#64)
var bool bSquadLaunched, HostSquadLaunchedSent; // host: the mission left from its squad screen with everyone ready (the players follow to the geoscape)
var bool bClientReady, ClientSquadLaunched; // client: we are ready; the host launched (we follow it to the geoscape)
var string ClientReadyLine;              // client: who is ready, from the host
var float ClientFollowTime;              // client: when we last went to the geoscape after the launch
var bool bAchCyberusKilled, bAchAllTiredAtStart; // host: this mission's data for the end's achievements (UR_Achievements)
var array<string> HostNarrativeKeys;     // host: the narrative moments in its queues at the last tick, already sent (UR_NarrativeSync)
var int NumNarrativesSent, NumNarrativesPlayed; // host: narrative moments sent; client: played (UR_NarrativeSync)
var array<string> NarrativesPlayed;      // client: the host's narrative moments played here (paths)
var array<string> HostAlertIds;          // host: its alerts sent to the clients (UR_AlertSync)
var array<string> ClientAlertHostIds, ClientAlertScreenNames; // client: the host's alerts shown here, and our screens
var array<int> GeoscapeReadySlots;
var float HostMoversSentAt;                // host: airships in flight sent (UR_GeoscapeSync, G3)
var int HostMoversSentCount;
var array<int> ClientMoverIds;             // client: the host's airships in flight, their place and heading
var array<Vector> ClientMoverPlaces;
var array<Rotator> ClientMoverHeadings;
var int NumMoverUpdates;      // host: clients on the geoscape
var array<int> PlayerPlaces;           // on the Avenger: each slot's place (UR_PlayerPlaces)
var array<int> PlayerActivities;       // on the Avenger: each slot's activity in its room (UR_PlayerPlaces.ACT_*)
var string PlacesSignature;            // host: the places last sent
var int ClientPlaceSent;               // client: our place as sent to the host
var int ClientActivitySent;            // client: our activity as sent to the host
var bool bHudButtonsMoved;              // the geoscape's and back buttons moved to the middle (UR_PlayerPlaces.MoveHudButtons)
var array<int> HaloRooms;               // the rooms' overlays lit in a player's colour (UR_PlayerPlaces, by RoomMapIndex)
var int NumServerProbes;                // UR_ServerProbe spawned and not done (HostStrategyTick: no actor walk while 0, #86)
var bool bHistorySenderBusy;            // UR_HistorySender has pieces to give (set by TakeOver, cleared once checked idle, #86)
var array<name> StaleScreens;           // strategy screens changed by the other side while hidden: refreshed on their return (#75)
var string PlacesDrawKey;               // what the players' list shows (UR_PlayerPlaces.Draw): drawn again when it changes (#71)
var float LastHaloTime;                 // RealTimeSeconds of the halos' last breath (UR_PlayerPlaces.DrawHalos, HALO_INTERVAL)
var int NumPlacesReceived;             // client: place lists received (tests)
var int ClientGeoscapeSent;             // client: our geoscape presence as sent to the host (-1: not yet)
var float ClientMapJoinTime;            // client: last time we joined it (forced)
var float ClientMapExitTime;              // client: last time our geoscape was closed (the host not on it)
var int NumClientSquadRebuilds;           // client: squad screen shown again for the host's squad (UR_PostMission; automated test, #102)
var int NumEmptySquadBoxes;         // client: squad screen redraws that left a soldier's box empty (#135)
var int ClientLoadoutUnit;           // client: the soldier of the loadout screen last redrawn at a sync (#133)
var int ClientLoadoutHistory;        // client: the history's length then
var array<int> ClientLoadoutStorage; // client: the HQ's storage then (item ids)
var float ClientSquadShownTime;        // client: RealTimeSeconds of the last time the host's squad was shown again (UR_PostMission)
var int ClientPostMissionTarget, ClientPostMissionShown, ClientPostMissionFrames; // client: the host's stage, the one shown here (UR_PostMission)
var array<string> PlayerNames;
var array<int> PlayerStates;          // UR_Players.STATE_*
var array<float> PlayerStateTimes;    // host: RealTimeSeconds of the last state change
var array<int> PlayerPings;           // each slot's latency in ms, UR_Latency.UNKNOWN if none (UR_Latency)
var array<float> PlayerPingTimes;     // host: RealTimeSeconds of each slot's last answer
var int LatencyId;                    // host: the last measure sent
var float LatencySendTime;            // host: RealTimeSeconds of the last measure sent
var float LatencySendTimes[16];       // host: the last measures' send times, by id % UR_Latency.KEPT_SENDS
var int StallGoalFrames;              // client: frames the host had sent while we were behind (0: not behind; UR_Latency.CheckStall)
var float StallSince;                 // client: RealTimeSeconds since we are behind them
var int NumStallRejoins;              // client: times we joined again after lost frames (UR_Latency.CheckStall)
var int NumHistoryGaps, NumHistoryRepairs; // client: partial histories that lost pieces, those made whole again (UR_HistoryReceiver)
var int NumGapRejoins;                // client: times we joined again for lost changes since the last one received (RejoinAfterGap)
var int NumLostHistoryRejoins;        // client: times we joined again after a mission's history lost on the way (RejoinLostHistory)
var array<int> PlayerHeld;            // host, per slot: 1 while a movie holds that player's game (UR_Latency.OnClientHeld)
var bool bHostHeld;                   // client: a movie holds the host's game (UR_Latency.OnHostHeld)
var float HostHeldNoticeTime;         // client: RealTimeSeconds of the last banner about it (0: none yet)
var int NumHostHolds, NumHeldNotices; // client: movies the host told us about, banners shown (automated test)
var float LastSilenceCheckTime;       // client: RealTimeSeconds of the last Avenger silence check (UR_Latency.CheckHostSilenceOnAvenger)
var bool bShowedReceiving;            // client: the campaign's reception shown in the main menu box (automated test)
var float LastMeasureTime;            // client: RealTimeSeconds of the host's last latency measure in the mission (UR_Latency.CheckHostSilence)
var int ExtraConnectionsLogged;       // host: connections beyond the players, last logged (UR_HostSync.CheckConnections)
var float LastPingTime;               // RealTimeSeconds of our last ping (UR_Pings)
var TTile LastPingTile;               // its tile (a second ping there soon after: Danger)
var bool bLastPingDouble;             // it was that second ping (no third)
var array<float> PlayerPingSent;      // host: RealTimeSeconds of each slot's last ping sent to everybody (UR_Pings)
var array<TTile> PlayerPingTiles;     // host: its tile
var array<int> PlayerPingKinds;       // host: its kind (UR_Pings.KIND_...)
var array<float> PingMarkerEnds;      // RealTimeSeconds when each slot's ping marker goes away (0: none shown; UR_Pings)
var array<int> PingedUnits;           // the unit each slot's ping marker is on (0: a tile; UR_Pings)
var array<string> ChatLines;          // the chat's last messages, ready to show ("Player: message", HTML; UR_Chat)
var array<float> ChatAges;            // seconds each one has been on screen
var bool bChatTyping;                 // the chat's input open: the last messages shown again
var string ChatDrawKey;               // what the chat's block last drew, and on which screen
var array<int> DebriefIDs;            // the mission debrief's soldiers (UR_DebriefStats): their unit
var array<int> DebriefSlots;          // their player
var array<string> DebriefNames;       // their name
var array<int> DebriefValues;         // their numbers, NUM_STATS per soldier in a row
var array<int> DebriefDamageIDs;      // host: the units whose damage results are read...
var array<int> DebriefDamageSeen;     // ...up to this many
var array<int> DebriefArrived;        // host: the players on their after-action screen
var bool bDebriefReady;               // the numbers are final (host: the mission ended; client: all received)
var array<int> DebriefRecordSlots;    // #95: the campaign records beaten this mission (UR_CampaignRecords): their player...
var array<int> DebriefRecordKeys;     // ...the record (REC_...)
var array<int> DebriefRecordValues;   // ...its new value
var array<string> RecordMetrics;      // host: the records' values to write in the campaign (UR_CampaignRecords.WritePending)
var array<int> RecordValues;
var array<int> PosterUnitIDs;         // #125: the co-op poster's soldiers (UR_CoopPoster), the host's choice
var int PosterMissionID;              // the mission it is for (an old choice is never used)
var name PosterFormation;
var string PosterTitle, PosterNames;  // its text: the mission's name, the players' names
var array<int> PosterDoneSlots;       // host: the players whose poster is taken
var int LocalSlot;                   // our slot: 0 on the host, given by the host on a client (-1 before)
var array<int> RollCallAnswers;       // host: slots that answered the roll call
var float RollCallDeadline;           // host: end of the roll call (0: none)
var float RollCallStart;              // host: RealTimeSeconds when the roll call was sent
var string RollCallWorld;             // host: the map of the roll call (its clock: RealTimeSeconds starts again with each map)
var bool bHelloSent;                  // client: UR_Hello sent for this connection
var string JoinRefusal;               // client: the host refused us (reason)

// Hacking (see UR_UIHackingScreen)
var int PendingClientHackUnitID;      // client: unit of the last hack started by this client
var int PendingRemoteHackUnitID;      // host: unit of the hack started by the client, waiting for its choice
var int PendingRemoteHackOption;      // host: the client's choice, if it arrived before the screen opened

// Disconnection / reconnection
var int NumReshares;                  // host: number of times the mission was shared again to a reconnected client
var bool bClientTravelCancelled;       // client: a place picked on the geoscape, its flight blocked: the map's flight mode to undo
var int TransferKind;                  // client: on the way with the host (1 to its mission, 2 back to its Avenger): UR_UITransfer over the main menu
var string TransferImage;              // client: the image of the mission left for (UR_UITransfer, #22; "" if not known)
var string TransferOpName, TransferDetails, TransferSquad; // client: its operation's name, details, squad (UR_UITransfer.RecordMission)
var int IntroSent;                     // host: the new campaign's movie the players were told about (UR_IntroSync: 0 none, 1, 2)
var int NumTransferScreens;            // client: transfer screens shown (tests)
var int TransferPolls;                 // client: UR_ShellListener polls (0.5 s) with the transfer screen up
var int HostPlace;                     // client: where the host is (UR_Players.CMD_HOST_PLACE: 0 main menu, 1 mission, 2 Avenger; -1 unknown)
var bool bRejoinPending;              // client: the connection to the host was lost in a mission, join it again from the main menu
var int NumFullHistoriesInMission;    // client: full histories received while already in the shared mission (URResendHistory)
var bool bCameFromAvenger;           // client: this mission came from the host's Avenger: at its end the host goes back there (2.0 #8)
var int MissionEndPlace;              // client: where the host went when it left the shared mission (CMD_MISSION_END, as HostPlace), -1 unknown
var int NumSavePreloads;              // client: maps opened in advance because the host loaded a save (automated test)
var bool bAvengerPreload;            // client: the Avenger opened in advance after the mission, waiting for the host's history (2.0 #8, UR_HQGame)
var int NumAvengerPreloads, NumAvengerPreloadsUsed; // client (automated test)
var bool bClientMissionComing;        // client: the host launched a mission from the Avenger and did not cancel it (UR_PostMission)
var string PreloadMapName;            // client: the mission's map opened in advance, its battle waiting for the host's history (2.0 #7, UR_MPTacticalGRI)
var float PreloadLoadedTime;          // client: RealTimeSeconds when that map was loaded (on that map)
var int NumPreloads, NumPreloadsUsed;  // client: maps opened in advance; those whose battle started there (automated test)

//---------------------------------------------------------------------------------------
// Connection
//---------------------------------------------------------------------------------------

/// Starts a co-op session (main menu "Host" button, or URHost, also in a mission): the players can join at any
/// time, and every mission the host plays is shared with them (HostAutoShare). Returns false if it failed.
function bool Host(int Port)
{
	local URL ServerURL;
	local string Error;
	local bool bOk;

	if (Port <= 0)
		Port = DEFAULT_PORT;
	// A second CreateServer fails to bind the port and leaves the game with two network drivers: the game
	// crashed at the next connection close ("Other object in slot").
	if (bHostingServer)
	{
		Say("Host: already hosting");
		return true;
	}
	if (IsJoiningOrConnected())
	{
		Say("Host: refused, already in another host's session (leave it first)");
		return false;
	}
	StartListening();
	ServerURL.Port = Port;
	AddSteamSockets(ServerURL);
	// #108: the online session first, then the server, as the old Dragonpunk co-op mod did (CreateOnlineGame, then
	// CreateServer once it completes): the server is then the game's own for that session (measured: created
	// before it, the game never put it in its lobby, and the invited friends never got its address)
	if (ServerURL.Op.Length > 0)
		GetSteamSession().HostAdvertise();
	bOk = GetNetMgr().CreateServer(ServerURL, Error);
	class'UR_Log'.static.Add("Host: CreateServer on port" @ Port @ (ServerURL.Op.Length > 0 ? "with Steam sockets (Steam id " $ GetLocalSteamId() $ ")" : "(no Steam)") @ "->" @ (bOk ? "OK" : "FAILED") @ Error);
	bHostingServer = bOk;
	HostPort = Port;
	bWaitForPlayers = false;
	LastSessionMessage = bOk ? "" : "port " $ Port $ ": " $ Error;
	if (!bOk)
	{
		GetSteamSession().HostStop();
		StopListening();
		return false;
	}
	GetConnectionDiag().OnHosting();
	class'UR_Players'.static.ResetRoster();
	class'UR_Tweaks'.static.ApplyAcademy(); // (a hosted game: the co-op GTS unlocks, UR_Session.IsHosted)
	class'UR_SteamP2P'.static.Ensure(); // #108: relay, the joiners' Steam sessions accepted
	if (`TACTICALRULES != none)
		Say("Hosting: the players can join, this mission is shared with them as soon as they are connected");
	return true;
}

function Join(string Address, int Port)
{
	local URL ClientURL;
	local string Error;
	local bool bOk;

	Address = StripQuotes(Address);
	if (Address == "")
		Address = DEFAULT_ADDRESS;
	if (Port <= 0)
		Port = DEFAULT_PORT;
	StartListening();
	LocalSlot = -1;
	bHelloSent = false;
	HelloElapsed = 0;
	HelloToken = Right("0000" $ ToHex(Rand(65536)), 4) $ Right("0000" $ ToHex(Rand(65536)), 4);
	GetConnectionDiag().OnJoinAttempt(Address);
	// a Steam id: through Steam (P2P, see AddSteamSockets), to the host's game server (#108, UR_SteamSession)
	ClientURL.Host = IsSteamId(Address) ? "steam." $ GetSteamSession().ServerFor(Address) : Address;
	ClientURL.Port = Port;
	bOk = GetNetMgr().CreateClient(ClientURL, Error);
	class'UR_Log'.static.Add("Join: CreateClient" @ Address $ ":" $ Port @ (ClientURL.Host != Address ? "(" $ ClientURL.Host $ ")" : "") @ "->" @ (bOk ? "OK" : "FAILED") @ Error);
	class'UR_SteamP2P'.static.Ensure(); // #108: relay, the host's Steam session accepted
	bJoinAttemptClosed = false;
	LastJoinTime = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (bOk)
	{
		bOk = GetNetMgr().ForceConnectionAttempt();
		class'UR_Log'.static.Add("Join: ForceConnectionAttempt ->" @ (bOk ? "OK" : "FAILED"));
	}
	KeepConnectionEventManagers();
}

//---------------------------------------------------------------------------------------
// Work item 4: join from the main menu ("Join (co-op)" box, UR_ShellListener)
//---------------------------------------------------------------------------------------

const JOIN_RETRY_INTERVAL = 10.0;
const HELLO_RETRY_INTERVAL = 2.0; // UR_Hello sent before the host accepted the connection is lost: repeated until answered
const JOIN_TIMEOUT = 60.0;
const SILENT_CONNECTION_RETRY = 12.0; // connected but no UR_Welcome: new connection (PollJoin)
const RECONNECT_TIMEOUT = 600.0; // the host may be creating a mission (SuspendServer) or playing a long cinematic

/// "address" or "address:port": remembered for next time, then joined (with retries, see PollJoin).
function StartJoin(string Text)
{
	local array<string> Parts;

	Text = Repl(Text, " ", "");
	if (Text == "")
		return;
	class'UR_Settings'.static.SetLastJoinAddress(Text);
	Parts = SplitString(Text, ":");
	JoinAddress = Parts[0];
	JoinPort = Parts.Length > 1 ? int(Parts[1]) : 0;
	bJoining = true;
	JoinRefusal = "";
	bReconnecting = false;
	bHostContentReceived = false;
	bLostHost = false;
	bHostClosedSession = false;
	if (class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController() != none)
		class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().bIgnoreNetworkMessages = false; // see Leave
	JoinElapsed = 0;
	JoinRetryElapsed = 0;
	Join(JoinAddress, JoinPort);
}

/// Called regularly while on the main menu. Returns the state: "connecting", "connected" (welcomed by the
/// host), "loading", "failed" (just timed out), "refused" (by the host, see JoinRefusal), "closed" (the host
/// ended the session) or "" (not joining).
function string PollJoin(float DeltaTime)
{
	if (JoinRefusal != "")
		return "refused";
	if (!bJoining)
		return "";
	if (bIsSharedMissionClient)
		return "loading";
	if (bJoinAttemptClosed)
	{
		// The attempt's connection closed (the host's server was down, e.g. restarting after a mission) but its
		// driver lingers and HasClientConnection stays true: we would say hello to nobody until the timeout
		// (measured). Start a fresh attempt now; the overall timeout (JoinElapsed) still applies.
		bJoinAttemptClosed = false;
		class'UR_Log'.static.Add("Join: the attempt's connection closed, trying again");
		Leave();
		Join(JoinAddress, JoinPort);
		JoinRetryElapsed = 0;
		return "connecting";
	}
	if (LocalSlot > 0 && (bLostHost || !GetNetMgr().HasClientConnection()) && !bHostClosedSession)
	{
		// Welcomed, then the connection closed on the main menu, the host still in its session: it creates a mission
		// (SuspendServer), plays a long cinematic (the connection timed out, measured: the game does not tick the
		// network during the campaign intro), or its game stopped. Join it again, with a long delay.
		StartReconnect();
		return "reconnecting";
	}
	bLostHost = false;
	if (LocalSlot >= 0 && (!GetNetMgr().HasClientConnection() || bHostClosedSession))
	{
		// welcomed, then the connection closed on the main menu: the host ended the session (UR_Closed)
		bJoining = false;
		bHostClosedSession = false;
		LocalSlot = 0;
		PlayerStates.Length = 0;
		Leave();
		LastSessionMessage = "closed";
		return "closed";
	}
	if (GetNetMgr().HasClientConnection())
	{
		if (LocalSlot >= 0)
		{
			bReconnecting = false;
			return "connected";
		}
		// The connection exists at once, but a command sent before the host accepted it is lost: say hello
		// again every 2 s until the host answers UR_Welcome or UR_Refused (the token tells it it is the same).
		HelloElapsed += DeltaTime;
		if (!bHelloSent || HelloElapsed >= HELLO_RETRY_INTERVAL)
		{
			bHelloSent = true;
			HelloElapsed = 0;
			class'UR_Players'.static.SendHello();
			GetConnectionDiag().OnHelloSent();
		}
		// A connection made while the host changed map stays dead (the host accepts and closes it every second,
		// no answer ever comes): start again with a new one.
		JoinRetryElapsed += DeltaTime;
		if (JoinRetryElapsed >= SILENT_CONNECTION_RETRY)
		{
			class'UR_Log'.static.Add("Join: no answer from the host on this connection, connecting again");
			JoinRetryElapsed = 0;
			bHelloSent = false;
			Leave();
			Join(JoinAddress, JoinPort);
		}
		JoinElapsed += DeltaTime;
		if (JoinElapsed >= (bReconnecting ? RECONNECT_TIMEOUT : JOIN_TIMEOUT))
		{
			bJoining = false;
			bReconnecting = false;
			GetConnectionDiag().EndAttempt("timed out");
			Leave();
			return "failed"; // connected but never answered (host without the mod, or not hosting a co-op game)
		}
		return bReconnecting ? "reconnecting" : "connecting";
	}
	JoinElapsed += DeltaTime;
	JoinRetryElapsed += DeltaTime;
	if (JoinElapsed >= (bReconnecting ? RECONNECT_TIMEOUT : JOIN_TIMEOUT))
	{
		bJoining = false;
		bReconnecting = false;
		GetConnectionDiag().EndAttempt("timed out");
		Leave();
		return "failed";
	}
	if (JoinRetryElapsed >= JOIN_RETRY_INTERVAL)
	{
		JoinRetryElapsed = 0;
		Leave();
		Join(JoinAddress, JoinPort);
	}
	return bReconnecting ? "reconnecting" : "connecting";
}

/// Client on the main menu: the connection to the host's session was lost: join it again (PollJoin), as the same
/// player (the host keeps our slot, UR_Players.OnHello).
function StartReconnect()
{
	class'UR_Log'.static.Add("Join: connection to the host lost on the main menu, reconnecting");
	bLostHost = false;
	Leave();
	LocalSlot = -1;
	PlayerStates.Length = 0;
	bJoining = true;
	bReconnecting = true;
	JoinElapsed = 0;
	JoinRetryElapsed = 0;
	Join(JoinAddress, JoinPort);
}

/// Client: not in a mission: the main menu, the Avenger, or a mission's map opened in advance whose battle has not
/// started (a closed connection there is joined again, as on the main menu).
function bool IsOutOfMission()
{
	return `TACTICALRULES == none || PreloadMapName != "";
}

/// Client on the host's Avenger: the map of the mission the host launched (its mission site's plot, chosen when the site
/// appeared on the geoscape), "" if unknown.
static function string GetLaunchedPlotMapName()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_MissionSite Mission;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none || XComHQ.MissionRef.ObjectID == 0)
		return "";
	Mission = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.MissionRef.ObjectID));
	return Mission != none ? Mission.GeneratedMission.Plot.MapName : "";
}

/// Client (UR_StrategyClientRuleset.PreloadMission): leave the Avenger for the launched mission's map. Its battle waits for
/// the host's history (UR_MPTacticalGRI), UR_PreloadWaiter joins the host again from there.
function StartPreload()
{
	local string MapName;

	MapName = GetLaunchedPlotMapName();
	class'UR_Log'.static.Add("Back from the host's Avenger to its mission's map (" $ NumStrategyBlocked $ " change(s) blocked, " $ NumStrategyPartials $ " partial histories received)");
	bIsStrategyClient = false;
	bRejoinPending = false;
	bLoadMissionRequested = false;
	bHistoryReceived = false;
	LocalSlot = -1;
	Leave();
	bJoining = false;
	PreloadMapName = MapName;
	bClientMissionComing = false;
	bCameFromAvenger = true;
	PreloadLoadedTime = 0;
	++NumPreloads;
	TransferKind = 0;
	class'UR_Log'.static.Add("Preload: 'open " $ MapName $ "?game=" $ ClientGameClass $ "'");
	OpenMap(MapName $ "?game=" $ ClientGameClass);
}

/// Host, a save read (UR_UILoadGame), its map about to load: the players open that map now, as the host does, instead of
/// after it (playtest: they waited for the host's whole load). Its map from the save's header (MapCommand: "open
/// Avenger_Root?game=..." or "open <plot>?game=...?LoadingSave").
function OnHostLoadingSave(int SaveID)
{
	local array<OnlineSaveGame> SaveGames;
	local array<byte> Params;
	local string MapName;
	local int Idx;

	if (!bHostingServer || GetNetMgr().Connections.Length == 0 || class'UR_Settings'.default.bNoMapPreload)
		return;
	`ONLINEEVENTMGR.GetSaveGames(SaveGames);
	for (Idx = 0; Idx < SaveGames.Length; ++Idx)
	{
		if (`ONLINEEVENTMGR.SaveNameToID(SaveGames[Idx].Filename) == SaveID && SaveGames[Idx].SaveGames.Length > 0)
			MapName = GetMapOfCommand(SaveGames[Idx].SaveGames[0].SaveGameHeader.MapCommand);
	}
	class'UR_Log'.static.Add("Host: loading save " $ SaveID $ ", its map '" $ MapName $ "' told to the players");
	if (MapName == "")
		return;
	class'UR_Players'.static.AddString(MapName, Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_SAVE_MAP, Params);
}

/// "open Map?options" -> "Map".
static function string GetMapOfCommand(string MapCommand)
{
	local string MapName;

	MapName = Repl(MapCommand, "open ", "");
	if (InStr(MapName, "?") >= 0)
		MapName = Left(MapName, InStr(MapName, "?"));
	return MapName;
}

/// Client (CMD_SAVE_MAP): the host loads a save. On the main menu or the host's Avenger, open its map now: the Avenger
/// (its strategy layer waits for the host's history, UR_HQGame) or a mission's map (its battle waits, UR_MPTacticalGRI).
/// UR_PreloadWaiter joins the host again from there; the host's history comes whole (a new one).
function OnHostSaveMap(string MapName)
{
	local bool bOnMainMenu, bInMission;

	bOnMainMenu = `TACTICALRULES == none && !bIsStrategyClient && !bIsSharedMissionClient && !bAvengerPreload && PreloadMapName == "";
	bInMission = bIsSharedMissionClient && UR_ClientRuleset(`TACTICALRULES) != none;
	if (MapName == "" || class'UR_Settings'.default.bNoMapPreload || LocalSlot <= 0 || !(bOnMainMenu || bIsStrategyClient || bInMission)
		|| !(MapName ~= "Avenger_Root" || KnowsPlot(MapName)))
	{
		class'UR_Log'.static.Add("The host's next map ('" $ MapName $ "'): not opened in advance here");
		return;
	}
	class'UR_Log'.static.Add("The host's next map: opening '" $ MapName $ "' in advance (from " $ (bIsStrategyClient ? "its Avenger" : (bInMission ? "its mission" : "the main menu")) $ ")");
	if (bInMission)
	{
		// the host loads a save from the mission (playtest: players reload after a mistake): leave this one
		if (UR_ClientRuleset(`TACTICALRULES).bInteractive)
			UR_ClientRuleset(`TACTICALRULES).SetInteractive(false);
		bIsSharedMissionClient = false;
		bMissionEnded = false;
		MissionEndPlace = -1;
		EndTurnReadySlots.Length = 0;
		PendingClientHackUnitID = 0;
		OwnedUnitIDs.Length = 0;
		OwnedUnitOwners.Length = 0;
	}
	bIsStrategyClient = false;
	bRejoinPending = false;
	bLoadMissionRequested = false;
	bLoadStrategyRequested = false;
	bHistoryReceived = false;
	bClientMissionComing = false;
	bCameFromAvenger = false;
	ReceivedBaseStates = 0; // a new history: the host sends it whole
	ReceivedBaseData.Length = 0;
	LocalSlot = -1;
	Leave();
	bJoining = false;
	TransferKind = 0;
	++NumSavePreloads;
	if (MapName ~= "Avenger_Root")
	{
		bAvengerPreload = true;
		++NumAvengerPreloads;
		OpenMap("Avenger_Root?game=XComGame.XComHeadquartersGame");
		return;
	}
	PreloadMapName = MapName;
	PreloadLoadedTime = 0;
	++NumPreloads;
	OpenMap(MapName $ "?game=" $ ClientGameClass);
}

/// Client: the map opened in advance is not used (another map comes, or back to the main menu).
function CancelPreload()
{
	if (bAvengerPreload)
		class'UR_Log'.static.Add("Preload: the Avenger not used");
	bAvengerPreload = false;
	if (PreloadMapName == "")
		return;
	class'UR_Log'.static.Add("Preload: '" $ PreloadMapName $ "' not used");
	PreloadMapName = "";
}

/// Client, at the end of a mission that came from the host's Avenger (UR_ClientRuleset.PreloadAvenger): open the Avenger
/// now instead of the main menu; UR_HQGame holds the strategy layer until the host's history comes (2.0 #8), and
/// UR_PreloadWaiter joins the host again from there. The client keeps its history (the main menu would empty it).
function StartAvengerPreload()
{
	class'UR_Log'.static.Add("Back from the shared mission to the host's Avenger, opened in advance (mission ended=" $ bMissionEnded $ ")");
	bIsSharedMissionClient = false;
	bMissionEnded = false;
	bRejoinPending = false;
	bLoadMissionRequested = false;
	bLoadStrategyRequested = false;
	bHistoryReceived = false;
	EndTurnReadySlots.Length = 0;
	PendingClientHackUnitID = 0;
	OwnedUnitIDs.Length = 0;
	OwnedUnitOwners.Length = 0;
	LocalSlot = -1;
	Leave();
	bJoining = false;
	bAvengerPreload = true;
	MissionEndPlace = -1;
	++NumAvengerPreloads;
	TransferKind = 0;
	// From a tactical map the "game=" option of the last map carries over, and the MP tactical game honours it: name the
	// Avenger's class (UR_HQGame through its override).
	OpenMap("Avenger_Root?game=XComGame.XComHeadquartersGame");
}

/// Client, the host left the shared mission (CMD_MISSION_END): it goes back to its Avenger if the mission came from it,
/// or is a campaign's (one loaded from a save, the campaign's first: playtest). (Not waiting for the end's frames: a slow
/// client may not have them yet. A host going to its main menu instead cancels the preload, CMD_HOST_PLACE.)
function bool CanPreloadAvenger()
{
	return (MissionEndPlace >= 0 ? MissionEndPlace == 2 : (bCameFromAvenger || IsCampaignMission())) && !class'UR_Settings'.default.bNoMapPreload && UR_ClientRuleset(`TACTICALRULES) != none;
}

/// The mission in the history ends on the Avenger: a campaign's, as X2TacticalGameRuleset.NextSessionCommand decides it
/// (not a skirmish, a ladder or a challenge).
static function bool IsCampaignMission()
{
	local XComGameStateHistory History;
	local XComGameState_BattleData BattleData;

	History = `XCOMHISTORY;
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	if (BattleData == none || BattleData.m_strDesc ~= "Challenge Mode" || BattleData.m_strDesc == "BenchmarkTest")
		return false;
	if (History.GetSingleGameStateObjectForClass(class'XComGameState_LadderProgress', true) != none)
		return false;
	if (BattleData.bIsTacticalQuickLaunch && !`REPLAY.bInTutorial)
		return false;
	return History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true) != none;
}

function bool IsJoiningOrConnected()
{
	return bJoining || GetNetMgr().HasClientConnection();
}

function Leave()
{
	local PlayerController PC;

	// On the main menu, a closed connection makes the game show an error and reload the menu ("returned to
	// the title screen because the active gamer profile changed"). Leaving is wanted here: the game's own flag
	// silences it (reset by StartJoin). In a mission the connection loss is handled by UR_ClientRuleset.
	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	if (IsOutOfMission() && PC != none)
		PC.bIgnoreNetworkMessages = true;
	bOwnLeave = true;
	class'UR_Latency'.static.Reset();
	GetNetMgr().Disconnect();
	bOwnLeave = false;
	StopListening();
	if (bHostingServer)
	{
		// the host ends the session: nobody is in it any more
		GetSteamSession().HostStop();
		bHostingServer = false;
		bWaitForPlayers = false;
		PlayerIds.Length = 0;
		PlayerTokens.Length = 0;
		PlayerNames.Length = 0;
		PlayerStates.Length = 0;
		PlayerStateTimes.Length = 0;
		EndTurnReadySlots.Length = 0;
		OwnedUnitIDs.Length = 0;
		OwnedUnitOwners.Length = 0;
		bOwnershipSet = false;
	}
	class'UR_Tweaks'.static.ApplyAcademy(); // (not hosted any more)
	class'UR_Log'.static.Add("Leave: disconnected");
}

/// Host, back on the main menu after a shared mission: leaving a mission (pause menu Exit, end of the mission) goes
/// through the game's "disconnect" command, which also shuts our server down (the players' connections close and
/// nobody can connect any more). Start it again on the same port, keeping the session (players, slots): the players
/// come back to the main menu by themselves and join again (UR_Players.OnHello: STATE_ENDING -> LOBBY).
function RestartServer()
{
	local URL ServerURL;
	local string Error;
	local bool bOk;

	if (!bHostingServer)
		return;
	GetNetMgr().Disconnect(); // whatever is left of the old server (a second CreateServer on a live one crashed the game)
	StopListening();
	StartListening();
	ServerURL.Port = HostPort > 0 ? HostPort : DEFAULT_PORT;
	AddSteamSockets(ServerURL);
	++NumServerRestarts;
	bOk = GetNetMgr().CreateServer(ServerURL, Error);
	class'UR_Log'.static.Add("Host: server restarted after the mission on port" @ ServerURL.Port @ "->" @ (bOk ? "OK" : "FAILED") @ Error);
	if (!bOk)
	{
		LastSessionMessage = "port " $ ServerURL.Port $ ": " $ Error;
		Leave();
		return;
	}
	if (ServerURL.Op.Length > 0)
		GetSteamSession().EnsureAdvertised();
}

/// Host, when the game starts creating a new mission (UR_HostRuleset, state CreateTacticalGame): close the server.
/// While a connection exists the game believes it is a multiplayer game (IsSinglePlayerGame false), and creating a
/// mission then skips the solo steps: no aliens, no mission objectives, no mission intro (which the loading then
/// waits for forever: measured on the first mission of a new campaign). The players reconnect by themselves
/// (PollJoin) once ResumeServer opens it again.
function SuspendServer()
{
	local array<byte> Params;
	local int Slot;

	if (!bHostingServer || bServerSuspended)
		return;
	// The players on their main menu (a new campaign's first mission) open the mission's map now, while we create it
	// (UR_NetSpike.OnHostSaveMap). Those on the Avenger open it by themselves (2.0 #7).
	for (Slot = class'UR_Players'.const.HOST_SLOT + 1; Slot < PlayerStates.Length && GetPlotMapName() != "" && !class'UR_Settings'.default.bNoMapPreload; ++Slot)
	{
		if (PlayerStates[Slot] != class'UR_Players'.const.STATE_LOBBY)
			continue;
		Params.Length = 0;
		class'UR_Players'.static.AddString(GetPlotMapName(), Params);
		class'UR_Players'.static.SendToSlot(Slot, CMD_SAVE_MAP, Params);
		class'UR_Log'.static.Add("Host: player " $ (Slot + 1) $ " told the mission's map '" $ GetPlotMapName() $ "' (it opens it while we create the mission)");
	}
	class'UR_Players'.static.SuspendPlayers();
	GetNetMgr().Disconnect();
	bServerSuspended = true;
	++NumServerSuspends;
	class'UR_Log'.static.Add("Host: server closed while the mission is created (single player game now: " $ class'Engine'.static.GetEngine().IsSinglePlayerGame() $ ")");
}

/// Host: the new mission is created (UR_HostTacticalListener): open the server again, the players come back and the
/// mission is shared with them (HostAutoShare).
function ResumeServer()
{
	if (!bServerSuspended)
		return;
	bServerSuspended = false;
	class'UR_Log'.static.Add("Host: the mission is created, opening the server again");
	RestartServer();
	class'UR_Players'.static.RefreshEnding();
}

//---------------------------------------------------------------------------------------
// Steam (experimental): the game's own way, see UIMPShell_Lobby.CreateServer / XComCheatManager.MPCreateServer.
// A server created with the "steamsockets" option also accepts connections through Steam: the client connects to
// "steam.<the host's 64-bit Steam id>", Steam finds the host (no port to open, no IP to give). Not tested yet with
// two Steam accounts; the direct IP keeps working (checked by the automated test, whose clients run without Steam).
//---------------------------------------------------------------------------------------

/// The local player's 64-bit Steam id ("7656119..."), "" without Steam.
static function string GetLocalSteamId()
{
	local OnlineSubsystem OnlineSub;
	local UniqueNetId PlayerId;
	local string SteamId;

	OnlineSub = class'GameEngine'.static.GetOnlineSubsystem();
	if (OnlineSubsystemSteamworks(OnlineSub) == none || OnlineSub.PlayerInterface == none || !OnlineSub.PlayerInterface.GetUniquePlayerId(0, PlayerId))
		return "";
	SteamId = OnlineSubsystemSteamworks(OnlineSub).UniqueNetIdToInt64(PlayerId);
	return IsSteamId(SteamId) ? SteamId : "";
}

/// With Steam running, the server also listens through Steam.
static function AddSteamSockets(out URL ServerURL)
{
	if (class'UR_Settings'.default.bUseSteamSockets && GetLocalSteamId() != "")
		ServerURL.Op.AddItem("steamsockets");
}

/// A 64-bit Steam id: 17 digits.
static function bool IsSteamId(string Text)
{
	local int Idx;

	if (Len(Text) != 17)
		return false;
	for (Idx = 0; Idx < Len(Text); ++Idx)
	{
		if (InStr("0123456789", Mid(Text, Idx, 1)) < 0)
			return false;
	}
	return true;
}

/// Host, on a new map out of a mission (main menu: UR_ShellListener; the Avenger: UR_StrategyListener): the mission
/// shared before is over (UR_Players.EndSharedMission). Leaving it may have shut our server down: the pause menu's
/// Exit and the end of a skirmish go through "disconnect", which does (measured); the return to the Avenger goes
/// through "servertravel", not measured yet. With nobody in the session, restart the server at once (nobody to drop);
/// else call the roll: a player who answers proves the server alive, no answer at all means it is dead
/// (UR_ServerProbe restarts it).
/// bOnlyIfShared: on a new mission map (UR_HostTacticalListener), only after a shared mission (the host loaded
/// another save from the mission; loading from the main menu keeps the server, measured).
function OnHostLeftMission(optional bool bOnlyIfShared)
{
	local UR_ServerProbe Probe;

	if (!bHostingServer)
		return;
	if (!class'UR_Players'.static.EndSharedMission() && bOnlyIfShared)
		return;
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY) + class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_ENDING) == 0)
	{
		RestartServer();
		return;
	}
	class'UR_Players'.static.StartRollCall();
	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'UR_ServerProbe', Probe)
		return; // already probing on this map
	bHeardFromClient = false; // a flag, not a time: RealTimeSeconds starts again from 0 on each map (measured)
	if (class'WorldInfo'.static.GetWorldInfo().Spawn(class'UR_ServerProbe') == none)
	{
		class'UR_Log'.static.Add("Host: could not start the server check, restarting the server");
		RestartServer();
		return;
	}
	class'UR_Log'.static.Add("Host: back out of the mission, roll call to see if the server survived");
}

/// UR_ServerProbe, after the roll call of OnHostLeftMission.
function OnServerProbeDone()
{
	if (!bHostingServer)
		return;
	// Any message from a player since the check started proves the server works (not only the answers to this roll
	// call: a later roll call, e.g. when the player's old connection closes, empties them; measured).
	if (bHeardFromClient)
	{
		class'UR_Log'.static.Add("Host: a player answered, the server survived the map change");
		++NumServerProbesAlive;
		return;
	}
	class'UR_Log'.static.Add("Host: nobody answered the roll call, the server did not survive the map change");
	RestartServer();
}

/// Main menu box "Leave": the host ends its session, a client leaves the host's one (or stops joining).
function LeaveSession()
{
	local array<byte> Params;
	local bool bWasClient;

	bWasClient = !bHostingServer;
	if (bWasClient)
		GetSteamSession().ClientStop(); // #108: the host's Steam lobby left
	if (bHostingServer && !bServerSuspended)
	{
		Params.Length = 0;
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, class'UR_Players'.const.CMD_SESSION_CLOSED, Params);
	}
	bServerSuspended = false;
	bJoining = false;
	bReconnecting = false;
	JoinRefusal = "";
	LastSessionMessage = "";
	Leave();
	if (bWasClient)
		PlayerStates.Length = 0; // the client's copy of the host's list
	LocalSlot = 0;
}

/// Host quitting the game (exit to desktop: pause menu, main menu): tell the players the session ends, so they go back to
/// their main menu with that message instead of waiting to join again (playtest). True if anyone was told: the exit then
/// waits a moment for the message to go out.
function bool TellSessionEnds()
{
	local array<byte> Params;

	if (!bHostingServer || bServerSuspended || GetNetMgr().Connections.Length == 0)
		return false;
	class'UR_Log'.static.Add("Host: we quit the game, the players are told the session ends");
	Params.Length = 0;
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, class'UR_Players'.const.CMD_SESSION_CLOSED, Params);
	return true;
}

/// Host: TellSessionEnds, then quit the game (after a moment if anyone was told). Holder runs the delay: a screen (its
/// timers run while the game is paused).
static function QuitGameTellingPlayers(Actor Holder)
{
	local UR_NetSpike Spike;

	class'UR_BugReport'.static.ClearSharedGame(); // (a normal way out, not a crash)
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none && Spike.TellSessionEnds() && Holder != none)
	{
		Holder.SetTimer(0.5, false, nameof(QuitGameNow), Spike);
		return;
	}
	Spike.QuitGameNow();
}

/// Timer (UR_Pings.ArmExpiry): the ping markers whose time is up go away.
function ExpirePingMarkers()
{
	class'UR_Pings'.static.ExpireMarkers();
}

function QuitGameNow()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC != none && PC.Pres != none)
		PC.Pres.UIEndGame();
	class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().ConsoleCommand("exit");
}

/// True while a co-op session runs here (hosting, or welcomed in a host's session).
function bool IsInSession()
{
	return bHostingServer || (LocalSlot > 0 && GetNetMgr().HasClientConnection());
}

function LogStatus()
{
	local XComGameStateNetworkManager NetMgr;
	local int Idx;

	NetMgr = GetNetMgr();
	class'UR_Log'.static.Add("Status: role=" $ GetRole() @ "listening=" $ bListening
		@ "connections=" $ NetMgr.Connections.Length
		@ "HasServerConnection=" $ NetMgr.HasServerConnection()
		@ "HasClientConnection=" $ NetMgr.HasClientConnection());
	for (Idx = 0; Idx < NetMgr.Connections.Length; ++Idx)
	{
		class'UR_Log'.static.Add("Status: connection" @ NetMgr.GetConnectionInfoDebugString(Idx)
			@ "validated=" $ NetMgr.Connections[Idx].bValidated);
	}
}

//---------------------------------------------------------------------------------------
// Step 2a - share a tactical mission
//---------------------------------------------------------------------------------------

const AUTO_SHARE_DELAY = 2.0; // seconds a player waits for the mission before it is sent (groups players arriving together)

/// Host, every 0.5 s on the tactical HUD (UR_HostTacticalListener): while hosting a session in a mission, the
/// players who are not in it (just joined: STATE_LOBBY; came back: STATE_RETURNING) get it, during the XCOM turn
/// once nothing plays. The first share of a mission makes the host wait for the players (bWaitForPlayers).
function HostAutoShare(float DeltaTime)
{
	local X2TacticalGameRuleset Rules;

	Rules = `TACTICALRULES;
	if (!bHostingServer || bIsSharedMissionClient || Rules == none || !class'UR_Session'.static.IsCoopHostActive()
		|| class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY)
			+ class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_RETURNING) == 0)
	{
		AutoShareElapsed = 0;
		return;
	}
	// A player still loading the mission reads nothing from the network: the history sent to everybody would
	// overflow its connection, which the game then closes (playtest 3.3: two players joining one after the other).
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING) > 0)
	{
		if (!bShareWaitLogged)
			class'UR_Log'.static.Add("Share: waiting, a player is still loading the mission");
		bShareWaitLogged = true;
		AutoShareElapsed = 0;
		return;
	}
	bShareWaitLogged = false;
	AutoShareElapsed += DeltaTime;
	if (AutoShareElapsed < AUTO_SHARE_DELAY || Rules.BuildingLatentGameState || Rules.GetStateName() != 'TurnPhase_UnitActions'
		|| (class'XComGameStateVisualizationMgr'.static.VisualizerBusy() && !IsHostReadingHelp()))
		return;
	AutoShareElapsed = 0;
	ShareMission();
}

/// Host, sharing the mission: the first history frame of the help windows (modal tutorial boxes) open or waiting on
/// our screen, 0 if none. A client loading the mission does not play the visualization of the frames it loads: it
/// shows them itself once loaded (ShowHostHelpBoxes; playtest: a campaign save opened with two of them).
static function int GetOpenHelpFrame()
{
	local array<X2Action> Nodes;
	local X2Action Node;
	local int FromFrame;

	if (`XCOMVISUALIZATIONMGR.VisualizationTree == none)
		return 0;
	`XCOMVISUALIZATIONMGR.GetNodesOfType(`XCOMVISUALIZATIONMGR.VisualizationTree, class'X2Action_ShowTutorialPopup', Nodes);
	foreach Nodes(Node)
	{
		if (!Node.bCompleted && Node.StateChangeContext != none && Node.StateChangeContext.AssociatedState != none
			&& (FromFrame == 0 || Node.StateChangeContext.AssociatedState.HistoryIndex < FromFrame))
			FromFrame = Node.StateChangeContext.AssociatedState.HistoryIndex;
	}
	return FromFrame;
}

/// Client, the shared mission loaded: the host's help windows still open when it was sent (GetOpenHelpFrame), and those
/// after them in the history. Pushed last first: they close in the host's order.
function ShowHostHelpBoxes()
{
	local XComGameStateHistory History;
	local XComGameStateContext_TutorialBox Context;
	local XComPresentationLayer Pres;
	local int Frame, NumShown;

	History = `XCOMHISTORY;
	Pres = `PRES;
	if (HelpBoxesFromFrame <= 0 || Pres == none)
		return;
	for (Frame = History.GetNumGameStates() - 1; Frame >= HelpBoxesFromFrame; --Frame)
	{
		Context = XComGameStateContext_TutorialBox(History.GetGameStateFromHistory(Frame).GetContext());
		if (Context == none || Context.BoxType != TutorialBoxType_Modal || Context.Remove)
			continue;
		Pres.UITutorialBox(Context.ExplicitTitle, GetHelpBoxText(Context), Context.ImagePath);
		++NumShown;
	}
	class'UR_Log'.static.Add("Client: the host's help windows shown (" $ NumShown $ ", from frame " $ HelpBoxesFromFrame $ ")");
	HelpBoxesFromFrame = 0;
}

/// A tutorial box's text, as X2Action_ShowTutorialPopup reads it.
static function string GetHelpBoxText(XComGameStateContext_TutorialBox Context)
{
	local X2MissionNarrativeTemplate NarrativeTemplate;

	if (Context.ExplicitText != "")
		return Context.ExplicitText;
	NarrativeTemplate = class'X2MissionNarrativeTemplateManager'.static.GetMissionNarrativeTemplateManager().FindMissionNarrativeTemplate(
		`TACTICALMISSIONMGR.ActiveMission.sType, `TACTICALMISSIONMGR.MissionQuestItemTemplate);
	return NarrativeTemplate != none ? NarrativeTemplate.GetObjectiveText(Context.ObjectiveTextIndex) : "";
}

/// Host: a help window is on screen (a modal tutorial box: the "first time" windows of UR_TacticalController, or the
/// mission's). Its visualization (X2Action_ShowTutorialPopup, no timeout) keeps the visualizer busy until the host
/// closes it: the players would wait for that click (playtest: a campaign save opened with two of them, the client
/// stayed on its loading screen). Nothing else plays meanwhile: the mission can be shared.
static function bool IsHostReadingHelp()
{
	local XComPresentationLayer Pres;

	Pres = `PRES;
	return Pres != none && Pres.IsTutorialBoxShown();
}

/// Host side, in a tactical mission: send the full history, then ask the clients to load it.
/// The players not in the mission get it: those who joined (UR_Players.STATE_LOBBY) and those who came back
/// (STATE_RETURNING, their soldiers kept). The first share of a mission gives every soldier to the host (it gives
/// them with the Co-op screen of the pause menu, UR_UICoopScreen) and makes it wait for the players.
function ShareMission()
{
	local array<byte> Params;
	local array<int> Targets;
	local XComGameStateHistory History;
	local int Slot, NumNew;
	local bool bFirstShare, bAnyReturning;

	if (GetRole() != "host")
	{
		class'UR_Log'.static.Add("Share: refused, we are not hosting a connected game (role=" $ GetRole() $ ")");
		return;
	}
	if (`TACTICALRULES == none)
	{
		class'UR_Log'.static.Add("Share: refused, not in a tactical mission");
		return;
	}
	for (Slot = 1; Slot < PlayerStates.Length; ++Slot)
	{
		if (PlayerStates[Slot] == class'UR_Players'.const.STATE_LOBBY || PlayerStates[Slot] == class'UR_Players'.const.STATE_RETURNING)
			Targets.AddItem(Slot);
		if (PlayerStates[Slot] == class'UR_Players'.const.STATE_RETURNING)
			bAnyReturning = true;
		else if (PlayerStates[Slot] == class'UR_Players'.const.STATE_LOBBY)
			++NumNew;
	}
	if (Targets.Length == 0)
	{
		Say("Share: no player to share the mission with (nobody joined yet)");
		return;
	}

	Params.Length = 0; // no parameters (also silences the "used before assigned" warning)
	StartListening();

	// Work item 2: who controls which soldier, known before the clients load the mission.
	bFirstShare = !bOwnershipSet;
	if (bFirstShare)
	{
		class'UR_Ownership'.static.FinalizeAtShare();
		bWaitForPlayers = true;
	}
	else
	{
		class'UR_Ownership'.static.AssignNewUnits(); // units that joined the squad meanwhile
		if (bAnyReturning)
			++NumReshares;
		NumLateJoins += NumNew;
	}
	foreach Targets(Slot)
	{
		class'UR_Players'.static.SetState(Slot, class'UR_Players'.const.STATE_LOADING);
		EndTurnReadySlots.RemoveItem(Slot);
	}
	class'UR_Ownership'.static.SendTable();
	class'UR_TacticalController'.static.SelectOwnUnitIfNeeded();
	class'UR_UIUnitFlag'.static.RefreshAll();

	// SendHistory goes to every connection: the players already in the mission receive it too (harmless,
	// checked by the automated test), but only the targets are asked to load.
	History = `XCOMHISTORY;
	class'UR_Log'.static.Add("Share: sending full history (" $ History.GetNumGameStates() $ " frames, map '" $ GetPlotMapName() $ "') for " $ Targets.Length $ " player(s)");
	class'UR_Players'.static.AddInt(SendHistoryTo(Targets), Params);
	class'UR_Players'.static.AddInt(GetOpenHelpFrame(), Params);
	GetOrSpawnHostSync().OnFullHistorySent();
	foreach Targets(Slot)
		class'UR_Players'.static.SendToSlot(Slot, CMD_LOAD_MISSION, Params);
	class'UR_Players'.static.SendRoster();
	class'UR_Log'.static.Add("Share: load request sent" $ (bFirstShare ? " (first share of this mission)" : ""));
	if (bAnyReturning)
		Say("Players back: they control their soldiers again once loaded");
}

/// Host: the wait screen's "Play without waiting" button, or nobody loading any more.
function StopWaitingForPlayers()
{
	bWaitForPlayers = false;
}

//---------------------------------------------------------------------------------------
// Level 3, step 1: the Avenger shared, read only
//---------------------------------------------------------------------------------------

const STRATEGY_SHARE_DELAY = 2.0;   // seconds a player waits on the main menu before the Avenger is sent
const AVENGER_OPEN_TIMEOUT = 60.0;  // seconds at most a later player's campaign waits for the other players' Avengers to open
const AVENGER_GONE_DELAY = 45.0;    // seconds without a latency answer before a player on the Avenger is taken for gone (#138; its own
                                    // silence rejoin comes after 30 s, UR_Latency.AVENGER_SILENCE_DELAY)
const AVENGER_GONE_OPENING = 120.0; // the same while its Avenger is still opening (it answers nothing while it loads)
const AVENGER_GONE_FREEZE = 5.0;    // a longer frame of ours: our own game was held (a movie), not counted
const MAX_GAP_REJOINS = 2;          // RejoinAfterGap
const STRATEGY_SETTLE_DELAY = 0.5;  // seconds the history must stay unchanged before a partial history is sent

/// Host on the Avenger, every tick (UR_StrategyMarker): the players of the main menu get the Avenger (full history,
/// then UR_LoadStrategy); later changes go to the players on it as partial histories.
/// The black market entry of the Avenger's shortcuts (created once).
function UR_MarketShortcut GetMarketShortcut()
{
	if (MarketShortcut == none)
		MarketShortcut = new class'UR_MarketShortcut';
	return MarketShortcut;
}

/// Host: the notices of its own actions (created once).
/// #108: the connection diagnostics of the reports.
function UR_ConnectionDiag GetConnectionDiag()
{
	if (ConnectionDiag == none)
		ConnectionDiag = new class'UR_ConnectionDiag';
	return ConnectionDiag;
}

function UR_SteamSession GetSteamSession()
{
	if (SteamSession == none)
		SteamSession = new class'UR_SteamSession';
	return SteamSession;
}

function UR_HostNotices GetHostNotices()
{
	if (HostNotices == none)
		HostNotices = new class'UR_HostNotices';
	return HostNotices;
}

/// Client on the host's Avenger, silent host (UR_Latency.CheckHostSilenceOnAvenger): as when the connection closes
/// there (OnConnectionClosed), back to the main menu to join again.
function OnHostSilentOnAvenger()
{
	if (!bIsStrategyClient || bOwnLeave || bRejoinPending || UR_StrategyClientRuleset(`XCOMGAME.GameRuleset) == none)
		return;
	bRejoinPending = true;
	++NumAvengerSilences;
	TransferKind = 1;
	HostPlace = -1;
	Say("Connection to the host lost on the Avenger: back to the main menu to join again");
	UR_StrategyClientRuleset(`XCOMGAME.GameRuleset).SetTimer(1.0, false, 'ReturnToMainMenu');
}

function HostStrategyTick(float DeltaTime)
{
	local UR_ServerProbe Probe;
	local int NumStates, QueuedBefore;

	if (!bHostingServer || bServerSuspended || `TACTICALRULES != none || GetRole() != "host")
		return;
	class'UR_PostMission'.static.HostTick(false); // the screens of the return from a mission
	class'UR_Latency'.static.HostTick(); // the players' latency
	CheckAvengerPlayersGone(DeltaTime);
	GetHostNotices().Tick(); // what the host does itself, told to the players
	// (every frame: the actors walked only while a probe or a send may run, the counts set right by the walk, #86)
	if (NumServerProbes > 0)
	{
		foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'UR_ServerProbe', Probe)
			return; // the server may be restarted: wait for the check
		NumServerProbes = 0; // (one gone with its map)
	}
	if (bHistorySenderBusy)
	{
		if (GetOrSpawnHistorySender().IsSending())
			return;
		bHistorySenderBusy = false;
	}
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY) > 0)
	{
		// New campaign: the intro plays on the Avenger map before the HQ exists (2 frames, then Gatecrasher):
		// share only once the host's Avenger or Geoscape is on screen.
		if (!HostStrategyReady())
		{
			StrategyShareWait = 0;
			return;
		}
		if (WaitForAvengersOpening(DeltaTime))
			return;
		StrategyShareWait += DeltaTime;
		if (StrategyShareWait >= STRATEGY_SHARE_DELAY)
		{
			StrategyShareWait = 0;
			ShareStrategy();
		}
		return;
	}
	StrategyShareWait = 0;
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) == 0)
		return;
	NumStates = `XCOMHISTORY.GetNumGameStates();
	if (NumStates != StrategySeenStates)
	{
		StrategySeenStates = NumStates;
		StrategySettle = 0;
		return;
	}
	StrategySettle += DeltaTime;
	if (NumStates <= StrategySentStates || StrategySettle < STRATEGY_SETTLE_DELAY)
		return;
	class'UR_Log'.static.Add("Strategy: partial history " $ StrategySentStates $ " -> " $ NumStates);
	QueuedBefore = GetNetMgr().OutGameData.Length;
	GetNetMgr().SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
	if (GetNetMgr().OutGameData.Length - QueuedBefore > class'UR_HistorySender'.const.MAX_QUEUED)
		GetOrSpawnHistorySender().TakeOver(QueuedBefore);
	else
		GetOrSpawnHistorySender().Keep(QueuedBefore);
	OnHistorySent(false);
	StrategySentStates = NumStates;
}

/// Host on the Avenger: the players of the main menu get the campaign (full history) and open the Avenger.
/// Host: the Avenger (its HUD) or the Geoscape is on screen, the strategy layer is running.
function bool HostStrategyReady()
{
	local XComHQPresentationLayer Pres;

	Pres = `HQPRES;
	if (Pres == none || Pres.ScreenStack == none)
		return false;
	return Pres.ScreenStack.GetScreen(class'UIAvengerHUD') != none || Pres.ScreenStack.GetScreen(class'UIStrategyMap') != none;
}

/// Host, a player waiting on the main menu: hold its campaign while another player opens the Avenger. The game sends a
/// full history to every connection: a player loading the Avenger reads nothing, its connection overflows and closes
/// silently (playtest of 2026-12-22: a third player joined while the two others loaded, both lost the host 30 s later).
/// At most AVENGER_OPEN_TIMEOUT (a player of an older version never says it is open).
function bool WaitForAvengersOpening(float DeltaTime)
{
	local int Slot, Opening;

	for (Slot = 1; Slot < PlayerStates.Length && Slot < AvengerOpening.Length; ++Slot)
	{
		if (AvengerOpening[Slot] != 0 && PlayerStates[Slot] == class'UR_Players'.const.STATE_AVENGER)
			++Opening;
	}
	if (Opening == 0 || AvengerOpenWait >= AVENGER_OPEN_TIMEOUT)
	{
		if (AvengerOpenWait > 0)
			class'UR_Log'.static.Add("Strategy: the waiting player's campaign goes after " $ int(AvengerOpenWait) $ " s (" $ Opening $ " Avenger(s) still opening)");
		AvengerOpenWait = 0;
		AvengerOpening.Length = 0; // (at the timeout: not waited for again)
		return false;
	}
	if (AvengerOpenWait == 0)
	{
		++NumAvengerOpenWaits;
		class'UR_Log'.static.Add("Strategy: a player waits for its campaign, " $ Opening $ " player(s) still opening the Avenger");
	}
	AvengerOpenWait += DeltaTime;
	return true;
}

/// Host on the Avenger: a player who stopped answering the latency measures for AVENGER_GONE_DELAY is gone (game
/// closed, connection lost for good): removed, so that the squad screen's READY does not wait for it (#138). The roll
/// call leaves the players on the Avenger alone (UR_Players). One that comes back joins as a new player.
function CheckAvengerPlayersGone(float DeltaTime)
{
	local int Slot;

	if (DeltaTime > AVENGER_GONE_FREEZE)
		return;
	for (Slot = 1; Slot < PlayerStates.Length; ++Slot)
	{
		while (AvengerSilence.Length <= Slot)
			AvengerSilence.AddItem(0);
		if (PlayerStates[Slot] != class'UR_Players'.const.STATE_AVENGER)
		{
			AvengerSilence[Slot] = 0;
			if (Slot < PlayerHeld.Length)
				PlayerHeld[Slot] = 0;
			continue;
		}
		AvengerSilence[Slot] += DeltaTime;
		if (Slot < PlayerHeld.Length && PlayerHeld[Slot] != 0 && AvengerSilence[Slot] < class'UR_Latency'.const.HELD_SILENCE_DELAY)
			continue;
		if (AvengerSilence[Slot] < ((Slot < AvengerOpening.Length && AvengerOpening[Slot] != 0) ? AVENGER_GONE_OPENING : AVENGER_GONE_DELAY))
			continue;
		AvengerSilence[Slot] = 0;
		++NumAvengerGone;
		SetAvengerOpening(Slot, 0);
		Say("Player " $ (Slot + 1) $ " (" $ PlayerNames[Slot] $ ") left: no answer on the Avenger for " $ int(AVENGER_GONE_DELAY) $ " s");
		class'UR_Players'.static.SetState(Slot, class'UR_Players'.const.STATE_EMPTY);
		class'UR_Players'.static.SendRoster();
	}
}

/// Host: a player answered a latency measure (UR_Latency.OnAnswer).
function OnLatencyAnswer(int Slot)
{
	while (AvengerSilence.Length <= Slot)
		AvengerSilence.AddItem(0);
	AvengerSilence[Slot] = 0;
}

function SetAvengerOpening(int Slot, byte Value)
{
	while (AvengerOpening.Length <= Slot)
		AvengerOpening.AddItem(0);
	AvengerOpening[Slot] = Value;
}

/// Host: a player's Avenger is open (CMD_AVENGER_OPEN).
function OnAvengerOpen(int Slot)
{
	if (Slot <= 0 || Slot >= AvengerOpening.Length || AvengerOpening[Slot] == 0)
		return;
	SetAvengerOpening(Slot, 0);
	class'UR_Log'.static.Add("Strategy: player " $ (Slot + 1) $ " has the Avenger open");
}

function ShareStrategy()
{
	local array<byte> Params;
	local array<int> Targets;
	local int Slot;

	for (Slot = 1; Slot < PlayerStates.Length; ++Slot)
	{
		if (PlayerStates[Slot] == class'UR_Players'.const.STATE_LOBBY)
			Targets.AddItem(Slot);
	}
	if (Targets.Length == 0)
		return;
	StartListening();
	foreach Targets(Slot)
	{
		class'UR_Players'.static.SetState(Slot, class'UR_Players'.const.STATE_AVENGER);
		SetAvengerOpening(Slot, 1);
	}
	++NumStrategyShares;
	class'UR_Log'.static.Add("Strategy: sending the campaign (" $ `XCOMHISTORY.GetNumGameStates() $ " frames) to " $ Targets.Length $ " player(s), they open the Avenger");
	Params.Length = 0;
	class'UR_Players'.static.AddInt(SendHistoryTo(Targets), Params);
	StrategySentStates = `XCOMHISTORY.GetNumGameStates();
	StrategySeenStates = StrategySentStates;
	foreach Targets(Slot)
		class'UR_Players'.static.SendToSlot(Slot, CMD_LOAD_STRATEGY, Params);
	class'UR_Players'.static.SendRoster();
	class'UR_PostMission'.static.HostTick(true); // where the host is in the screens of the return (after-action, loot)
}

/// Client: UR_LoadStrategy and the full history both arrived: open the Avenger from the history (UR_HQGame: the
/// strategy layer starts like a loaded save, its changes blocked by UR_StrategyClientRuleset).
function TryLoadStrategy()
{
	if (!bLoadStrategyRequested || !bHistoryReceived)
		return;
	bLoadStrategyRequested = false;
	bHistoryReceived = false;
	bClientMissionComing = false;
	bCameFromAvenger = false;
	PreloadMapName = "";
	bIsStrategyClient = true;
	TransferKind = 0; // (its screen goes with the main menu)
	ClientGeoscapeSent = -1; // tell the host where we are
	ClientPlaceSent = -100; // (UR_PlayerPlaces: none sent yet)
	ClientActivitySent = -1;
	ClientPostMissionShown = class'UR_PostMission'.const.STAGE_NONE;
	NumStrategyPartials = 0;
	NumStrategyBlocked = 0;
	NumStrategyForwarded = 0;
	NumStrategyAccepted = 0;
	NumStrategyRefused = 0;
	if (bAvengerPreload && UR_HQGame(`XCOMGAME) != none && UR_HQGame(`XCOMGAME).bStartDeferred)
	{
		// the Avenger opened in advance after the mission (2.0 #8): its strategy layer starts now, from this history
		bAvengerPreload = false;
		++NumAvengerPreloadsUsed;
		class'UR_Log'.static.Add("Strategy: the host's Avenger already open, starting it (" $ `XCOMHISTORY.GetNumGameStates() $ " frames)");
		UR_HQGame(`XCOMGAME).ReleaseStart();
		return;
	}
	bAvengerPreload = false;
	class'UR_Log'.static.Add("Strategy: opening the host's Avenger (" $ `XCOMHISTORY.GetNumGameStates() $ " frames)");
	OpenMap("Avenger_Root"); // UR_HQGame (forced class of this map)
}

/// Host: the game's SendHistory, paced. SendHistory cuts the history into pieces of 608 bytes and hands them all to the
/// network at once, without flow control: a campaign's history (7 MB, 12 000 pieces) was lost but for 51 pieces and
/// the client waited forever (measured). The pieces wait in the manager's OutGameData queue, readable from script: they
/// are taken out at once and given back at a steady rate by UR_HistorySender. A skirmish's history (200 KB) goes the same
/// way in about a second.
function SendHistoryThrottled(XComGameStateHistory History)
{
	local int QueuedBefore;

	QueuedBefore = GetNetMgr().OutGameData.Length;
	GetNetMgr().SendHistory(History, `XEVENTMGR);
	GetOrSpawnHistorySender().TakeOver(QueuedBefore);
	OnHistorySent(true);
}

/// Host: a history went to every connection (full, or the changes since the last one): it is the base of the next
/// partial send. The players that had the last one have this one too.
function OnHistorySent(bool bFull)
{
	local int Slot, NumStates;

	NumStates = `XCOMHISTORY.GetNumGameStates();
	for (Slot = 1; Slot < ClientHistoryBases.Length; ++Slot)
	{
		if (bFull || (ClientHistoryBases[Slot] == HostHistoryBase && HostHistoryBase > 0))
			ClientHistoryBases[Slot] = (bFull && Slot < PlayerStates.Length && PlayerStates[Slot] == class'UR_Players'.const.STATE_EMPTY) ? -1 : NumStates;
	}
	HostHistoryBase = NumStates;
	// one copy of the base, made in place (#76)
	if (BaseSnapshots.Length >= MAX_BASE_SNAPSHOTS)
		BaseSnapshots.Remove(0, BaseSnapshots.Length - MAX_BASE_SNAPSHOTS + 1);
	BaseSnapshots.Add(1);
	BaseSnapshots[BaseSnapshots.Length - 1].NumStates = NumStates;
	BaseSnapshots[BaseSnapshots.Length - 1].Data = GetNetMgr().BaseHistoryData;
}

/// Host: the history for the players about to open a map (Targets). Only its changes since the last send (the game's
/// SendPartialHistory: a binary delta from that send, BaseHistoryData) when every target kept that send (2.0 #9: it
/// opened the map in advance, its history untouched), else the whole history. Returns the size the targets' history
/// must reach, 0 after a full send.
function int SendHistoryTo(array<int> Targets)
{
	local int NumStates, QueuedBefore, Base, SnapshotIdx;

	NumStates = `XCOMHISTORY.GetNumGameStates();
	Base = GetCommonHistoryBase(Targets);
	SnapshotIdx = BaseSnapshots.Find('NumStates', Base);
	if (Base <= 0 || Base >= NumStates || SnapshotIdx == INDEX_NONE || class'UR_Settings'.default.bNoHistoryDelta)
	{
		++NumFullSends;
		class'UR_Log'.static.Add("History: the whole history (" $ NumStates $ " frames) for " $ Targets.Length $ " player(s) (their common base: " $ Base
			$ " frames, " $ (SnapshotIdx == INDEX_NONE ? "not" : "") $ " among our last sends)");
		SendHistoryThrottled(`XCOMHISTORY);
		return 0;
	}
	++NumDeltaSends;
	// the delta from the send they kept, not from our last one (BaseHistoryData)
	GetNetMgr().BaseHistoryData = BaseSnapshots[SnapshotIdx].Data;
	HostHistoryBase = Base;
	QueuedBefore = GetNetMgr().OutGameData.Length;
	GetNetMgr().SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
	class'UR_Log'.static.Add("History: only the changes, frames " $ Base $ " -> " $ NumStates $ ", for " $ Targets.Length $ " player(s) ("
		$ (GetNetMgr().OutGameData.Length - QueuedBefore) $ " piece(s) instead of the whole history)");
	if (GetNetMgr().OutGameData.Length - QueuedBefore > class'UR_HistorySender'.const.MAX_QUEUED || GetOrSpawnHistorySender().IsSending())
		GetOrSpawnHistorySender().TakeOver(QueuedBefore);
	else
		GetOrSpawnHistorySender().Keep(QueuedBefore);
	OnHistorySent(false);
	return NumStates;
}

/// Host: the history size every target kept, also every other player whose history follows ours (on the Avenger or
/// in the mission: our partial sends go to every connection); -1 if they differ or one is unknown.
function int GetCommonHistoryBase(array<int> Targets)
{
	local int Slot, Base;

	Base = -1;
	for (Slot = 1; Slot < PlayerStates.Length; ++Slot)
	{
		if (Targets.Find(Slot) == INDEX_NONE && PlayerStates[Slot] != class'UR_Players'.const.STATE_AVENGER
			&& PlayerStates[Slot] != class'UR_Players'.const.STATE_SYNCED && PlayerStates[Slot] != class'UR_Players'.const.STATE_LOADING)
			continue;
		if (Slot >= ClientHistoryBases.Length || ClientHistoryBases[Slot] <= 0 || (Base > 0 && ClientHistoryBases[Slot] != Base))
			return -1;
		Base = ClientHistoryBases[Slot];
	}
	return Base;
}

/// Host: a player's history base (CMD_HISTORY_BASE). -1: it did not get the changes we announced, the whole history
/// and the load request again.
function OnClientHistoryBase(int Slot, int NumStates)
{
	local array<byte> Params;

	while (ClientHistoryBases.Length <= Slot)
		ClientHistoryBases.AddItem(-1);
	class'UR_Log'.static.Add("History: " $ class'UR_Players'.static.SlotName(Slot) $ " kept " $ NumStates $ " frames (our last send: " $ HostHistoryBase $ ")");
	ClientHistoryBases[Slot] = NumStates;
	if (NumStates >= 0)
		return;
	if (PlayerStates[Slot] != class'UR_Players'.const.STATE_AVENGER && PlayerStates[Slot] != class'UR_Players'.const.STATE_LOADING)
		return; // not opening a map
	++NumFullSends;
	class'UR_Log'.static.Add("History: " $ class'UR_Players'.static.SlotName(Slot) $ " missed the changes, the whole history again");
	SendHistoryThrottled(`XCOMHISTORY);
	if (FindHostSync() != none)
		FindHostSync().OnFullHistorySent();
	if (`TACTICALRULES == none)
		StrategySentStates = `XCOMHISTORY.GetNumGameStates();
	class'UR_Players'.static.AddInt(0, Params);
	if (`TACTICALRULES != none)
		class'UR_Players'.static.AddInt(GetOpenHelpFrame(), Params);
	class'UR_Players'.static.SendToSlot(Slot, `TACTICALRULES != none ? CMD_LOAD_MISSION : CMD_LOAD_STRATEGY, Params);
}

static function UR_HistorySender GetOrSpawnHistorySender()
{
	local UR_HistorySender Sender;

	Sender = FindHistorySender();
	if (Sender != none)
		return Sender;
	return class'WorldInfo'.static.GetWorldInfo().Spawn(class'UR_HistorySender');
}

static function UR_HistorySender FindHistorySender()
{
	local UR_HistorySender Sender;

	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'UR_HistorySender', Sender)
		return Sender;
	return none;
}

/// (dev) Host, in a shared mission: full history again to every connected client, without asking them to load.
/// The live sync goes on (the partial sends continue from the current size).
function ResendFullHistory()
{
	if (GetRole() != "host" || FindHostSync() == none)
	{
		Say("ResendHistory: refused, not hosting a shared mission");
		return;
	}
	SendHistoryThrottled(`XCOMHISTORY);
	FindHostSync().LastSentNumStates = `XCOMHISTORY.GetNumGameStates();
	FindHostSync().LastSeenNumStates = FindHostSync().LastSentNumStates;
	Say("ResendHistory: full history sent again (" $ `XCOMHISTORY.GetNumGameStates() $ " frames)");
}

/// Client side: called when the host's full history arrives (the native code has already replaced our history).
function OnReceiveHistory(XComGameStateHistory InHistory, X2EventManager EventManager)
{
	class'UR_Log'.static.Add("Received full history: " $ `XCOMHISTORY.GetNumGameStates() $ " frames, map '" $ GetPlotMapName() $ "'");
	KeepReceivedBase();
	ExpectedHistoryStates = 0; // (the changes did not fit: the whole history instead)
	class'UR_HistoryReceiver'.static.OnHistoryArrived(true); // tell the host at once: we may open a map below
	if (bIsSharedMissionClient)
	{
		// Already in the mission: later histories are handled by the replay (step 2b). A full one comes when the
		// host shares the mission again (URResendHistory; with several players, someone came back).
		++NumFullHistoriesInMission;
		class'UR_Log'.static.Add("Full history received while in the mission (" $ NumFullHistoriesInMission $ ")");
		return;
	}
	if (bIsStrategyClient)
	{
		class'UR_Log'.static.Add("Strategy: full history received while on the Avenger");
		return;
	}
	bHistoryReceived = true;
	if (bLoadStrategyRequested)
		TryLoadStrategy();
	else
		TryLoadSharedMission();
}

/// Client: a history (full or partial) arrived: keep its base, the next delta's (2.0 #9).
function KeepReceivedBase()
{
	// (copied here: the connection's end empties it before the map opens; measured, #76)
	ReceivedBaseData = GetNetMgr().BaseHistoryData;
	ReceivedBaseStates = `XCOMHISTORY.GetNumGameStates();
}

/// Client: open a map ("Map?options").
function OpenMap(string MapCommand)
{
	class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().ConsoleCommand("open" @ MapCommand);
}

/// Client, welcomed on a map opened in advance: the size of the history we kept, its base given back to the network
/// manager (emptied by the map change); -1 if it is not the last one received.
function int RestoreReceivedBase()
{
	if (ReceivedBaseStates <= 0 || ReceivedBaseStates != `XCOMHISTORY.GetNumGameStates() || ReceivedBaseData.Length == 0)
		return -1;
	GetNetMgr().BaseHistoryData = ReceivedBaseData;
	return ReceivedBaseStates;
}

/// Client: tell the host the size of the history we kept from its last send (2.0 #9), -1 for none.
function SendHistoryBase(int NumStates)
{
	local array<byte> Params;

	class'UR_Log'.static.Add("History: telling the host we kept " $ NumStates $ " frames (base data " $ GetNetMgr().BaseHistoryData.Length $ " bytes)");
	class'UR_Players'.static.AddInt(NumStates, Params);
	class'UR_Players'.static.SendToHost(CMD_HISTORY_BASE, Params);
}

/// Client: a load request (mission or Avenger), with the size the host's changes bring our history to, 0 if the host
/// sent the whole history.
function OnLoadRequest(int ExpectedStates)
{
	ExpectedHistoryStates = ExpectedStates;
	if (ExpectedStates <= 0)
		return;
	DeltaWaitStart = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	class'UR_Log'.static.Add("History: the host sends only its changes, up to " $ ExpectedStates $ " frames (we have " $ `XCOMHISTORY.GetNumGameStates() $ ")");
	CheckHistoryDelta();
}

/// Client, the host's changes announced: our history is ready once it reaches the announced size. If the changes did
/// not fit our history (it did not reach that size) or did not come, the whole history (fallback).
function CheckHistoryDelta()
{
	local int NumStates;

	if (ExpectedHistoryStates <= 0 || bHistoryReceived)
		return;
	NumStates = `XCOMHISTORY.GetNumGameStates();
	if (NumStates == ExpectedHistoryStates)
	{
		class'UR_Log'.static.Add("History: up to date from the host's changes alone (" $ NumStates $ " frames, "
			$ int(class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - DeltaWaitStart) $ " s after the load request)");
		ExpectedHistoryStates = 0;
		++NumDeltasUsed;
		bHistoryReceived = true;
		class'UR_HistoryReceiver'.static.OnHistoryArrived(true);
		if (bLoadStrategyRequested)
			TryLoadStrategy();
		else
			TryLoadSharedMission();
		return;
	}
	if (NumStates < ExpectedHistoryStates && class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - DeltaWaitStart < HISTORY_DELTA_TIMEOUT)
		return;
	class'UR_Log'.static.Add("History: the host's changes did not bring us to " $ ExpectedHistoryStates $ " frames (" $ NumStates $ "), asking for the whole history");
	ExpectedHistoryStates = 0;
	++NumDeltaFallbacks;
	SendHistoryBase(-1);
}

/// Client side: load the host's map once we have both its history and its load request.
function TryLoadSharedMission()
{
	local string MapCommand;
	local PlayerController PC;

	if (!bLoadMissionRequested || !bHistoryReceived)
	{
		class'UR_Log'.static.Add("Load mission: waiting (requested=" $ bLoadMissionRequested $ ", history=" $ bHistoryReceived $ ")");
		return;
	}
	bLoadMissionRequested = false;
	bHistoryReceived = false;

	if (GetPlotMapName() == "")
	{
		class'UR_Log'.static.Add("Load mission: FAILED, no BattleData / plot map in the received history");
		return;
	}

	if (FindMissingMap() != "")
	{
		LeaveForMissingMap(FindMissingMap());
		return;
	}

	if (bAvengerPreload)
	{
		class'UR_Log'.static.Add("Load mission: the host shares a mission instead of its Avenger");
		bAvengerPreload = false;
	}
	// The mission's map opened in advance (2.0 #7): its battle starts now, from this history.
	if (PreloadMapName != "")
	{
		if (PreloadMapName ~= GetPlotMapName() && class'UR_MPTacticalGRI'.static.Find() != none && class'UR_MPTacticalGRI'.static.Find().bBattleDeferred)
		{
			class'UR_Log'.static.Add("Load mission: '" $ PreloadMapName $ "' already open for " $ int(class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - PreloadLoadedTime) $ " s");
			PreloadMapName = "";
			++NumPreloadsUsed;
			bIsSharedMissionClient = true;
			TransferKind = 0;
			class'UR_MPTacticalGRI'.static.Find().ReleaseBattle();
			return;
		}
		class'UR_Log'.static.Add("Load mission: the map opened in advance is '" $ PreloadMapName $ "', the host's '" $ GetPlotMapName() $ "'");
		CancelPreload();
	}

	// The history has no start state on top, so XComTacticalGRI.InitBattle will take the LoadGame path,
	// rebuilding everything from the history exactly like a saved game.
	MapCommand = "open" @ GetPlotMapName() $ "?game=" $ ClientGameClass;
	bIsSharedMissionClient = true;
	TransferKind = 0; // (its screen goes with the main menu)
	class'UR_Log'.static.Add("Load mission: '" $ MapCommand $ "'");
	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	PC.ConsoleCommand(MapCommand);
}

/// Client: the first map of the received mission (its plot, then its buildings) that this game does not know, "" if none:
/// a map mod only the host has (#28). The game would open it all the same and go nowhere.
static function string FindMissingMap()
{
	local XComGameState_BattleData BattleData;
	local StoredMapData_Parcel Parcel;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	if (BattleData == none)
		return "";
	if (!KnowsPlot(BattleData.MapData.PlotMapName))
		return BattleData.MapData.PlotMapName;
	foreach BattleData.MapData.ParcelData(Parcel)
	{
		if (Parcel.MapName != "" && !KnowsParcel(Parcel.MapName))
			return Parcel.MapName;
	}
	foreach BattleData.MapData.PlotCoverParcelData(Parcel)
	{
		if (Parcel.MapName != "" && !KnowsPlotCover(Parcel.MapName))
			return Parcel.MapName;
	}
	return "";
}

static function bool KnowsPlot(string MapName)
{
	local PlotDefinition Plot;

	foreach `PARCELMGR.arrPlots(Plot)
	{
		if (Plot.MapName ~= MapName)
			return true;
	}
	return false;
}

static function bool KnowsParcel(string MapName)
{
	local ParcelDefinition Parcel;

	foreach `PARCELMGR.arrAllParcelDefinitions(Parcel)
	{
		if (Parcel.MapName ~= MapName)
			return true;
	}
	return false;
}

static function bool KnowsPlotCover(string MapName)
{
	local PCPDefinition PlotCover;

	foreach class'XComPlotCoverParcelManager'.default.arrAllPCPDefs(PlotCover)
	{
		if (PlotCover.MapName ~= MapName)
			return true;
	}
	return false;
}

/// Client: this game cannot open the host's mission: out of the session (the host plays on, with our soldiers), a popup on
/// the main menu says why.
function LeaveForMissingMap(string MapName)
{
	local array<byte> Params;
	local bool bOnOpenedMap;

	bOnOpenedMap = PreloadMapName != "" || bAvengerPreload;
	class'UR_Log'.static.Add("Load mission: this game does not have the map '" $ MapName $ "': leaving the session");
	class'UR_Players'.static.AddString(MapName, Params);
	class'UR_Players'.static.SendToHost(class'UR_Players'.const.CMD_NO_MAP, Params); // (it does not wait for us)
	CancelPreload();
	LeaveSession();
	TransferKind = 0;
	MissingMap = MapName;
	++NumMissingMaps;
	if (bOnOpenedMap)
		class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().ConsoleCommand("disconnect"); // (then OnBackToMainMenu)
	else
		TellMissingMap();
}

function TellMissingMap()
{
	if (MissingMap == "")
		return;
	class'UR_ContentCheck'.static.ShowMissingMap(MissingMap);
	MissingMap = "";
}

/// Client side, once the tactical map is loaded: switch the ruleset into the MP replay mode,
/// which visualizes whatever frames the history receives. Returns true when done.
function bool StartClientReplay()
{
	local XComTacticalGRI TacticalGRI;
	local XComMPReplayMgr MPReplayMgr;
	local name RulesState;
	local array<byte> Params;

	if (`TACTICALRULES == none)
		return false;

	RulesState = `TACTICALRULES.GetStateName();
	if (RulesState == 'LoadTacticalGame' || RulesState == '')
		return false; // still loading

	TacticalGRI = XComTacticalGRI(class'WorldInfo'.static.GetWorldInfo().GRI);
	MPReplayMgr = TacticalGRI != none ? XComMPReplayMgr(TacticalGRI.ReplayMgr) : none;
	class'UR_Log'.static.Add("Client replay: ruleset=" $ `TACTICALRULES.Class.Name @ "state=" $ RulesState
		@ "replayMgr=" $ (TacticalGRI != none ? string(TacticalGRI.ReplayMgr.Class.Name) : "none"));

	if (MPReplayMgr == none)
	{
		// Not synchronized at all: say it loudly instead of letting the player play a solo copy.
		Say("ERROR: no MP replay manager (ruleset " $ `TACTICALRULES.Class.Name $ ", game class '" $ ClientGameClass $ "'): NOT synchronized with the host");
		return true;
	}
	if (bMissionEnded)
	{
		// the host left the mission while we were loading it
		ReturnToMenuAfterMissionEnd();
		return true;
	}
	MPReplayMgr.ResumeReplay();
	class'UR_Log'.static.Add("Client replay: started (history frames=" $ `XCOMHISTORY.GetNumGameStates() $ ", the host's " $ ReceivedBaseStates $ ")");
	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest() != none)
		class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest().Check(`XCOMHISTORY.GetNumGameStates() == ReceivedBaseStates,
			"client: the mission's load added nothing of ours to the host's history (" $ `XCOMHISTORY.GetNumGameStates() $ " frames, " $ ReceivedBaseStates $ " received, "
			$ (UR_ClientRuleset(`TACTICALRULES) != none ? UR_ClientRuleset(`TACTICALRULES).NumLoadBlocked : 0) $ " refused)");
	Params.Length = 0;
	class'UR_Players'.static.SendToHost(CMD_CLIENT_READY, Params);
	class'UR_Log'.static.Add("Client replay: told the host we are ready");

	// Prototype level 1: our client ruleset gives the controls back and intercepts the actions.
	if (UR_ClientRuleset(`TACTICALRULES) != none)
	{
		UR_ClientRuleset(`TACTICALRULES).SetInteractive(true);
		Say("Synchronized with the host, your actions are sent to the host");
		ShowHostHelpBoxes();
	}
	else
	{
		Say("WARNING: ruleset " $ `TACTICALRULES.Class.Name $ " is not UR_ClientRuleset (class override missing?), spectator only");
	}
	return true;
}

function SetClientGameClass(string GameClass)
{
	GameClass = StripQuotes(GameClass);
	if (GameClass != "")
		ClientGameClass = GameClass;
	class'UR_Log'.static.Add("Client game class: '" $ ClientGameClass $ "'");
}

/// Client side: frames streamed by the host (step 2b). The MP ruleset acknowledges them by itself.
function OnReceivePartialHistory(XComGameStateHistory InHistory, X2EventManager EventManager)
{
	class'UR_Log'.static.Add("Received partial history: now " $ `XCOMHISTORY.GetNumGameStates() $ " frames");
	if (UR_ClientRuleset(`TACTICALRULES) != none)
		UR_ClientRuleset(`TACTICALRULES).OnHostFrames(ReceivedBaseStates);
	KeepReceivedBase();
	NumGapRejoins = 0;
	class'UR_HistoryReceiver'.static.OnHistoryArrived(false);
	if (ExpectedHistoryStates > 0)
	{
		CheckHistoryDelta();
		return;
	}
	// (automated test client only) the host's new unit states bring back the DLC body parts (measured after Gatecrasher:
	// crash while the Avenger filled its rooms with the crew, the partial history came 2 s earlier; crash as the co-op
	// poster took the soldiers of a won Gatecrasher), see UR_DlcParts.
	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest() != none)
		class'UR_Log'.static.Add("Partial history: test client, " $ class'UR_DlcParts'.static.StripFromHistory(`XCOMHISTORY) $ " DLC body part(s) replaced in the new frames");
	if (bIsStrategyClient)
	{
		++NumStrategyPartials;
		class'UR_StrategyClientListener'.static.RefreshArmoryScreens(); // level 3, step 4: our change came back
	}
}

/// Host: a game state sent by a client on the Avenger (level 3, step 4: UR_StrategyChanges).
function OnReceiveGameState(XComGameState GameState)
{
	class'UR_StrategyChanges'.static.OnHostReceived(GameState);
}

/// Both sides.
/// Host, in a shared mission: the mission goes on, the host controls the whole squad until the client is
/// back (UR_HostSync shares the mission again when a client connects).
/// Client, in a shared mission: stop intercepting, go back to the main menu and join the host again
/// (UR_ClientRuleset.ReturnToMainMenu, then UR_ShellListener / OnBackToMainMenu).
/// #108, host: the game accepted a connection (a join request reached us).
function OnConnectionAccepted(int ConnectionIdx)
{
	KeepConnectionEventManagers();
	if (bHostingServer)
		GetConnectionDiag().OnAccepted(ConnectionIdx);
}

function OnConnectionClosed(int ConnectionIdx)
{
	class'UR_Log'.static.Add("Connection closed (index " $ ConnectionIdx $ "), role now=" $ GetRole() $ ", connections=" $ GetNetMgr().Connections.Length);
	KeepConnectionEventManagers(ConnectionIdx);
	if (bHostingServer)
		GetConnectionDiag().OnClosed();
	if (GetRole() == "host")
		class'UR_Players'.static.StartRollCall(); // which player left? (UR_Players.UpdatePresence)
	else if (bJoining && LocalSlot < 0 && IsOutOfMission() && !bOwnLeave && class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - LastJoinTime > 0.2)
		bJoinAttemptClosed = true; // a join attempt failed: PollJoin tries again (not our own Leave just before a Join)
	else if (GetRole() != "host" && LocalSlot > 0 && IsOutOfMission() && !bOwnLeave && !bIsSharedMissionClient)
		bLostHost = true; // welcomed, the connection to the host closed on the main menu: PollJoin reconnects
	if (bIsStrategyClient && !bOwnLeave && !bRejoinPending && UR_StrategyClientRuleset(`XCOMGAME.GameRuleset) != none
		&& bClientMissionComing && !bHostClosedSession && GetLaunchedPlotMapName() != "" && KnowsPlot(GetLaunchedPlotMapName()) && !class'UR_Settings'.default.bNoMapPreload)
	{
		// The host left the Avenger for the mission it launched (it creates it: SuspendServer): open that mission's map now,
		// its battle waits for the host's history (2.0 #7, UR_MPTacticalGRI).
		bRejoinPending = true;
		HostPlace = -1;
		class'UR_Log'.static.Add("Connection to the host lost on the Avenger after the launch: opening the mission's map in advance");
		UR_StrategyClientRuleset(`XCOMGAME.GameRuleset).SetTimer(0.5, false, 'PreloadMission');
	}
	else if (bIsStrategyClient && !bOwnLeave && !bRejoinPending && UR_StrategyClientRuleset(`XCOMGAME.GameRuleset) != none)
	{
		// The host left the Avenger (it creates a mission: SuspendServer) or stopped: back to the main menu, join again
		// (hidden by UR_UITransfer).
		bRejoinPending = true;
		TransferKind = bHostClosedSession ? 0 : 1;
		HostPlace = -1;
		Say(bHostClosedSession ? "The host ended the session: back to the main menu"
			: "Connection to the host lost on the Avenger: back to the main menu to join again");
		UR_StrategyClientRuleset(`XCOMGAME.GameRuleset).SetTimer(1.0, false, 'ReturnToMainMenu');
	}
	if (UR_ClientRuleset(`TACTICALRULES) != none && bIsSharedMissionClient && !bRejoinPending)
	{
		if (UR_ClientRuleset(`TACTICALRULES).bInteractive)
			UR_ClientRuleset(`TACTICALRULES).SetInteractive(false);
		bRejoinPending = true;
		HostPlace = -1;
		if (!bHostClosedSession && CanPreloadAvenger() && (bMissionEnded || UR_ClientRuleset(`TACTICALRULES).bMissionEndSeen))
		{
			// the mission is over and came from the host's Avenger: the host goes back there (2.0 #8)
			class'UR_Log'.static.Add("Connection to the host lost after the mission: opening its Avenger in advance");
			UR_ClientRuleset(`TACTICALRULES).SetTimer(1.0, false, 'PreloadAvenger');
			return;
		}
		TransferKind = bHostClosedSession ? 0 : 2;
		Say(bHostClosedSession ? "The host ended the session: back to the main menu" : "Connection to the host lost: back to the main menu to join again");
		UR_ClientRuleset(`TACTICALRULES).SetTimer(3.0, false, 'ReturnToMainMenu');
	}
	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest() != none)
		class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest().OnConnectionClosed();
}

/// Client, in the shared mission, still connected: the host's frames stopped arriving (UR_Latency.CheckStall, #116).
/// Same way back as a lost connection (OnConnectionClosed): the main menu, then the host shares the mission again
/// with the full history (we come back as STATE_RETURNING once our connection closed).
function RejoinStalled()
{
	if (UR_ClientRuleset(`TACTICALRULES) == none || bRejoinPending)
		return;
	++NumStallRejoins;
	LogStatus();
	if (UR_ClientRuleset(`TACTICALRULES).bInteractive)
		UR_ClientRuleset(`TACTICALRULES).SetInteractive(false);
	bRejoinPending = true;
	HostPlace = -1;
	TransferKind = 2;
	Say("Out of sync with the host: back to the main menu to join again");
	UR_ClientRuleset(`TACTICALRULES).SetTimer(3.0, false, 'ReturnToMainMenu');
}

/// Client: changes of the host's history are lost for good (UR_HistoryReceiver, UR_Latency.CheckStall): join it again, it
/// sends its whole history. MAX_GAP_REJOINS times without a change received in between: no endless loop of whole histories.
function RejoinAfterGap()
{
	if (bRejoinPending)
		return;
	if (NumGapRejoins >= MAX_GAP_REJOINS)
	{
		Say("Out of sync with the host, joining again did not help: quit and join again");
		return;
	}
	if (UR_ClientRuleset(`TACTICALRULES) != none)
	{
		++NumGapRejoins;
		RejoinStalled();
		return;
	}
	if (!bIsStrategyClient || bOwnLeave || UR_StrategyClientRuleset(`XCOMGAME.GameRuleset) == none)
		return; // (on the main menu: its own delays, RejoinLostHistory, CheckHistoryDelta)
	++NumGapRejoins;
	bRejoinPending = true;
	TransferKind = 1;
	HostPlace = -1;
	Say("Out of sync with the host on its Avenger: back to the main menu to join again");
	UR_StrategyClientRuleset(`XCOMGAME.GameRuleset).SetTimer(1.0, false, 'ReturnToMainMenu');
}

/// Client on the main menu, waiting for the mission's history (UR_HistoryReceiver.Tick): its transfer stopped. One
/// lost piece and the game drops every next one, the transfer never ends (playtest 3.3): join the host again, it shares
/// the mission again with a new connection.
function RejoinLostHistory()
{
	if (GetRole() == "host" || bIsSharedMissionClient || !bLoadMissionRequested || bHistoryReceived)
		return;
	++NumLostHistoryRejoins;
	LogStatus();
	Say("The mission did not arrive: joining the host again");
	bLoadMissionRequested = false;
	LocalSlot = -1;
	Leave();
	JoinHostAgain();
}

/// Client: UR_MissionEnd, the host left the shared mission (main menu, another mission): back to the main menu,
/// still in the session (OnBackToMainMenu).
function OnMissionEnd()
{
	bLoadMissionRequested = false;
	bHistoryReceived = false;
	if (!bIsSharedMissionClient)
		return; // on the main menu already
	bMissionEnded = true;
	TransferKind = 2; // back with the host (its Avenger; its main menu after a skirmish: UR_ShellListener then shows the menu)
	HostPlace = -1;
	if (`TACTICALRULES != none)
		ReturnToMenuAfterMissionEnd();
	// else: the map is loading, StartClientReplay goes back once it is there
}

function ReturnToMenuAfterMissionEnd()
{
	if (UR_ClientRuleset(`TACTICALRULES) == none)
		return;
	if (UR_ClientRuleset(`TACTICALRULES).bInteractive)
		UR_ClientRuleset(`TACTICALRULES).SetInteractive(false);
	if (CanPreloadAvenger())
	{
		class'UR_Log'.static.Add("The host left the mission: opening its Avenger in advance");
		bRejoinPending = true;
		UR_ClientRuleset(`TACTICALRULES).SetTimer(1.0, false, 'PreloadAvenger');
		return;
	}
	Say("The host left the mission: back to the main menu (you stay in the co-op session)");
	UR_ClientRuleset(`TACTICALRULES).SetTimer(2.0, false, 'ReturnToMainMenu');
}

/// Client, on the main menu (UR_ShellListener): if we come back from a shared mission, forget it. The host
/// ended the mission: stay in the session and tell the host we are back (UR_InMenu). The connection was lost:
/// join the host again. Else the player left the mission: leave the session.
function OnBackToMainMenu()
{
	local array<byte> Params;

	MissionEndPlace = -1;
	TellMissingMap();
	if (bIsStrategyClient)
	{
		// Back from the host's Avenger: join the session again (the host will send the mission, or the Avenger again).
		class'UR_Log'.static.Add("Back to the main menu from the host's Avenger (" $ NumStrategyBlocked $ " change(s) blocked, " $ NumStrategyPartials $ " partial histories received)");
		bIsStrategyClient = false;
		bRejoinPending = false;
		bCameFromAvenger = true; // (the next mission, if any, comes from the Avenger)
		LocalSlot = -1;
		Leave();
		JoinHostAgain();
		return;
	}
	if (!bIsSharedMissionClient)
		return;
	class'UR_Log'.static.Add("Back to the main menu from a shared mission (mission ended=" $ bMissionEnded $ ", rejoin=" $ bRejoinPending $ ")");
	bIsSharedMissionClient = false;
	bLoadMissionRequested = false;
	bHistoryReceived = false;
	EndTurnReadySlots.Length = 0;
	PendingClientHackUnitID = 0;
	OwnedUnitIDs.Length = 0;
	OwnedUnitOwners.Length = 0;
	if (bMissionEnded && !GetNetMgr().HasClientConnection())
		bRejoinPending = true; // the host ended the mission and its server went down with it: join it again
	if (bMissionEnded && !bRejoinPending && GetNetMgr().HasClientConnection() && LocalSlot > 0)
	{
		bMissionEnded = false;
		Params.Length = 0;
		class'UR_Players'.static.SendToHost(class'UR_Players'.const.CMD_IN_MENU, Params);
		Say("Back on the main menu, still in the host's co-op session");
		return;
	}
	bMissionEnded = false;
	LocalSlot = -1;
	Leave();
	if (bRejoinPending)
	{
		bRejoinPending = false;
		JoinHostAgain();
	}
	else
	{
		bJoining = false;
	}
}

/// Client, back on the main menu from the host's Avenger or mission: join the host again, unless it ended the session
/// (it quit the game: UR_Closed): then out of it, the main menu says why (UR_ShellListener).
function JoinHostAgain()
{
	if (bHostClosedSession)
	{
		class'UR_Log'.static.Add("The host ended the session: not joining it again");
		bHostClosedSession = false;
		bJoining = false;
		bRejoinPending = false;
		bCameFromAvenger = false;
		LocalSlot = 0;
		PlayerStates.Length = 0;
		TransferKind = 0;
		LastSessionMessage = "closed";
		return;
	}
	if (JoinAddress != "")
		StartJoin(JoinAddress $ (JoinPort > 0 ? ":" $ JoinPort : ""));
	else
		StartJoin(class'UR_Settings'.static.GetLastJoinAddress());
	bReconnecting = true; // (the long delay: a movie of 98 s holding the host outlasted JOIN_TIMEOUT, the client stayed out, measured)
}

/// Host side: the live sync actor of the current tactical world (spawned on demand).
static function UR_HostSync GetOrSpawnHostSync()
{
	local UR_HostSync Sync;

	Sync = FindHostSync();
	if (Sync == none)
	{
		Sync = class'WorldInfo'.static.GetWorldInfo().Spawn(class'UR_HostSync');
		class'UR_Log'.static.Add("HostSync spawned");
	}
	return Sync;
}

static function UR_HostSync FindHostSync()
{
	local UR_HostSync Sync;

	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'UR_HostSync', Sync)
	{
		return Sync;
	}
	return none;
}

function SendEmptyCommand(string Command)
{
	local array<byte> Params;

	Params.Length = 0;
	GetNetMgr().SendRemoteCommand(Command, Params);
}

function SetForwardActions(bool bEnable)
{
	bForwardActions = bEnable;
	Say("Forward client actions to the host: " $ bForwardActions);
}

static function string GetPlotMapName()
{
	local XComGameState_BattleData BattleData;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	return BattleData != none ? BattleData.MapData.PlotMapName : "";
}

//---------------------------------------------------------------------------------------
// Step 2c - the client asks the host to move a soldier
//---------------------------------------------------------------------------------------

/// Both sides: list the living XCOM soldiers, numbered (the number is used by URMove).
function ListUnits()
{
	local array<XComGameState_Unit> Units;
	local XComGameState_Unit Unit;
	local int Idx;

	GetXComUnits(Units);
	Say("XCOM units (" $ Units.Length $ "), use: URMove <number> <dx> <dy>");
	// Diagnosis of who controls what (the host's selection filter is UR_TacticalController.Visualizer_SelectUnit)
	Say("  role=" $ GetRole() $ ", local player=" $ LocalSlot $ ", co-op host=" $ class'UR_Session'.static.IsCoopHostActive()
		$ ", co-op client=" $ class'UR_Session'.static.IsCoopClientActive()
		$ ", controller=" $ class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().Class.Name
		$ ", players " $ class'UR_Players'.static.DescribeStates());
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		Unit = Units[Idx];
		Say("  " $ (Idx + 1) $ ". " $ Unit.GetFullName() @ "[id " $ Unit.ObjectID $ ", "
			$ class'UR_Ownership'.static.OwnerName(class'UR_Ownership'.static.GetOwner(Unit.ObjectID)) $ "]"
			@ "tile (" $ Unit.TileLocation.X $ "," $ Unit.TileLocation.Y $ "," $ Unit.TileLocation.Z $ ")"
			@ "AP=" $ Unit.NumAllActionPoints()
			@ (class'UR_Ownership'.static.IsLocallyControlled(Unit.ObjectID) ? "controlled here" : "not controlled here"));
	}
}

/// Client side: ask the host to move unit number UnitNumber by (DX, DY) tiles.
function RequestMove(int UnitNumber, int DX, int DY)
{
	local array<XComGameState_Unit> Units;
	local array<byte> Params;

	GetXComUnits(Units);
	if (UnitNumber < 1 || UnitNumber > Units.Length)
	{
		Say("Move: no unit number " $ UnitNumber $ " (see URUnits)");
		return;
	}
	if (DX == 0 && DY == 0)
	{
		Say("Move: give a tile offset, e.g. URMove 1 3 0");
		return;
	}

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Units[UnitNumber - 1].ObjectID, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(DX, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(DY, Params);
	class'UR_Players'.static.SendToHost(CMD_MOVE_REQUEST, Params);
	Say("Move: asked the host to move " $ Units[UnitNumber - 1].GetFullName() @ "by (" $ DX $ "," $ DY $ ")");
}

/// Host side: validate and execute a move request. Returns a message for the client.
function string ExecuteMoveRequest(int UnitObjectID, int DX, int DY)
{
	local XComGameStateHistory History;
	local XComGameState_Unit Unit;
	local XComGameState_Ability AbilityState;
	local XComWorldData World;
	local XGUnit UnitVisualizer;
	local GameRulesCache_Unit UnitCache;
	local AvailableAction Action, MoveAction;
	local TTile TargetTile, FloorTile;
	local vector TargetPosition;
	local array<TTile> PathTiles;
	local bool bFoundMove;

	if (`TACTICALRULES == none)
		return "refused: the host is not in a tactical mission";

	History = `XCOMHISTORY;
	Unit = XComGameState_Unit(History.GetGameStateForObjectID(UnitObjectID));
	if (Unit == none || Unit.GetTeam() != eTeam_XCom || !Unit.IsAlive() || Unit.GetMyTemplate().bIsCosmetic)
		return "refused: unit " $ UnitObjectID $ " is not a living XCOM soldier";

	// Target: current tile + offset, snapped to the floor.
	World = class'XComWorldData'.static.GetWorldData();
	TargetTile = Unit.TileLocation;
	TargetTile.X += DX;
	TargetTile.Y += DY;
	TargetPosition = World.GetPositionFromTileCoordinates(TargetTile);
	if (!World.GetFloorTileForPosition(TargetPosition, FloorTile))
		return "refused: no floor at (" $ TargetTile.X $ "," $ TargetTile.Y $ ")";

	// The ability must currently be usable (right turn, action points left...).
	`TACTICALRULES.GetGameRulesCache_Unit(Unit.GetReference(), UnitCache);
	foreach UnitCache.AvailableActions(Action)
	{
		AbilityState = XComGameState_Ability(History.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
		if (AbilityState != none && AbilityState.GetMyTemplateName() == 'StandardMove')
		{
			MoveAction = Action;
			bFoundMove = true;
			break;
		}
	}
	if (!bFoundMove)
		return "refused: " $ Unit.GetFullName() $ " has no move ability";
	if (MoveAction.AvailableCode != 'AA_Success')
		return "refused: " $ Unit.GetFullName() $ " cannot move now (" $ MoveAction.AvailableCode $ ")";

	// Path within the unit's movement range, like the UI does.
	UnitVisualizer = XGUnit(Unit.GetVisualizer());
	if (UnitVisualizer == none || UnitVisualizer.m_kReachableTilesCache == none
		|| !UnitVisualizer.m_kReachableTilesCache.BuildPathToTile(FloorTile, PathTiles) || PathTiles.Length < 2)
		return "refused: tile (" $ FloorTile.X $ "," $ FloorTile.Y $ "," $ FloorTile.Z $ ") is out of reach";

	if (!class'XComGameStateContext_Ability'.static.ActivateAbility(MoveAction, , , , PathTiles))
		return "failed: the ruleset rejected the move";

	return "OK: " $ Unit.GetFullName() $ " moves to (" $ FloorTile.X $ "," $ FloorTile.Y $ "," $ FloorTile.Z $ "), " $ PathTiles.Length $ " tiles";
}

/// Living XCOM soldiers, sorted by ObjectID so that both sides number them the same way.
static function GetXComUnits(out array<XComGameState_Unit> Units)
{
	local XComGameState_Unit Unit;
	local int Idx;

	Units.Length = 0;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() != eTeam_XCom || !Unit.IsAlive() || Unit.GetMyTemplate().bIsCosmetic)
			continue;
		for (Idx = 0; Idx < Units.Length && Units[Idx].ObjectID < Unit.ObjectID; ++Idx) {}
		Units.InsertItem(Idx, Unit);
	}
}

/// Write to the log and to the in-game console (the big one, opened with the console key).
/// PlayerController.ClientMessage is not displayed by XCOM, so we write to the console directly.
static function Say(string Text)
{
	local PlayerController PC;
	local LocalPlayer LP;

	class'UR_Log'.static.Add(Text);
	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	LP = PC != none ? LocalPlayer(PC.Player) : none;
	if (LP != none && LP.ViewportClient != none && LP.ViewportClient.ViewportConsole != none)
		LP.ViewportClient.ViewportConsole.OutputTextLine("[UR] " $ Text);
}

//---------------------------------------------------------------------------------------
// Messages
//---------------------------------------------------------------------------------------

function SendMessage(string Message)
{
	local array<byte> Params;

	Message = StripQuotes(Message);
	StartListening();
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(GetLocalName(), Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Message, Params);
	GetNetMgr().SendRemoteCommand(CMD_MSG, Params);
	class'UR_Log'.static.Add("Sent message: '" $ Message $ "' (connections=" $ GetNetMgr().Connections.Length $ ")");
}

function SendPing()
{
	local array<byte> Params;
	local int PingId;

	StartListening();
	PingId = NextPingId++;
	PingSentTimes[PingId] = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(PingId, Params);
	GetNetMgr().SendRemoteCommand(CMD_PING, Params);
	class'UR_Log'.static.Add("Sent ping #" $ PingId);
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local string Sender, Message, PlayerId, Reason;
	local int PingId;
	local array<byte> ReplyParams;
	local float RoundTripMs;
	local int UnitObjectID, DX, DY, SenderSlot;

	// Addressing (UR_Players): a client's command starts with its slot, a host's with the slot it is for.
	if (GetRole() == "host" && (class'UR_Players'.static.IsClientCommand(Command) || Command == class'UR_Players'.const.CMD_HELLO))
		bHeardFromClient = true; // the server works (UR_ServerProbe)
	if (class'UR_Players'.static.IsClientCommand(Command))
	{
		if (GetRole() != "host")
			return;
		SenderSlot = class'UR_Players'.static.GetInt(RawParams);
		if (SenderSlot <= 0 || SenderSlot >= PlayerStates.Length || PlayerStates[SenderSlot] == class'UR_Players'.const.STATE_EMPTY)
		{
			class'UR_Log'.static.Add("Received '" $ Command $ "' from an unknown player (slot " $ SenderSlot $ "), ignored");
			return;
		}
	}
	else if (class'UR_Players'.static.IsHostCommand(Command))
	{
		if (GetRole() == "host" || !class'UR_Players'.static.ReadIsForMe(RawParams))
			return;
	}

	if (Command == CMD_MSG)
	{
		Sender = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		Message = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		class'UR_Log'.static.Add("Received message from '" $ Sender $ "': '" $ Message $ "'");
	}
	else if (Command == CMD_PING)
	{
		PingId = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		class'UR_Log'.static.Add("Received ping #" $ PingId $ ", replying");
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(PingId, ReplyParams);
		GetNetMgr().SendRemoteCommand(CMD_PONG, ReplyParams);
	}
	else if (Command == class'UR_Players'.const.CMD_HELLO)
	{
		if (GetRole() != "host")
			return;
		PlayerId = class'UR_Players'.static.GetString(RawParams);
		Message = class'UR_Players'.static.GetString(RawParams);
		Reason = class'UR_Players'.static.GetString(RawParams); // connection token
		Sender = class'UR_Players'.static.GetString(RawParams); // build id
		class'UR_Players'.static.OnHello(PlayerId, Message, Reason, Sender, class'UR_Players'.static.GetString(RawParams));
	}
	else if (Command == class'UR_ContentCheck'.const.CMD_CONTENT_CLIENT || Command == class'UR_ContentCheck'.const.CMD_CONTENT_HOST)
	{
		class'UR_ContentCheck'.static.OnReceive(Command, RawParams);
	}
	else if (Command == class'UR_Players'.const.CMD_WELCOME)
	{
		PlayerId = class'UR_Players'.static.GetString(RawParams);
		if (PlayerId == class'UR_Settings'.static.GetPlayerId())
		{
			LocalSlot = class'UR_Players'.static.GetInt(RawParams);
			GetConnectionDiag().EndAttempt("welcomed");
			Say("Welcomed by the host: you are player " $ (LocalSlot + 1));
			class'UR_ContentCheck'.static.ClientCheck("");
			SendHistoryBase((bAvengerPreload || PreloadMapName != "") ? RestoreReceivedBase() : -1);
		}
	}
	else if (Command == class'UR_Players'.const.CMD_REFUSED)
	{
		// Only for a client not welcomed yet (a welcomed one may share the id, see REASON_DUPLICATE_ID).
		PlayerId = class'UR_Players'.static.GetString(RawParams);
		if (PlayerId == class'UR_Settings'.static.GetPlayerId() && LocalSlot < 0)
		{
			Reason = class'UR_Players'.static.GetString(RawParams);
			if (Reason == class'UR_Players'.const.REASON_DUPLICATE_ID)
			{
				class'UR_Log'.static.Add("Players: id " $ PlayerId $ " already in use, new id " $ class'UR_Settings'.static.NewPlayerId());
				class'UR_Players'.static.SendHello();
			}
			else
			{
				JoinRefusal = Reason;
				GetConnectionDiag().EndAttempt("refused (" $ Reason $ ")");
				class'UR_ContentCheck'.static.ClientCheck(Reason);
				Say("Refused by the host: " $ JoinRefusal);
				bJoining = false;
				Leave();
			}
		}
	}
	else if (Command == class'UR_Players'.const.CMD_ROSTER)
	{
		class'UR_Players'.static.ReceiveRoster(RawParams);
	}
	else if (Command == class'UR_Players'.const.CMD_ROLL_CALL)
	{
		if (LocalSlot > 0)
		{
			ReplyParams.Length = 0;
			class'UR_Players'.static.SendToHost(class'UR_Players'.const.CMD_PRESENT, ReplyParams);
		}
	}
	else if (Command == class'UR_Players'.const.CMD_PRESENT)
	{
		class'UR_Players'.static.OnPresent(SenderSlot);
	}
	else if (Command == class'UR_Latency'.const.CMD_LATENCY)
	{
		class'UR_Latency'.static.OnMeasure(RawParams);
	}
	else if (Command == class'UR_Latency'.const.CMD_LATENCY_ANSWER)
	{
		class'UR_Latency'.static.OnAnswer(SenderSlot, RawParams);
	}
	else if (Command == class'UR_Latency'.const.CMD_HOST_HELD)
	{
		class'UR_Latency'.static.OnHostHeld(RawParams);
	}
	else if (Command == class'UR_Latency'.const.CMD_CLIENT_HELD)
	{
		class'UR_Latency'.static.OnClientHeld(SenderSlot, RawParams);
	}
	else if (Command == class'UR_Pings'.const.CMD_PING_REQUEST)
	{
		class'UR_Pings'.static.OnRequest(SenderSlot, RawParams);
	}
	else if (Command == class'UR_Pings'.const.CMD_PING_SHOW)
	{
		class'UR_Pings'.static.OnShow(RawParams);
	}
	else if (Command == class'UR_Chat'.const.CMD_CHAT_SEND)
	{
		class'UR_Chat'.static.OnSend(SenderSlot, RawParams);
	}
	else if (Command == class'UR_Chat'.const.CMD_CHAT_SHOW)
	{
		class'UR_Chat'.static.OnShow(RawParams);
	}
	else if (Command == class'UR_TestAbilities'.const.CMD_ORDER || Command == class'UR_TestAbilities'.const.CMD_ANSWER)
	{
		// (dev) the automated test's own, ignored in a player's game
		if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest() != none)
			class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest().OnAbilitiesCommand(Command, RawParams);
	}
	else if (Command == class'UR_DebriefStats'.const.CMD_DEBRIEF_HERE)
	{
		class'UR_DebriefStats'.static.OnHere(SenderSlot);
	}
	else if (Command == class'UR_DebriefStats'.const.CMD_DEBRIEF_SOLDIER)
	{
		class'UR_DebriefStats'.static.OnSoldier(RawParams);
	}
	else if (Command == class'UR_CoopPoster'.const.CMD_POSTER)
	{
		class'UR_CoopPoster'.static.OnPoster(RawParams);
	}
	else if (Command == class'UR_CoopPoster'.const.CMD_POSTER_DONE)
	{
		class'UR_CoopPoster'.static.OnDone(SenderSlot);
	}
	else if (Command == class'UR_CampaignRecords'.const.CMD_DEBRIEF_RECORD)
	{
		class'UR_CampaignRecords'.static.OnFlag(RawParams);
	}
	else if (Command == class'UR_DebriefStats'.const.CMD_DEBRIEF_END)
	{
		class'UR_DebriefStats'.static.OnEnd(RawParams);
	}
	else if (Command == CMD_HISTORY_BASE)
	{
		OnClientHistoryBase(SenderSlot, class'UR_Players'.static.GetInt(RawParams));
	}
	else if (Command == class'UR_Players'.const.CMD_SUMMARY_SHOWN)
	{
		class'UR_Log'.static.Add("Received: the host's mission summary is shown");
		if (UR_ClientRuleset(`TACTICALRULES) != none)
			UR_ClientRuleset(`TACTICALRULES).bHostSummaryShown = true;
	}
	else if (Command == class'UR_Players'.const.CMD_MISSION_END)
	{
		MissionEndPlace = RawParams.Length > 0 ? class'UR_Players'.static.GetInt(RawParams) : -1;
		class'UR_Log'.static.Add("Received mission end from the host (its place now: " $ MissionEndPlace $ ")");
		OnMissionEnd();
	}
	else if (Command == CMD_SAVE_MAP)
	{
		OnHostSaveMap(class'UR_Players'.static.GetString(RawParams));
	}
	else if (Command == class'UR_Players'.const.CMD_SESSION_CLOSED)
	{
		class'UR_Log'.static.Add("The host ended the session");
		bHostClosedSession = true;
		if (bIsStrategyClient || bIsSharedMissionClient)
			OnConnectionClosed(-1); // (it quits the game: not waiting for its connection to drop)
	}
	else if (Command == class'UR_Players'.const.CMD_NO_MAP)
	{
		class'UR_Players'.static.OnNoMap(SenderSlot, class'UR_Players'.static.GetString(RawParams));
	}
	else if (Command == class'UR_Players'.const.CMD_IN_MENU)
	{
		class'UR_Players'.static.OnBackInMenu(SenderSlot);
	}
	else if (Command == class'UR_PlayerPlaces'.const.CMD_PLACES)
	{
		class'UR_PlayerPlaces'.static.OnReceivePlaces(RawParams);
	}
	else if (Command == class'UR_GeoscapeSync'.const.CMD_MOVERS)
	{
		class'UR_GeoscapeSync'.static.OnReceiveMovers(RawParams);
	}
	else if (Command == class'UR_AlertSync'.const.CMD_ALERT)
	{
		class'UR_AlertSync'.static.OnReceiveAlert(RawParams);
	}
	else if (Command == class'UR_IntroSync'.const.CMD_INTRO)
	{
		class'UR_IntroSync'.static.OnReceive(RawParams);
	}
	else if (Command == class'UR_Players'.const.CMD_HOST_PLACE)
	{
		HostPlace = class'UR_Players'.static.GetInt(RawParams);
		class'UR_Log'.static.Add("The host is " $ (HostPlace == 0 ? "on its main menu" : (HostPlace == 1 ? "in a mission" : "on its Avenger")));
		if (bAvengerPreload && HostPlace == 0)
		{
			// the Avenger opened in advance, but the host went to its main menu: there too
			class'UR_Log'.static.Add("Preload: the host is not going back to its Avenger, to the main menu");
			CancelPreload();
			bIsStrategyClient = true; // (OnBackToMainMenu joins the host again)
			class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().ConsoleCommand("disconnect");
		}
	}
	else if (Command == class'UR_Achievements'.const.CMD_ACHIEVEMENT)
	{
		class'UR_Achievements'.static.OnReceive(RawParams);
	}
	else if (Command == class'UR_NarrativeSync'.const.CMD_NARRATIVE)
	{
		class'UR_NarrativeSync'.static.OnReceive(RawParams);
	}
	else if (Command == class'UR_AlertSync'.const.CMD_HOST_SCREEN)
	{
		class'UR_AlertSync'.static.OnReceiveHostScreen(RawParams);
	}
	else if (Command == class'UR_AlertSync'.const.CMD_MISSION_WINDOW)
	{
		class'UR_AlertSync'.static.OnReceiveMissionWindow(RawParams);
	}
	else if (Command == class'UR_AlertSync'.const.CMD_ALERT_CLOSE)
	{
		class'UR_AlertSync'.static.OnReceiveClose(RawParams);
	}
	else if (Command == class'UR_SquadReady'.const.CMD_READY)
	{
		if (GetRole() == "host")
			class'UR_SquadReady'.static.OnReady(SenderSlot, RawParams);
	}
	else if (Command == class'UR_SquadReady'.const.CMD_READY_STATE)
	{
		class'UR_SquadReady'.static.OnReadyState(RawParams);
	}
	else if (Command == class'UR_StrategyChanges'.const.CMD_GIVE_SOLDIER)
	{
		if (GetRole() == "host")
			class'UR_StrategyChanges'.static.OnGiveSoldier(SenderSlot, RawParams);
	}
	else if (Command == class'UR_SoldierBonds'.const.CMD_BOND)
	{
		if (GetRole() == "host")
			class'UR_SoldierBonds'.static.OnReceiveConfirm(SenderSlot, RawParams);
	}
	else if (Command == class'UR_SoldierBonds'.const.CMD_BOND_NO)
	{
		if (GetRole() == "host")
			class'UR_SoldierBonds'.static.OnReceiveNo(SenderSlot, RawParams);
	}
	else if (Command == class'UR_SoldierBonds'.const.CMD_BOND_NOTICE)
	{
		class'UR_SoldierBonds'.static.OnReceiveNotice(RawParams);
	}
	else if (Command == class'UR_StrategyChanges'.const.CMD_CLASS_MOVIE)
	{
		if (GetRole() == "host")
			class'UR_StrategyChanges'.static.OnClassMovieSeen(SenderSlot, RawParams);
	}
	else if (Command == class'UR_StrategyChanges'.const.CMD_DISMISS)
	{
		if (GetRole() == "host")
			class'UR_StrategyChanges'.static.OnDismiss(SenderSlot, RawParams);
	}
	else if (Command == class'UR_StrategyChanges'.const.CMD_SQUAD_SLOT)
	{
		if (GetRole() == "host")
			class'UR_StrategyChanges'.static.OnSquadSlot(SenderSlot, RawParams);
	}
	else if (Command == class'UR_Intents'.const.CMD_INTENT)
	{
		if (GetRole() == "host")
			class'UR_Intents'.static.OnIntent(SenderSlot, RawParams);
	}
	else if (Command == class'UR_CovertActions'.const.CMD_COVERT_VIEW)
	{
		if (GetRole() == "host")
			class'UR_CovertActions'.static.OnView(SenderSlot, RawParams);
	}
	else if (Command == class'UR_Intents'.const.CMD_INTENT_RESULT)
	{
		class'UR_Intents'.static.ReceiveResult(RawParams);
	}
	else if (Command == class'UR_Intents'.const.CMD_INTENT_NOTICE)
	{
		class'UR_Intents'.static.ReceiveNotice(RawParams);
	}
	else if (Command == class'UR_Intents'.const.CMD_INTENT_RIGHTS)
	{
		class'UR_Intents'.static.ReceiveRights(RawParams);
	}
	else if (Command == class'UR_Tweaks'.const.CMD_TWEAKS)
	{
		class'UR_Tweaks'.static.ReceiveTweaks(RawParams);
	}
	else if (Command == class'UR_HistorySender'.const.CMD_XFER_ACK)
	{
		// (2.0, issue #6) a client's count of the history pieces received: no log, it comes every frame of a transfer
		if (GetRole() == "host" && FindHistorySender() != none)
			FindHistorySender().OnAckParams(SenderSlot, RawParams);
	}
	else if (Command == class'UR_HistorySender'.const.CMD_PIECES_ASK)
	{
		if (GetRole() == "host")
			GetOrSpawnHistorySender().OnPiecesAsked(SenderSlot, RawParams);
	}
	else if (Command == class'UR_HistorySender'.const.CMD_PIECE)
	{
		class'UR_HistoryReceiver'.static.Ensure().OnPiece(RawParams);
	}
	else if (Command == class'UR_HistorySender'.const.CMD_XFER_START)
	{
		class'UR_HistoryReceiver'.static.OnTransferStart(RawParams);
	}
	else if (Command == class'UR_ClientLogs'.const.CMD_LOG_REQUEST)
	{
		class'UR_ClientLogs'.static.OnRequest(class'UR_Players'.static.GetInt(RawParams));
	}
	else if (Command == class'UR_ClientLogs'.const.CMD_LOG_PART)
	{
		PingId = class'UR_Players'.static.GetInt(RawParams); // (request id)
		DX = class'UR_Players'.static.GetInt(RawParams); // (part)
		DY = class'UR_Players'.static.GetInt(RawParams); // (parts)
		Message = class'UR_Players'.static.GetString(RawParams);
		if (!class'UR_ClientLogs'.static.OnPartForRelay(SenderSlot, PingId, DX, DY, Message) && ReportClientLogs != none)
			ReportClientLogs.OnPart(SenderSlot, PingId, DX, DY, Message);
	}
	else if (Command == class'UR_ClientLogs'.const.CMD_LOG_ASK)
	{
		class'UR_ClientLogs'.static.OnAsk(SenderSlot, class'UR_Players'.static.GetInt(RawParams));
	}
	else if (Command == class'UR_ClientLogs'.const.CMD_LOG_RELAY)
	{
		UnitObjectID = class'UR_Players'.static.GetInt(RawParams); // (source slot)
		PingId = class'UR_Players'.static.GetInt(RawParams);
		DX = class'UR_Players'.static.GetInt(RawParams);
		DY = class'UR_Players'.static.GetInt(RawParams);
		if (ReportClientLogs != none)
			ReportClientLogs.OnPart(UnitObjectID, PingId, DX, DY, class'UR_Players'.static.GetString(RawParams));
	}
	else if (Command == CMD_AVENGER_OPEN)
	{
		if (GetRole() == "host")
			OnAvengerOpen(SenderSlot);
	}
	else if (Command == class'UR_PlayerPlaces'.const.CMD_PLACE)
	{
		if (GetRole() == "host")
			class'UR_PlayerPlaces'.static.OnClientPlace(SenderSlot, RawParams);
	}
	else if (Command == class'UR_GeoscapeSync'.const.CMD_ON_GEOSCAPE)
	{
		if (GetRole() == "host")
			class'UR_GeoscapeSync'.static.OnClientGeoscape(SenderSlot, RawParams);
	}
	else if (Command == class'UR_PostMission'.const.CMD_GEOSCAPE_TIME)
	{
		class'UR_PostMission'.static.OnReceiveTime(RawParams);
	}
	else if (Command == class'UR_PostMission'.const.CMD_POST_MISSION)
	{
		class'UR_PostMission'.static.OnReceive(RawParams);
	}
	else if (Command == CMD_LOAD_STRATEGY)
	{
		class'UR_Log'.static.Add("Received load strategy request");
		bLoadStrategyRequested = true;
		OnLoadRequest(class'UR_Players'.static.GetInt(RawParams));
		TryLoadStrategy();
	}
	else if (Command == CMD_LOAD_MISSION)
	{
		class'UR_Log'.static.Add("Received load mission request");
		bLoadMissionRequested = true;
		OnLoadRequest(class'UR_Players'.static.GetInt(RawParams));
		HelpBoxesFromFrame = RawParams.Length >= 4 ? class'UR_Players'.static.GetInt(RawParams) : 0;
		TryLoadSharedMission();
	}
	else if (Command == CMD_MOVE_REQUEST)
	{
		UnitObjectID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		DX = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		DY = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Message = ExecuteMoveRequest(UnitObjectID, DX, DY);
		Say("Move request of " $ class'UR_Players'.static.SlotName(SenderSlot) $ " (unit " $ UnitObjectID $ ", " $ DX $ "," $ DY $ "): " $ Message);
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(Message, ReplyParams);
		class'UR_Players'.static.SendToSlot(SenderSlot, CMD_MOVE_RESULT, ReplyParams);
	}
	else if (Command == CMD_MOVE_RESULT)
	{
		Message = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		Say("Host answer to our move: " $ Message);
	}
	else if (Command == class'UR_Actions'.const.CMD_ACTION)
	{
		Message = class'UR_Actions'.static.ExecuteOnHost(SenderSlot, RawParams);
		Say("Action of " $ class'UR_Players'.static.SlotName(SenderSlot) $ ": " $ Message);
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(Message, ReplyParams);
		class'UR_Players'.static.SendToSlot(SenderSlot, class'UR_Actions'.const.CMD_ACTION_RESULT, ReplyParams);
	}
	else if (Command == class'UR_TurnSync'.const.CMD_TAKE_BACK)
	{
		Message = class'UR_TurnSync'.static.TakeBack(SenderSlot);
		Say("End turn taken back by " $ class'UR_Players'.static.SlotName(SenderSlot) $ ": " $ Message);
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(Message, ReplyParams);
		class'UR_Players'.static.SendToSlot(SenderSlot, class'UR_Actions'.const.CMD_ACTION_RESULT, ReplyParams);
	}
	else if (Command == class'UR_Actions'.const.CMD_END_TURN)
	{
		Message = class'UR_TurnSync'.static.OnClientEndTurn(SenderSlot);
		Say("End turn of " $ class'UR_Players'.static.SlotName(SenderSlot) $ ": " $ Message);
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(Message, ReplyParams);
		class'UR_Players'.static.SendToSlot(SenderSlot, class'UR_Actions'.const.CMD_ACTION_RESULT, ReplyParams);
	}
	else if (Command == class'UR_TurnSync'.const.CMD_TURN_STATUS)
	{
		class'UR_TurnSync'.static.OnStatusReceived(RawParams);
	}
	else if (Command == class'UR_Ownership'.const.CMD_OWNERSHIP)
	{
		class'UR_Ownership'.static.ReceiveTable(RawParams);
	}
	else if (Command == class'UR_StrategyChanges'.const.CMD_STRATEGY_RESULT)
	{
		class'UR_StrategyChanges'.static.ReceiveResult(RawParams);
	}
	else if (Command == class'UR_Ownership'.const.CMD_PLAN)
	{
		class'UR_Ownership'.static.ReceivePlan(RawParams);
	}
	else if (Command == class'UR_Actions'.const.CMD_HACK_CHOICE)
	{
		UnitObjectID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		DX = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams); // reward option
		Say("Hack choice of " $ class'UR_Players'.static.SlotName(SenderSlot) $ ": unit " $ UnitObjectID $ ", reward option " $ DX);
		if (UnitObjectID == PendingRemoteHackUnitID && class'UR_Ownership'.static.GetOwner(UnitObjectID) == SenderSlot
			&& !class'UR_UIHackingScreen'.static.HostApplyClientChoice(UnitObjectID, DX))
			PendingRemoteHackOption = DX; // the hacking screen is not open yet
	}
	else if (Command == class'UR_Actions'.const.CMD_HACK_CANCEL)
	{
		UnitObjectID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Say("Hack canceled by " $ class'UR_Players'.static.SlotName(SenderSlot) $ ": unit " $ UnitObjectID);
		if (class'UR_Ownership'.static.GetOwner(UnitObjectID) == SenderSlot)
			class'UR_UIHackingScreen'.static.HostApplyClientCancel(UnitObjectID);
	}
	else if (Command == class'UR_Actions'.const.CMD_ACTION_RESULT)
	{
		LastActionResult = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		++NumActionResults;
		class'UR_Actions'.static.OnActionResult(LastActionResult);
	}
	else if (Command == CMD_CLIENT_READY)
	{
		class'UR_Log'.static.Add("Received ready from " $ class'UR_Players'.static.SlotName(SenderSlot));
		if (FindHostSync() != none)
			FindHostSync().OnClientReady(SenderSlot);
	}
	else if (Command == CMD_MP_HISTORY_RECEIVED)
	{
		if (FindHostSync() != none)
			FindHostSync().OnHistoryAcknowledged();
	}
	else if (Command == CMD_PONG)
	{
		PingId = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (PingId >= 0 && PingId < PingSentTimes.Length)
		{
			RoundTripMs = (class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - PingSentTimes[PingId]) * 1000.0;
			class'UR_Log'.static.Add("Received pong #" $ PingId $ ", round trip" @ int(RoundTripMs) @ "ms");
		}
		else
		{
			class'UR_Log'.static.Add("Received pong #" $ PingId $ " (unknown ping id)");
		}
	}
	else if (Command == CMD_REQUEST_NEW_HISTORY && GetRole() == "host")
	{
		// The changes did not fit a player's base: the game has just queued the whole history, unpaced (lost pieces, 2.0 #9).
		++NumFullSends;
		class'UR_Log'.static.Add("History: a player could not apply our changes, the game sends the whole history (paced)");
		GetOrSpawnHistorySender().TakeOver(0);
		OnHistorySent(true);
		if (FindHostSync() != none)
			FindHostSync().OnFullHistorySent();
		if (`TACTICALRULES == none)
			StrategySentStates = `XCOMHISTORY.GetNumGameStates();
	}
	else
	{
		// Commands from the base game (lobby, chat...) also arrive here: log them, it is useful to learn.
		class'UR_Log'.static.Add("Received other remote command: '" $ Command $ "' (" $ RawParams.Length $ " bytes)");
	}
}

//---------------------------------------------------------------------------------------
// Helpers
//---------------------------------------------------------------------------------------

/// #146, both sides. The game gives each connection its own event manager (ConnectionInfo.EventManagerMirror), built with
/// the same lock as every other one: the first one destroyed deletes the lock, and the next garbage collections use it once
/// freed (crash, often at a map change). So none is ever destroyed. Emptied once its connection is gone (or closing:
/// ClosingIdx, still in the list then): its listeners would keep the map they come from in memory.
function KeepConnectionEventManagers(optional int ClosingIdx = INDEX_NONE)
{
	local XComGameStateNetworkManager NetMgr;
	local X2EventManager Kept;
	local int Idx;

	NetMgr = GetNetMgr();
	for (Idx = 0; Idx < NetMgr.Connections.Length; ++Idx)
	{
		Kept = NetMgr.Connections[Idx].EventManagerMirror;
		if (Kept != none && KeptEventManagers.Find(Kept) == INDEX_NONE)
		{
			KeptEventManagers.AddItem(Kept);
			class'UR_Log'.static.Add("Connection " $ Idx $ ": its event manager kept (" $ KeptEventManagers.Length $ " since the game started)");
		}
	}
	foreach KeptEventManagers(Kept)
	{
		Idx = NetMgr.Connections.Find('EventManagerMirror', Kept);
		if (Idx == INDEX_NONE || Idx == ClosingIdx)
			Kept.Clear();
	}
}

function StartListening()
{
	if (!bListening)
	{
		GetNetMgr().AddReceiveRemoteCommandDelegate(OnRemoteCommand);
		GetNetMgr().AddReceiveHistoryDelegate(OnReceiveHistory);
		GetNetMgr().AddReceivePartialHistoryDelegate(OnReceivePartialHistory);
		GetNetMgr().AddReceiveGameStateDelegate(OnReceiveGameState); // level 3, step 4: a client's change (UR_StrategyChanges)
		// Having at least one listener also disables the game's fallback, which sends everybody
		// back to the main menu when a connection closes and nobody is listening.
		GetNetMgr().AddNotifyConnectionClosedDelegate(OnConnectionClosed);
		GetNetMgr().AddNotifyAcceptedConnectionDelegate(OnConnectionAccepted); // #108
		bListening = true;
	}
}

function StopListening()
{
	if (bListening)
	{
		GetNetMgr().ClearReceiveRemoteCommandDelegate(OnRemoteCommand);
		GetNetMgr().ClearReceiveHistoryDelegate(OnReceiveHistory);
		GetNetMgr().ClearReceivePartialHistoryDelegate(OnReceivePartialHistory);
		GetNetMgr().ClearReceiveGameStateDelegate(OnReceiveGameState);
		GetNetMgr().ClearNotifyConnectionClosedDelegate(OnConnectionClosed);
		GetNetMgr().ClearNotifyAcceptedConnectionDelegate(OnConnectionAccepted);
		bListening = false;
	}
}

/// The console passes string arguments with their surrounding quotes: remove them.
static function string StripQuotes(string Value)
{
	if (Len(Value) >= 2 && Left(Value, 1) == "\"" && Right(Value, 1) == "\"")
		return Mid(Value, 1, Len(Value) - 2);
	return Value;
}

static function XComGameStateNetworkManager GetNetMgr()
{
	return class'XComGameStateNetworkManager'.static.GetGameStateNetworkManager();
}

static function string GetRole()
{
	local XComGameStateNetworkManager NetMgr;

	NetMgr = GetNetMgr();
	// Verified in game: HasServerConnection() is true on the host (we are the server),
	// HasClientConnection() is true on the client.
	if (NetMgr.HasServerConnection())
		return "host";
	if (NetMgr.HasClientConnection())
		return "client";
	return "none";
}

/// The local player's name (sent to the host in UR_Hello).
/// Our name for the other players: the one chosen in the main menu's box, else the game's (Steam's, when Steam runs);
/// "" when there is none worth showing (they then see "Player N", UR_Players.SlotLabel).
static function string GetLocalPlayerName()
{
	local PlayerController PC;

	if (class'UR_Settings'.default.DisplayName != "")
		return class'UR_Players'.static.CleanName(class'UR_Settings'.default.DisplayName);
	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	return (PC != none && PC.PlayerReplicationInfo != none) ? class'UR_Players'.static.CleanName(PC.PlayerReplicationInfo.PlayerName) : "";
}

static function string GetLocalName()
{
	local PlayerController PC;

	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	if (PC != none && PC.PlayerReplicationInfo != none)
		return PC.PlayerReplicationInfo.PlayerName $ " (" $ GetRole() $ ")";
	return "unknown (" $ GetRole() $ ")";
}

defaultproperties
{
	ClientGameClass="XComGame.XComMPTacticalGame"
	ReadyTurnIndex=-2
	LocalSlot=0
	MissionEndPlace=-1
	bForwardActions=true
}
