//---------------------------------------------------------------------------------------
//  FILE:    UR_AutoTest.uc
//  PURPOSE: (dev) Automated in-game test of a co-op session, run by tools/autotest.ps1.
//
//           Off unless a test config file exists (XComUnitedResistanceTest.ini, never shipped:
//           the script writes it before launching the games and deletes it afterwards) AND its
//           ValidUntil time is not past. The host and the client get different files thanks to
//           the Sandboxie file overlay (the client runs in a sandbox).
//
//           Host:   main menu -> HOST (co-op box) -> wait for the NumClients clients in the session -> load
//                   SaveFile -> the mission is shared by itself, the host waits for the players -> gives the
//                   soldiers with the pause menu's Co-op screen -> quit when every client is done.
//                   -HostInMission: load SaveFile, then URHost in the mission; the clients join it there.
//           Client: main menu -> JOIN (co-op box, retried) -> shared mission -> soldiers from the host -> Co-op
//                   screen (read only) -> scenario: every step goes through the same functions as the UI
//                   (cursor + PerformPath, unit selection, ability buttons, end turn button) and checks the
//                   result -> quit.
//                   Player 2 plays the full scenario (with the reconnection); players 3 and 4 a short
//                   one (move, end turn, then they wait for player 2's reconnection and check they went on).
//           Latecomer: a client started by the script once the mission is shared: it joins the session during
//                   the mission, gets it (no soldier), then quits.
//           Results are logged as "AUTOTEST PASS/FAIL/INFO ..." and a final "AUTOTEST RESULT" line.
//
//           The client's scenario (RunScenario, one value of Step each; an impossible step is skipped with INFO):
//             0, 60-63  wait for soldiers from the host; the pause menu's Co-op screen (read only here)
//             1-5       start state (own slot, our controller, a soldier of ours selected, partner flags), path preview
//                       and a move (cursor + PerformPath), another soldier selected
//             28-29     a soldier of another player can't be selected, an action sent for it is refused by the host
//             6-8       an ability without target from the bar: the input state comes back, the host answers OK
//             20-27     grenades: one 40 tiles away sent by hand (refused: out of range), one through the UI, one sent by
//                       hand on a safe tile (the host computes the area itself)
//             9-11      End turn: ready, our soldiers lose their action points, the turn ends with the host's, enemy turn
//             85-86     (in 10) End turn pressed again: taken back, our soldiers' action points back; then ready again
//             12-18     new turn: selection and preview; a shot if an enemy is in sight
//             30-31     reconnection: the connection cut, back to the main menu, joined again, the mission received again,
//                       our soldiers and flags back
//             50-57     hacking (save with a hack target): the client chooses, the host rolls, the result shows here
//             40-41     players 3 and 4: player 2 leaves and comes back, the mission goes on
//           -MindControl: HostMindControlTick (host), during the scenario.
//           -MissionEnd / -CampaignEnd: HostMissionEndTick, ClientMissionEndTick. -FromAvenger: AvengerLaunchTick (host),
//           AvengerClientTick (client: AvClientStep). tools/autotest.ps1 describes every option.
//           RecordCamera logs the camera on both sides ("AUTOTEST CAMERA", "frame" is the history index: the same on
//           both sides) to compare what the host and the client see.
//
//  NOTE:    lives across map changes (held by the DLCInfo): no Actor reference here.
//           Driven every frame by UR_AutoTestRunner (one per map, spawned by UR_AutoTestListener).
//---------------------------------------------------------------------------------------

class UR_AutoTest extends Object config(UnitedResistanceTest);

// Written by tools/autotest.ps1
var int CleanKeptID, CleanGoneID, CleanSoldiers, CleanDangling; // host: the history cleaning's checks (PrepareCleaningCheck)
var StateObjectReference CleanTutorialRef;
var string ProbeCode; // -SteamProbe: the code shown at the first hosting
var config string Role;        // "host" or "client"; empty = test mode off
var config string SaveFile;    // host: save to load, e.g. "save_UR_Test"
var config string ValidUntil;  // local time "YYYYMMDDhhmm": the test mode is ignored after it
var config string HostAddress; // client: address to join
var config int MaxSeconds;     // watchdog: quit after this many seconds whatever happens
var config int NumClients;     // host: number of clients to wait for before pressing Start co-op (default 1)
var config bool HostInMission; // host: load the save first, then host from the mission (URHost): the clients join it there
var config bool MissionEnd;    // the host leaves the first mission, then plays a second one (session kept)
var string InstantEvents;       // #132: the game's events during the instant purchase
var config bool NoBigSquad;    // with FromAvenger: Squad Size 0 and III not bought (the mission's own slots)
var int HostSlotChanges, HostSlotIndex;   // #135: the host's own slot changes on the squad screen
var StateObjectReference HostSlotUnit;
var config int SquadSlots;     // with FromAvenger: a mod's squad size, this many slots allowed on the mission (0: the game's), all of them filled
var config bool ModAbilities;  // another mod's abilities, each used by the client then by the host (UR_TestAbilities)
var config string ModClasses;  // with ModAbilities: only these soldier classes (comma-separated)
var config string ModEnemies;  // -ModEnemies, with ModAbilities: these enemies (character templates, e.g. an alien ruler) instead of the mod's
var config int EnemyTurns;     // -EnemyTurns N, with ModAbilities: no ability, N enemy turns in a row, compared after each
var config string ModSkip;     // with ModAbilities: abilities done in another run (comma-separated, as the AUTOTEST ABILITY lines name them)
var config int RandomPlay;     // -RandomPlay N, with ModAbilities: N actions drawn at random instead of the mod's (UR_TestRandom)
var config int RandomSeed;     // with RandomPlay: the draws' seed
var UR_TestAbilities Abilities;
var bool bAbilitiesPrepared;
var config bool FormedSquad;   // with FromAvenger: a squad formed by a mod, sent to the mission's spot, launched from there days later (HostFormedTick)
var config bool TwoSquads;     // with FormedSquad: a second squad sent to another mission while the first one is away
var config bool LeaveAtReady;  // with FormedSquad: the player leaves instead of its READY at the launch, days later
var int FirstMissionID, NumSecondTries; // TwoSquads, host: the first squad's mission
var array<int> FirstSoldiers;
var bool bSecondReady, bClientSquadGone;
var float ClientSecondSquadTime;
const INFILTRATION_SAVE = "UR_Test_Infiltration"; // written by HostFormedTick (the file: "save_" and this name)
const ABSENT_PLAYER_ID = "0123456789ABCDEF";
var array<int> FormedSoldiers, OtherSoldiers; // FormedSquad, host: the squad, the one picked on the open screen
var int AbsentUnit;
var string OwnersBefore;
var UIScreen EditorUnder;
var float ArrivalSeenTime;
var bool bCheckedAway, bListedOwners;
var TDateTime InfiltrationStart;
var string ClientFormedKey;    // ClientFormedTick
var float ClientFormedTime, ClientLaunchTime;
var bool bClientFormedChecked, bClientArrivalSeen;
var int ClientLaunchStep;
var config bool SevenSlots;    // with FromAvenger: Squad Size III only (one slot more, 7 on a 6-soldier mission)
var config bool FinalMission;  // with FromAvenger: the squad screen of the campaign's final mission (wounded soldiers allowed, its warning shown)
var config bool LoadInMission; // with MissionEnd: the host loads the save again from the mission instead of leaving it
var config bool CampaignEnd;   // with MissionEnd: a campaign mission (SaveFile), the host wins it and goes back to the Avenger
var config bool FromAvenger;   // with CampaignEnd: SaveFile is on the Avenger, the host launches a mission from there first
var config int NumLatecomers;  // host: number of clients the script starts after the first share (they join the mission)
var config bool AvengerLatecomer; // with FromAvenger: one more client joins while the others open the host's Avenger (it waits for them);
                                  // it leaves once it has the Avenger, and the host removes it (#138)
var float AvLateTime;             // AvengerLatecomer: host, the latecomer's campaign sent; client, our Avenger open
var config bool SquadLatecomer;   // -SquadLatecomer, with AvengerLatecomer: the latecomer joins later (LATE_SQUAD_JOIN), once the host is on its squad screen
var int LateSquadStep;            // SquadLatecomer, host: on the squad screen before the latecomer comes (1), its slots checked (2)
var float LateSquadTime;
var bool bAvengerAlivePassed; // client: alive on the host's Avenger after the mission (MEStep 7)
const AVENGER_LATE_END = 60.0;
const AVENGER_LATE_CHECK = 330.0; // AvengerLatecomer, host: seconds at most after the latecomer's campaign for its removal (#138)
const AVENGER_STAY_END = 180.0; // client, after the mission: seconds at most on the host's Avenger while the host checks
const AVENGER_LATE_JOIN = 60.0;   // AvengerLatecomer: seconds after its runner started (started with the clients) it joins: while the
                                  // others open the host's Avenger (its first share at 100-112 s, their Avenger open 30 s later; 45 s was
                                  // sometimes before the share, 75 s after the opening)
const LATE_SQUAD_JOIN = 200.0;    // SquadLatecomer: the same, the host's Avenger open and its squad screen shown by then
var config string PlotMap;      // -PlotMap, with FromAvenger: a mission on this map (another mod's, #28), whatever the campaign has
var float MissingMapStart;      // PlotMap, client without that map: out of the session since
var int PlotMissionID;         // PlotMap: the mission added for it
var config bool ModLooks;      // -ModLooks, with FromAvenger: the squad wears other mods' accessories, face paints and voices, and an outfit only the host knows (#28)
var config bool LongMovie;     // -LongMovie, with FromAvenger: movies that hold a game on the Avenger, then the host's game killed (HostLongMovieTick)
var int LMStep, LMRound, LMShares;
var float LMTime, LMStart, LMMeasure;
var int LMWall; // (UR_HitchLogger.WallMs: the engine's clock stops while a movie holds the game)
const LONG_MOVIE = "X2NarrativeMoments.Strategy.GP_WelcomeToTheResistance"; // 98 s
var config bool PincerFlank;    // -PincerFlank (#139): Flanking on, the host puts a soldier of each player on both sides of an enemy: Outflanked on every machine
var int PincerStep, PincerTries, PincerTargetID, PincerFirstFrame;
var float PincerTime;
var config bool ClientLogReport; // -ClientLogReport: the host sends a bug report to the test server (127.0.0.1:8099) once the clients are synchronized, with their logs (#63);
                                 // then a client sends one, with the host's and the other clients' logs gathered by the host (3.8)
var UR_ClientLogs TestClientLogs;
var int ClientLogReportStep;
const CLIENT_REPORT_DELAY = 25.0; // -ClientLogReport, client: seconds after its synchronization it sends its report (the host's sent by then)
var float ClientLogReportTime;
var config bool ReportToWorker;  // -ReportSpike -ReportToWorker: the real report goes to the real report server
var config bool FakeContentDiff; // -ContentDiff: the client pretends other DLCs and mods (UR_ContentCheck popup)
var config bool HostQuits;       // with MissionEnd: the host quits the game from the pause menu; the players go back to their main menu, out of the session
var config bool TransferCancel;  // with MissionEnd: the client cancels the transfer screen on its way back; it leaves the session
var config bool MindControl;     // #127: the host mind-controls one of its soldiers during the scenario (HostMindControlTick)

const SELF_TARGET_PRIORITY = "Overwatch,PistolOverwatch,SniperRifleOverwatch,LongWatch,HunkerDown";
const CAMERA_CLASSES = "X2Camera_FollowMouseCursor,X2Camera_FollowMovingUnit,X2Camera_FrameAbility,X2Camera_FrameVisualizationActions,X2Camera_LookAtActor_AIReveal,X2Camera_LookAtActorTimed,X2Camera_LookAtActor,X2Camera_LookAtLocationTimed,X2Camera_LookAtLocation,X2Camera_LookAtEnemyHead,X2Camera_MidpointTimed,X2Camera_Midpoint,X2Camera_OTSTargeting,X2Camera_OTSReactionFireShooter,X2Camera_OTSReactionFireTarget,X2Camera_OverTheShoulder,X2Camera_MatineePodReveal,X2Camera_Matinee,X2Camera_Cinescript,X2Camera_ReflexActionReveal,X2Camera_TheLostReveal,X2Camera_RushCam,X2Camera_Fixed,X2Camera_FollowCursor";
const CAMERA_SAMPLE_INTERVAL = 0.25;
const CAMERA_MAX_LOG_LINES = 400;
const TILE_SIZE = 96.0;
const GRENADE_ABILITIES = "ThrowGrenade,LaunchGrenade";
const HACK_ABILITIES = "Hack,Hack_Chest,Hack_Workstation,Hack_ObjectiveChest,Hack_Scan,IntrusionProtocol,IntrusionProtocol_Chest,IntrusionProtocol_Workstation,IntrusionProtocol_ObjectiveChest,IntrusionProtocol_Scan,HaywireProtocol";
const MAX_HACKS = 2;
const TEST_STALE_NICKNAME = "URStale"; // level 3 step 4: the nickname of a change built on an old version (refused)
const TEST_CHAT = "autotest chat from player "; // -CampaignEnd: each client's message on the after-action screen (#99)
const TEST_NICKNAME = "URTest"; // level 3 step 4: the nickname the client gives its soldier on the Avenger
const AV_CLIENT_DONE = 99;
const MC_TEST_HP = 200;    // -MindControl: the controlled soldier's health (HostMindControlTick)
const CONC_ROUNDS = 7;     // -FromAvenger with 2 clients: the concurrency rounds (HostConcurrencyTick, ClientConcurrencyTick)
const CONC_GO = "urtest";  // a round's start, in the host's rights (not a category): every client sees it at once
const CONC_OK = "urtestok"; // a round's result on the host (ConcValue): the clients' histories must give the same
const TEST_NARRATIVE = "X2NarrativeMoments.Strategy.Shen_Support_Thanks_Workshop"; // a line of an advisor, played by the host on the Avenger (UR_NarrativeSync)     // AvClientStep once the checks on the Avenger are over

var bool bChecked;
var bool bActive;
var float Elapsed;      // seconds since the test started (across maps)
var float LastRealTime; // RecordHitch: the previous frame's real time (it starts again from 0 on each map)
var string HitchList;   // RecordHitch: "elapsed:ms" of the long frames (#90: the engine's purge every 15 s)
var int NumHitches;
var float SummaryClosingTime; // host, mission end: Elapsed when Continue was pressed on the summary (#93: its photo)
var float WaitTime;     // seconds in the current phase / step
var bool bQuitting;
var float QuitDelay;

// Host
var bool bLoadRequested, bHosting, bMissionReady, bShared, bCheckedWaitScreen, bQuicksaveTested, bHostEndedTurn;
var bool bHelpBoxOpened;     // host: a help window opened before the first share (it must not hold the share)
var bool bClientHelpChecked; // client: the host's help window shown here once the mission loaded
var int NumSharedClients; // clients loading the mission at its first share
var float AllSyncedTime;  // host: Elapsed when every client was synchronized
var int CoopStep;         // pause menu / Co-op screen sequence (HostCoopTick, client steps 60-62)
var float CoopTime;
var int AvStep;           // -FromAvenger: mission launch from the Avenger (AvengerLaunchTick); 3: launched, the mission loads
var int AvMissionID;
var int NumSpawnedMissions;
var int NumPlannedForClient;  // -FromAvenger: squad soldiers planned for player 2 on the squad screen
var bool bLostPieces;           // -FromAvenger host: pieces of a partial history lost on purpose (LosePieces)
var array<int> GearUnits;      // -FromAvenger host, squad screen: the soldiers whose gear is taken off (GearTakeOff)
var array<string> GearBefore, GearAfter; // their gear before, and right after
var int AvBaseSlots;          // -FromAvenger host: the mission's squad slots before Squad Size 0 and III are bought (#96)
var bool bCheckedPlanShown;    // client: the soldiers planned for us arrived (main menu box, or on the Avenger)
var bool bCheckedAvenger;      // client: on the host's Avenger (level 3, step 1)
var float AvRenameSeenTime;     // -FromAvenger host: when the player's renaming of its soldier came in (0: not yet)
var bool bAvChangesChecked;     // -FromAvenger host: the step 4 checks ran (the player changed its soldier)
var int AvClientStep;          // client on the host's Avenger (AvengerClientTick): read-only checks, a research and a proving ground project by intents (32 to 35), then changes of our soldier (10 to 12), its equipment (13, 14), an old change (15, 16), customization (17, 18), promotion (19, 20), dismissal (21, 22), giving a soldier (23, 24); AV_CLIENT_DONE: over
var int AvNumAbilities;        // AvengerClientTick: abilities of our soldier before the promotion
var int AvPromoUnitID;         // AvengerClientTick: the soldier promoted
var int AvGiveID;              // AvengerClientTick: our soldier given to the next player
var int AvGiveCancelID;        // client step 24: our soldier whose give was cancelled first (it must stay ours)
var bool bCareerChecked;       // client step 24: the soldier detail's CAREER button tried (#95)
var int AvBondA, AvBondB;      // AvengerClientTick: the two soldiers of the bond being tested (27 to 30)
var int AvBondNotices;         // AvengerClientTick: bond notices received before the test
var int AvDismissID, AvHostSoldierID; // AvengerClientTick: our soldier dismissed, the host's soldier we try to dismiss
var bool bCheckedClientSummary; // client, mission end: its summary checked against the host's
var float ClientSummaryTime;    // client, mission end: when the summary showed (0: combat interface checked under it)
var bool bHostNarrativePlayed;  // host on the Avenger: TEST_NARRATIVE played
var int HostCustomizeStep;     // host on the Avenger: the player's soldier's customization watched while the player renames it (1 armory, 2 customization)
var int AvNumRefreshes;        // AvengerClientTick: UR_NetSpike.NumScreenRefreshes when the barracks opened
var UIPanel AvBarracksItem;    // AvengerClientTick: the first entry of the barracks list then (a new one once rebuilt)
var float AfterActionSince;     // -CampaignEnd, host: when the clients could see the after-action screen
var float ClockCheckTime;      // client: when the clock's check began (> 0: under way)
var float PickedSiteTime;      // client: a place picked on the host's geoscape (its flight must not start here)
var bool bCheckedReadyFollow, bClickedReady, bHostClickedReady; // READY on the squad screen (UR_SquadReady)
var float ReadyClickedTime;
var int ReadyLockStep; // client: READY locks our slots, taken back unlocks them, READY again (#64)
var bool bHostCheckedReadyLock; // host: READY locked our slots and the navigation help (#64)
var float DepartureSeenTime;    // client: when the mission left (0: not yet); the squad screen must not come back after it
var bool bSquadCameBack;
var float NextStageTime;        // client: when the host's stage after the departure arrived
var bool bCheckedSquad;         // client: the host's squad screen was checked here (ClientSquadTick, level 3 step 5)
var float SquadSeenTime;
var int SquadStep, SquadSlotTested, SquadUnitTested, SquadHostSlot; // client, squad slots (ClientSquadTick)
var float SquadStepTime;
var bool bAvGeoscapeDone;        // -FromAvenger, host: went to the geoscape before the mission
var bool bCheckedGeoscape, bCheckedGeoscapeClosed; // client: the host's geoscape followed (ClientGeoscapeTick)
var float GeoscapeSeenTime, GeoscapeLeftTime;
var int GeoscapeTimesBefore;
var bool bAvGeoscapeWaitChecked, bCheckedJoin; // the host's time waited; the client's join button
var float JoinSeenTime;
var bool bHostIntentSetup;      // -FromAvenger, host: what the players' intents need, set up (HostSetupIntentTargets)
var int HostStaffInfoStep;       // AvengerLaunchTick: the staff info window (playtest: the host frozen after one)
var float HostStaffInfoTime;
var string HostStaffInfoName;    // its screen (UR_AlertSync: not sent to the players)
var int AvGiveReopened;          // client step 24: the soldier detail opened again (gone with the host's window)
var int GeoStaffInfoStep;        // AvStep 31: the same on the geoscape
var name GeoStaffInfoUnder;      // the geoscape's top screen under it
var int HostSpendStep;           // -FromAvenger, host: spending supplies denied after the player's recruit, then allowed again
var int HostRecruitsAtSetup, HostRefusedAtDeny;
var bool bAvAlertShown, bAvAlertClosed;   // -FromAvenger, host: an alert on the geoscape (G1)
var bool bCheckedAlertShown, bCheckedAlertClosed; // client: it came, then closed
var bool bAvMissionWindowShown, bAvMissionWindowClosed; // -FromAvenger, host: a mission window on the geoscape (G2)
var bool bCheckedMissionWindowShown, bCheckedMissionWindowClosed; // client: it came, then closed
var int WindowMissionID; // client: the mission it showed (WindowUnderDialogTick)
var int WindowUnderDialogStep; // client: 0 to do, 1 open under our dialog box, 2 closed, 3 a mod's mission window open, 4 done
var float WindowUnderDialogTime;
var float MissionWindowSeenTime;
var float MissionWindowGoneTime; // client: when a mission window seen went away before it was checked (a diagnosis)
var bool bAvHostScreenShown, bAvHostScreenClosed; // -FromAvenger, host: the ADVENT operations on the geoscape (G4)
var bool bCheckedHostScreenShown, bCheckedHostScreenClosed; // client: they came, then closed
var float AfterActionSeenTime;    // -CampaignEnd, client: when the after-action screen appeared here
var bool bCheckedClientPoster;    // -CampaignEnd, client: the co-op poster taken on our summary (#125)
var EInventorySlot AvEquipSlot; // level 3 step 4: the slot and item the client equips on its soldier (EquipSomething)
var name AvEquipTemplate;
var int AvNumAccepted, AvNumRefused;
var float AvClientTime;
var int HostIntentsSeen; // -FromAvenger host: the players' intents run here so far (their pop-ups closed)
var float HostIntentTime; // AvengerLaunchTick: when the last player's intent was applied
var int AvRoomID, AvRoomCancelSent, AvFacilityID, AvRoomNext; // AvengerClientTick: #15 (48 to 53)
var int AvStaffSlotID; // AvengerClientTick: #16 (61 to 66), the slot staffed
var StaffUnitInfo AvStaffUnit;
var int AvStaffDone;
var bool bAvStaffWantFilled;
var int AvRecruitID; // AvengerClientTick: #105 (67 to 69, once the rest is done)
var int HostOrdersStep, HostOrdersApplied; // host: #18, the shared orders window (HostOrdersTick; 3: done)
var float HostOrdersTime;
var int HostInstantStep, HostInstantNotices; // host: a proving ground project done at once from the game's screen (HostInstantTick; 3: done)
var float HostInstantTime;
var bool bAvOrdersSeen; // client: #18, the host's orders window opened here, not ready yet
var UR_UIStrategyPolicy HostOrdersScreen; // host: #18, our orders window
var int AvOrdersStep, AvOrdersCard; // client: #18 (OrdersClientTick; 9: done), the order played
var float AvOrdersTime;
var int OwnSquadSize; // client: our game's squad size before the test changes it (ClientSquadTick)
var bool bHostMonthEndShown; // host: #154, the end of the month's ADVENT operations opened (HostOrdersTick)
var int ConcOrderA, ConcOrderB; // round 7: the orders of players 2 and 3, played in the first wild card slot
var int AvSoldierSlotID, AvSoldierID, AvIntentRefused, AvStatesBefore; // AvengerClientTick: #104 (91 to 98), the soldier slot, our soldier
var int AvCovertActionID, AvCovertSlotID, AvCovertUnitID; // CovertClientTick: #17 (120 to 129), the action, its slot, our soldier
var int HostCovertStep;              // host: #17, a player's soldier on a covert action (HostCovertTick; 2: done)
var float HostCovertTime;
var bool bAvRecruitTested;
var int ConcStep, ConcRound;     // -FromAvenger with 2 clients, host: the concurrency rounds (ConcStep -1: done)
var float ConcTime;
var int ConcDone, ConcApplied, ConcRefused, ConcResource, ConcForSale, ConcPrice; // host: the counters before a round
var int ConcTechA, ConcTechB, ConcHostTech, ConcEngID, ConcEngID2, ConcRoomID; // both: the round's targets (ConcTargets)
var array<int> ConcSlots;
var int ConcSoldierSlot, ConcSoldierA, ConcSoldierB; // round 6: the soldier slot, the soldiers of players 2 and 3
var array<int> ConcGivenSoldiers; // host, round 6: the host's soldiers given to the players for it (given back after)
var name ConcFacility;
var int ConcRewardID;
var int AvConcRound, AvConcPhase; // client: the concurrency round, its phase (ClientConcurrencyTick)
var float AvConcResultTime; // concurrency: when our history gave the round's result (its notices waited for after)
var float AvConcTime;
var int AvConcAnswers, AvConcRefused, AvConcNotices;
var bool bAvConcSent;
var int AvConcHostNotices;
const NOTICE_TEST = "URTEST notice";
const MISSING_AMMO_CARD = "UR_FakeTestAmmo"; // #136: a card without an item
var int AvMarketCount, AvSaleItemID, AvSupplies; // AvengerClientTick: the black market (70 to 73)
var name AvBuiltItem; // AvengerClientTick: the item built (43 to 45)
var int AvBuiltCount;
var int AvQueueMoved, AvQueueCancelled, AvQueueSupplies; // AvengerClientTick: the proving ground's queue (38 to 42)
var int AvIntentTech, AvIntentSent, AvIntentNotices; // AvengerClientTick: the project started by an intent (32 to 36), the counters before it
var string AvScreenOpened;       // client on the Avenger: the screen opened for the check
var bool bAvGeoscapeTwice;       // client on the Avenger: the geoscape entered a second time over itself (UR_StrategyClientListener.DropOlderGeoscape)
var float HostAvengerSince;    // host: Elapsed when a player was first on its Avenger (the launch waits for its checks)
var int MEStep;           // -MissionEnd sequence (HostMissionEndTick, ClientMissionEndTick)
var int LoadScreenStep;   // host: a save loaded through the load screen (LoadThroughScreen)
var float LoadScreenTime;
var bool bTransferCancelled;
var string SummarySkipReason; // -CampaignEnd, host: why the game shows no end-of-mission screen after this mission ("" if it does) // -TransferCancel, client: Cancel pressed on the transfer screen
var float NoSoldierSince;
var float NetLogTime;     // last LogNetTransfer line (Elapsed)
var float NetQuietTime;     // Elapsed when the network manager's queues emptied last (a history just applied)
var bool bNetQueuesBusy;  // the network manager had pending game data at the last check // client: Elapsed since when it waits for a soldier from the host

// Client
var bool bJoined, bLoggedConnectedMP, bJoinedThroughMenu;
var bool bCheckedMenuRoster;   // client: the main menu listed the players
var bool bCheckedReassign;     // host: a soldier given to a client and back during the mission
var int JoinAttempts;
var int Step;
var array<XComGameStateNetworkManager.PendingGameData> SpikePieces; // -ReportSpike: the history captured in the mission
var int SpikeFrames;
var string SpikeMap;
var UR_ReportLink SpikeLink;
var bool bSpikeCrashAsked, bSpikeCrashChecked;
var int NumPassed, NumFailed;
var int EarlyOtherID; // client: the soldier picked while the first move runs (playtest 7)
var int TestUnitID, OtherUnitID, AbilityIndex, ActionPointsBefore, ResultsAtStart, TurnStartIndex;
var TTile StartTile, CursorTile;
var bool bSawEnemyTurn;
var float AllClientsReadyTime; // host: Elapsed when every client was ready to end the turn
var bool bCheckedTurnWait;
var bool bTookBackTurn; // #24: the End turn taken back once (steps 85-86)
var int UnitsWithPointsAtEndTurn; // #24: our soldiers with action points when End turn was pressed
var bool bCheckedTurnText;  // client, step 11: "waiting for the host" on screen  // client, step 11: action points removed and "waiting for" shown
var int NumClientLosses;                        // host: connections closed (clients and latecomers)
var bool bReadyAtTakeBack, bReadyChecked; // client step 85: ready here when End turn was pressed again (checked in 86)
var int Player2Losses;                          // host: times player 2 was marked away (roll call)
var int MCStep;          // -MindControl, host (HostMindControlTick)
var int MCUnitID, MCAlienID, MCIndex, MCTurnIndex, MCNewTurnIndex;
var float MCTime;
var float AllGoneTime;                          // host: Elapsed when every client was gone
var bool bCheckedPartnerAway, bCheckedReshare;  // host: reconnection checks done
var bool bReconnecting, bReconnectTested, bLoggedRejoin; // client: reconnection scenario
var int PreviewRetries;    // client, step 2
var bool bPreviewCleared;  // client, step 130: the preview cleared on purpose, once (#141)
var int NewTurnPreviewRetries; // client, step 14
var int HackAbilityID, NumHacks; // client, steps 50-57 (hacking)
var float HackBaseBefore;        // the hacker's base hacking before the hack (#111: +1 after it)
var int ShotClickRetries;        // the shot's button clicked again: the targeting had not opened
var int PairHelperID;            // #111 Pair Programming: the Specialist next to the first hacker (put there by the host's test)
var float PairHelperBase;        // its base hacking before the hack (+1 after it, as a helper)
var name HackAbilityName;
var bool bSawPlayer2Leave; // client of slot 2+: player 2 seen away or loading again
var float ReconnectStart;
var int EnemyCameraFollows; // UR_Action_CameraFollowUnit: enemy moves followed by the camera
var int ShotTargetID, ShotTargetHPBefore;
var int GrenadeAbilityID;
var name GrenadeAbilityName;

// Camera recorder (both roles, in mission): logs "AUTOTEST CAMERA" lines to compare host and client.
var float CamNextSample, CamLastLogTime;
var string CamLastClasses, CamTurnTeam;
var vector CamLastFocus;
var int CamLastHistoryIndex, CamLogLines, CamEnemyTurnEnemyFocus;
var bool bCamTurnIsXCom;

//---------------------------------------------------------------------------------------
// Activation
//---------------------------------------------------------------------------------------

function bool IsActive(Actor Clock)
{
	local string Now;

	if (!bChecked)
	{
		bChecked = true;
		if (Role != "")
		{
			Now = GetNowString(Clock);
			bActive = (Role == "host" || Role == "client" || Role == "latecomer" || Role == "reportspike" || Role == "steamprobe" || Role == "newcampaign") && ValidUntil != "" && Now <= ValidUntil;
			class'UR_Settings'.default.bUseSteamSockets = Role == "steamprobe"; // the test clients run without Steam: direct IP (not saved)
			class'UR_Log'.static.Add("AUTOTEST config: role=" $ Role @ "save=" $ SaveFile @ "validUntil=" $ ValidUntil @ "now=" $ Now
				@ "-> " $ (bActive ? "ACTIVE" : "ignored"));
			if (MaxSeconds <= 0)
				MaxSeconds = 900;
			if (HostAddress == "")
				HostAddress = "127.0.0.1";
			if (NumClients <= 0)
				NumClients = 1;
		}
	}
	return bActive;
}

static function string GetNowString(Actor Clock)
{
	local int Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec;

	Clock.GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec);
	return Year $ Pad2(Month) $ Pad2(Day) $ Pad2(Hour) $ Pad2(Min);
}

static function string Pad2(int Value)
{
	return (Value < 10 ? "0" : "") $ Value;
}

//---------------------------------------------------------------------------------------
// Main loop (called every frame by UR_AutoTestRunner)
//---------------------------------------------------------------------------------------

function Tick(float DeltaTime, Actor Runner)
{
	Elapsed += DeltaTime;
	WaitTime += DeltaTime;
	RecordHitch(Runner.WorldInfo.RealTimeSeconds);

	if (bQuitting)
	{
		QuitDelay -= DeltaTime;
		if (QuitDelay <= 0)
		{
			class'UR_Log'.static.Add("AUTOTEST quitting the game");
			bQuitting = false;
			bActive = false;
			Runner.ConsoleCommand("exit");
		}
		return;
	}
	if (Elapsed > MaxSeconds)
	{
		Fail("watchdog: test not finished after " $ MaxSeconds $ " s (role " $ Role $ ", step " $ Step $ ")");
		if (Role == "host" && bAbilitiesPrepared)
			GetAbilities().Report(); // (what was done until then)
		Finish();
		return;
	}

	if (`TACTICALRULES != none)
		RecordCamera();
	LogNetTransfer();

	if (Role == "host")
		HostTick();
	else if (Role == "reportspike")
		ReportSpikeTick(Runner);
	else if (Role == "steamprobe")
		SteamProbeTick();
	else if (Role == "newcampaign")
		NewCampaignTick(Runner);
	else
		ClientTick();
}

/// Close the "first time" help window on top, if there is one.
function CloseHelpWindow(XComPresentationLayerBase Pres)
{
	local UIScreen HelpWindow;

	HelpWindow = Pres.ScreenStack.GetFirstInstanceOf(class'UITutorialBox');
	if (HelpWindow == none)
		return;
	Info("a help window closed");
	HelpWindow.CloseScreen();
}

/// -NewCampaign, the host's game alone, not hosted: a new campaign started from the game's own difficulty screen (or a
/// mod's), its first mission won (EndBattle), then the Avenger saved as SaveFile. For the saves of a mod that needs its own campaign (#28).
function NewCampaignTick(Actor Runner)
{
	local XComPlayerController PC;
	local UIShellDifficulty Difficulty;
	local XComGameState_MissionSite Mission;
	local UIScreen Top;
	local bool bXPackNarrative;

	PC = XComPlayerController(Runner.WorldInfo.GetALocalPlayerController());
	if (PC == none || PC.Pres == none || PC.Pres.ScreenStack == none)
		return;
	if (Elapsed - NetLogTime > 10)
	{
		NetLogTime = Elapsed;
		Info("new campaign: step " $ Step $ ", screens: " $ DescribeScreenStack() $ (`TACTICALRULES != none ? ", ruleset " $ `TACTICALRULES.GetStateName() : "")
			$ ", movie " $ class'XComEngine'.static.IsAnyMoviePlaying());
	}
	// the intro and the loading screens' movies, skipped like with a key once the map behind them runs
	if (Step > 1 && WaitTime > 30 && class'XComEngine'.static.IsAnyMoviePlaying() && Elapsed - LoadScreenTime > 20)
	{
		LoadScreenTime = Elapsed;
		Info("new campaign: a movie stopped");
		`XENGINE.StopCurrentMovie();
	}
	// a help window keeps the visualizer busy: the mission would not end
	if (Step > 1 && WaitTime > 3)
		CloseHelpWindow(PC.Pres);
	if (Step > 1 && WaitTime > 20 && !Runner.WorldInfo.bContinueToSeamlessTravelDestination)
		Runner.WorldInfo.bContinueToSeamlessTravelDestination = true;

	switch (Step)
	{
	case 0:
		if (WaitTime < 8 || !`ONLINEEVENTMGR.bHasProfileSettings || class'UR_ShellListener'.static.FindBox() == none)
			return;
		if (!Check(`ONLINEEVENTMGR.SaveNameToID(SaveFile) < 0, "new campaign: no save named '" $ SaveFile $ "' yet"))
		{
			Quit(2);
			return;
		}
		PC.Pres.UIDifficulty();
		Step = 1;
		NextPhase();
		return;
	case 1:
		Difficulty = UIShellDifficulty(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIShellDifficulty'));
		if (Difficulty == none || !Difficulty.bIsInited || WaitTime < 5)
		{
			if (WaitTime > 60)
			{
				Fail("new campaign: no difficulty screen after 60 s");
				Quit(2);
			}
			return;
		}
		CloseDialogs(PC);
		Info("new campaign: started from " $ Difficulty.Class.Name $ ", difficulty " $ Difficulty.m_iSelectedDifficulty);
		Difficulty.ForceTutorialOff();
		Difficulty.m_bShowedFirstTimeTutorialNotice = true;
		// Gatecrasher, not the Lost and Abandoned start; the player's own choice put back at once
		bXPackNarrative = `XPROFILESETTINGS.Data.m_bXPackNarrative;
		`XPROFILESETTINGS.Data.m_bXPackNarrative = false;
		Difficulty.OnDifficultyConfirm(Difficulty.m_StartButton);
		`XPROFILESETTINGS.Data.m_bXPackNarrative = bXPackNarrative;
		Step = 2;
		NextPhase();
		return;
	case 2:
		if (`TACTICALRULES == none || `TACTICALRULES.GetStateName() != 'TurnPhase_UnitActions')
		{
			if (WaitTime > 600)
			{
				Fail("new campaign: the first mission not started after 600 s");
				Finish();
			}
			return;
		}
		Step = 3;
		NextPhase();
		return;
	case 3:
		if (WaitTime < 20 || class'XComGameStateVisualizationMgr'.static.VisualizerBusy())
			return;
		Pass("new campaign: the first mission runs (" $ GetMissionSourceName() $ ", " $ class'UR_NetSpike'.static.GetPlotMapName() $ "; units by team: "
			$ TeamCounts() $ "; " $ `XCOMHISTORY.GetNumGameStates() $ " frames)");
		`TACTICALRULES.EndBattle(XGBattle_SP(`BATTLE).GetHumanPlayer());
		Step = 4;
		NextPhase();
		return;
	case 4:
		if (XComHQPresentationLayer(PC.Pres) != none)
		{
			Pass("new campaign: back on the Avenger");
			Step = 5;
			NextPhase();
			return;
		}
		if (MissionSummaryScreen() != none && WaitTime > 15)
		{
			MissionSummaryScreen().CloseScreenTakePhoto();
			WaitTime = 0;
		}
		else if (WaitTime > 300)
		{
			Fail("new campaign: not on the Avenger 300 s after the victory");
			Finish();
		}
		return;
	case 5: // the after-action report, the loot, the first pop-ups: closed one after the other, until the Avenger stays free
		Top = PC.Pres.ScreenStack.GetCurrentScreen();
		if (Elapsed - AfterActionSince > 600 && AfterActionSince > 0)
		{
			Fail("new campaign: the Avenger still not free after 600 s (" $ DescribeScreenStack() $ ")");
			Finish();
			return;
		}
		if (AfterActionSince == 0)
			AfterActionSince = Elapsed;
		if (UIFacilityGrid(Top) != none || UIStrategyMap(Top) != none)
		{
			if (WaitTime < 25)
				return;
			Step = 6;
			NextPhase();
			return;
		}
		if (WaitTime < 15 || Top == none)
			return;
		WaitTime = 0;
		Info("new campaign: closing " $ Top.Class.Name);
		if (AfterActionScreen() == Top)
			AfterActionScreen().OnContinue();
		else if (UIDialogueBox(Top) != none)
			CloseDialogs(PC);
		else
			Top.CloseScreen();
		return;
	case 6:
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
		{
			if (Mission.Available)
				Info("new campaign: mission " $ Mission.GetMissionSource().DataName $ " (" $ Mission.GeneratedMission.Mission.MissionName $ "), "
					$ class'X2StrategyGameRulesetDataStructures'.static.GetMaxSoldiersAllowedOnMission(Mission) $ " soldiers");
		}
		Info("new campaign: saving '" $ Mid(SaveFile, 5) $ "', " $ `XCOMHISTORY.GetNumGameStates() $ " frames, base squad size "
			$ class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission);
		`ONLINEEVENTMGR.SetPlayerDescription(Mid(SaveFile, 5)); // the file: "save_" and this name
		`ONLINEEVENTMGR.SaveGame(`AUTOSAVEMGR.GetNextSaveID(), false, false, OnNewCampaignSaved);
		Step = 7;
		NextPhase();
		return;
	case 7:
		if (WaitTime < 15)
			return;
		Check(`ONLINEEVENTMGR.SaveNameToID(SaveFile) >= 0, "new campaign: '" $ SaveFile $ "' saved");
		Step = 8;
		Finish();
		return;
	}
}

/// Host, on the after-action screen: two enemies of past missions, one of which the campaign refers to (the tutorial's
/// soldier, unused outside of it), and what must not change.
function PrepareCleaningCheck()
{
	local XComGameState_Unit Unit;
	local XComGameState_HeadquartersXCom HQ;
	local XComGameState NewGameState;

	CleanKeptID = 0;
	CleanGoneID = 0;
	GetSpike().NumUnitsCleaned = 0;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetMyTemplateName() != 'Sectoid' && Unit.GetMyTemplateName() != 'HostileCivilian' && Unit.GetMyTemplateName() != 'AdvTrooperM1'
			&& Unit.GetMyTemplateName() != 'PsiZombie')
			continue;
		// (the oldest ones: the last mission's stay)
		if (CleanKeptID == 0 || Unit.ObjectID < CleanKeptID)
		{
			CleanGoneID = CleanKeptID;
			CleanKeptID = Unit.ObjectID;
		}
		else if (CleanGoneID == 0 || Unit.ObjectID < CleanGoneID)
			CleanGoneID = Unit.ObjectID;
	}
	CountCampaignPeople(CleanSoldiers, CleanDangling);
	if (CleanKeptID == 0)
		return;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR autotest: an enemy the campaign refers to");
	HQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID));
	CleanTutorialRef = HQ.TutorialSoldier;
	HQ.TutorialSoldier.ObjectID = CleanKeptID;
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
}

/// The soldiers in the campaign; the references of the lists of people that lead to nobody.
static function CountCampaignPeople(out int Soldiers, out int Dangling)
{
	local XComGameState_Unit Unit;
	local XComGameState_HeadquartersXCom HQ;
	local XComGameState_AdventChosen Chosen;
	local array<StateObjectReference> Refs;
	local StateObjectReference Ref;

	Soldiers = 0;
	Dangling = 0;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.IsSoldier())
			++Soldiers;
	}
	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Refs = HQ.Crew;
	foreach HQ.DeadCrew(Ref)
	{
		Refs.AddItem(Ref);
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_AdventChosen', Chosen)
	{
		foreach Chosen.CapturedSoldiers(Ref)
		{
			Refs.AddItem(Ref);
		}
	}
	foreach Refs(Ref)
	{
		if (!IsUnitInCampaign(Ref.ObjectID))
			++Dangling;
	}
}

static function bool IsUnitInCampaign(int UnitID)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	return Unit != none && !Unit.bRemoved;
}

/// Host, the cleaning over: the past enemy nothing refers to is gone, the other one and every soldier are there, the
/// safety save can be loaded.
function CheckCleaning()
{
	local XComGameState_HeadquartersXCom HQ;
	local XComGameState_Item Item;
	local XComGameState_Unit Carrier;
	local XComGameState NewGameState;
	local string MissingDLC, LoadedMissingDLC;
	local int Soldiers, Dangling, SaveID, LoadedSaveID, Orphans;
	local bool bAccepted, bLoadedAccepted;

	if (GetSpike().NumUnitsCleaned == 0)
	{
		Info("history cleaning: nothing removed (no past enemies, Ironman, or another mod's objects in the campaign)");
		return;
	}
	Check(IsUnitInCampaign(CleanKeptID), "history cleaning: an enemy the campaign refers to stays (" $ CleanKeptID $ ")");
	if (CleanGoneID != 0)
		Check(!IsUnitInCampaign(CleanGoneID), "history cleaning: a past enemy nothing refers to is gone (" $ CleanGoneID $ ", " $ GetSpike().NumUnitsCleaned $ " in all)");
	CountCampaignPeople(Soldiers, Dangling);
	Check(Soldiers == CleanSoldiers && Dangling == CleanDangling, "history cleaning: every soldier stays, the crew, the dead and the captured are found ("
		$ Soldiers $ "/" $ CleanSoldiers $ " soldiers, " $ Dangling $ "/" $ CleanDangling $ " not found)");
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Item', Item)
	{
		Carrier = Item.OwnerStateObject.ObjectID > 0 ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Item.OwnerStateObject.ObjectID)) : none;
		if (Carrier != none && Carrier.bRemoved)
			++Orphans;
	}
	Check(Orphans == 0, "history cleaning: no item left of a removed unit (" $ Orphans $ ")");
	SaveID = `ONLINEEVENTMGR.SaveNameToID("save_" $ class'UR_HistoryCleaner'.static.GetSaveName());
	Check(SaveID >= 0 && `ONLINEEVENTMGR.CheckSaveVersionRequirements(SaveID), "history cleaning: the safety save is there, its version accepted (id " $ SaveID $ ")");
	// (a campaign begun with mods absent here: the game says so for each of its saves, the one this test loaded included)
	LoadedSaveID = `ONLINEEVENTMGR.SaveNameToID(SaveFile);
	bAccepted = SaveID >= 0 && `ONLINEEVENTMGR.CheckSaveDLCRequirements(SaveID, MissingDLC);
	bLoadedAccepted = LoadedSaveID >= 0 && `ONLINEEVENTMGR.CheckSaveDLCRequirements(LoadedSaveID, LoadedMissingDLC);
	Check(bAccepted || (LoadedSaveID >= 0 && !bLoadedAccepted && MissingDLC == LoadedMissingDLC),
		"history cleaning: the game accepts the safety save as it does the save loaded (" $ bAccepted $ "/" $ bLoadedAccepted $ ", missing '" $ MissingDLC $ "' / '" $ LoadedMissingDLC $ "')");
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR autotest: the enemy referred to, back");
	HQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID));
	HQ.TutorialSoldier = CleanTutorialRef;
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
}

static function bool HistoryCleanerRuns()
{
	local UR_HistoryCleaner Cleaner;

	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'UR_HistoryCleaner', Cleaner)
		return true;
	return false;
}

/// The pop-ups after a mission, closed one after the other (every 8 s) until the Avenger is free.
function CloseTopScreen()
{
	local UIScreen Top;

	Top = `HQPRES.ScreenStack.GetCurrentScreen();
	if (Top == none || UIFacilityGrid(Top) != none || UIStrategyMap(Top) != none || Elapsed - LoadScreenTime < 8)
		return;
	LoadScreenTime = Elapsed;
	Info("history cleaning: closing " $ Top.Class.Name);
	if (UIDialogueBox(Top) != none)
		CloseDialogs(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()));
	else
		Top.CloseScreen();
}

function OnNewCampaignSaved(bool bWasSuccessful)
{
	Check(bWasSuccessful, "new campaign: the game says the save is written");
}

const PROBE_SHOWN = 5.0; // seconds a state of the box stays on screen

/// #108, -SteamProbe, the host's game alone, Steam logged on, SteamServerIdWatch running: HOST with Steam sockets. The
/// box waits (spinner), then shows INVITE and the code, without a manual step (the watcher copies it,
/// UR_SteamSession.CheckClipboard); the same after LEAVE and HOST again (the watcher copies an id only once). Last, the
/// id unknown and nothing copied: the script asked for, then the code once "the script" (the test) copies it. Then a client joining an
/// account without a code: the box waits for it, then says so (reports #149, #150).
function SteamProbeTick()
{
	local UR_SteamSession Session;
	local UR_UICodeBox CodeBox;

	Session = GetSpike().GetSteamSession();
	CodeBox = class'UR_ShellListener'.static.FindCodeBox();
	switch (Step)
	{
	case 0:
		if (WaitTime < 15 || !`ONLINEEVENTMGR.bHasProfileSettings || class'UR_ShellListener'.static.FindBox() == none)
			return;
		ProbeHost("steam probe");
		Step = 1;
		return;
	case 1:
		if (CodeBox == none && WaitTime < 60)
			return;
		Check(CodeBox != none && Session.bServerInLobby, "steam: the game server's id put in the lobby without a manual step (" $ int(WaitTime) $ " s)");
		if (CodeBox == none)
		{
			Finish();
			return;
		}
		ProbeCode = CodeBox.Code;
		Check(ProbeCode == Session.HostServer && class'UR_ShellListener'.static.FindBoxButton('UR_InviteButton') != none
			&& class'UR_ShellListener'.static.FindBoxButton('UR_CopyIdButton') == none && !class'UR_ShellListener'.static.IsSpinnerShown(),
			"steam: the box shows INVITE and the code, no script nor spinner");
		class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().CopyToClipboard("autotest");
		CodeBox.OnFillMouseEvent(CodeBox.Fill, class'UIUtilities_Input'.const.FXS_L_MOUSE_UP);
		Check(class'UR_SteamSession'.static.Clipboard() == ProbeCode, "steam: a click on the code copies it");
		ProbeLeave();
		Step = 2;
		return;
	case 2:
		if (WaitTime < 5)
			return;
		ProbeHost("steam, hosting again");
		Step = 3;
		return;
	case 3:
		if (CodeBox == none && !Session.NeedsScript() && WaitTime < 60)
			return;
		Check(CodeBox != none && Session.bServerInLobby, "steam, hosting again: the code shown and in the lobby (" $ int(WaitTime) $ " s)");
		if (CodeBox != none)
		{
			Info("steam: code " $ ProbeCode $ ", hosting again " $ CodeBox.Code);
			ProbeCode = CodeBox.Code;
		}
		Step = 10;
		NextPhase();
		return;
	case 10: // (long enough on screen for -ScreenshotDir)
		if (WaitTime < PROBE_SHOWN)
			return;
		ProbeLeave();
		Session.HostServer = "";
		class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().CopyToClipboard(ProbeCode);
		Step = 4;
		return;
	case 4:
		if (WaitTime < 5)
			return;
		ProbeHost("steam, no code");
		Session.bServerAnnounced = true; // (measured: from the second hosting on, the game gives the id itself; not here)
		Step = 5;
		return;
	case 5:
		if (class'UR_ShellListener'.static.FindBoxButton('UR_CopyIdButton') == none && CodeBox == none && WaitTime < 30)
			return;
		Check(class'UR_ShellListener'.static.FindBoxButton('UR_CopyIdButton') != none && class'UR_ShellListener'.static.FindBoxButton('UR_InviteButton') == none
			&& CodeBox == none && !class'UR_ShellListener'.static.IsSpinnerShown(), "steam, no code: the script asked for, no INVITE (" $ int(WaitTime) $ " s)");
		class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().CopyToClipboard(ProbeCode); // what the script does
		Step = 6;
		NextPhase();
		return;
	case 6:
		if (CodeBox == none && WaitTime < 15)
			return;
		Check(CodeBox != none && CodeBox.Code == ProbeCode && class'UR_ShellListener'.static.FindBoxButton('UR_InviteButton') != none,
			"steam, no code: INVITE and the code once the script ran (" $ int(WaitTime) $ " s)");
		ProbeLeave();
		Step = 7;
		return;
	case 7:
		if (WaitTime < 5)
			return;
		GetSpike().StartJoin(class'UR_NetSpike'.static.GetLocalSteamId()); // (our own account: it hosts nothing now)
		Step = 8;
		NextPhase();
		return;
	case 8:
		if (WaitTime < 3)
			return;
		Check(InStr(class'UR_ShellListener'.static.GetShownStatus(), class'UR_ShellListener'.default.m_strWaitCode) >= 0, "steam, joining an account: the box waits for the host's code");
		CheckNoDialog("steam, joining an account");
		Step = 9;
		return;
	case 9:
		if (GetSpike().bJoining && WaitTime < 90)
			return;
		Check(!GetSpike().bJoining && InStr(class'UR_ShellListener'.static.GetShownStatus(), class'UR_ShellListener'.default.m_strNoCode) >= 0,
			"steam, joining an account: the box says the session gave no code (" $ int(WaitTime) $ " s)");
		CheckNoDialog("steam, no code from the host");
		Step = 11;
		NextPhase();
		return;
	case 11:
		if (WaitTime < PROBE_SHOWN)
			return;
		Finish();
		return;
	}
}

/// -SteamProbe: HOST clicked, the box must wait for the code.
function ProbeHost(string Label)
{
	class'UR_ShellListener'.static.FindBoxButton('UR_HostButton').OnClickedDelegate(class'UR_ShellListener'.static.FindBoxButton('UR_HostButton'));
	Check(GetSpike().bHostingServer, Label $ ": HOST opens the session (Steam sockets " $ class'UR_Settings'.default.bUseSteamSockets $ ", Steam id " $ class'UR_NetSpike'.static.GetLocalSteamId() $ ")");
	Check(class'UR_ShellListener'.static.IsSpinnerShown() && class'UR_ShellListener'.static.FindBoxButton('UR_InviteButton') == none
		&& class'UR_ShellListener'.static.FindBoxButton('UR_CopyIdButton') == none, Label $ ": the box waits for the code, no INVITE nor script");
	NextPhase();
}

/// No window of the game over the box ("Opponent left"...).
function CheckNoDialog(string Label)
{
	local UIDialogueBox Dialog;

	Dialog = UIDialogueBox(class'UR_BugReport'.static.GetPres().ScreenStack.GetScreen(class'UIDialogueBox'));
	Check(Dialog == none || !Dialog.ShowingDialog(), Label $ ": no window of the game over the box");
}

function ProbeLeave()
{
	class'UR_ShellListener'.static.FindBoxButton('UR_LeaveButton').OnClickedDelegate(class'UR_ShellListener'.static.FindBoxButton('UR_LeaveButton'));
	NextPhase();
}

//---------------------------------------------------------------------------------------
// Bug reports, technical spike (issue #63): -ReportSpike, the host's game alone. In a mission: the history's bytes
// without a client (UR_ReportHistory.Capture), sent over raw TCP as an HTTP POST to a test server on this PC
// (UR_ReportLink, 127.0.0.1:8099); back on the main menu: the same bytes given to the network manager as received
// (UR_ReportHistory.Inject), the game must open the mission again the way a client joins one.
//---------------------------------------------------------------------------------------

function ReportSpikeTick(Actor Runner)
{
	local UR_NetSpike Spike;
	local array<byte> Bytes;
	local int SaveID, FramesNow;
	local UIDialogueBox Dialog;
	local UIInputDialogue Form;

	Spike = GetSpike();
	switch (Step)
	{
	case 0:
		// After a crash: the last co-op game marked as stopped in the middle, the main menu must offer a report.
		if (!bSpikeCrashAsked)
		{
			bSpikeCrashAsked = true;
			class'UR_Settings'.static.SetSharedGameRunning("mission (automated test)");
			Spike.bLastGameChecked = false;
			return;
		}
		if (!bSpikeCrashChecked)
		{
			Dialog = UIDialogueBox(class'UR_BugReport'.static.GetPres().ScreenStack.GetScreen(class'UIDialogueBox'));
			if ((Dialog == none || !Dialog.ShowingDialog()) && WaitTime < 15)
				return;
			bSpikeCrashChecked = true;
			Check(Dialog != none && Dialog.ShowingDialog() && Spike.LastGameStopped == "mission (automated test)" && class'UR_Settings'.default.SharedGameRunning == "",
				"report: at launch, the last co-op game stopped in the middle: a report is offered (" $ Spike.LastGameStopped $ ")");
			if (Dialog != none && Dialog.ShowingDialog())
				Dialog.OnCancel();
			NextPhase();
			return;
		}
		if (WaitTime < 5 || !`ONLINEEVENTMGR.bHasProfileSettings)
			return;
		SaveID = `ONLINEEVENTMGR.SaveNameToID(SaveFile);
		if (SaveID < 0)
		{
			Fail("report spike: save '" $ SaveFile $ "' not found");
			Quit(2);
			return;
		}
		`ONLINEEVENTMGR.LoadGame(SaveID, OnHostSaveLoaded);
		Step = 1;
		NextPhase();
		return;
	case 1:
		if (`TACTICALRULES == none)
		{
			NextPhase();
			return;
		}
		if (WaitTime < 20)
			return;
		SpikeFrames = `XCOMHISTORY.GetNumGameStates();
		SpikeMap = class'UR_NetSpike'.static.GetPlotMapName();
		SpikePieces.Length = 0;
		class'UR_ReportHistory'.static.Capture(SpikePieces);
		if (!Check(SpikePieces.Length > 0, "report spike: the game serializes its history without a client (" $ SpikePieces.Length $ " pieces, "
			$ SpikeFrames $ " frames, map " $ SpikeMap $ ")"))
		{
			Quit(2);
			return;
		}
		class'UR_ReportHistory'.static.Serialize(SpikePieces, Bytes);
		Info("report spike: " $ Bytes.Length $ " bytes to send");
		SpikeLink = Runner.Spawn(class'UR_ReportLink');
		SpikeLink.Send("127.0.0.1", 8099, "/report", "application/octet-stream", Bytes);
		Step = 2;
		NextPhase();
		return;
	case 2:
		if (SpikeLink.ReportState != eURReport_Done && SpikeLink.ReportState != eURReport_Failed && WaitTime < 60)
			return;
		Check(SpikeLink.ReportState == eURReport_Done, "report spike: the bytes reached the test server over raw TCP (" $ SpikeLink.Result
			$ ", " $ SpikeLink.BodySent $ " bytes in " $ int(WaitTime) $ " s)");
		SpikeLink = none;
		// The real report, like the player: REPORT A BUG, the consent, the form, Confirm (to the test server).
		if (!ReportToWorker) // (else the real report server: -ReportToWorker)
		{
			class'UR_BugReport'.default.ReportHost = "127.0.0.1";
			class'UR_BugReport'.default.ReportPort = 8099;
		}
		class'UR_Settings'.static.SetReportConsent(false);
		Spike.LastReportResult = "";
		Spike.LastReportPicture = "";
		class'UR_BugReport'.static.Open();
		Step = 10;
		NextPhase();
		return;
	case 10:
		Dialog = UIDialogueBox(`PRES.ScreenStack.GetScreen(class'UIDialogueBox'));
		if (Dialog == none || !Dialog.ShowingDialog())
		{
			if (WaitTime > 10)
			{
				Fail("report: no consent window the first time");
				Step = 13;
			}
			return;
		}
		if (WaitTime < 3) // (a screenshot can show it)
			return;
		Pass("report: the first report asks for the player's consent");
		Dialog.OnAccept();
		Step = 11;
		NextPhase();
		return;
	case 11:
		Form = UIInputDialogue(`PRES.ScreenStack.GetFirstInstanceOf(class'UIInputDialogue'));
		if (Form == none || !Form.bIsInited)
		{
			if (WaitTime > 10)
			{
				Fail("report: no report form after the consent");
				Step = 13;
			}
			return;
		}
		if (WaitTime < 3) // (a screenshot can show it)
			return;
		Check(class'UR_Settings'.default.bReportConsent, "report: the consent is kept");
		Check(Form.m_CrashDumpCheck != none && Form.m_CrashDumpCheck.Checkbox.bChecked && Form.m_CrashDumpCheck.bIsVisible,
			"report: the form's box (I am still in the game...) is shown, checked in a game");
		Form.OnAccept();
		Step = 12;
		NextPhase();
		return;
	case 12:
		if (Spike.LastReportResult == "")
		{
			if (WaitTime > 60)
			{
				Fail("report: no answer to the report within 60 s");
				Step = 13;
			}
			return;
		}
		Check(InStr(Spike.LastReportResult, "sent OK") == 0, "report: sent with the game's history, the server answered (" $ Spike.LastReportResult
			$ ", " $ int(WaitTime) $ " s; " $ Spike.RecentLog.Length $ " log lines kept)");
		Check(InStr(Spike.LastReportPicture, "x") > 0 && InStr(Spike.LastReportPicture, "failed") < 0,
			"report: a picture of the game goes with it (" $ Spike.LastReportPicture $ ")");
		Step = 13;
		NextPhase();
		return;
	case 13:
		if (WaitTime < 3) // (the result window: a screenshot can show it)
			return;
		CloseDialogs(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()));
		class'UR_Settings'.static.SetReportConsent(false); // (the player's own choice, not the test's)
		class'UR_Log'.static.Add("AUTOTEST report spike: back to the main menu");
		Runner.ConsoleCommand("disconnect");
		Step = 3;
		NextPhase();
		return;
	case 3:
		if (`TACTICALRULES != none || class'UR_ShellListener'.static.FindBox() == none || WaitTime < 5)
			return;
		Spike.StartListening();
		Spike.bLoadMissionRequested = true;
		class'UR_ReportHistory'.static.Inject(SpikePieces);
		Step = 4;
		NextPhase();
		return;
	case 4:
		// the game reassembles the pieces (UR_NetSpike.OnReceiveHistory), then opens the map as a client
		if (!Spike.bIsSharedMissionClient)
		{
			if (WaitTime > 15)
			{
				Fail("report spike: the injected pieces were not taken as a received history (InGameData now " $ class'UR_NetSpike'.static.GetNetMgr().InGameData.Length $ ")");
				Quit(2);
			}
			return;
		}
		Pass("report spike: the injected history was received, the map opens (" $ `XCOMHISTORY.GetNumGameStates() $ " frames)");
		Step = 5;
		NextPhase();
		return;
	case 5:
		if (UR_ClientRuleset(`TACTICALRULES) == none || !UR_ClientRuleset(`TACTICALRULES).bInteractive)
		{
			if (WaitTime > 180)
			{
				Fail("report spike: the mission did not open from the injected history within 180 s");
				Quit(2);
			}
			return;
		}
		FramesNow = `XCOMHISTORY.GetNumGameStates();
		Check(FramesNow == SpikeFrames && class'UR_NetSpike'.static.GetPlotMapName() == SpikeMap,
			"report spike: the reported game reopened (" $ FramesNow $ " frames, map " $ class'UR_NetSpike'.static.GetPlotMapName() $ "; captured "
			$ SpikeFrames $ ", " $ SpikeMap $ ", in " $ int(WaitTime) $ " s)");
		Step = 6;
		NextPhase();
		return;
	case 6:
		if (WaitTime < 10) // (a screenshot can show it)
			return;
		class'UR_Log'.static.Add("AUTOTEST RESULT (" $ Role $ "): " $ NumPassed $ " passed, " $ NumFailed $ " failed, " $ int(Elapsed) $ " s");
		Quit(2);
		Step = 7;
		return;
	}
}

//---------------------------------------------------------------------------------------
// Camera recorder
//---------------------------------------------------------------------------------------

/// Every CAMERA_SAMPLE_INTERVAL: which camera types are on the stack, which ground point the view
/// looks at and the closest unit to it. Logged when the camera types change, or when the focus
/// moves by more than 4 tiles (at most once per second).
function RecordCamera()
{
	local XComTacticalController PC;
	local XComCamera Cam;
	local array<string> Known;
	local string Classes, Near;
	local vector CamLoc, Dir, Focus;
	local rotator CamRot;
	local float FloorZ;
	local XComGameState_Unit NearUnit;
	local bool bClassesChanged, bFocusMoved, bValidFocus;
	local int Idx;

	if (Elapsed < CamNextSample || CamLogLines >= CAMERA_MAX_LOG_LINES)
		return;
	CamNextSample = Elapsed + CAMERA_SAMPLE_INTERVAL;

	PC = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Cam = PC != none ? XComCamera(PC.PlayerCamera) : none;
	if (Cam == none || Cam.CameraStack == none)
		return;

	UpdateCameraTurn();

	Known = SplitString(CAMERA_CLASSES, ",");
	for (Idx = 0; Idx < Known.Length; ++Idx)
	{
		if (Cam.CameraStack.ContainsCameraOfClass(name(Known[Idx])))
			Classes $= (Classes == "" ? "" : "+") $ Repl(Known[Idx], "X2Camera_", "");
	}

	// Ground point under the center of the view (plane at the height of the selected unit).
	Cam.GetCameraViewPoint(CamLoc, CamRot);
	Dir = vector(CamRot);
	FloorZ = PC.ControllingUnitVisualizer != none ? PC.ControllingUnitVisualizer.Location.Z : 0.0;
	bValidFocus = Dir.Z < -0.05;
	if (bValidFocus)
		Focus = CamLoc + Dir * ((FloorZ - CamLoc.Z) / Dir.Z);

	bClassesChanged = Classes != CamLastClasses;
	bFocusMoved = bValidFocus && VSize2D(Focus - CamLastFocus) > 4 * TILE_SIZE && Elapsed - CamLastLogTime > 1.0;
	if (!bClassesChanged && !bFocusMoved)
		return;

	NearUnit = bValidFocus ? FindUnitNear(Focus, 6 * TILE_SIZE) : none;
	Near = NearUnit != none ? (NearUnit.GetFullName() $ " [" $ TeamName(NearUnit.GetTeam()) $ "]") : "nobody";
	if (!bCamTurnIsXCom && NearUnit != none && NearUnit.GetTeam() != eTeam_XCom && bFocusMoved)
		++CamEnemyTurnEnemyFocus;

	class'UR_Log'.static.Add("AUTOTEST CAMERA t=" $ int(Elapsed) @ "frame=" $ `XCOMHISTORY.GetCurrentHistoryIndex()
		@ "vis=" $ `XCOMVISUALIZATIONMGR.LastStateHistoryVisualized @ "turn=" $ CamTurnTeam
		@ "cams=[" $ Classes $ "]"
		@ "focus=" $ (bValidFocus ? ("(" $ int(Focus.X / TILE_SIZE) $ "," $ int(Focus.Y / TILE_SIZE) $ ")") : "none")
		@ "near=" $ Near @ "ctx=" $ DescribeFrame(`XCOMVISUALIZATIONMGR.LastStateHistoryVisualized));
	++CamLogLines;
	CamLastClasses = Classes;
	if (bValidFocus)
		CamLastFocus = Focus;
	CamLastLogTime = Elapsed;
}

/// Team of the player whose turn it is (latest turn begin in the history), recomputed when the history grows.
function UpdateCameraTurn()
{
	local XComGameStateHistory History;
	local XComGameState GameState;
	local XComGameStateContext_TacticalGameRule RuleContext;
	local XComGameState_Player PlayerState;
	local int Idx;

	History = `XCOMHISTORY;
	if (History.GetCurrentHistoryIndex() == CamLastHistoryIndex)
		return;
	CamLastHistoryIndex = History.GetCurrentHistoryIndex();
	for (Idx = CamLastHistoryIndex; Idx >= 0; --Idx)
	{
		GameState = History.GetGameStateFromHistory(Idx);
		RuleContext = GameState != none ? XComGameStateContext_TacticalGameRule(GameState.GetContext()) : none;
		if (RuleContext != none && RuleContext.GameRuleType == eGameRule_PlayerTurnBegin)
		{
			PlayerState = XComGameState_Player(History.GetGameStateForObjectID(RuleContext.PlayerRef.ObjectID));
			if (PlayerState != none)
			{
				CamTurnTeam = TeamName(PlayerState.TeamFlag);
				bCamTurnIsXCom = PlayerState.TeamFlag == eTeam_XCom;
			}
			return;
		}
	}
}

/// Short description of the context of a history frame (for the camera log).
static function string DescribeFrame(int HistoryIndex)
{
	local XComGameState GameState;

	if (HistoryIndex < 0)
		return "none";
	GameState = `XCOMHISTORY.GetGameStateFromHistory(HistoryIndex);
	if (GameState == none || GameState.GetContext() == none)
		return "none";
	return Left(GameState.GetContext().SummaryString(), 90);
}

/// (dev) True while an automated test runs: the visualization overrides then log their decisions.
static function bool TraceEnabled()
{
	local UR_AutoTest Test;

	Test = class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest();
	return Test != none && Test.bActive;
}

static function XComGameState_Unit FindUnitNear(vector Point, float MaxDist)
{
	local XComGameState_Unit Unit, Best;
	local XGUnit Visualizer;
	local float Dist, BestDist;

	BestDist = MaxDist;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!Unit.IsAlive() || Unit.bRemovedFromPlay || Unit.GetMyTemplate().bIsCosmetic)
			continue;
		Visualizer = XGUnit(Unit.GetVisualizer());
		if (Visualizer == none)
			continue;
		Dist = VSize2D(Visualizer.Location - Point);
		if (Dist < BestDist)
		{
			BestDist = Dist;
			Best = Unit;
		}
	}
	return Best;
}

static function string TeamName(ETeam Team)
{
	return Repl(string(Team), "eTeam_", "");
}

function Quit(float Delay)
{
	// the test leaves its co-op game in the middle: not a crash for the player's next launch (UR_BugReport)
	class'UR_BugReport'.static.QuitClicked();
	bQuitting = true;
	QuitDelay = Delay;
}

function NextPhase()
{
	WaitTime = 0;
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

function HostTick()
{
	local XComGameStateNetworkManager NetMgr;
	local int SaveID, NumLobby;

	ClientLogReportTick();
	if (PincerFlank && HostPincerFlankTick())
		return;

	if (MissionEnd && bShared)
	{
		HostMissionEndTick();
		return;
	}
	if (FromAvenger && bLoadRequested && AvStep != 3 && `TACTICALRULES == none
		&& XComHQPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres) != none)
	{
		AvengerLaunchTick();
		return;
	}
	if (`TACTICALRULES == none)
	{
		// Main menu: host with the HOST button of the co-op box (UR_ShellListener), wait for the clients to join the
		// session, then load the test save like a player would. In the mission, UR_HostTacticalListener must share it
		// by itself. -HostInMission: load the save first, then URHost in the mission (the clients join it there).
		if (!bHosting && !HostInMission && WaitTime > 5 && `ONLINEEVENTMGR.bHasProfileSettings && class'UR_ShellListener'.static.FindBox() != none)
		{
			bHosting = true;
			Info("host: IsMultiPlayerGame before hosting = " $ `XENGINE.IsMultiPlayerGame());
			if (!Check(class'UR_ShellListener'.static.FindBoxButton('UR_HostButton') != none && class'UR_ShellListener'.static.FindBoxButton('UR_JoinButton') != none
				&& class'UR_ShellListener'.static.FindBoxButton('UR_LeaveButton') == none, "host: the main menu box has HOST and JOIN, no LEAVE"))
			{
				Quit(2);
				return;
			}
			class'UR_ShellListener'.static.FindBoxButton('UR_HostButton').OnClickedDelegate(class'UR_ShellListener'.static.FindBoxButton('UR_HostButton'));
			Check(GetSpike().bHostingServer && class'UR_ShellListener'.static.FindBoxButton('UR_LeaveButton') != none
				&& class'UR_ShellListener'.static.FindBoxButton('UR_HostButton') == none, "host: HOST opens the session, the box shows LEAVE");
			Info("host: IsMultiPlayerGame after CreateServer = " $ `XENGINE.IsMultiPlayerGame());
			NextPhase();
			return;
		}
		NumLobby = class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY);
		if (!bLoadRequested && (HostInMission ? (WaitTime > 5 && `ONLINEEVENTMGR.bHasProfileSettings)
			: (bHosting && ((NumLobby >= NumClients && class'UR_Players'.static.GetStateAge(NumLobby) > 2 && ShowsEveryPing(NumClients)) || WaitTime > 180))))
		{
			bLoadRequested = true;
			if (!HostInMission)
			{
				Check(NumLobby == NumClients && GetSpike().PlayerStates.Length == NumClients + 1,
					"host: the " $ NumClients $ " client(s) joined the session on the main menu, players 2 to " $ (NumClients + 1) $ " (" $ NumLobby $ " joined)");
				Check(ShowsEverySlot(class'UR_ShellListener'.static.GetShownRoster(), NumClients + 1),
					"host: the box lists the players, each in its colour (" $ class'UR_ShellListener'.static.GetShownRoster() $ ")");
				Check(ShowsEveryPing(NumClients), "host: every client's latency measured and shown in the box (" $ class'UR_Latency'.static.ReportText() $ ")");
				CheckRightsWindow();
				CheckTweaksWindow();
			}
			SaveID = `ONLINEEVENTMGR.SaveNameToID(SaveFile);
			class'UR_Log'.static.Add("AUTOTEST host: loading '" $ SaveFile $ "' (id " $ SaveID $ ")");
			if (SaveID < 0)
			{
				Fail("host: save '" $ SaveFile $ "' not found");
				Quit(2);
				return;
			}
			if (FromAvenger) // #136: a card an uninstalled mod left (the decks are kept while a save loads)
				class'X2CardManager'.static.GetCardManager().AddCardToDeck('ExperimentalAmmoRewards', MISSING_AMMO_CARD);
			`ONLINEEVENTMGR.LoadGame(SaveID, OnHostSaveLoaded);
			NextPhase();
		}
		return;
	}

	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	if (MindControl && bQuicksaveTested)
		HostMindControlTick();
	if (Player2Losses > 0 && RandomPlay == 0) // (random play: the client does not come back, UR_TestRandom.CheckLost)
	{
		HostReconnectTick();
		return;
	}
	if (!bMissionReady)
	{
		// A mission launched from the Avenger waits for a key at the end of the loading screen ("press any key"):
		// the ruleset waits for this flag, set by the key (UIDropshipHUD.OnUnrealCommand).
		if (FromAvenger && Elapsed - NetLogTime > 10)
		{
			NetLogTime = Elapsed;
			Info("host: waiting for the mission to start: ruleset state " $ `TACTICALRULES.GetStateName() $ ", continue flag "
				$ class'WorldInfo'.static.GetWorldInfo().bContinueToSeamlessTravelDestination $ ", paused " $ (class'WorldInfo'.static.GetWorldInfo().Pauser != none)
				$ ", movie " $ class'XComEngine'.static.IsAnyMoviePlaying() $ " (loading movie " $ class'XComEngine'.static.IsLoadingMoviePlaying() $ ")");
		}
		// The loading screen of a mission launched from the Avenger loops a movie until a key ("press any key"): the
		// ruleset waits for it to stop (X2TacticalGameRuleset.CreateTacticalGame). Stop it like the key.
		if (FromAvenger && WaitTime > 20 && class'XComEngine'.static.IsAnyMoviePlaying() && !class'XComEngine'.static.IsLoadingMoviePlaying()
			&& `TACTICALRULES.GetStateName() == 'CreateTacticalGame')
		{
			Info("host: the loading screen's movie still plays, stopped like a key press");
			`XENGINE.StopCurrentMovie();
			WaitTime = 0;
		}
		if (FromAvenger && !class'WorldInfo'.static.GetWorldInfo().bContinueToSeamlessTravelDestination && WaitTime > 5)
		{
			Info("host: end of the loading screen, a key pressed to start the mission");
			class'WorldInfo'.static.GetWorldInfo().bContinueToSeamlessTravelDestination = true;
		}
		// a mod's help window at the start of the mission keeps the visualizer busy: the mission would never be shared
		if (!bHelpBoxOpened && WaitTime > 3 && `TACTICALRULES.GetStateName() == 'TurnPhase_UnitActions')
			CloseHelpWindow(`PRES);
		if (ModAbilities && !bAbilitiesPrepared)
		{
			// alone in the mission, before hosting: the soldiers remade with the mod's classes
			if (WaitTime < 5 || `TACTICALRULES.GetStateName() != 'TurnPhase_UnitActions' || class'XComGameStateVisualizationMgr'.static.VisualizerBusy())
				return;
			bAbilitiesPrepared = GetAbilities().PrepareTick();
			return;
		}
		if (HostInMission && !bHelpBoxOpened && `TACTICALRULES.GetStateName() == 'TurnPhase_UnitActions'
			&& !class'XComGameStateVisualizationMgr'.static.VisualizerBusy() && WaitTime > 3)
		{
			// Like the "first time" help windows of a campaign save (playtest): open before the players join, the share
			// must not wait for its click (its visualization keeps the visualizer busy).
			bHelpBoxOpened = true;
			class'XComGameStateContext_TutorialBox'.static.AddModalTutorialBoxToHistoryExplicit("Autotest", "A help window open on the host");
			Info("host: a help window opened before hosting");
			return;
		}
		if (`TACTICALRULES.GetStateName() == 'TurnPhase_UnitActions' && WaitTime > 3
			&& (bHelpBoxOpened ? `PRES.IsTutorialBoxShown() : !class'XComGameStateVisualizationMgr'.static.VisualizerBusy()))
		{
			bMissionReady = true;
			if (HostInMission)
			{
				// Like URHost typed in a mission loaded from a save: the players who join get the mission.
				Check(GetSpike().Host(0) && GetSpike().bHostingServer, "host: URHost in the mission opens a session");
			}
			class'UR_Log'.static.Add("AUTOTEST host: mission ready (hosting " $ (HostInMission ? "from the mission" : "since the main menu") $ ")");
			BuyPairProgrammingForHack();
			CheckRuleOverrides();
			Check(IsOurModEntryCached(), "host: our mod entry found in the event manager's list (FindNetSpike without a copy, 2.0 #78)");
			Check(class'UR_Session'.static.IsCoopHostActive(), "host: co-op session active in the mission (solo rules restored)");
			if (FromAvenger)
			{
				// A new mission: created with the server closed (UR_HostRuleset), like a solo game: aliens placed.
				Check(GetSpike().NumServerSuspends > 0 && !GetSpike().bServerSuspended,
					"host: the server was closed while the new mission was created, then opened again (" $ GetSpike().NumServerSuspends $ ")");
				Check(CountAliens() > 0, "host: the new mission has enemies (" $ CountAliens() $ "; units by team: " $ TeamCounts() $ ")");
				CheckEnemyHPBonus("host");
	CheckPincer("host");
			}
			NextPhase();
		}
	}
	else if (LeaveAtReady)
	{
		// (the player left while its READY was waited for: the mission is ours alone)
		if (WaitTime < 6)
			return;
		Check(GetSpike().bHostingServer && class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING) == 0 && CountSoldiersOf(class'UR_Players'.const.HOST_SLOT) == CountSoldiersOf(-1),
			"host: alone in the mission after the player left, every soldier ours (" $ CountSoldiersOf(class'UR_Players'.const.HOST_SLOT) $ " of " $ CountSoldiersOf(-1) $ "), the session still open");
		Finish();
	}
	else if (!bShared)
	{
		// The players in the session get the mission by themselves (UR_NetSpike.HostAutoShare): no button.
		if (GetSpike().bOwnershipSet)
		{
			// (#143: not before, every soldier would be the host's, with no other player's to come near of)
			if (FromAvenger || (CountSoldiersOf(class'UR_Players'.const.HOST_SLOT) > 0 && CountSoldiersOf(1) > 0)) // (a save made in a co-op mission)
				CheckMilitia();
			bShared = true;
			NumSharedClients = class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING);
			Check(NumSharedClients > 0 && class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY) == 0,
				"host: the players of the session are loading the mission (" $ NumSharedClients $ ")");
			Pass("host: the mission was shared automatically after " $ int(WaitTime) $ " s (connections: " $ NetMgr.Connections.Length $ ")");
			Info("host: IsMultiPlayerGame with a client connected = " $ `XENGINE.IsMultiPlayerGame() $ ", NetMode=" $ class'WorldInfo'.static.GetWorldInfo().NetMode);
			CheckSquadOnMap("host");
			if (FromAvenger)
				Check(NumPlannedForClient > 0 && CountSoldiersOf(1) == NumPlannedForClient,
					"host: the mission starts with the split planned on the squad screen (" $ CountSoldiersOf(1) $ " soldier(s) to player 2, " $ NumPlannedForClient $ " planned)");
			else
				Check(CountSoldiersOf(class'UR_Players'.const.HOST_SLOT) == CountSoldiersOf(-1) && CountSoldiersOf(-1) > 0,
					"host: every soldier is the host's when the mission is shared (" $ CountSoldiersOf(class'UR_Players'.const.HOST_SLOT) $ " of " $ CountSoldiersOf(-1) $ ")");
			Check(GetSpike().bWaitForPlayers, "host: the host waits for the players at the first share");
			if (bHelpBoxOpened && `PRES.ScreenStack.GetFirstInstanceOf(class'UITutorialBox') != none)
			{
				Pass("host: the mission was shared with the help window still open");
				`PRES.ScreenStack.GetFirstInstanceOf(class'UITutorialBox').CloseScreen();
			}
			else if (bHelpBoxOpened)
				Fail("host: the help window was not open any more at the share");
			NextPhase();
		}
		else if (WaitTime > (HostInMission ? 300 : 60))
		{
			Fail("host: the mission was not shared after " $ int(WaitTime) $ " s");
			Finish();
		}
	}
	else if (ModAbilities)
		GetAbilities().HostTick(XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()));
	else if (!bCheckedWaitScreen)
	{
		if (WaitTime < 2)
			return;
		bCheckedWaitScreen = true;
		Check(class'UR_UIWaitPlayers'.static.FindScreen() != none || class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING) == 0,
			"host: the wait screen is shown while the players load (" $ class'UR_UIWaitPlayers'.static.LoadingPlayersText() $ ")");
		NextPhase();
	}
	else if (!bQuicksaveTested)
	{
		if (CoopStep == 0)
		{
			// Once every client is in the mission (the resend must reach synchronized clients, not loading ones).
			if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) < NumClients && WaitTime < 300)
				return;
			if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING) > 0
				|| class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY) > 0)
			{
				AllSyncedTime = 0;
				return;
			}
			if (AllSyncedTime == 0)
				AllSyncedTime = Elapsed;
			if (Elapsed - AllSyncedTime < 2)
				return;
			Check(class'UR_UIWaitPlayers'.static.FindScreen() == none && !GetSpike().bWaitForPlayers, "host: the wait screen closed once every player is in the mission");
			Check(class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) == NumClients,
				"host: the " $ NumClients $ " client(s) are synchronized (" $ class'UR_Players'.static.DescribeStates() $ ")");
			// The pause menu's Co-op screen: the host gives the soldiers (several frames: HostCoopTick).
			CoopStep = 1;
			CoopTime = Elapsed;
		}
		if (!HostCoopTick())
			return;
		// F5 during the session (solo rule restored by UR_AutosaveMgr). Overwrites the quicksave slot.
		bQuicksaveTested = true;
		// Every client synchronized (state READY): the host must still not select their soldiers.
		Info("host: player states " $ class'UR_Players'.static.DescribeStates());
		CheckHostOwnership();
		Check(UR_AutosaveMgr(`AUTOSAVEMGR) != none, "rules: the autosave manager is UR_AutosaveMgr (" $ `AUTOSAVEMGR.Class.Name $ ")");
		`AUTOSAVEMGR.DoQuicksave(OnHostQuicksave);
		// Multiplayer study: a synchronized client receives the full history again (what a reconnection does to
		// the other clients); the client's scenario must go on normally.
		Info("host: full history sent again to the synchronized clients");
		GetSpike().ResendFullHistory();
	}
	else if (AllClientsReady() && !class'UR_TurnSync'.static.IsReady(0) && !bHostEndedTurn)
	{
		// Work item 3: every client is ready; the host plays its End turn button 2 s later (the screen is updated).
		if (AllClientsReadyTime == 0)
			AllClientsReadyTime = Elapsed;
		if (Elapsed - AllClientsReadyTime > 2)
		{
			bHostEndedTurn = true;
			Check(class'UR_TurnSync'.static.CheckXComTurn() == "", "host: still the XCOM turn while the client waits");
			Check(CountUnitsWithActionPoints(false) == 0, "host: the soldiers of the ready clients have no action points left ("
				$ CountUnitsWithActionPoints(false) $ " with some)");
			Check(CountUnitsWithActionPoints(true) > 0, "host: the host's soldiers still have their action points");
			Check(ShowsEveryReadyClient(class'UR_TurnStatusListener'.static.GetShownText()),
				"host: the screen says who is ready, each in its colour (" $ class'UR_TurnStatusListener'.static.GetShownText() $ ")");
			SubmitNoiseAlert();
			XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).PerformEndTurn(ePlayerEndTurnType_PlayerInput);
			Info("host: End turn pressed (every client ready)");
			NextPhase();
		}
	}
	else if (!bHostEndedTurn)
		AllClientsReadyTime = 0; // a client took its End turn back (#24): 2 s again once all are ready
}

/// Host, once player 2's connection closed: the host takes its soldiers, then it comes back (client scenario
/// step 30) and the mission is shared again. The test ends once every client is done (NumClients + 1 closes).
function UR_TestAbilities GetAbilities()
{
	if (Abilities == none)
	{
		if (RandomPlay > 0)
			Abilities = new class'UR_TestRandom';
		else
			Abilities = new class'UR_TestAbilities';
		Abilities.Test = self;
	}
	return Abilities;
}

/// Its messages between the two games (UR_NetSpike).
function OnAbilitiesCommand(string Command, array<byte> Params)
{
	if (!ModAbilities)
		return;
	if (Command == class'UR_TestAbilities'.const.CMD_ORDER)
		GetAbilities().OnOrder(Params);
	else
		GetAbilities().OnAnswer(Params);
}

function HostReconnectTick()
{
	local array<XComGameState_Unit> Units;
	local int Idx, UnitOwner, NumWrong, NumHeld;

	if (!bCheckedPartnerAway && Player2Losses == 1)
	{
		bCheckedPartnerAway = true;
		Check(class'UR_Players'.static.GetState(1) == class'UR_Players'.const.STATE_AWAY || class'UR_Players'.static.GetState(1) == class'UR_Players'.const.STATE_RETURNING,
			"host: player 2 is away after its connection closed (roll call, state " $ class'UR_Players'.static.GetState(1) $ ")");
		// The host controls its soldiers and those of the absent players, not those of the players still there.
		class'UR_NetSpike'.static.GetXComUnits(Units);
		for (Idx = 0; Idx < Units.Length; ++Idx)
		{
			UnitOwner = class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID);
			if (class'UR_Ownership'.static.IsLocallyControlled(Units[Idx].ObjectID)
				!= (UnitOwner == class'UR_Players'.const.HOST_SLOT || !class'UR_Players'.static.IsPresent(UnitOwner)))
				++NumWrong;
			else if (UnitOwner == 1)
				++NumHeld;
		}
		// (ModAbilities: the soldiers change hands for each use, all may be the host's at the end)
		Check(NumWrong == 0 && (NumHeld > 0 || ModAbilities), "host: the host controls player 2's soldiers while it is away, and not those of the players still there ("
			$ NumHeld $ " held, " $ NumWrong $ " wrong, " $ Units.Length $ " soldiers)");
	}
	if (!bCheckedReshare && Player2Losses == 1 && GetSpike().NumReshares > 0)
	{
		bCheckedReshare = true;
		Pass("host: the mission was shared again with the reconnected client after " $ int(WaitTime) $ " s");
		Check(class'UR_Players'.static.IsPresent(1), "host: player 2 is back");
		CheckHostOwnership();
	}
	if (!bCheckedReshare && WaitTime > 240)
	{
		Fail("host: the client did not come back within 240 s");
		Finish();
		return;
	}
	// The end: every client gone (player 2 a second time, the latecomers once they played), 120 s at most after
	// the clients of the start are gone.
	if (bCheckedReshare && Player2Losses >= 2 && class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AWAY) >= NumClients)
	{
		if (AllGoneTime == 0)
			AllGoneTime = Elapsed;
		if ((GetSpike().NumLateJoins >= NumLatecomers + (HostInMission ? NumClients - NumSharedClients : 0)
				&& CountClientsInSession() == 0) || Elapsed - AllGoneTime > 120)
		{
			Check(GetSpike().NumLateJoins >= NumLatecomers, "host: every latecomer got the mission while it was already shared ("
				$ GetSpike().NumLateJoins $ " late join(s), " $ NumLatecomers $ " latecomer(s))");
			Check(CountClientsInSession() == 0, "host: every client is gone (" $ class'UR_Players'.static.DescribeStates() $ ")");
			class'UR_Log'.static.Add("AUTOTEST host: every client gone, end of the test");
			Finish();
		}
	}
}

/// Host: the gameplay rule overrides (UR_AbilityToHitCalc_*, UR_Effect_*) must be the objects actually
/// used by the ability templates, otherwise the solo rules are not restored.
function CheckRuleOverrides()
{
	CheckAbilityObjects('StandardShot');
	CheckAbilityObjects('SniperStandardFire');
	CheckAbilityObjects('PistolStandardShot');
	CheckAbilityObjects('ThrowGrenade');
	CheckAbilityObjects('Suppression');
	CheckAbilityObjects('SKULLJACKAbility');
	CheckAbilityObjects('Shadowbind');
	CheckOverwatchVisualization('Overwatch');
	CheckOverwatchVisualization('PistolOverwatch');
	CheckSyncVisualizations();
	CheckFramingWrapper();
	CheckFinalizeHackRule('FinalizeHack');
	CheckFinalizeHackRule('FinalizeIntrusion');
	Check(UR_HostRuleset(`TACTICALRULES) != none, "rules: the host's ruleset is UR_HostRuleset (" $ `TACTICALRULES.Class.Name $ ")");
}

function CheckAbilityObjects(name TemplateName)
{
	local X2AbilityTemplate Template;
	local X2Effect Effect;
	local string Objects;
	local bool bBaseClassLeft;

	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(TemplateName);
	if (Template == none)
	{
		Info("rules: no ability template " $ TemplateName);
		return;
	}
	if (Template.AbilityToHitCalc != none)
	{
		Objects = "hit calc " $ Template.AbilityToHitCalc.Class.Name;
		bBaseClassLeft = bBaseClassLeft || IsReplacedBaseClass(Template.AbilityToHitCalc.Class.Name);
	}
	foreach Template.AbilityTargetEffects(Effect)
	{
		Objects $= ", effect " $ Effect.Class.Name;
		bBaseClassLeft = bBaseClassLeft || IsReplacedBaseClass(Effect.Class.Name);
	}
	foreach Template.AbilityMultiTargetEffects(Effect)
	{
		Objects $= ", multi effect " $ Effect.Class.Name;
		bBaseClassLeft = bBaseClassLeft || IsReplacedBaseClass(Effect.Class.Name);
	}
	Check(!bBaseClassLeft, "rules: " $ TemplateName $ " uses the mod's classes (" $ Objects $ ")");
}

function CheckOverwatchVisualization(name TemplateName)
{
	local X2AbilityTemplate Template;
	local delegate<X2AbilityTemplate.BuildVisualizationDelegate> OurFn;
	local int Idx;

	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(TemplateName);
	if (Template == none)
	{
		Info("rules: no ability template " $ TemplateName);
		return;
	}
	OurFn = class'UR_Visualizations'.static.OverwatchAbility_BuildVisualization;
	// wrapped by the framing wrapper (UR_Visualizations.WrapFramingTemplates): the original it keeps
	Idx = GetSpike().FramingTemplateNames.Find(TemplateName);
	Check(Idx != INDEX_NONE ? GetSpike().FramingHolders[Idx].OriginalIsOverwatchCopy() : Template.BuildVisualizationFn == OurFn,
		"rules: " $ TemplateName $ " uses the mod's overwatch visualization");
}

/// Framing of the abilities of units the client does not see: visualizations wrapped (UR_Visualizations).
function CheckFramingWrapper()
{
	local X2AbilityTemplate Template;
	local delegate<X2AbilityTemplate.BuildVisualizationDelegate> WrapperFn;

	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate('StandardShot');
	WrapperFn = class'UR_Visualizations'.static.CoopFraming_BuildVisualization;
	Check(GetSpike().FramingTemplateNames.Length > 100 && Template != none && Template.BuildVisualizationFn == WrapperFn,
		"rules: ability visualizations wrapped for the client's framing (" $ GetSpike().FramingTemplateNames.Length $ " templates, StandardShot included)");
}

/// The hack reward rule must be the mod's copy (it finds UR_UIHackingScreen, see UR_AbilityRules).
function CheckFinalizeHackRule(name TemplateName)
{
	local X2AbilityTemplate Template;
	local delegate<X2AbilityTemplate.BuildNewGameStateDelegate> OurFn;

	OurFn = class'UR_AbilityRules'.static.FinalizeHackAbility_BuildGameState;
	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(TemplateName);
	if (Template != none && Template.BuildNewGameStateFn != OurFn && InStr(class'UR_ContentCheck'.static.LocalMods(), "|") >= 0)
	{
		// (#28: another mod's rule, run with our screen's values once the screen opens, UR_AbilityRules.KeepOtherModRule)
		Info("rules: " $ TemplateName $ " has another mod's hack rule");
		return;
	}
	Check(Template != none && Template.BuildNewGameStateFn == OurFn, "rules: " $ TemplateName $ " uses the mod's hack reward rule");
}

/// The 4 "sync" visualizations (rebuilt on load) must be the mod's copies (UR_Visualizations).
function CheckSyncVisualizations()
{
	local X2AbilityTemplateManager Manager;
	local delegate<X2AbilityTemplate.BuildVisualizationSyncDelegate> OurFn;
	local X2AbilityTemplate Template;

	Manager = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager();

	OurFn = class'UR_Visualizations'.static.BlazingPinionsStage1_BuildVisualizationSync;
	Template = Manager.FindAbilityTemplate('BlazingPinionsStage1');
	Check(Template != none && Template.BuildAppliedVisualizationSyncFn == OurFn, "rules: BlazingPinionsStage1 uses the mod's sync visualization");

	OurFn = class'UR_Visualizations'.static.PsiBombStage1_BuildAffectedVisualization;
	Template = Manager.FindAbilityTemplate('PsiBombStage1');
	Check(Template != none && Template.BuildAffectedVisualizationSyncFn == OurFn, "rules: PsiBombStage1 uses the mod's sync visualization");

	OurFn = class'UR_Visualizations'.static.DimensionalRift1_BuildAffectedVisualization;
	Template = Manager.FindAbilityTemplate('PsiDimensionalRiftStage1');
	Check(Template != none && Template.BuildAffectedVisualizationSyncFn == OurFn, "rules: PsiDimensionalRiftStage1 uses the mod's sync visualization");

	OurFn = class'UR_Visualizations'.static.Cocoon_BuildVisualizationSyncDelegate;
	Template = Manager.FindAbilityTemplate('CocoonGestationTimeStage1');
	Check(Template != none && Template.BuildAffectedVisualizationSyncFn == OurFn, "rules: CocoonGestationTimeStage1 uses the mod's sync visualization");
}

/// A base game class that the mod replaces (its instance should have been created as the mod class).
static function bool IsReplacedBaseClass(name ClassName)
{
	return ClassName == 'X2AbilityToHitCalc_StandardAim' || ClassName == 'X2AbilityToHitCalc_StasisLance'
		|| ClassName == 'X2Effect_Suppression' || ClassName == 'X2Effect_SpawnShadowbindUnit';
}

/// Host, every client synchronized: the pause menu's Co-op entry opens the Co-op screen; the test gives the soldiers
/// with it (clicks, like the host would), following ComputeAutomaticSplit, then checks a change during the mission
/// (a host soldier to player 2 and back), and closes everything. One step per call; true once done.
function bool HostCoopTick()
{
	local XComPlayerController PC;
	local UR_UICoopScreen Screen;
	local UIPauseMenu Menu;
	local int Idx;

	if (Elapsed - CoopTime < 0.6)
		return false;
	CoopTime = Elapsed;
	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	switch (CoopStep)
	{
	case 1:
		XComPresentationLayer(PC.Pres).UIPauseMenu();
		CoopStep = 2;
		return false;
	case 2:
		Menu = class'UR_PauseMenuListener'.static.FindMenu();
		Idx = class'UR_PauseMenuListener'.static.FindCoopItemIndex();
		if (!Check(Menu != none && Idx >= 0, "host: the pause menu has a Co-op entry (item " $ Idx $ ")"))
		{
			CoopStep = 4;
			return false;
		}
		// Second, after "Return to game"; the game's entries after it keep their action (indices moved down).
		Check(Idx == class'UR_PauseMenuListener'.const.COOP_ITEM_POSITION && Menu.m_optReturnToGame == 0 && Menu.m_optSave == Idx + 1
			&& Menu.MAX_OPTIONS == Menu.List.ItemCount,
			"host: the Co-op entry is second in the pause menu, the game's entries moved down (save: " $ Menu.m_optSave $ ", " $ Menu.MAX_OPTIONS $ " entries)");
		Menu.List.OnItemClicked(Menu.List, Idx); // a click on it
		CoopStep = 3;
		return false;
	case 3:
		Screen = class'UR_UICoopScreen'.static.FindScreen();
		if (Check(Screen != none, "host: the Co-op entry opens the Co-op screen"))
		{
			Check(ShowsEverySlot(Screen.GetPlayersShown(), NumClients + 1), "host: the Co-op screen lists the players, each in its colour (" $ Screen.GetPlayersShown() $ ")");
			AssignWithCoopScreen(Screen);
			CheckReassignDuringMission(Screen);
		}
		CoopStep = 4;
		return false;
	case 4:
		Screen = class'UR_UICoopScreen'.static.FindScreen();
		if (Screen != none)
			Screen.CloseScreen();
		Menu = class'UR_PauseMenuListener'.static.FindMenu();
		if (Menu != none)
			Menu.OnUCancel();
		CoopStep = 5;
		return false;
	case 5:
		Check(class'UR_UICoopScreen'.static.FindScreen() == none && class'UR_PauseMenuListener'.static.FindMenu() == none, "host: the Co-op screen and the pause menu closed");
		CoopStep = 6;
		return true;
	}
	return true;
}

/// The test gives the soldiers with the Co-op screen, following ComputeAutomaticSplit.
function AssignWithCoopScreen(UR_UICoopScreen Screen)
{
	local array<int> UnitIDs, Owners;
	local UIButton Button;
	local int Idx, Clicks, NumWrong;
	local string Texts;

	class'UR_Ownership'.static.ComputeAutomaticSplit(UnitIDs, Owners);
	for (Idx = 0; Idx < UnitIDs.Length; ++Idx)
	{
		for (Clicks = 0; Clicks < 5 && class'UR_Ownership'.static.GetOwner(UnitIDs[Idx]) != Owners[Idx]; ++Clicks)
		{
			Button = Screen.FindSoldierButton(UnitIDs[Idx]);
			if (Button == none)
				break;
			Button.OnClickedDelegate(Button);
		}
		if (class'UR_Ownership'.static.GetOwner(UnitIDs[Idx]) != Owners[Idx]
			|| InStr(Screen.GetOwnerShown(UnitIDs[Idx]), class'UR_Players'.static.SlotHtmlColor(Owners[Idx])) < 0)
			++NumWrong;
		Texts $= (Texts == "" ? "" : ", ") $ UnitIDs[Idx] $ "=" $ Owners[Idx];
	}
	Check(UnitIDs.Length > 0 && NumWrong == 0, "host: soldiers given with the Co-op screen, owner shown in the player's colour (" $ Texts $ ", " $ NumWrong $ " wrong)");
}

/// A host soldier is given to player 2 (no longer controlled by the host, table sent), then back to the host.
function CheckReassignDuringMission(UR_UICoopScreen Screen)
{
	local array<XComGameState_Unit> Units;
	local UIButton Button;
	local int Idx, UnitID, NumSentBefore, Clicks;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length && UnitID == 0; ++Idx)
	{
		if (class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID) == class'UR_Players'.const.HOST_SLOT)
			UnitID = Units[Idx].ObjectID;
	}
	if (UnitID == 0)
	{
		Info("host: no soldier of the host, reassignment during the mission not tested");
		return;
	}
	Button = Screen.FindSoldierButton(UnitID);
	if (!Check(Button != none, "host: the Co-op screen has a button per soldier"))
		return;
	NumSentBefore = GetSpike().NumTablesSent;
	Button.OnClickedDelegate(Button);
	Check(class'UR_Ownership'.static.GetOwner(UnitID) == 1 && !class'UR_Ownership'.static.IsLocallyControlled(UnitID),
		"host: during the mission, a click gives the host's soldier to player 2 (no longer controlled by the host)");
	for (Clicks = 0; Clicks < 4 && class'UR_Ownership'.static.GetOwner(UnitID) != class'UR_Players'.const.HOST_SLOT; ++Clicks)
		Screen.FindSoldierButton(UnitID).OnClickedDelegate(Screen.FindSoldierButton(UnitID));
	Check(class'UR_Ownership'.static.GetOwner(UnitID) == class'UR_Players'.const.HOST_SLOT && GetSpike().NumTablesSent > NumSentBefore,
		"host: given back to the host, the table sent to the players at each change (" $ (GetSpike().NumTablesSent - NumSentBefore) $ " sends)");
}

/// Soldiers of a player (-1: every living XCOM soldier).
/// The soldiers whose stored player (the campaign's plan, UR_Ownership.GetStoredPlayerId) is this one.
static function int CountStoredFor(array<XComGameState_Unit> Units, string PlayerId)
{
	local XComGameState_Unit Unit;
	local int Idx, Count;

	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Units[Idx].ObjectID)); // the latest state
		if (Unit != none && PlayerId != "" && class'UR_Ownership'.static.GetStoredPlayerId(Unit) == PlayerId)
			++Count;
	}
	return Count;
}

/// The Avenger's crew (campaign), empty out of a campaign.
static function GetCrewUnits(out array<XComGameState_Unit> Units)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local int Idx;

	Units.Length = 0;
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
		return;
	for (Idx = 0; Idx < XComHQ.Crew.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Crew[Idx].ObjectID));
		if (Unit != none)
			Units.AddItem(Unit);
	}
}

/// The crew's soldier of this rank in the crew list (the same on every side: the histories are the same), none if fewer.
static function XComGameState_Unit CrewSoldier(int Index)
{
	local array<XComGameState_Unit> Units;
	local int Idx, Count;

	GetCrewUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (!Units[Idx].IsSoldier())
			continue;
		if (Count == Index)
			return Units[Idx];
		++Count;
	}
	return none;
}

/// The first soldier of the crew that belongs to this player (UR_Ownership.OwnerSlotOf), none if none.
/// Client: a soldier of the crew that is not ours (UR_StrategyClientListener.IsOwnSoldier: the one the armory greys).
static function XComGameState_Unit CrewSoldierNotOurs()
{
	local array<XComGameState_Unit> Units;
	local int Idx;

	GetCrewUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (Units[Idx].IsSoldier() && !class'UR_StrategyClientListener'.static.IsOwnSoldier(Units[Idx].ObjectID))
			return Units[Idx];
	}
	return none;
}

static function XComGameState_Unit CrewSoldierOf(int Slot, optional int ExceptID)
{
	local array<XComGameState_Unit> Units;
	local int Idx;

	GetCrewUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (Units[Idx].IsSoldier() && Units[Idx].ObjectID != ExceptID && class'UR_Ownership'.static.OwnerSlotOf(Units[Idx].ObjectID) == Slot)
			return Units[Idx];
	}
	return none;
}

/// Level 3, step 4 (client on the Avenger): renames the soldier like a screen does, a change container submitted to
/// the ruleset (UR_StrategyClientRuleset: forwarded to the host if the soldier is ours, else blocked).
static function SubmitNickname(XComGameState_Unit Unit, string Nickname)
{
	local XComGameState NewGameState;

	if (Unit == none)
		return;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: rename a soldier");
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	Unit.SetUnitName(Unit.GetFirstName(), Unit.GetLastName(), Nickname);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
}

/// Level 3, step 4: the same change sent to the host without our checks (as a bug would): the host must refuse it.
static function ForceSendNickname(XComGameState_Unit Unit, string Nickname, optional int BaseFrame = -1)
{
	local XComGameState NewGameState;
	local XComGameStateContext_ChangeContainer Context;
	local array<int> NoNewIDs;

	NoNewIDs.Length = 0; // (no new object)
	if (Unit == none)
		return;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: forced rename");
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	Unit.SetUnitName(Unit.GetFirstName(), Unit.GetLastName(), Nickname);
	Context = XComGameStateContext_ChangeContainer(NewGameState.GetContext());
	Context.ChangeInfo = class'UR_StrategyChanges'.static.MakeTag(GetSpike().LocalSlot, BaseFrame >= 0 ? BaseFrame : `XCOMHISTORY.GetNumGameStates(), NoNewIDs) $ Context.ChangeInfo;
	class'UR_NetSpike'.static.GetNetMgr().SendGameState(NewGameState, `XCOMHISTORY.GetCurrentHistoryIndex());
	`XCOMHISTORY.CleanupPendingGameState(NewGameState);
}

/// Level 3, step 4: a change of the Avenger HQ alone, submitted like a screen does (our ruleset must block it).
static function SubmitHQOnly()
{
	local XComGameState NewGameState;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: HQ alone");
	NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
}

/// Level 3, step 4: in the loadout screen, like the player: a slot of the equipped list (not the armor: its first
/// time plays a cinematic), then an item of the locker list the soldier does not have. Remembers the slot and the item
/// (AvEquipSlot, AvEquipTemplate). False if nothing could be equipped.
function bool EquipSomething(UIArmory_Loadout Loadout, XComGameState_Unit Unit)
{
	local UIArmory_LoadoutItem SlotItem, Choice;
	local int Idx, LockerIdx, Pass;

	AvEquipTemplate = '';
	// First pass: an item that creates a new object when equipped (infinite, or taken from a stack:
	// XComGameState_HeadquartersXCom.GetItemFromInventory), the host must take its ObjectID; then any item.
	for (Pass = 0; Pass < 2; ++Pass)
	{
		for (Idx = 0; Idx < Loadout.EquippedList.ItemCount; ++Idx)
		{
			SlotItem = UIArmory_LoadoutItem(Loadout.EquippedList.GetItem(Idx));
			if (SlotItem == none || SlotItem.IsDisabled || SlotItem.IsLocked || SlotItem.EquipmentSlot == eInvSlot_Armor)
				continue;
			Loadout.ChangeActiveList(Loadout.EquippedList, true);
			Loadout.EquippedList.SetSelectedIndex(Idx);
			Loadout.OnItemClicked(Loadout.EquippedList, Idx); // the locker list of this slot
			for (LockerIdx = 0; LockerIdx < Loadout.LockerList.ItemCount; ++LockerIdx)
			{
				Choice = UIArmory_LoadoutItem(Loadout.LockerList.GetItem(LockerIdx));
				if (Choice == none || Choice.IsDisabled || Choice.ItemTemplate == none || Unit.HasItemOfTemplateType(Choice.ItemTemplate.DataName)
					|| (Pass == 0 && !Choice.IsInfinite && Choice.Count <= 1))
					continue;
				AvEquipSlot = SlotItem.EquipmentSlot;
				AvEquipTemplate = Choice.ItemTemplate.DataName;
				Info("client avenger: equipping " $ AvEquipTemplate $ " in slot " $ AvEquipSlot $ " (was "
					$ (SlotItem.ItemTemplate != none ? string(SlotItem.ItemTemplate.DataName) : "empty") $ "; "
					$ (Choice.IsInfinite ? "infinite" : Choice.Count $ " in the inventory") $ ")");
				Loadout.LockerList.SetSelectedIndex(LockerIdx);
				Loadout.OnItemClicked(Loadout.LockerList, LockerIdx);
				return true;
			}
			Loadout.ChangeActiveList(Loadout.EquippedList, true); // nothing for this slot: back
		}
	}
	return false;
}

static function int CountSoldiersOf(int Slot)
{
	local array<XComGameState_Unit> Units;
	local int Idx, Count;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (Slot < 0 || class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID) == Slot)
			++Count;
	}
	return Count;
}

/// The text names every player of slots 0 to NumSlots - 1, each in its colour.
/// Host: every client's latency known, and as many in the main menu box (UR_Latency).
static function bool ShowsEveryPing(int NumPinged)
{
	local string Roster, Unit;
	local int Slot, NumShown;

	for (Slot = 1; Slot <= NumPinged; ++Slot)
	{
		if (class'UR_Latency'.static.GetPing(Slot) == class'UR_Latency'.const.UNKNOWN)
			return false;
	}
	Roster = class'UR_ShellListener'.static.GetShownRoster();
	Unit = Repl(class'UR_Latency'.default.m_strMs, "%N", "");
	while (InStr(Roster, Unit) >= 0)
	{
		Roster = Mid(Roster, InStr(Roster, Unit) + Len(Unit));
		++NumShown;
	}
	return NumShown == NumPinged;
}

static function bool ShowsEverySlot(string Text, int NumSlots)
{
	local int Slot;

	for (Slot = 0; Slot < NumSlots; ++Slot)
	{
		if (InStr(Text, class'UR_Players'.static.SlotHtmlColor(Slot)) < 0)
			return false;
	}
	return Text != "";
}
/// Host, right after sharing: work item 2.
function CheckHostOwnership()
{
	local XComTacticalController PC;
	local array<XComGameState_Unit> Units;
	local XComGameState_Unit Selected;
	local array<int> Slots;
	local int Idx, NumClient, UnitIdx, NumOwned;

	PC = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Check(UR_TacticalController(PC) != none, "host: controller is UR_TacticalController (" $ PC.Class.Name $ ")");
	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID) != class'UR_Players'.const.HOST_SLOT)
			++NumClient;
	}
	Check(NumClient > 0 && NumClient < Units.Length, "host: soldiers split between host and clients (" $ NumClient $ " of " $ Units.Length $ " to the clients)");
	class'UR_Players'.static.GetPlayingSlots(Slots);
	for (Idx = 0; Idx < Slots.Length && Slots.Length <= Units.Length; ++Idx)
	{
		if (Slots[Idx] > NumClients)
			continue; // a latecomer: nobody gave it soldiers

		NumOwned = 0;
		for (UnitIdx = 0; UnitIdx < Units.Length; ++UnitIdx)
		{
			if (class'UR_Ownership'.static.GetOwner(Units[UnitIdx].ObjectID) == Slots[Idx])
				++NumOwned;
		}
		Check(NumOwned > 0, "host: " $ class'UR_Players'.static.SlotName(Slots[Idx]) $ " has soldiers (" $ NumOwned $ ")");
	}
	Selected = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PC.ControllingUnit.ObjectID));
	Check(Selected == none || class'UR_Ownership'.static.IsLocallyControlled(Selected.ObjectID), "host: the selected soldier is one of the host's");
	// A soldier of a client who is there (loading or synchronized): neither controlled nor selectable by the host.
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID) != class'UR_Players'.const.HOST_SLOT
			&& (GetSpike().PlayerStates[class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID)] == class'UR_Players'.const.STATE_SYNCED
				|| GetSpike().PlayerStates[class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID)] == class'UR_Players'.const.STATE_LOADING))
		{
			Check(!class'UR_Ownership'.static.IsLocallyControlled(Units[Idx].ObjectID) && !PC.Visualizer_SelectUnit(Units[Idx]),
				"host: a soldier of a client who is there can't be selected by the host (" $ Units[Idx].GetFullName() $ ", players " $ class'UR_Players'.static.DescribeStates() $ ")");
			break;
		}
	}
}

function OnHostQuicksave(bool bWasSuccessful)
{
	Check(bWasSuccessful, "host: quicksave (F5) during the co-op session");
}

function OnHostSaveLoaded(bool bWasSuccessful)
{
	class'UR_Log'.static.Add("AUTOTEST host: save read " $ (bWasSuccessful ? "OK" : "FAILED"));
	if (bWasSuccessful)
		GetSpike().OnHostLoadingSave(`ONLINEEVENTMGR.SaveNameToID(SaveFile)); // (as the load screen does: UR_UILoadGame)
	if (!bWasSuccessful)
	{
		Fail("host: could not read the save");
		Quit(2);
	}
}

/// Host: every client in the mission (READY) has pressed End turn.
/// Host: the turn status names every client ready to end the turn, in its colour.
static function bool ShowsEveryReadyClient(string Text)
{
	local int Slot;

	for (Slot = 1; Slot < class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().PlayerStates.Length; ++Slot)
	{
		if (class'UR_TurnSync'.static.IsReady(Slot) && InStr(Text, class'UR_Players'.static.SlotHtmlColor(Slot)) < 0)
			return false;
	}
	return Text != "";
}

/// Host: XCOM soldiers with action points, among the host's (bHost) or the clients'.
static function int CountUnitsWithActionPoints(bool bHost)
{
	local array<XComGameState_Unit> Units;
	local int Idx, Count;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if ((class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID) == class'UR_Players'.const.HOST_SLOT) == bHost && Units[Idx].ActionPoints.Length > 0)
			++Count;
	}
	return Count;
}

/// #120: End turn taken back or pressed again just as the host ended the turn: refused, the XCOM turn is over.
/// The host's own timing, not a fault.
static function bool IsTurnOverRefusal()
{
	return InStr(class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().LastActionResult, "it is not the XCOM turn") >= 0;
}

/// The XCOM turn ended under our take-back: no checks of a waiting client any more (our action points, the
/// screen's text), straight to the enemy turn.
function SkipToEnemyTurn(string What)
{
	Info("end turn: " $ What $ " after the host ended the turn, refused as expected ("
		$ class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().LastActionResult $ ")");
	bTookBackTurn = true;
	bCheckedTurnText = true;
	bCheckedTurnWait = true;
	GotoStep(11);
}

/// XCOM soldiers controlled here with action points.
static function int CountLocalUnitsWithActionPoints()
{
	local array<XComGameState_Unit> Units;
	local int Idx, Count;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.IsLocallyControlled(Units[Idx].ObjectID) && Units[Idx].ActionPoints.Length > 0)
			++Count;
	}
	return Count;
}

static function bool AllClientsReady()
{
	local int Slot, NumReady;

	for (Slot = 1; Slot < GetSpike().PlayerStates.Length; ++Slot)
	{
		if (class'UR_Players'.static.GetState(Slot) != class'UR_Players'.const.STATE_SYNCED)
			continue;
		if (!class'UR_TurnSync'.static.IsReady(Slot))
			return false;
		++NumReady;
	}
	return NumReady > 0;
}

/// From UR_NetSpike.OnConnectionClosed.
function OnConnectionClosed()
{
	if (bActive && Role == "host" && bShared)
	{
		++NumClientLosses;
		Info("host: a client's connection closed (" $ NumClientLosses $ ")");
		NextPhase();
	}
}

/// From UR_Players.OnPlayerLost (host: the roll call found a player gone).
function OnPlayerLost(int Slot)
{
	if (bActive && Role == "host")
	{
		Info("host: player " $ (Slot + 1) $ " marked away");
		if (Slot == 1 && bShared)
		{
			++Player2Losses;
			NextPhase();
		}
	}
}

/// From UR_Players.Refuse (host).
function OnRefused(string Reason)
{
	if (!bActive || Role != "host")
		return;
	if (Reason == class'UR_Players'.const.REASON_DUPLICATE_ID)
	{
		Info("host: a player with an id already in use was told to draw another one");
		return;
	}
	Fail("host: a player was refused (" $ Reason $ ")");
}

/// Host: clients still in the session (in the mission, loading it, or about to).
static function int CountClientsInSession()
{
	return class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) + class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING)
		+ class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_RETURNING) + class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY);
}

//---------------------------------------------------------------------------------------
// Latecomer (started by the script once the mission is launched)
//---------------------------------------------------------------------------------------

function LatecomerTick()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (AvengerLatecomer)
	{
		AvengerLatecomerTick(Spike);
		return;
	}
	if (`TACTICALRULES == none)
	{
		if (!bJoined)
		{
			if (WaitTime > 8 && `ONLINEEVENTMGR.bHasProfileSettings && (class'UR_ShellListener'.static.FindBoxButton('UR_JoinButton') != none || WaitTime > 30))
			{
				bJoined = true;
				Check(class'UR_ShellListener'.static.FindBoxButton('UR_JoinButton') != none, "latecomer: the main menu box has the JOIN button");
				Spike.StartJoin(HostAddress);
				NextPhase();
			}
			return;
		}
		if (Spike.JoinRefusal != "" || (!Spike.bJoining && !Spike.bIsSharedMissionClient))
		{
			Fail("latecomer: could not join the session during the mission (" $ Spike.JoinRefusal $ ")");
			Finish();
		}
		else if (WaitTime > 240)
		{
			Fail("latecomer: the mission was not shared after 240 s");
			Finish();
		}
		return;
	}
	// In the mission (shared while it was already going on): synchronized, every soldier the host's or another's.
	if (!class'UR_ClientRuleset'.static.IsCoopClientActive())
	{
		WaitTime = 0;
		return;
	}
	if (WaitTime < 10)
		return;
	Check(Spike.LocalSlot > NumClients - 1, "latecomer: welcomed in the session during the mission as player " $ (Spike.LocalSlot + 1));
	Pass("latecomer: joined the mission while it was going on, synchronized");
	Check(CountSoldiersOf(Spike.LocalSlot) == 0, "latecomer: no soldier given to it yet (" $ CountSoldiersOf(Spike.LocalSlot) $ ")");
	Finish();
}

/// -AvengerLatecomer, host: once the latecomer's campaign is sent (the second share), nothing more; a while
/// later the checks, then the end. True from that share on.
function bool HostAvengerLatecomerTick()
{
	if (SquadLatecomer && HostLateSquadTick())
		return true;
	if (GetSpike().NumStrategyShares < 2)
		return false;
	if (AvLateTime == 0)
		AvLateTime = Elapsed;
	// (the latecomer leaves once on the Avenger: removed AVENGER_GONE_DELAY later, or AVENGER_GONE_OPENING before it said
	// its Avenger open; the clients stay until we are done)
	if (Elapsed - AvLateTime < 2 * AVENGER_LATE_END + 30 || (GetSpike().NumAvengerGone == 0 && Elapsed - AvLateTime < AVENGER_LATE_CHECK))
		return true;
	if (!SquadLatecomer)
		Check(GetSpike().NumAvengerOpenWaits > 0, "host: the latecomer's campaign waited for the others' Avenger to open (" $ GetSpike().NumAvengerOpenWaits $ " wait(s))");
	if (LateSquadStep == 2)
		CheckSquadSlotsOwned("the latecomer removed");
	Check(class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) == NumClients && GetSpike().NumAvengerGone == 1,
		"host: the latecomer, gone from the Avenger, removed from the players (#138), the others still there (" $ class'UR_Players'.static.DescribeStates()
		$ ", " $ GetSpike().NumAvengerGone $ " removed)");
	Finish();
	return true;
}

/// -SquadLatecomer, host: our squad screen opened before the latecomer comes, the game filling every slot with our
/// soldiers; once it is a player, its slots must no longer hold them (they were ours and its at once). True while that
/// runs (the rest of our Avenger test waits).
function bool HostLateSquadTick()
{
	local XComGameState_MissionSite Mission, Chosen;
	local array<int> Players;
	local Object ThisObj;

	switch (LateSquadStep)
	{
	case 0:
		if (WaitTime < 15 || `HQPRES == none || `HQPRES.m_kAvengerHUD == none || class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) < NumClients)
			return false;
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
		{
			if (Mission.Available && Mission.CanLaunchMission() && Mission.GetMissionSource().DataName != 'MissionSource_Final')
				Chosen = Mission;
		}
		if (Chosen == none && NumSpawnedMissions < 5)
		{
			// (as the launch step: a guerrilla op added like the SpawnMission cheat, looked for again 5 s later)
			++NumSpawnedMissions;
			Info("squad latecomer: no mission on the geoscape, adding a guerrilla op (SpawnMission cheat)");
			SpawnGuerrillaOp();
			WaitTime = 10;
			return true;
		}
		if (Chosen == none)
		{
			Info("squad latecomer: no mission to open the squad screen with, skipped");
			LateSquadStep = 3;
			return false;
		}
		// (8 slots: 3 players get 3 3 2, 4 players 2 2 2 2: the latecomer takes one of ours)
		BuySquadSizeUnlocks();
		Info("squad latecomer: the host opens the squad screen before the latecomer joins (" $ Chosen.GetMissionSource().DataName $ ")");
		if (FormedSquad) // (a mod's squad: everyone in it stays when the latecomer joins, then leaves)
		{
			PrepareFormedOwners();
			SetHQSquad("AUTOTEST: another squad before", OtherSoldiers, false);
			ThisObj = self;
			`XEVENTMGR.RegisterForEvent(ThisObj, 'EnterSquadSelect', OnEnterSquadSelect, ELD_Immediate);
		}
		Chosen.SelectSquad();
		LateSquadStep = 1;
		LateSquadTime = Elapsed;
		return true;
	case 1:
		class'UR_Ownership'.static.GetAssignableSlots(Players);
		if (Players.Length < NumClients + 2)
		{
			LateSquadTime = Elapsed;
			return true;
		}
		if (Elapsed - LateSquadTime < 3)
			return true;
		CheckSquadSlotsOwned("the latecomer arrived on our squad screen");
		LateSquadStep = 2;
		return false;
	}
	return false;
}

/// Host's squad screen: every soldier in a slot belongs to that slot's player (UR_Ownership.SquadSlotOwner).
function CheckSquadSlotsOwned(string When)
{
	local int NumLost;
	local UISquadSelect Squad;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local int Slot, Owner, NumWrong;
	local string Text;

	Squad = UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	if (!Check(Squad != none, "squad latecomer: the squad screen still open (" $ When $ ")"))
		return;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	if (FormedSquad)
	{
		for (Slot = 0; Slot < FormedSoldiers.Length; ++Slot)
			NumLost += XComHQ.Squad.Find('ObjectID', FormedSoldiers[Slot]) == INDEX_NONE ? 1 : 0;
		Check(FormedSoldiers.Length == 4 && NumLost == 0 && class'UR_FormedSquad'.static.IsFormed(), "squad latecomer: nobody of the mod's squad taken out, " $ When $ " (" $ NumLost $ " lost)");
	}
	for (Slot = 0; Slot < Squad.SoldierSlotCount && Slot < XComHQ.Squad.Length; ++Slot)
	{
		Owner = class'UR_Ownership'.static.SquadSlotOwner(Slot, Squad.SoldierSlotCount);
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Squad[Slot].ObjectID));
		Text $= " " $ Slot $ ":" $ Owner $ "=" $ (Unit != none ? string(class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID)) : "-");
		if (Unit != none && Unit.IsSoldier() && class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID) != Owner)
			++NumWrong;
	}
	Check(NumWrong == 0, "squad latecomer: every slot holds its player's soldier or none, " $ When $ " (slot:player=soldier's player," $ Text $ ")");
}

/// -AvengerLatecomer: joins while the other players open the host's Avenger (AVENGER_LATE_JOIN), gets it once theirs is open
/// (UR_NetSpike.WaitForAvengersOpening), then leaves the game.
function AvengerLatecomerTick(UR_NetSpike Spike)
{
	local XComPlayerController PC;

	if (!bJoined)
	{
		if (Elapsed >= (SquadLatecomer ? LATE_SQUAD_JOIN : AVENGER_LATE_JOIN) && `ONLINEEVENTMGR.bHasProfileSettings && class'UR_ShellListener'.static.FindBoxButton('UR_JoinButton') != none)
		{
			bJoined = true;
			WaitTime = 0;
			Info("latecomer: joins the session while the others open the host's Avenger");
			Spike.StartJoin(HostAddress);
		}
		return;
	}
	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (Spike.bIsStrategyClient && PC != none && XComHQPresentationLayer(PC.Pres) != none && UR_StrategyClientRuleset(`XCOMGAME.GameRuleset) != none)
	{
		Pass("latecomer: on the host's Avenger after joining while the others opened it (" $ int(WaitTime) $ " s after joining)");
		Check(Spike.NumAvengerSilences == 0, "latecomer: never lost the host on its Avenger (" $ Spike.NumAvengerSilences $ ")");
		Finish();
		return;
	}
	if (Spike.JoinRefusal != "" || WaitTime > 240)
	{
		Fail("latecomer: not on the host's Avenger 240 s after joining (" $ Spike.JoinRefusal $ ")");
		Finish();
	}
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

function ClientTick()
{
	local UR_NetSpike Spike;
	local XComPlayerController PC;
	local array<XComGameState_Unit> Units;

	if (Role == "latecomer")
	{
		LatecomerTick();
		return;
	}
	if (GetSpike().NumMissingMaps > 0)
	{
		ClientMissingMapTick();
		return;
	}
	if (PincerFlank && PincerStep == 1)
	{
		ClientPincerFlankTick(); // (also once the host left)
		return;
	}
	if (MissionEnd && MEStep > 0)
	{
		ClientMissionEndTick();
		return;
	}
	Spike = GetSpike();
	if (bReconnecting && Elapsed - ReconnectStart > 240)
	{
		bReconnecting = false;
		Fail("client: not synchronized again 240 s after the connection loss");
		Finish();
		return;
	}
	if (`TACTICALRULES == none)
	{
		if (bReconnecting && !bLoggedRejoin && Spike.bJoining)
		{
			bLoggedRejoin = true;
			Pass("client: back on the main menu after the connection loss, joining the host again");
		}
		// Session: once welcomed, the main menu box lists the players, ours and the host's in their colours, and LEAVE.
		if (!bCheckedMenuRoster && !bReconnecting && Spike.LocalSlot > 0
			&& InStr(class'UR_ShellListener'.static.GetShownRoster(), class'UR_Players'.static.SlotHtmlColor(Spike.LocalSlot)) >= 0
			&& InStr(class'UR_ShellListener'.static.GetShownRoster(), class'UR_Players'.static.SlotHtmlColor(0)) >= 0)
		{
			bCheckedMenuRoster = true;
			Pass("client: the main menu box lists the players (" $ class'UR_ShellListener'.static.GetShownRoster() $ ")");
			Check(class'UR_ShellListener'.static.FindBoxButton('UR_LeaveButton') != none && class'UR_ShellListener'.static.FindBoxButton('UR_JoinButton') == none,
				"client: in the session, the box shows LEAVE instead of HOST / JOIN");
			Check(class'UR_ShellListener'.static.AreGameButtonsBlocked(), "client: in the session, the main menu's game buttons (new game, load...) are disabled");
		}
		// Level 3, step 1: in the session, the host on the Avenger sends it; we open it, read only.
		PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
		if (Spike.bIsStrategyClient && !bCheckedAvenger && PC != none && XComHQPresentationLayer(PC.Pres) != none
			&& UR_StrategyClientRuleset(`XCOMGAME.GameRuleset) != none && PC.bIgnoreNetworkMessages)
		{
			bCheckedAvenger = true;
			AvClientTime = Elapsed;
			Pass("client: on the host's Avenger, loaded from its history (" $ `XCOMHISTORY.GetNumGameStates() $ " frames), changes blocked, network errors silenced");
			if (!class'UR_Settings'.default.bNoMapPreload)
				Check(Spike.NumSavePreloads == 1, "client: the Avenger opened while the host loaded its save (" $ Spike.NumSavePreloads $ " save map(s) opened in advance)");
		}
		// -FromAvenger: the soldiers the host planned for us on the squad screen arrive (shown in the main menu box;
		// on the Avenger, the box is not there).
		if (FromAvenger && !bCheckedPlanShown && Spike.MyPlannedSoldiers != ""
			&& (Spike.bIsStrategyClient || InStr(class'UR_ShellListener'.static.GetShownRoster(), Repl(Spike.MyPlannedSoldiers, ", ", "<br/>")) >= 0))
		{
			bCheckedPlanShown = true;
			Pass("client: the soldiers planned for us arrived (" $ Spike.MyPlannedSoldiers $ ")");
		}
		if (bCheckedAvenger && LongMovie)
		{
			ClientLongMovieTick(Spike, PC);
			return;
		}
		if (bCheckedAvenger && Spike.bIsStrategyClient && AvengerLatecomer)
		{
			// -AvengerLatecomer: only the latecomer's arrival, the host's Avenger kept the while
			if (AvLateTime == 0)
				AvLateTime = Elapsed;
			if (Elapsed - AvLateTime > 2 * AVENGER_LATE_END && !bAvengerAlivePassed)
			{
				bAvengerAlivePassed = true;
				Check(Spike.NumAvengerSilences == 0, "client: never lost the host on its Avenger while the latecomer joined (" $ Spike.NumAvengerSilences $ ")");
			}
			// (then here until the host is done: a player gone from its Avenger is removed, #138)
			if (bAvengerAlivePassed && (Elapsed - AvLateTime > 2 * AVENGER_LATE_END + AVENGER_STAY_END || !class'UR_NetSpike'.static.GetNetMgr().HasClientConnection()))
				Finish();
			return;
		}
		if (bCheckedAvenger && Spike.bIsStrategyClient)
		{
			ClientSquadTick(PC);
			ClientReadyTick(PC);
			ClientFormedTick(PC);
			ClientGeoscapeTick(PC);
			ClientAlertTick(PC);
			ClientMissionWindowTick(PC);
			ClientHostScreenTick(PC);
			AvengerClientTick(PC);
			return;
		}
		// Main menu: join the host (retry until the host is up), then wait for the shared mission.
		if (Spike.bIsSharedMissionClient)
		{
			if (!bCheckedMenuRoster && !bReconnecting)
			{
				bCheckedMenuRoster = true;
				Fail("client: the main menu did not list the players before the mission was shared ("
					$ class'UR_ShellListener'.static.GetShownRoster() $ ")");
			}
			if (!bLoggedConnectedMP)
			{
				bLoggedConnectedMP = true;
				if (!HostInMission && !class'UR_Settings'.default.bNoMapPreload)
					Check(Spike.NumSavePreloads == 1, "client: the host's save map opened while the host loaded it (" $ Spike.NumSavePreloads $ " save map(s) opened in advance)");
				Info("client: IsMultiPlayerGame once connected, before loading = " $ `XENGINE.IsMultiPlayerGame());
			}
			return; // the mission is loading
		}
		if (!bJoined)
		{
			// Wait for the main menu and its co-op Join button (at most 30 s).
			if (WaitTime > 8 && `ONLINEEVENTMGR.bHasProfileSettings && (class'UR_ShellListener'.static.FindBoxButton('UR_JoinButton') != none || WaitTime > 30))
			{
				bJoined = true;
				++JoinAttempts;
				class'UR_Log'.static.Add("AUTOTEST client: joining " $ HostAddress $ " (attempt " $ JoinAttempts $ ")");
				// The main menu box has JOIN; join like its address dialog does (with retries).
				Check(class'UR_ShellListener'.static.FindBoxButton('UR_JoinButton') != none, "client: the main menu box has the JOIN button");
				bJoinedThroughMenu = true;
				Spike.StartJoin(HostAddress);
				NextPhase();
			}
		}
		else if (bJoinedThroughMenu && !Spike.bJoining && Spike.LocalSlot < 0 && Spike.JoinRefusal == ""
			&& !class'UR_NetSpike'.static.GetNetMgr().HasClientConnection() && Spike.PreloadMapName == "" && !Spike.bAvengerPreload)
		{
			// the join gave up (60 s: the host was still loading its save, -HostInMission): join again
			class'UR_Log'.static.Add("AUTOTEST client: the join gave up, joining again");
			bJoined = false;
			WaitTime = 0;
		}
		else if (!bJoinedThroughMenu && WaitTime > 15 && !class'UR_NetSpike'.static.GetNetMgr().HasClientConnection())
		{
			class'UR_Log'.static.Add("AUTOTEST client: no connection yet, retrying");
			Spike.Leave();
			bJoined = false;
			WaitTime = 0;
		}
		return;
	}

	if (!class'UR_ClientRuleset'.static.IsCoopClientActive())
	{
		WaitTime = 0; // not synchronized yet
		return;
	}
	ClientLogReportTick();
	if (PincerFlank)
	{
		ClientPincerFlankTick();
		return;
	}
	if (HostInMission && !bClientHelpChecked)
	{
		// the host shared the mission with a help window open (UR_NetSpike.ShowHostHelpBoxes)
		bClientHelpChecked = true;
		// (a third player joining while the second one loads gets the mission later, the host's window closed since: #141)
		if (Spike.LocalSlot < 2)
			Check(`PRES.ScreenStack.GetFirstInstanceOf(class'UITutorialBox') != none, "client: the host's help window shown here once the mission loaded");
		while (`PRES.ScreenStack.GetFirstInstanceOf(class'UITutorialBox') != none)
			`PRES.ScreenStack.GetFirstInstanceOf(class'UITutorialBox').CloseScreen();
	}
	if (ModAbilities)
	{
		GetAbilities().ClientTick(XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()));
		return;
	}
	if (MissionEnd)
	{
		Pass("mission end: client synchronized in the first mission");
		if (FromAvenger)
		{
			CheckEnemyHPBonus("client");
			if (ModLooks)
				CheckModLooks();
			CheckPincer("client");
			CheckSquadOnMap("client");
			Check(bCheckedPlanShown, "client: the planned soldiers arrived before the mission");
			Check(bCheckedAvenger, "client: was on the host's Avenger before the mission (level 3)");
			Check(bCheckedSquad, "client: saw the host's squad screen before the mission (level 3, step 5)");
			Check(bCheckedGeoscape && bCheckedGeoscapeClosed, "client: followed the host's geoscape before the mission");
			Check(bCheckedAlertShown && bCheckedAlertClosed, "client: saw the host's alert open and close before the mission");
			Check(WindowUnderDialogStep == 4, "client: the host's mission window under a dialog box and a mod's were checked (step " $ WindowUnderDialogStep $ ")");
			Check(bCheckedMissionWindowShown && bCheckedMissionWindowClosed, "client: saw the host's mission window open and close before the mission (shown "
				$ bCheckedMissionWindowShown $ ", first seen at " $ int(MissionWindowSeenTime) $ " s, last gone at " $ int(MissionWindowGoneTime) $ " s)");
			Check(bCheckedHostScreenShown && bCheckedHostScreenClosed, "client: saw the host's ADVENT operations open and close before the mission");
			Check(Spike.NarrativesPlayed.Find(TEST_NARRATIVE) != INDEX_NONE,
				"client: the host's narrative moment played here too (" $ Spike.NumNarrativesPlayed $ " played)");
			// 2.0 #7: the mission's map opens in advance, without the main menu (UR_MPTacticalGRI); with bNoMapPreload, the main menu hidden.
			if (class'UR_Settings'.default.bNoMapPreload)
				Check(Spike.NumTransferScreens >= 1, "client: on the way from the host's Avenger to its mission, our main menu hidden (" $ Spike.NumTransferScreens $ " transfer screen(s))");
			else
				Check(Spike.NumPreloadsUsed >= 1 && Spike.NumTransferScreens == 0, "client: on the way from the host's Avenger to its mission, its map opened in advance, no main menu ("
					$ Spike.NumPreloadsUsed $ "/" $ Spike.NumPreloads $ " map(s) used, " $ Spike.NumTransferScreens $ " transfer screen(s))");
			// 2.0 #9: the map opened in advance kept our history, the host sent only its changes
			if (!class'UR_Settings'.default.bNoMapPreload && !class'UR_Settings'.default.bNoHistoryDelta)
				Check(Spike.NumDeltasUsed >= 1 && Spike.NumDeltaFallbacks == 0, "client: on the way to the mission, only the history's changes came ("
					$ Spike.NumDeltasUsed $ " used, " $ Spike.NumDeltaFallbacks $ " whole history asked)");
			Check(AvClientStep >= AV_CLIENT_DONE, "client: the checks on the Avenger (read only, changes and equipment of our soldier) ran before the mission (step " $ AvClientStep $ ")");
			Check(Spike.NumHistoryGaps >= 1 && Spike.NumHistoryRepairs == Spike.NumHistoryGaps && Spike.NumStallRejoins == 0, "client: the history's pieces lost on the way asked again and put back ("
				$ Spike.NumHistoryGaps $ " gap(s), " $ Spike.NumHistoryRepairs $ " repaired)");
			Check(Spike.NumStrategyPartials > 0, "client: the host's changes on the Avenger arrived (" $ Spike.NumStrategyPartials $ " partial histories, "
				$ Spike.NumStrategyBlocked $ " change(s) of our game blocked)");
			Check(CountSoldiersOf(Spike.LocalSlot) > 0, "client: the soldiers planned on the squad screen are ours from the start ("
				$ CountSoldiersOf(Spike.LocalSlot) $ ")");
			class'UR_NetSpike'.static.GetXComUnits(Units);
			Check(CountStoredFor(Units, class'UR_Settings'.static.GetPlayerId()) == CountSoldiersOf(Spike.LocalSlot),
				"client: the host's history carries the plan, our id on our soldiers (" $ CountStoredFor(Units, class'UR_Settings'.static.GetPlayerId()) $ ")");
		}
		MEStep = 1;
		WaitTime = 0;
		return;
	}
	RunScenario();
}

function GotoStep(int NewStep)
{
	Step = NewStep;
	WaitTime = 0;
}

function RunScenario()
{
	local XComTacticalController PC;
	local XComGameStateHistory History;
	local XComGameState_Unit Unit;
	local UITacticalHUD TacticalHUD;
	local UR_NetSpike Spike;
	local UR_UIHackingScreen HackScreen;
	local bool bBusy;

	PC = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	History = `XCOMHISTORY;
	Spike = GetSpike();
	TacticalHUD = XComPresentationLayer(PC.Pres).GetTacticalHUD();
	bBusy = class'XComGameStateVisualizationMgr'.static.VisualizerBusy() || PC.m_bInCinematicMode;

	switch (Step)
	{
	case 0: // let the mission settle, and wait for the host to give us soldiers (Co-op screen)
		if (CountSoldiersOf(Spike.LocalSlot) == 0)
		{
			if (NoSoldierSince == 0)
				NoSoldierSince = Elapsed;
			if (Elapsed - NoSoldierSince > 240)
			{
				Fail("client: no soldier given by the host after 240 s");
				Finish();
			}
			WaitTime = 0;
			break;
		}
		if (!bBusy && WaitTime > 4)
		{
			Info("scenario starts (" $ History.GetNumGameStates() $ " frames), IsMultiPlayerGame=" $ `XENGINE.IsMultiPlayerGame()
				$ ", NetMode=" $ class'WorldInfo'.static.GetWorldInfo().NetMode $ ", local client player=" $ `TACTICALRULES.GetLocalClientPlayerObjectID()
				$ ", controlling player=" $ PC.ControllingPlayer.ObjectID);
			GotoStep(60); // the Co-op screen, then the scenario (step 1)
		}
		break;

	case 60: // the pause menu's Co-op entry: the Co-op screen, read only on a client
		if (bBusy || WaitTime < 1)
			break;
		XComPresentationLayer(PC.Pres).UIPauseMenu();
		GotoStep(61);
		break;

	case 61:
		if (WaitTime < 0.6)
			break;
		CoopStep = class'UR_PauseMenuListener'.static.FindCoopItemIndex();
		// opened with Enter here (#23: the menu's keys run its own function), with a click on the host
		if (Check(class'UR_PauseMenuListener'.static.FindMenu() != none && CoopStep >= 0, "client: the pause menu has a Co-op entry (item " $ CoopStep $ ")"))
		{
			class'UR_PauseMenuListener'.static.FindMenu().SetSelected(class'UR_PauseMenuListener'.static.FindMenu().List, CoopStep);
			class'UR_PauseMenuListener'.static.FindMenu().OnUnrealCommand(class'UIUtilities_Input'.const.FXS_KEY_ENTER, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
		}
		GotoStep(62);
		break;

	case 62:
		if (WaitTime < 0.6)
			break;
		CheckClientCoopScreen();
		if (class'UR_UICoopScreen'.static.FindScreen() != none)
			class'UR_UICoopScreen'.static.FindScreen().CloseScreen();
		if (class'UR_PauseMenuListener'.static.FindMenu() != none)
			class'UR_PauseMenuListener'.static.FindMenu().OnUCancel();
		GotoStep(63);
		break;

	case 63:
		if (WaitTime < 0.6)
			break;
		Check(class'UR_UICoopScreen'.static.FindScreen() == none && class'UR_PauseMenuListener'.static.FindMenu() == none, "client: the Co-op screen and the pause menu closed");
		GotoStep(1);
		break;

	case 1: // controls given back to the player
		Check(UR_MPTacticalController(PC) != none, "controller is UR_MPTacticalController (" $ PC.Class.Name $ ")");
		Check(PC.GetInputState() == 'ActiveUnit_Moving', "input state is ActiveUnit_Moving (" $ PC.GetInputState() $ ")");
		Unit = GetSelectedUnit(PC);
		if (!Check(Unit != none && `TACTICALRULES.UnitHasActionsAvailable(Unit), "a soldier that can act is selected"))
		{
			Abort("no selected soldier");
			break;
		}
		Check(class'UR_Ownership'.static.IsLocallyControlled(Unit.ObjectID), "the selected soldier is one of the client's (" $ Unit.GetFullName() $ ")");
		class'UR_Ownership'.static.LogTable("client, at the start of the scenario");
		Check(Spike.LocalSlot >= 1, "client: welcomed by the host as player " $ (Spike.LocalSlot + 1) $ " (slot " $ Spike.LocalSlot $ ")");
		if (Spike.LocalSlot >= 2)
			Info("client: player " $ (Spike.LocalSlot + 1) $ ", short scenario (move, end turn, player 2's reconnection)");
		CheckPartnerFlags(PC);
		// A save with something to hack (e.g. save_UR_Test_Piratage_1): hacking first (steps 50-57), then end turn.
		if (Spike.LocalSlot == 1 && FindUnitWithAbility(HACK_ABILITIES, HackAbilityID, HackAbilityName) != none)
		{
			GotoStep(50);
			break;
		}
		TestUnitID = Unit.ObjectID;
		// The Specialist helping player 2's hack (BuyPairProgrammingForHack): not moved before that hack is done (#141).
		if (Spike.LocalSlot >= 2 && class'UR_HackAssist'.static.HasPairProgramming()
			&& Unit.GetSoldierClassTemplateName() == class'UR_HackAssist'.const.SPECIALIST_CLASS && FindPairPartner(TestUnitID) != 0)
		{
			PairHelperBase = Unit.GetBaseStat(eStat_Hacking);
			GotoStep(64);
			break;
		}
		StartMoveTest(PC, Unit);
		break;

	case 64: // the helping Specialist learns from the hack once it is done
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		if (WaitTime < 120 && (bBusy || Unit.GetBaseStat(eStat_Hacking) <= PairHelperBase))
			break;
		Info("player 2's hack done or not waited for any more (" $ int(WaitTime) $ " s), " $ Unit.GetFullName() $ " can move");
		StartMoveTest(PC, Unit);
		break;

	case 2: // the movement preview follows the cursor from the selected soldier (what the player sees)
		if (WaitTime < 1.0)
			break;
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		// Another player's action replayed meanwhile (e.g. sent while we were loading) clears the preview, like
		// in solo while an action plays; a player moves the mouse again. Same here, up to 3 times: on another tile
		// each time, the game only builds a cleared preview again for a new destination (XComPathingPawn.Tick, #141).
		if (!PreviewStartsOn(PC, Unit.TileLocation) && PreviewRetries < 3)
		{
			++PreviewRetries;
			Info("no movement preview yet (" $ PreviewDesc(PC) $ ", visualizer busy=" $ bBusy $ "), cursor put again");
			if (!bBusy)
				PointCursorNear(PC, Unit, true);
			WaitTime = 0;
			break;
		}
		if (!bPreviewCleared && !bBusy && PreviewStartsOn(PC, Unit.TileLocation))
		{
			bPreviewCleared = true;
			ClearPreview(PC);
			Info("preview hidden for a moment, cursor still (" $ PreviewDesc(PC) $ ")");
			GotoStep(130);
			break;
		}
		Check(PreviewStartsOn(PC, Unit.TileLocation), "movement preview attached to the selected soldier at mission start (" $ PreviewDesc(PC) $ ")");
		Info("preview ends on the cursor tile: " $ PreviewEndsOn(PC, CursorTile));
		// Click on the tile: same call as XComTacticalInput.
		if (!Check(PC.PerformPath(XGUnit(Unit.GetVisualizer()), true), "PerformPath accepted the move (click)"))
		{
			GotoStep(4);
			break;
		}
		ResultsAtStart = Spike.NumActionResults;
		// Like a player: the next soldier picked at once, before the host's move plays here. Its start must not
		// select the moving soldier again (UR_MPTacticalController.Visualizer_SelectUnit).
		EarlyOtherID = 0;
		Unit = Spike.LocalSlot == 1 ? FindOtherActingUnit(TestUnitID) : none;
		if (Unit != none && PC.Visualizer_SelectUnit(Unit))
			EarlyOtherID = Unit.ObjectID;
		GotoStep(3);
		break;

	case 130: // #141: shown again by the game, still empty while the cursor stays on its tile, back on another one
		if (bBusy || WaitTime < 1.0)
			break;
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		Info("preview after " $ WaitTime $ " s with the cursor still: " $ PreviewDesc(PC));
		Check(PointCursorNear(PC, Unit, true) && PreviewStartsOn(PC, Unit.TileLocation) && PreviewEndsOn(PC, CursorTile),
			"movement preview cleared: back once the cursor is on another tile (" $ PreviewDesc(PC) $ ")");
		GotoStep(2);
		break;

	case 3: // the host executes the move, the client sees it
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		if (!SameTile(Unit.TileLocation, StartTile) && !bBusy)
		{
			Pass("move executed by the host and replayed (" $ Unit.GetFullName() $ ", host said: " $ Spike.LastActionResult $ ")");
			if (EarlyOtherID != 0)
				Check(PC.ControllingUnit.ObjectID == EarlyOtherID, "the soldier picked during the move is still selected after it ("
					$ XComGameState_Unit(History.GetGameStateForObjectID(PC.ControllingUnit.ObjectID)).GetFullName() $ ")");
			GotoStep(Spike.LocalSlot >= 2 ? 9 : 4);
		}
		// (moved here, another player's action played right after it: waited for, #141)
		else if (WaitTime > (SameTile(Unit.TileLocation, StartTile) ? 30 : 120))
		{
			Fail("move not replayed after " $ int(WaitTime) $ " s (moved: " $ !SameTile(Unit.TileLocation, StartTile) $ ", visualizer busy: " $ bBusy $ ", host said: " $ Spike.LastActionResult $ ")");
			GotoStep(Spike.LocalSlot >= 2 ? 9 : 4);
		}
		break;

	case 4: // select another soldier, like a click on it
		if (bBusy || WaitTime < 1)
			break;
		Unit = FindOtherActingUnit(PC.ControllingUnit.ObjectID);
		if (Unit == none)
		{
			Info("no other soldier can act, unit switching not tested");
			GotoStep(6);
			break;
		}
		OtherUnitID = Unit.ObjectID;
		Check(PC.Visualizer_SelectUnit(Unit), "Visualizer_SelectUnit accepted " $ Unit.GetFullName());
		Check(PC.ControllingUnit.ObjectID == OtherUnitID, "selection switched to " $ Unit.GetFullName());
		Check(PC.GetInputState() == 'ActiveUnit_Moving', "input state still ActiveUnit_Moving after the switch (" $ PC.GetInputState() $ ")");
		PointCursorNear(PC, Unit);
		GotoStep(5);
		break;

	case 5: // the preview moved to the new soldier
		if (WaitTime < 1.0)
			break;
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(OtherUnitID));
		Check(PreviewStartsOn(PC, Unit.TileLocation), "movement preview follows the newly selected soldier (" $ PreviewDesc(PC) $ ")");
		GotoStep(28);
		break;

	case 28: // work item 2: a soldier of another player can't be selected, and an action for it is refused by the host
		if (bBusy || WaitTime < 1)
			break;
		Unit = FindForeignUnitWithAbility(GrenadeAbilityID);
		if (Unit == none)
		{
			Info("no soldier of another player can act, ownership negative tests skipped");
			GotoStep(6);
			break;
		}
		Check(!PC.Visualizer_SelectUnit(Unit), "a soldier of another player can't be selected by the client (" $ Unit.GetFullName() $ ")");
		ResultsAtStart = Spike.NumActionResults;
		class'UR_Actions'.static.SendRawLocationAction(GrenadeAbilityID, Unit.ObjectID,
			class'XComWorldData'.static.GetWorldData().GetPositionFromTileCoordinates(Unit.TileLocation));
		GotoStep(29);
		break;

	case 29:
		if (Spike.NumActionResults > ResultsAtStart)
		{
			Check(InStr(Spike.LastActionResult, "is controlled by the") >= 0, "action for a soldier of another player refused by the host (" $ Spike.LastActionResult $ ")");
			GotoStep(6);
		}
		else if (WaitTime > 10)
		{
			Fail("no answer from the host to the action for another player's soldier");
			GotoStep(6);
		}
		break;

	case 6: // pick a self-targeted ability, click its button once (targeting opens)
		if (bBusy || WaitTime < 1)
			break;
		Unit = GetSelectedUnit(PC);
		AbilityIndex = FindSelfTargetAbility(TacticalHUD);
		if (Unit == none || AbilityIndex < 0)
		{
			Info("no self-targeted ability available, ability step skipped");
			GotoStep(9);
			break;
		}
		TestUnitID = Unit.ObjectID;
		ActionPointsBefore = Unit.NumAllActionPoints();
		Info("ability: " $ GetAbilityName(TacticalHUD, AbilityIndex) $ " by " $ Unit.GetFullName());
		TacticalHUD.m_kAbilityHUD.DirectConfirmAbility(AbilityIndex);
		GotoStep(7);
		break;

	case 7: // click the button again: confirm
		if (WaitTime < 1.0)
			break;
		Info("before confirm: input=" $ PC.GetInputState() $ ", HUD raised=" $ TacticalHUD.m_isMenuRaised);
		ResultsAtStart = Spike.NumActionResults;
		TacticalHUD.m_kAbilityHUD.DirectConfirmAbility(AbilityIndex);
		Check(PC.GetInputState() == 'ActiveUnit_Moving', "input back to ActiveUnit_Moving right after the ability (" $ PC.GetInputState() $ ")");
		GotoStep(8);
		break;

	case 8: // the host executes it
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		if (Spike.NumActionResults > ResultsAtStart && Unit.NumAllActionPoints() < ActionPointsBefore && !bBusy)
		{
			Check(Left(Spike.LastActionResult, 2) == "OK", "ability executed by the host (" $ Spike.LastActionResult $ ")");
			GotoStep(20);
		}
		else if (WaitTime > 20)
		{
			Fail("ability not replayed after 20 s (host answers=" $ (Spike.NumActionResults - ResultsAtStart) $ ", last: " $ Spike.LastActionResult $ ")");
			GotoStep(20);
		}
		break;

	case 20: // grenade, negative test: an action aimed 40 tiles away, sent by hand, must be refused
		if (bBusy || WaitTime < 1)
			break;
		Unit = FindUnitWithAbility(GRENADE_ABILITIES, GrenadeAbilityID, GrenadeAbilityName);
		if (Unit == none)
		{
			Info("no soldier can throw a grenade, grenade steps skipped");
			GotoStep(9);
			break;
		}
		TestUnitID = Unit.ObjectID;
		ResultsAtStart = Spike.NumActionResults;
		class'UR_Actions'.static.SendRawLocationAction(GrenadeAbilityID, Unit.ObjectID,
			class'XComWorldData'.static.GetWorldData().GetPositionFromTileCoordinates(Unit.TileLocation) + vect(3840, 0, 0));
		GotoStep(21);
		break;

	case 21:
		if (Spike.NumActionResults > ResultsAtStart)
		{
			Check(InStr(Spike.LastActionResult, "out of range") >= 0, "grenade aimed 40 tiles away refused by the host (" $ Spike.LastActionResult $ ")");
			GotoStep(22);
		}
		else if (WaitTime > 10)
		{
			Fail("no answer from the host to the out-of-range grenade");
			GotoStep(22);
		}
		break;

	case 22: // grenade through the UI: select the thrower, click the grenade button
		if (bBusy || WaitTime < 1)
			break;
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		if (PC.ControllingUnit.ObjectID != Unit.ObjectID)
			PC.Visualizer_SelectUnit(Unit);
		GotoStep(23);
		break;

	case 23:
		if (WaitTime < 1)
			break;
		AbilityIndex = TacticalHUD.m_kAbilityHUD.GetAbilityIndexByName(GrenadeAbilityName);
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		if (!Check(AbilityIndex >= 0, GrenadeAbilityName $ " in the ability bar of " $ Unit.GetFullName()))
		{
			GotoStep(9);
			break;
		}
		TacticalHUD.m_kAbilityHUD.DirectConfirmAbility(AbilityIndex);
		if (!PointCursorAwayFromSquad(PC, Unit))
		{
			Info("no safe spot for the grenade, canceled");
			TacticalHUD.CancelTargetingAction();
			GotoStep(9);
			break;
		}
		GotoStep(24);
		break;

	case 24: // confirm the throw
		if (WaitTime < 2)
			break;
		Info("before throwing: input=" $ PC.GetInputState() $ ", HUD raised=" $ TacticalHUD.m_isMenuRaised);
		ResultsAtStart = Spike.NumActionResults;
		TacticalHUD.m_kAbilityHUD.DirectConfirmAbility(AbilityIndex);
		GotoStep(25);
		break;

	case 25:
		if (Spike.NumActionResults > ResultsAtStart && !bBusy && WaitTime > 2)
		{
			Check(Left(Spike.LastActionResult, 2) == "OK" && InStr(Spike.LastActionResult, "units in the area") >= 0,
				"grenade thrown through the UI, area computed by the host (" $ Spike.LastActionResult $ ")");
			GotoStep(9);
		}
		else if (WaitTime > 3 && Spike.NumActionResults == ResultsAtStart)
		{
			// The UI aims where the mouse is when it is over the game window, not necessarily at our cursor
			// tile: if that is near the squad, the game asks to confirm the friendly fire. Decline, close the
			// targeting, and test the host's area computation with a throw aimed by hand at the safe tile.
			if (CancelOpenDialog(PC))
				Info("UI aim hit the squad (mouse over the window?): friendly fire dialog declined");
			if (TacticalHUD.m_isMenuRaised)
				TacticalHUD.CancelTargetingAction();
			Info("grenade not sent by the UI, throwing it by hand at the safe tile");
			GotoStep(26);
		}
		break;

	case 26: // grenade aimed by hand at the safe tile, in range: the host must compute the area and throw it
		if (bBusy || WaitTime < 1)
			break;
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		ResultsAtStart = Spike.NumActionResults;
		class'UR_Actions'.static.SendRawLocationAction(GrenadeAbilityID, Unit.ObjectID,
			class'XComWorldData'.static.GetWorldData().GetPositionFromTileCoordinates(CursorTile));
		GotoStep(27);
		break;

	case 27:
		if (Spike.NumActionResults > ResultsAtStart && !bBusy && WaitTime > 2)
		{
			Check(Left(Spike.LastActionResult, 2) == "OK" && InStr(Spike.LastActionResult, "units in the area") >= 0,
				"grenade aimed at a safe tile in range, area computed by the host (" $ Spike.LastActionResult $ ")");
			GotoStep(9);
		}
		else if (WaitTime > 30)
		{
			Fail("grenade not executed after 30 s (host answers=" $ (Spike.NumActionResults - ResultsAtStart) $ ", last: " $ Spike.LastActionResult $ ")");
			GotoStep(9);
		}
		break;

	case 9: // end turn button
		if (bBusy || WaitTime < 2)
			break;
		TurnStartIndex = History.GetCurrentHistoryIndex();
		ResultsAtStart = Spike.NumActionResults;
		EnemyCameraFollows = 0;
		bSawEnemyTurn = false;
		bCheckedTurnWait = false;
		bCheckedTurnText = false;
		bTookBackTurn = false;
		UnitsWithPointsAtEndTurn = CountLocalUnitsWithActionPoints();
		Check(PC.PerformEndTurn(ePlayerEndTurnType_PlayerInput), "end turn button accepted");
		GotoStep(10);
		break;

	case 10: // the host ends the turn
		if (Spike.NumActionResults > ResultsAtStart)
		{
			// (#120: also the first press, when none of our soldiers could act: ready by itself, the host may end the turn first)
			if (IsTurnOverRefusal() && (bTookBackTurn || UnitsWithPointsAtEndTurn == 0))
			{
				SkipToEnemyTurn(bTookBackTurn ? "pressed again" : "pressed with no soldier able to act");
				break;
			}
			// Work item 3: the client is ready first, the turn waits for the host (the host's test presses End turn then).
			if (Check((Left(Spike.LastActionResult, 2) == "OK" && InStr(Spike.LastActionResult, "waiting for the host") >= 0)
				|| (UnitsWithPointsAtEndTurn == 0 && InStr(Spike.LastActionResult, "can act") >= 0),
				"end turn: client ready, waiting for the host (" $ Spike.LastActionResult $ ")"))
				GotoStep(bTookBackTurn ? 11 : 85);
			else
				GotoStep(13);
		}
		else if (WaitTime > 15)
		{
			Fail("no answer from the host to the end turn after 15 s");
			GotoStep(13);
		}
		break;

	case 11: // enemy turn, then XCOM turn again
		// Ready before the host: our soldiers lost their action points, and the screen says who the turn waits for.
		// #120: after End turn taken back and pressed again, the text comes a moment later: read again until 5 s
		if (!bCheckedTurnText && WaitTime > 1)
		{
			if (FindTurnBegin(TurnStartIndex, false) >= 0)
			{
				bCheckedTurnText = true;
				Info("end turn: the enemy turn began before the screen could be checked");
			}
			else if (InStr(class'UR_TurnStatusListener'.static.GetShownText(), class'UR_Players'.static.SlotHtmlColor(0)) >= 0 || WaitTime > 5)
			{
				bCheckedTurnText = true;
				Check(InStr(class'UR_TurnStatusListener'.static.GetShownText(), class'UR_Players'.static.SlotHtmlColor(0)) >= 0,
					"end turn: the screen says the turn waits for the host, in its colour (" $ class'UR_TurnStatusListener'.static.GetShownText() $ ")");
			}
		}
		// (at the latest when the enemy turn begins: the new XCOM turn gives them back)
		if (!bCheckedTurnWait && (WaitTime > 2 || FindTurnBegin(TurnStartIndex, false) >= 0))
		{
			bCheckedTurnWait = true;
			Check(CountLocalUnitsWithActionPoints() == 0, "end turn: our soldiers have no action points left (" $ CountLocalUnitsWithActionPoints() $ " with some)");
		}
		if (!bSawEnemyTurn && FindTurnBegin(TurnStartIndex, false) >= 0)
		{
			bSawEnemyTurn = true;
			Pass("enemy turn started");
		}
		if (bSawEnemyTurn && FindTurnBegin(TurnStartIndex, true) >= 0)
		{
			Pass("new XCOM turn started");
			Info("enemy moves followed by the camera during the enemy turn: " $ EnemyCameraFollows);
			GotoStep(Spike.LocalSlot >= 2 ? 40 : 12);
		}
		else if (WaitTime > 300)
		{
			Fail("turn did not come back to XCOM after 300 s (enemy turn seen: " $ bSawEnemyTurn $ ")");
			GotoStep(13);
		}
		break;

	case 85: // #24: End turn pressed again while waiting: taken back
		if (WaitTime < 0.5)
			break;
		bTookBackTurn = true;
		ResultsAtStart = Spike.NumActionResults;
		// checked with the host's answer: the host may have ended the turn meanwhile, the ready flags gone with it (#120)
		bReadyAtTakeBack = class'UR_TurnSync'.static.IsReady(Spike.LocalSlot);
		bReadyChecked = false;
		PC.PerformEndTurn(ePlayerEndTurnType_PlayerInput);
		GotoStep(86);
		break;

	case 86: // the host's answer, our soldiers' action points back; then End turn again
		if (Spike.NumActionResults <= ResultsAtStart && WaitTime < 15)
			break;
		if (IsTurnOverRefusal())
		{
			SkipToEnemyTurn("taken back");
			break;
		}
		if (!bReadyChecked)
		{
			bReadyChecked = true;
			Check(bReadyAtTakeBack, "end turn: we were ready here before taking it back (the host's status)");
		}
		if (CountLocalUnitsWithActionPoints() < UnitsWithPointsAtEndTurn && WaitTime < 10)
			break;
		// none of our soldiers could act: ready by itself, for good (UR_TurnSync.AutoReady)
		if (UnitsWithPointsAtEndTurn == 0)
			Check(InStr(Spike.LastActionResult, "can act") >= 0, "end turn: pressed again, kept by the host, none of our soldiers can act (" $ Spike.LastActionResult $ ")");
		else
			Check(InStr(Spike.LastActionResult, "taken back") >= 0, "end turn: pressed again, taken back by the host (" $ Spike.LastActionResult $ ")");
		if (UnitsWithPointsAtEndTurn == 0)
			Info("end turn: no soldier of ours had action points left, none to give back");
		else
			Check(CountLocalUnitsWithActionPoints() == UnitsWithPointsAtEndTurn, "end turn: taken back, our soldiers have their action points again ("
				$ CountLocalUnitsWithActionPoints() $ "/" $ UnitsWithPointsAtEndTurn $ " with some)");
		ResultsAtStart = Spike.NumActionResults;
		Check(PC.PerformEndTurn(ePlayerEndTurnType_PlayerInput), "end turn button accepted again");
		GotoStep(10);
		break;

	case 12: // new turn: controls and selection like in solo
		if (bBusy || WaitTime < 3)
			break;
		Unit = GetSelectedUnit(PC);
		// The selected soldier may have died during the enemy turn: the next one is selected a moment later
		// (UR_ClientRuleset.EnsureSelectedUnit, every 0.25 s). #120: a latecomer's selection came just after 8 s,
		// give it 20 s and log the delay (much more than a few seconds: a real wait for the player, not the test's).
		if ((Unit == none || !`TACTICALRULES.UnitHasActionsAvailable(Unit)) && WaitTime < 20)
			break;
		if (Unit != none && `TACTICALRULES.UnitHasActionsAvailable(Unit))
			Info("new turn: a soldier that can act selected after " $ WaitTime $ " s");
		Check(PC.GetInputState() == 'ActiveUnit_Moving', "new turn: input state ActiveUnit_Moving (" $ PC.GetInputState() $ ")");
		Check(Unit != none && `TACTICALRULES.UnitHasActionsAvailable(Unit), "new turn: a soldier that can act is selected");
		if (Unit != none && PointCursorNear(PC, Unit))
		{
			TestUnitID = Unit.ObjectID;
			GotoStep(14);
		}
		else
		{
			GotoStep(13);
		}
		break;

	case 14: // preview on the new turn
		if (WaitTime < 1.0)
			break;
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		// Like step 2: an action of the host replayed at the start of the turn (measured: a partial history arrives
		// right then) clears the preview, as in solo while an action plays; a player moves the mouse again.
		if (!PreviewStartsOn(PC, Unit.TileLocation) && NewTurnPreviewRetries < 3)
		{
			++NewTurnPreviewRetries;
			Info("new turn: no movement preview yet (" $ PreviewDesc(PC) $ ", visualizer busy=" $ bBusy $ "), cursor put again");
			if (!bBusy)
				PointCursorNear(PC, Unit, true);
			WaitTime = 0;
			break;
		}
		Check(PreviewStartsOn(PC, Unit.TileLocation), "new turn: movement preview attached to the selected soldier (" $ PreviewDesc(PC) $ ")");
		Check(TacticalHUD.bIsVisible, "new turn: the combat interface is shown (last turn banner " $ `PRES.GetLastTurnOverlay()
			$ ", waits for an update " $ TacticalHUD.m_bIgnoreShowUntilInternalUpdate $ ")");
		CheckNoiseAlert();
		GotoStep(70);
		break;

	case 70: // #141: the soldier selected under the enemy's banner, our turn shown after (its last frame came by itself)
		if (bBusy || WaitTime < 1)
			break;
		`PRES.UIEndTurn(eTurnOverlay_TheLost);
		TacticalHUD.ForceUpdate(-1);
		`PRES.UIEndTurn(eTurnOverlay_Local);
		Info("late start of our turn: combat interface shown " $ TacticalHUD.bIsVisible);
		GotoStep(71);
		break;

	case 71:
		if (WaitTime < 3 && !TacticalHUD.bIsVisible)
			break;
		Check(TacticalHUD.bIsVisible, "late start of our turn: the combat interface comes back (after " $ WaitTime $ " s)");
		if (!TacticalHUD.bIsVisible)
			TacticalHUD.ForceUpdate(-1); // (for the rest of the test)
		// A move the host refuses: PerformPath has already marked the soldier as moving.
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		XGUnit(Unit.GetVisualizer()).m_bIsMoving = true;
		ResultsAtStart = Spike.NumActionResults;
		SendUnknownAction(TestUnitID);
		GotoStep(72);
		break;

	case 72:
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		if (WaitTime < 10 && (Spike.NumActionResults == ResultsAtStart || XGUnit(Unit.GetVisualizer()).m_bIsMoving))
			break;
		Check(Spike.NumActionResults > ResultsAtStart && Left(Spike.LastActionResult, 7) == "refused", "refused move: the host refused it (" $ Spike.LastActionResult $ ")");
		Check(!XGUnit(Unit.GetVisualizer()).m_bIsMoving, "refused move: the soldier can move and aim again (after " $ WaitTime $ " s)");
		XGUnit(Unit.GetVisualizer()).m_bIsMoving = false;
		GotoStep(15);
		break;

	case 15: // shoot at an enemy, if a soldier has one in sight
		if (bBusy || WaitTime < 1)
			break;
		Unit = FindShooter(ShotTargetID);
		if (Unit == none)
		{
			Info("no soldier has an enemy in sight, shot not tested");
			GotoStep(13);
			break;
		}
		TestUnitID = Unit.ObjectID;
		ShotTargetHPBefore = GetUnitHP(ShotTargetID);
		if (PC.ControllingUnit.ObjectID != Unit.ObjectID)
			PC.Visualizer_SelectUnit(Unit);
		Info("shot: " $ Unit.GetFullName() $ " has " $ XComGameState_Unit(History.GetGameStateForObjectID(ShotTargetID)).GetFullName() $ " in sight");
		GotoStep(16);
		break;

	case 16: // click the shot button: targeting opens on an enemy
		if (WaitTime < 1)
			break;
		AbilityIndex = FindShotAbility(TacticalHUD);
		if (!Check(AbilityIndex >= 0, "shot ability in the ability bar"))
		{
			GotoStep(13);
			break;
		}
		TacticalHUD.m_kAbilityHUD.DirectConfirmAbility(AbilityIndex);
		GotoStep(17);
		break;

	case 17: // click again: fire
		if (WaitTime < 2)
			break;
		// The game refuses a click without a word (seen once, #141): why, then clicked again, like a player.
		if (!TacticalHUD.m_isMenuRaised && ShotClickRetries < 3)
		{
			++ShotClickRetries;
			Info("shot: the targeting did not open (" $ DescribeRefusedClick(PC, TacticalHUD, AbilityIndex) $ "), clicked again");
			TacticalHUD.m_kAbilityHUD.ResetMouse();
			GotoStep(16);
			break;
		}
		Info("before firing: input=" $ PC.GetInputState() $ ", HUD raised=" $ TacticalHUD.m_isMenuRaised);
		ResultsAtStart = Spike.NumActionResults;
		TacticalHUD.m_kAbilityHUD.DirectConfirmAbility(AbilityIndex);
		GotoStep(18);
		break;

	case 18: // the host fires, the client replays the shot
		if (Spike.NumActionResults > ResultsAtStart && !bBusy && WaitTime > 2)
		{
			Check(Left(Spike.LastActionResult, 2) == "OK", "shot executed by the host (" $ Spike.LastActionResult $ ")");
			Info("target HP " $ ShotTargetHPBefore $ " -> " $ GetUnitHP(ShotTargetID) $ " (a miss is possible)");
			Check(PC.GetInputState() == 'ActiveUnit_Moving', "input back to ActiveUnit_Moving after the shot (" $ PC.GetInputState() $ ")");
			GotoStep(13);
		}
		else if (WaitTime > 90 || (WaitTime > 30 && !(Spike.NumActionResults > ResultsAtStart && bBusy)))
		{
			// Accepted and still visualizing: a shot can start a long chain (concealment broken, reveals,
			// reaction fire, the Lost...): up to 90 s then.
			Fail("shot not replayed after " $ int(WaitTime) $ " s (host answers=" $ (Spike.NumActionResults - ResultsAtStart) $ ", visualizer busy=" $ bBusy $ ", last: " $ Spike.LastActionResult $ ")");
			GotoStep(13);
		}
		break;

	case 30: // disconnection: drop the connection like a network loss, the client must come back by itself
		if (bBusy || WaitTime < 2)
			break;
		Info("reconnection: the client drops its connection");
		bReconnecting = true;
		ReconnectStart = Elapsed;
		Spike.Leave(); // closes the connection (the host sees it closed); our own notification is simulated:
		Spike.OnConnectionClosed(-1);
		Check(Spike.bRejoinPending && !class'UR_ClientRuleset'.static.IsCoopClientActive(), "client: connection loss handled (controls off, rejoin pending)");
		GotoStep(31);
		break;

	case 31: // runs again once the mission is loaded again and synchronized
		if (bBusy || WaitTime < 3)
			break;
		bReconnecting = false;
		bReconnectTested = true;
		Pass("client: synchronized again with the host " $ int(Elapsed - ReconnectStart) $ " s after the connection loss");
		Unit = GetSelectedUnit(PC);
		Check(Unit != none && class'UR_Ownership'.static.IsLocallyControlled(Unit.ObjectID), "reconnection: the selected soldier is one of the client's");
		Check(Spike.OwnedUnitIDs.Length > 0, "reconnection: the ownership table was received again (" $ Spike.OwnedUnitIDs.Length $ " units)");
		CheckPartnerFlags(PC);
		GotoStep(13);
		break;

	case 50: // hacking: select a soldier of ours that can hack now
		if (bBusy || WaitTime < 1)
			break;
		Unit = FindUnitWithAbility(HACK_ABILITIES, HackAbilityID, HackAbilityName);
		if (Unit == none)
		{
			Info("no hack available any more");
			GotoStep(9);
			break;
		}
		TestUnitID = Unit.ObjectID;
		Info("hack: " $ HackAbilityName $ " by " $ Unit.GetFullName());
		if (PC.ControllingUnit.ObjectID != Unit.ObjectID)
			PC.Visualizer_SelectUnit(Unit);
		GotoStep(51);
		break;

	case 51: // click the hack button: targeting opens
		if (WaitTime < 1)
			break;
		AbilityIndex = TacticalHUD.m_kAbilityHUD.GetAbilityIndexByName(HackAbilityName);
		if (!Check(AbilityIndex >= 0, HackAbilityName $ " in the ability bar"))
		{
			GotoStep(9);
			break;
		}
		TacticalHUD.m_kAbilityHUD.DirectConfirmAbility(AbilityIndex);
		GotoStep(52);
		break;

	case 52: // click again: confirm on the first target
		if (WaitTime < 2)
			break;
		Info("before hacking: input=" $ PC.GetInputState() $ ", HUD raised=" $ TacticalHUD.m_isMenuRaised);
		HackBaseBefore = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(TestUnitID)).GetBaseStat(eStat_Hacking);
		if (NumHacks == 0 && class'UR_HackAssist'.static.HasPairProgramming())
		{
			PairHelperID = FindPairPartner(TestUnitID);
			Check(PairHelperID != 0, "pair programming: bought, a Specialist next to the hacker helps it");
		}
		if (PairHelperID != 0)
			PairHelperBase = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PairHelperID)).GetBaseStat(eStat_Hacking);
		ResultsAtStart = Spike.NumActionResults;
		TacticalHUD.m_kAbilityHUD.DirectConfirmAbility(AbilityIndex);
		GotoStep(53);
		break;

	case 53: // the host starts the hack; its visualization opens the hacking screen here, as our own hack
		if (Spike.NumActionResults > ResultsAtStart && Left(Spike.LastActionResult, 2) != "OK")
		{
			Fail("hack refused by the host (" $ Spike.LastActionResult $ ")");
			GotoStep(9);
			break;
		}
		HackScreen = class'UR_UIHackingScreen'.static.FindOpenScreen();
		if (HackScreen != none && Spike.NumActionResults > ResultsAtStart)
		{
			Check(Left(Spike.LastActionResult, 2) == "OK", "hack started by the host (" $ Spike.LastActionResult $ ")");
			Check(int(HackScreen.CoopMode) == 1, "hacking screen open on the client as its own hack (mode " $ int(HackScreen.CoopMode) $ ", 1 = ClientOwn)");
			GotoStep(54);
		}
		else if (WaitTime > 40)
		{
			Fail("no hacking screen 40 s after the hack (host answers=" $ (Spike.NumActionResults - ResultsAtStart) $ ", last: " $ Spike.LastActionResult $ ")");
			GotoStep(9);
		}
		break;

	case 54: // choose the first reward, like a click on it then on the hack button
		if (WaitTime < 4)
			break;
		HackScreen = class'UR_UIHackingScreen'.static.FindOpenScreen();
		if (HackScreen == none)
		{
			Fail("hacking screen closed before the choice");
			GotoStep(9);
			break;
		}
		Info("hack: rewards " $ HackScreen.HackRewards.Length $ ", chance of reward 1: " $ HackScreen.GetHackChance(1) $ "%");
		if (PairHelperID != 0)
			Check(class'UR_HackAssist'.static.AssistBonus(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(TestUnitID)), HackScreen.HackTargetObject) > 0,
				"pair programming: the Specialist next to the hacker adds to the hack (+" $ class'UR_HackAssist'.static.AssistBonus(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(TestUnitID)), HackScreen.HackTargetObject)
				$ ", hack offense " $ HackScreen.HackOffense $ ")");
		HackScreen.OnCommand("SelectReward", "1");
		HackScreen.InitiateHack();
		Check(HackScreen.bChoiceSent, "hack: choice sent to the host (reward 1)");
		GotoStep(55);
		break;

	case 55: // the host rolls and finalizes the hack; the screen shows its result
		HackScreen = class'UR_UIHackingScreen'.static.FindOpenScreen();
		if (HackScreen != none && HackScreen.bResultShown)
		{
			Pass("hack: the host's result is shown on the client after " $ int(WaitTime) $ " s");
			GotoStep(56);
		}
		else if (HackScreen == none || WaitTime > 30)
		{
			Fail("hack: no result from the host after " $ int(WaitTime) $ " s (screen open: " $ (HackScreen != none) $ ")");
			GotoStep(9);
		}
		break;

	case 56: // the result animation ends, then "any key" closes the screen
		HackScreen = class'UR_UIHackingScreen'.static.FindOpenScreen();
		if (HackScreen == none)
		{
			GotoStep(57);
			break;
		}
		if (HackScreen.bWaitingForInput || WaitTime > 20)
		{
			if (!HackScreen.bWaitingForInput)
				Info("hack: result animation not finished after 20 s, closing anyway");
			HackScreen.HackEnded();
			GotoStep(57);
		}
		break;

	case 57: // back to the mission
		if (bBusy || WaitTime < 3)
			break;
		++NumHacks;
		Check(class'UR_UIHackingScreen'.static.FindOpenScreen() == none, "hack: the hacking screen is closed");
		Check(PC.GetInputState() == 'ActiveUnit_Moving', "hack: input back to ActiveUnit_Moving (" $ PC.GetInputState() $ ")");
		Check(Spike.PendingClientHackUnitID == 0, "hack: no pending hack left on the client");
		// (another mod's hack rule may teach more, #28)
		Check(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(TestUnitID)).GetBaseStat(eStat_Hacking) == HackBaseBefore + class'UR_HackAssist'.const.HACK_PROGRESS
			|| (Spike.HackRuleNames.Length > 0 && XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(TestUnitID)).GetBaseStat(eStat_Hacking) > HackBaseBefore),
			"hack: the hacker learned from it (hacking " $ int(HackBaseBefore) $ " -> " $ int(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(TestUnitID)).GetBaseStat(eStat_Hacking)) $ ", #111)");
		if (PairHelperID != 0)
		{
			Check(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PairHelperID)).GetBaseStat(eStat_Hacking) == PairHelperBase + class'UR_HackAssist'.const.HACK_PROGRESS,
				"pair programming: the helping Specialist learned from the hack too (hacking " $ int(PairHelperBase) $ " -> "
				$ int(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PairHelperID)).GetBaseStat(eStat_Hacking)) $ ")");
			PairHelperID = 0; // (the next hack without it)
		}
		class'UR_Ownership'.static.LogTable("client, after hack " $ NumHacks);
		GotoStep(NumHacks < MAX_HACKS ? 50 : 9);
		break;

	case 40: // players 3 and 4: player 2 leaves and comes back (step 30); this client must go on
		if (class'UR_Players'.static.GetState(1) != class'UR_Players'.const.STATE_SYNCED)
		{
			if (!bSawPlayer2Leave)
				Info("client: player 2 is " $ (class'UR_Players'.static.GetState(1) == class'UR_Players'.const.STATE_AWAY ? "away" : "loading the mission again")
					$ " (state " $ class'UR_Players'.static.GetState(1) $ ", after " $ int(WaitTime) $ " s)");
			bSawPlayer2Leave = true;
		}
		else if (bSawPlayer2Leave && !bBusy && Spike.NumFullHistoriesInMission >= 2) // the reshare's history
		{
			Pass("client: player 2 came back (" $ int(WaitTime) $ " s)");
			GotoStep(41);
			break;
		}
		if (WaitTime > 400)
		{
			Fail("client: player 2 did not leave and come back within 400 s (seen away: " $ bSawPlayer2Leave $ ")");
			GotoStep(13);
		}
		break;

	case 41: // after player 2's reconnection
		if (bBusy || WaitTime < 5)
			break;
		Check(Spike.NumFullHistoriesInMission >= 2, "client: received the full history again in the mission, at the resend and at player 2's reconnection, and went on ("
			$ Spike.NumFullHistoriesInMission $ ")");
		Check(Spike.OwnedUnitIDs.Length > 0, "client: ownership table received again after player 2's reconnection (" $ Spike.OwnedUnitIDs.Length $ " units)");
		Unit = GetSelectedUnit(PC);
		Check(Unit != none && class'UR_Ownership'.static.IsLocallyControlled(Unit.ObjectID), "client: the selected soldier is still one of ours after player 2's reconnection");
		CheckPartnerFlags(PC);
		GotoStep(13);
		break;

	case 13: // done (after the reconnection scenario)
		if (!bReconnectTested && Spike.LocalSlot == 1)
		{
			Check(Spike.NumFullHistoriesInMission > 0, "client: received a full history again in the mission and went on (" $ Spike.NumFullHistoriesInMission $ ")");
			GotoStep(30);
			break;
		}
		Finish();
		break;
	}
}

/// Client, Co-op screen open: the players, each soldier's owner in its colour, and no button to give them.
function CheckClientCoopScreen()
{
	local UR_UICoopScreen Screen;
	local array<XComGameState_Unit> Units;
	local int Idx, NumWrong, NumButtons;

	Screen = class'UR_UICoopScreen'.static.FindScreen();
	if (!Check(Screen != none, "client: the Co-op entry opens the Co-op screen (Enter)"))
		return;
	Check(InStr(Screen.GetPlayersShown(), class'UR_Players'.static.SlotHtmlColor(GetSpike().LocalSlot)) >= 0
		&& InStr(Screen.GetPlayersShown(), class'UR_Players'.static.SlotHtmlColor(0)) >= 0, "client: the Co-op screen lists the players (" $ Screen.GetPlayersShown() $ ")");
	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (Screen.FindSoldierButton(Units[Idx].ObjectID) != none)
			++NumButtons;
		if (InStr(Screen.GetOwnerShown(Units[Idx].ObjectID), class'UR_Players'.static.SlotHtmlColor(class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID))) < 0)
			++NumWrong;
	}
	Check(Units.Length > 0 && NumWrong == 0, "client: the Co-op screen shows the owner of each soldier in its colour (" $ NumWrong $ " wrong of " $ Units.Length $ ")");
	Check(NumButtons == 0, "client: the Co-op screen is read only (" $ NumButtons $ " soldier buttons)");
}

//---------------------------------------------------------------------------------------
// -MissionEnd: the host leaves the shared mission and plays another one
//---------------------------------------------------------------------------------------

/// Host, once the first mission is shared: every client synchronized, the host leaves the mission like a player
/// (pause menu, Exit: UIPauseMenu.Disconnect), the clients come back to the main menu and stay in the session,
/// then the host loads the save again and the second mission is shared with them.
function HostMissionEndTick()
{
	local array<XComGameState_Unit> Units;

	switch (MEStep)
	{
	case 0:
		if (`TACTICALRULES == none || class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) < NumClients)
		{
			if (WaitTime > 300)
			{
				Fail("mission end: the clients were not synchronized in the first mission after 300 s");
				Finish();
			}
			return;
		}
		if (WaitTime < 5)
			return;
		Pass("mission end: every client synchronized in the first mission (" $ class'UR_Players'.static.DescribeStates() $ ")");
		if (class'UR_UIWaitPlayers'.static.FindScreen() != none)
			class'UR_UIWaitPlayers'.static.FindScreen().CloseScreen();
		XComPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres).UIPauseMenu();
		MEStep = 1;
		NextPhase();
		return;
	case 1:
		if (WaitTime < 1.5)
			return;
		if (!Check(class'UR_PauseMenuListener'.static.FindMenu() != none, "mission end: the host's pause menu is open"))
		{
			Finish();
			return;
		}
		if (CampaignEnd)
		{
			// Like winning the mission (the game's EndBattle cheat): the end-of-mission screen, then the Avenger.
			Info("mission end: the host wins the campaign mission (EndBattle, " $ GetMissionSourceName() $ ")");
			// the game shows no end-of-mission screen after some missions (X2TacticalGameRuleset.EndTacticalGame)
			SummarySkipReason = GetMissionSourceName();
			if (SummarySkipReason != "MissionSource_Final" && SummarySkipReason != "MissionSource_LostAndAbandoned")
				SummarySkipReason = "";
			class'UR_PauseMenuListener'.static.FindMenu().OnUCancel();
			GiveSoldiersForPoster();
			`TACTICALRULES.EndBattle(XGBattle_SP(`BATTLE).GetHumanPlayer());
			MEStep = 20;
			NextPhase();
			return;
		}
		if (LoadInMission)
		{
			// Like Load in the pause menu: a save loaded from the mission (the same one: the test only has it), through
			// the load screen and its "progress lost" question (UR_UILoadGame tells the players the save's map).
			Info("mission end: the host loads a save from the mission (load screen)");
			class'UR_PauseMenuListener'.static.FindMenu().OnUCancel();
			MEStep = 11;
			NextPhase();
			return;
		}
		if (HostQuits)
		{
			// Like Quit game in the pause menu, then Accept: the players are told the session ends, then the game exits.
			// Our result first: the game goes before Finish could write it.
			Check(class'UR_PauseMenuListener'.static.FindMenu().m_optQuitGame >= 0, "host quits: the pause menu has Quit game");
			WriteResult();
			Info("host quits: Quit game in the pause menu");
			class'UR_PauseMenuListener'.static.FindMenu().List.OnItemClicked(class'UR_PauseMenuListener'.static.FindMenu().List,
				class'UR_PauseMenuListener'.static.FindMenu().m_optQuitGame);
			MEStep = 30;
			NextPhase();
			return;
		}
		Info("mission end: the host leaves the mission (pause menu, Exit)");
		class'UR_PauseMenuListener'.static.FindMenu().Disconnect();
		MEStep = 2;
		NextPhase();
		return;
	case 20: // -CampaignEnd: the end-of-mission screen, validated like the Enter key
		if (MissionSummaryScreen() == none && XComHQPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres) != none)
		{
			// back on the Avenger without one
			Check(SummarySkipReason != "", "mission end: the game showed no end-of-mission screen, as expected after this mission (" $ SummarySkipReason $ ")");
			MEStep = 21;
			NextPhase();
			return;
		}
		if (MissionSummaryScreen() == none)
		{
			if (WaitTime > 180)
			{
				Fail("mission end: no end-of-mission screen 180 s after the victory");
				Finish();
			}
			return;
		}
		if (WaitTime < 5)
			return;
		// #125: the co-op poster taken here and by every player first (the host's Continue waits for it)
		if (FindPoster() != none && FindPoster().bStarted && (!FindPoster().IsEveryoneDone(GetSpike()) || FindPoster().bHolding) && WaitTime < 40)
			return;
		CheckHostPoster();
		Pass("mission end: the end-of-mission screen is shown");
		// #93: no automatic photo (unless bAutoMissionPhoto), the poster button left for a photo by hand
		Check(MissionSummaryScreen().bUserPhotoTaken != class'UR_Settings'.default.bAutoMissionPhoto,
			"mission end: the automatic photo " $ (class'UR_Settings'.default.bAutoMissionPhoto ? "kept (bAutoMissionPhoto)" : "skipped"));
		if (!MissionSummaryScreen().bAllSoldiersDead)
			Check(MissionSummaryScreen().m_PosterButton != none && MissionSummaryScreen().m_PosterButton.bIsVisible, "mission end: the host's summary has its poster button (photo by hand)");
		MissionSummaryScreen().CloseScreenTakePhoto();
		SummaryClosingTime = Elapsed;
		MEStep = 21;
		NextPhase();
		return;
	case 21: // back on the Avenger
		if (XComHQPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres) == none)
		{
			// #93: the summary's automatic photo, between Continue and the summary's close (the return to the Avenger,
			// and with it the players' notice, waits for that close)
			if (SummaryClosingTime > 0 && MissionSummaryScreen() == none)
			{
				Info("mission end: the summary's photo took " $ int((Elapsed - SummaryClosingTime) * 1000) $ " ms (Continue to the summary closed)");
				SummaryClosingTime = 0;
			}
			if (MissionSummaryScreen() != none && WaitTime > 20)
			{
				MissionSummaryScreen().CloseScreenTakePhoto(); // the photo may have kept it open
				WaitTime = 0;
			}
			if (WaitTime > 300)
			{
				Fail("mission end: not back on the Avenger 300 s after the end-of-mission screen");
				Finish();
			}
			return;
		}
		Pass("mission end: the host is back on the Avenger after " $ int(WaitTime) $ " s");
		Check(GetSpike().bHostingServer && !GetSpike().bOwnershipSet, "mission end: on the Avenger, the host still hosts the session, the soldiers forgotten");
		if (FromAvenger)
		{
			// Level 3, step 3: the plan came back from the mission with the soldiers (campaign).
			GetCrewUnits(Units);
			Check(CountStoredFor(Units, GetSpike().PlayerIds[1]) > 0,
				"mission end: back on the Avenger, the campaign still has the plan (" $ CountStoredFor(Units, GetSpike().PlayerIds[1])
				$ " soldier(s) with player 2's id, " $ NumPlannedForClient $ " planned before the mission)");
		}
		MEStep = 22;
		NextPhase();
		return;
	case 22: // the clients came back to the main menu, in the session
		if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY) < NumClients)
		{
			if (WaitTime > 180)
			{
				Fail("mission end: the clients did not come back to the main menu in the session (" $ class'UR_Players'.static.DescribeStates() $ ")");
				Finish();
			}
			return;
		}
		Pass("mission end: every client is back on the main menu, still in the session, " $ int(WaitTime) $ " s after the host reached the Avenger");
		Info("mission end: the return to the Avenger " $ (GetSpike().NumServerProbesAlive > 0 ? "kept the host's server (players answered the roll call)"
			: (GetSpike().NumServerRestarts > 0 ? "shut the host's server down (restarted, " $ GetSpike().NumServerRestarts $ " restart(s))" : "left no trace (neither answer nor restart)")));
		MEStep = 23;
		NextPhase();
		return;
	case 23: // the after-action screen, validated like the player; then the clients open the Avenger (campaign shared)
		// The Skyranger's screen first (UIDropShipBriefing_MissionEnd, "press any key"): the key sets this flag.
		if (!class'WorldInfo'.static.GetWorldInfo().bContinueToSeamlessTravelDestination && WaitTime > 5)
		{
			Info("mission end: end of the Skyranger's screen, a key pressed");
			class'WorldInfo'.static.GetWorldInfo().bContinueToSeamlessTravelDestination = true;
			WaitTime = 0;
			return;
		}
		if (AfterActionScreen() != none)
		{
			// The campaign is shared during it: the clients show it too (UR_PostMission); give them time to load it.
			if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) < NumClients && WaitTime < 180)
				return;
			if (AfterActionSince == 0)
				AfterActionSince = Elapsed;
			if (Elapsed - AfterActionSince > 60) // the clients load the Avenger, then open the screen
			{
				CheckDebrief();
				Check(GetSpike().DebriefArrived.Length >= NumClients, "debrief: every player told the host it is on its after-action screen ("
					$ GetSpike().DebriefArrived.Length $ "/" $ NumClients $ ")");
				Check(!ContinueGreyed(), "debrief: the host's Continue given back once every player saw the debrief");
				CheckFeatCounts();
				Check(CountTestChats() >= NumClients, "chat: every player's message on the Avenger reached the host (" $ CountTestChats() $ "/" $ NumClients $ ")");
				Info("mission end: the host validates the after-action screen");
				PrepareCleaningCheck();
				AfterActionScreen().OnContinue();
				AfterActionSince = 0;
				WaitTime = 0;
			}
			return;
		}
		if (LootScreen() != none)
		{
			if (WaitTime > 15)
			{
				Info("mission end: the host closes the loot screen (" $ class'UIUtilities_Strategy'.static.GetXComHQ().LootRecovered.Length $ " recovered, " $ LootScreen().List.ItemCount $ " entries)");
				LootScreen().CloseScreen();
				WaitTime = 0;
			}
			return;
		}
		if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) < NumClients)
		{
			if (Elapsed - NetLogTime > 20)
			{
				NetLogTime = Elapsed;
				Info("mission end: waiting for the share, host screens: " $ DescribeScreenStack());
			}
			if (WaitTime > 240)
			{
				Fail("mission end: the clients did not get the Avenger 240 s after the after-action screen (" $ class'UR_Players'.static.DescribeStates() $ ")");
				Finish();
			}
			return;
		}
		Pass("mission end: the campaign was shared with every client after the after-action screen (" $ int(WaitTime) $ " s)");
		if (CleanSoldiers == 0)
			PrepareCleaningCheck(); // (no after-action screen after the final mission; the pop-up on screen holds the cleaning)
		MEStep = 24;
		NextPhase();
		return;
	case 24: // the clients' games survive the Avenger (crash measured after Gatecrasher)
		if (WaitTime < 45)
			return;
		Check(class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) == NumClients,
			"mission end: every client is still on the Avenger 45 s later (" $ class'UR_Players'.static.DescribeStates() $ ")");
		MEStep = 25;
		NextPhase();
		return;
	case 25: // #134, #82: the past missions' enemies leave the campaign once the Avenger is free (UR_HistoryCleaner)
		if (HistoryCleanerRuns())
		{
			CloseTopScreen();
			if (WaitTime < 180)
				return;
			Fail("history cleaning: still waiting after 180 s (" $ DescribeScreenStack() $ ")");
		}
		CheckCleaning();
		Info("history cleaning over: " $ `XCOMHISTORY.GetNumGameStates() $ " frames");
		MEStep = 26;
		NextPhase();
		return;
	case 26: // the players' Avenger still there once the cleaned campaign was sent
		if (WaitTime < 40)
			return;
		Check(class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) == NumClients,
			"history cleaning: every client is still on the Avenger 40 s later (" $ class'UR_Players'.static.DescribeStates() $ ")");
		MEStep = 6;
		NextPhase();
		return;
	case 11: // -LoadInMission: the load screen
		if (!LoadThroughScreen())
			return;
		MEStep = 10;
		NextPhase();
		return;
	case 30: // -HostQuits: the game's question, accepted; the game exits half a second later (the players told first)
		if (WaitTime < 1)
			return;
		if (UIDialogueBox(`PRES.ScreenStack.GetScreen(class'UIDialogueBox')) == none || !UIDialogueBox(`PRES.ScreenStack.GetScreen(class'UIDialogueBox')).ShowingDialog())
		{
			class'UR_Log'.static.Add("AUTOTEST FAIL: host quits: no question after Quit game");
			Quit(2);
			MEStep = 32;
			return;
		}
		class'UR_Log'.static.Add("AUTOTEST INFO: host quits: the question accepted, the game exits");
		UIDialogueBox(`PRES.ScreenStack.GetScreen(class'UIDialogueBox')).OnAccept();
		MEStep = 31;
		NextPhase();
		return;
	case 31:
		if (WaitTime > 10)
		{
			class'UR_Log'.static.Add("AUTOTEST FAIL: host quits: the game still runs 10 s after the question");
			Quit(1);
			MEStep = 32;
		}
		return;
	case 32:
		return;
	case 10: // -LoadInMission: the new mission is there, the shared one is over
		if (`TACTICALRULES == none || GetSpike().bOwnershipSet || class'UR_HostTacticalListener'.static.FindHUD() == none)
		{
			if (WaitTime > 180)
			{
				Fail("mission end: the save loaded from the mission did not end the shared mission after 180 s");
				Finish();
			}
			return;
		}
		Check(GetSpike().bHostingServer, "mission end: the save loaded from the mission, the host still hosts the session, the soldiers forgotten");
		MEStep = 4; // the second mission is shared once the clients are back (case 4, then 5)
		NextPhase();
		return;
	case 2:
		if (`TACTICALRULES != none || class'UR_ShellListener'.static.FindBox() == none)
		{
			if (WaitTime > 120)
			{
				Fail("mission end: the host is not back on the main menu after 120 s");
				Finish();
			}
			return;
		}
		Check(GetSpike().bHostingServer && !GetSpike().bOwnershipSet, "mission end: back on the main menu, the host still hosts the session, the soldiers forgotten");
		MEStep = 3;
		NextPhase();
		return;
	case 3:
		if (TransferCancel && !bTransferCancelled)
		{
			// the last player cancelled its transfer screen: it left the session, the host's box says so; the others come
			// back and play on (one client alone: the scenario ends there)
			if ((class'UR_Players'.static.GetState(NumClients) != class'UR_Players'.const.STATE_EMPTY
				|| class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY) < NumClients - 1) && WaitTime < 120)
				return;
			Check(class'UR_Players'.static.GetState(NumClients) == class'UR_Players'.const.STATE_EMPTY && GetSpike().bHostingServer,
				"transfer cancel: the last player left the session, the host still hosts it (" $ class'UR_Players'.static.DescribeStates() $ ")");
			bTransferCancelled = true;
			if (NumClients <= 1)
			{
				MEStep = 6;
				NextPhase();
				return;
			}
			--NumClients; // (the others go on with the second mission)
			Info("transfer cancel: " $ NumClients $ " client(s) left in the session, they go on");
		}
		if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY) < NumClients)
		{
			if (WaitTime > 180)
			{
				Fail("mission end: the clients did not come back to the main menu in the session (" $ class'UR_Players'.static.DescribeStates() $ ")");
				Finish();
			}
			return;
		}
		Pass("mission end: every client is back on the main menu, still in the session, after " $ int(WaitTime) $ " s");
		Check(ShowsEverySlot(class'UR_ShellListener'.static.GetShownRoster(), NumClients + 1), "mission end: the host's box still lists the players ("
			$ class'UR_ShellListener'.static.GetShownRoster() $ ")");
		Info("mission end: the host loads the save again (load screen)");
		MEStep = 12;
		NextPhase();
		return;
	case 12: // the main menu's load screen
		if (!LoadThroughScreen())
			return;
		MEStep = 4;
		NextPhase();
		return;
	case 4:
		if (`TACTICALRULES == none || !GetSpike().bOwnershipSet)
		{
			if (WaitTime > 240)
			{
				Fail("mission end: the second mission was not shared after 240 s");
				Finish();
			}
			return;
		}
		Pass("mission end: the second mission was shared automatically");
		MEStep = 5;
		NextPhase();
		return;
	case 5:
		if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) < NumClients)
		{
			if (WaitTime > 300)
			{
				Fail("mission end: the clients were not synchronized in the second mission after 300 s");
				Finish();
			}
			return;
		}
		Pass("mission end: every client synchronized in the second mission");
		MEStep = 6;
		NextPhase();
		return;
	case 6:
		if (WaitTime > 15)
		{
			// playtest of 2026-12-19: after a save loaded from the mission, the host had no combat interface until the
			// next turn
			if (LoadInMission)
				Check(`PRES.m_kTacticalHUD != none && `PRES.m_kTacticalHUD.bIsVisible, "mission end: the save loaded from the mission, the host's combat interface is shown ("
					$ class'UR_ClientRuleset'.static.VisibleCombatUI() $ ", turn overlay: other turn " $ `PRES.m_kTurnOverlay.IsShowingOtherTurn() $ ", alien turn " $ `PRES.m_kTurnOverlay.IsShowingAlienTurn()
					$ ", wait for internal update " $ (`PRES.m_kTacticalHUD != none && `PRES.m_kTacticalHUD.m_bIgnoreShowUntilInternalUpdate) $ ")");
			Finish();
		}
		return;
	}
}

/// (diagnosis) Every 10 s while the game's network manager has data in its queues (a full history being sent or
/// received...): what each queued item is and how far it got (bunches), and the connections' history positions.
function LogNetTransfer()
{
	local XComGameStateNetworkManager NetMgr;
	local string Text;
	local int Idx;

	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	if (NetMgr.InGameData.Length == 0 && NetMgr.OutGameData.Length == 0)
	{
		if (bNetQueuesBusy)
		{
			Info("net: queues empty again");
			NetQuietTime = Elapsed;
		}
		bNetQueuesBusy = false;
		return;
	}
	if (bNetQueuesBusy && Elapsed - NetLogTime < 10)
		return;
	bNetQueuesBusy = true;
	NetLogTime = Elapsed;
	Text = "net: in " $ NetMgr.InGameData.Length $ ", out " $ NetMgr.OutGameData.Length $ ", since last send " $ NetMgr.TimeSinceLastNetworkSend $ " s;";
	for (Idx = 0; Idx < NetMgr.OutGameData.Length && Idx < 4; ++Idx)
		Text @= "OUT[" $ Idx $ "] type " $ NetMgr.OutGameData[Idx].GameDataType $ " state " $ NetMgr.OutGameData[Idx].PendingState
			$ " bunch " $ NetMgr.OutGameData[Idx].BunchOffset $ "/" $ NetMgr.OutGameData[Idx].TotalBunches $ " raw " $ NetMgr.OutGameData[Idx].GameStateRaw.Length
			$ " conn " $ NetMgr.OutGameData[Idx].ConnectionIndex $ " tick " $ NetMgr.OutGameData[Idx].LastUpdateTick $ ";";
	for (Idx = 0; Idx < NetMgr.InGameData.Length && Idx < 4; ++Idx)
		Text @= "IN[" $ Idx $ "] type " $ NetMgr.InGameData[Idx].GameDataType $ " state " $ NetMgr.InGameData[Idx].PendingState
			$ " bunch " $ NetMgr.InGameData[Idx].BunchOffset $ "/" $ NetMgr.InGameData[Idx].TotalBunches $ " raw " $ NetMgr.InGameData[Idx].GameStateRaw.Length
			$ " tick " $ NetMgr.InGameData[Idx].LastUpdateTick $ ";";
	for (Idx = 0; Idx < NetMgr.Connections.Length; ++Idx)
		Text @= "CONN[" $ Idx $ "] send " $ NetMgr.Connections[Idx].CurrentSendHistoryIndex $ " recv " $ NetMgr.Connections[Idx].CurrentRecvHistoryIndex
			$ " full " $ NetMgr.Connections[Idx].bHasFullHistory $ ";";
	Info(Text);
}

/// Host: the detail of a player's soldier: its menu greyed (the soldier is the player's), a "player: ..." button that gives
/// the soldier to the next player (twice: to the host, then back).
function HostCheckPlayerSoldierDetail(XComPlayerController PC)
{
	local UIArmory_MainMenu Armory;
	local UIListItemString Give;
	local int Idx, NumEnabled, UnitID;

	Armory = UIArmory_MainMenu(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu'));
	if (!Check(Armory != none, "avenger: the detail of the player's soldier opens"))
		return;
	UnitID = Armory.GetUnitRef().ObjectID;
	for (Idx = 0; Idx < Armory.List.ItemCount; ++Idx)
	{
		if (UIListItemString(Armory.List.GetItem(Idx)) != none && !UIListItemString(Armory.List.GetItem(Idx)).bDisabled)
			++NumEnabled;
	}
	Check(class'UR_Ownership'.static.OwnerSlotOf(UnitID) == 1 && NumEnabled == 0, "avenger: the player's soldier is greyed here (" $ NumEnabled $ " entries not)");
	Give = class'UR_StrategyClientListener'.static.GiveEntry(Armory);
	if (Check(Give != none && Give.bIsVisible, "avenger: the soldier detail has the player entry, last in its list (" $ (Give != none ? Give.Text : "none") $ ")"))
	{
		// each player gives its own soldiers (decision of 2026-12-05): greyed here, a click does nothing
		Check(Give.bDisabled, "avenger: the player entry is greyed on the player's soldier here");
		Armory.List.OnItemClicked(Armory.List, Armory.List.GetItemIndex(Give));
		Check(class'UR_Ownership'.static.GetPlannedOwner(UnitID) == 1, "avenger: the host cannot give the player's soldier");
	}
	Armory.CloseScreen();
}

/// Host: the ADVENT operations as another mod shows them, by its own class (#28): a mod's here if one replaces them, else
/// the test's.
function OpenModOperations(XComHQPresentationLayer Pres)
{
	local UIAdventOperations Screen;

	if (class'Engine'.static.GetEngine().ModClassOverrides.Find('BaseGameClass', 'UIAdventOperations') != INDEX_NONE)
	{
		Pres.UIAdventOperations(false);
	}
	else
	{
		Screen = Pres.Spawn(class'UR_TestModOperations', Pres);
		Pres.ScreenStack.Push(Screen, Pres.Get3DMovie());
	}
	Screen = UIAdventOperations(Pres.ScreenStack.GetFirstInstanceOf(class'UIAdventOperations'));
	Check(Screen != none && class'UR_ModCompat'.static.IsModClass(Screen.Class), "avenger: the ADVENT operations open here in a mod's own class ("
		$ (Screen != none ? string(Screen.Class.Name) : "none") $ ")");
}

/// Client: the host's ADVENT operations (G4) open here, then close with the host's. Checked once.
function ClientHostScreenTick(XComPlayerController PC)
{
	local UIScreen Screen;

	if (bCheckedHostScreenClosed || AvOrdersStep < 9) // (#154: the end of the month's own first, OrdersClientTick)
		return;
	Screen = PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAdventOperations');
	if (!bCheckedHostScreenShown)
	{
		if (Screen == none || GetSpike().ClientAlertScreenNames.Find(string(Screen.Name)) == INDEX_NONE)
			return;
		bCheckedHostScreenShown = true;
		Pass("client avenger: the host's ADVENT operations are shown here");
		Info("client avenger: the campaign's reception was shown in the main menu box: " $ GetSpike().bShowedReceiving);
		return;
	}
	// the host closes its own: ours stays (rule of playtest 3), we close it with our CLOSE button
	if (Screen == none || !HostClosedOurCopy(Screen))
		return;
	bCheckedHostScreenClosed = true;
	Pass("client avenger: the ADVENT operations stay here after the host closed its own");
	if (Check(PC.Pres.ScreenStack.GetCurrentScreen() != Screen || class'UR_StrategyClientListener'.static.FindDismissButton() != none, "client avenger: they have a CLOSE button here"))
	{
		if (class'UR_StrategyClientListener'.static.FindDismissButton() != none)
			class'UR_StrategyClientListener'.static.FindDismissButton().OnClickedDelegate(class'UR_StrategyClientListener'.static.FindDismissButton());
		else
			Screen.CloseScreen();
		Check(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAdventOperations') == none || PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAdventOperations').bIsRemoved,
			"client avenger: our CLOSE button closes them");
	}
}

/// Client: the host closed its window: ours is still known as the host's (its name) but no longer bound to the host's.
function bool HostClosedOurCopy(UIScreen Screen)
{
	local int Idx;

	Idx = GetSpike().ClientAlertScreenNames.Find(string(Screen.Name));
	return Idx != INDEX_NONE && GetSpike().ClientAlertHostIds[Idx] == "";
}

/// Client: the mission window opened here for the host's (UR_AlertSync), or the first mission window when none is.
function UIMission FindHostMissionWindow(XComPlayerController PC)
{
	local UIScreen Screen;

	foreach PC.Pres.ScreenStack.Screens(Screen)
	{
		if (UIMission(Screen) != none && GetSpike().ClientAlertScreenNames.Find(string(Screen.Name)) != INDEX_NONE)
			return UIMission(Screen);
	}
	return UIMission(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIMission'));
}

/// Client: the host's mission window (G2) opens here (its launch greyed), then closes with the host's. Checked once.
function ClientMissionWindowTick(XComPlayerController PC)
{
	local UIMission Window;
	local string Found;

	if (bCheckedMissionWindowClosed)
	{
		WindowUnderDialogTick(PC);
		return;
	}
	// only a window opened for the host's (UR_AlertSync): the test save's geoscape opens its final mission's by itself.
	// Any mission window: the host may pick the final mission rather than a guerrilla op (UIMission_GoldenPath).
	Window = FindHostMissionWindow(PC);
	if (Window != none && GetSpike().ClientAlertScreenNames.Find(string(Window.Name)) == INDEX_NONE && !bCheckedMissionWindowShown)
		Window = none;
	if (!bCheckedMissionWindowShown)
	{
		if (Window == none)
		{
			if (MissionWindowSeenTime > 0)
				MissionWindowGoneTime = Elapsed;
			MissionWindowSeenTime = 0;
			return;
		}
		if (MissionWindowSeenTime == 0)
			MissionWindowSeenTime = Elapsed;
		if (Elapsed - MissionWindowSeenTime < 4)
			return;
		bCheckedMissionWindowShown = true;
		WindowMissionID = Window.MissionRef.ObjectID;
		Pass("client avenger: the host's mission window is shown here (" $ Window.Class.Name $ ", mission " $ Window.MissionRef.ObjectID $ ")");
		Check(class'UR_StrategyClientListener'.static.CountActiveControls(Window, Found) == 0, "client avenger: nothing to launch in it (" $ Found $ ")");
		return;
	}
	if (Window == none || !HostClosedOurCopy(Window))
		return;
	bCheckedMissionWindowClosed = true;
	Pass("client avenger: the mission window stays here after the host closed its own (we close it)");
	Window.CloseScreen();
}

/// Client, after the host's mission window: the same one again (as if the host opened it) while a dialog box is open
/// here: the window under the dialog is the one followed, not the dialog.
function WindowUnderDialogTick(XComPlayerController PC)
{
	local TDialogueBoxData Data;
	local UIDialogueBox Dialog;
	local UIMission Window;
	local array<byte> Params;

	if (WindowUnderDialogStep >= 2)
	{
		ModMissionWindowTick(PC);
		return;
	}
	Window = WindowUnderDialogStep == 0 ? FindHostMissionWindow(PC) : none;
	if (Window != none)
	{
		// (the host may show a second one, a guerrilla op, after the final mission's its game opens by itself)
		if (WindowMissionID <= 0 || UIMission_GOps(Window) != none)
			WindowMissionID = Window.MissionRef.ObjectID;
		if (HostClosedOurCopy(Window))
		{
			Window.CloseScreen();
			return;
		}
		if (UIMission_GOps(Window) != none)
			return; // (still the host's)
	}
	if (WindowUnderDialogStep == 0 && (WindowMissionID <= 0 || !bCheckedGeoscape || !IsGeoscapeOnTop(PC)))
		return;
	Dialog = UIDialogueBox(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIDialogueBox'));
	if (WindowUnderDialogStep == 0)
	{
		if (Dialog != none && Dialog.ShowingDialog())
			return; // (a dialog of another check: after it)
		WindowUnderDialogStep = 1;
		WindowUnderDialogTime = Elapsed;
		Data.strTitle = "AUTOTEST";
		Data.strText = "A window of the host opens under this one";
		Data.strAccept = "OK";
		PC.Pres.UIRaiseDialog(Data);
		class'UR_Players'.static.AddString("AUTOTEST_Window", Params);
		class'UR_Players'.static.AddInt(WindowMissionID, Params);
		class'UR_Players'.static.AddString("", Params);
		class'UR_AlertSync'.static.OnReceiveMissionWindow(Params);
		Window = FindTestMissionWindow("AUTOTEST_Window");
		Check(UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()) != none, "client avenger: our dialog box stays above the host's mission window (" $ PC.Pres.ScreenStack.GetCurrentClass() $ ")");
		Check(Window != none && Window.MissionRef.ObjectID == WindowMissionID, "client avenger: under a dialog box, the host's mission window is the one followed ("
			$ (Window != none ? Window.Class.Name $ ", mission " $ Window.MissionRef.ObjectID : "none") $ ")");
		return;
	}
	if (Elapsed - WindowUnderDialogTime < 1)
		return;
	WindowUnderDialogStep = 2;
	if (Dialog != none && Dialog.ShowingDialog())
		Dialog.OnCancel();
	Window = FindTestMissionWindow("AUTOTEST_Window");
	if (Window != none)
		Window.CloseScreen();
}

/// Client: our copy of a mission window the test said the host opened, by its id.
function UIMission FindTestMissionWindow(string Id)
{
	local int Idx;

	Idx = GetSpike().ClientAlertHostIds.Find(Id);
	return UIMission(Idx != INDEX_NONE ? class'UR_AlertSync'.static.FindScreen(`HQPRES, GetSpike().ClientAlertScreenNames[Idx]) : none);
}

/// The geoscape, or a mission window, a faction's popup (young campaign) or a dialog box over it, is what shows: no other check's screen is open over it.
static function bool IsGeoscapeOnTop(XComPlayerController PC)
{
	local UIScreen Top;

	Top = PC.Pres.ScreenStack.GetCurrentScreen();
	return PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIStrategyMap') != none
		&& (UIStrategyMap(Top) != none || UIMission(Top) != none || UIFactionPopup(Top) != none || UIDialogueBox(Top) != none);
}

/// Client, then (#28): the host shows a mission in a window of a mod's own class: the same class here, nothing to launch in
/// it, our CLOSE button closes it.
function ModMissionWindowTick(XComPlayerController PC)
{
	local UIMission Window;
	local array<byte> Params;
	local string Found;

	if (WindowUnderDialogStep == 4)
		return;
	if (WindowUnderDialogStep == 2)
	{
		WindowUnderDialogStep = 3;
		WindowUnderDialogTime = Elapsed;
		class'UR_Players'.static.AddString("AUTOTEST_ModWindow", Params);
		class'UR_Players'.static.AddInt(WindowMissionID, Params);
		class'UR_Players'.static.AddString(PathName(class'UR_TestModMission'), Params);
		class'UR_AlertSync'.static.OnReceiveMissionWindow(Params);
		return;
	}
	if (Elapsed - WindowUnderDialogTime < 2)
		return;
	WindowUnderDialogStep = 4;
	Window = FindTestMissionWindow("AUTOTEST_ModWindow");
	if (!Check(UR_TestModMission(Window) != none && Window.MissionRef.ObjectID == WindowMissionID,
		"client avenger: the host's mission window of a mod's own class opens here in that class (" $ (Window != none ? string(Window.Class.Name) : "none") $ ")"))
		return;
	Check(class'UR_StrategyClientListener'.static.CountActiveControls(Window, Found) == 0, "client avenger: nothing to launch in the mod's mission window (" $ Found $ ")");
	if (PC.Pres.ScreenStack.GetCurrentScreen() != Window)
	{
		Info("client avenger: " $ PC.Pres.ScreenStack.GetCurrentClass() $ " over the mod's mission window, our CLOSE button not checked");
		Window.CloseScreen();
		return;
	}
	if (Check(class'UR_StrategyClientListener'.static.FindDismissButton() != none, "client avenger: the mod's mission window has our CLOSE button"))
		class'UR_StrategyClientListener'.static.FindDismissButton().OnClickedDelegate(class'UR_StrategyClientListener'.static.FindDismissButton());
	Check(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UR_TestModMission') == none, "client avenger: our CLOSE button closes the mod's mission window");
}

/// Client: the host's alert (G1, UR_AlertSync) opens here, then closes with the host's. Checked once.
function ClientAlertTick(XComPlayerController PC)
{
	local UIAlert Alert;
	local UIButton Close;

	if (bCheckedAlertClosed)
		return;
	if (!bCheckedAlertShown)
	{
		// the host test's own (AvengerLaunchTick 31): the pop-ups of our intents come and go before it (the host closes them)
		Alert = UIAlert(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert'));
		if (GetSpike().ClientAlertHostIds.Length == 0 || Alert == none || Alert.eAlertName != 'eAlert_ForceUnderstrength')
			return;
		bCheckedAlertShown = true;
		Pass("client avenger: the host's alert is shown here (" $ Alert.eAlertName $ ")");
		return;
	}
	if (UIAlert(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert')) == none)
	{
		// (shown over one of our test's screens, it may go with it when that one closes, measured: not the host's doing)
		bCheckedAlertClosed = true;
		Info("client avenger: our copy of the host's alert went with the screen under it, its closing not checked");
		return;
	}
	if (!HostClosedOurCopy(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert')))
		return;
	bCheckedAlertClosed = true;
	Pass("client avenger: the alert stays here after the host closed its own");
	Alert = UIAlert(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert'));
	Close = Alert.Button2.bIsVisible ? Alert.Button2 : Alert.Button1;
	Close.OnClickedDelegate(Close);
	Check(Alert.bIsRemoved, "client avenger: its button closes it (" $ Close.Text $ ")");
}

/// Client on the host's Avenger: the host's geoscape opens here while the host is on it; our time paused, the host's
/// clock shown (several times received while the host's time runs); it closes when the host leaves it. Checked once.
function ClientGeoscapeTick(XComPlayerController PC)
{
	local UR_NetSpike Spike;
	local XGGeoscape Geoscape;
	local UR_StrategyClientListener Listener;
	local string ScanFound;
	local XComGameState_ScanningSite PickedSite;

	Spike = GetSpike();
	if (bCheckedGeoscapeClosed || Spike.ClientPostMissionTarget != class'UR_PostMission'.const.STAGE_GEOSCAPE && GeoscapeSeenTime == 0)
		return;
	if (!bCheckedGeoscape)
	{
		if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIStrategyMap') == none)
		{
			// the host is on the geoscape, not us: the players' list says it; we go and look (UR_GeoscapeSync)
			if (JoinSeenTime == 0)
				JoinSeenTime = Elapsed;
			// (not during the recruitment's test: going to the geoscape closes its screen, autotest of 2026-12-18)
			if (!bCheckedJoin && Elapsed - JoinSeenTime > 12 && (AvClientStep < 67 || AvClientStep > 69))
			{
				bCheckedJoin = true;
				Check(class'UR_PlayerPlaces'.static.ListShown() && class'UR_PlayerPlaces'.static.ShownPlace(class'UR_Players'.const.HOST_SLOT) == class'UR_PlayerPlaces'.const.PLACE_GEOSCAPE,
					"client avenger: the host is on the geoscape: the players' list says it (host's place " $ class'UR_PlayerPlaces'.static.ShownPlace(class'UR_Players'.const.HOST_SLOT) $ ")");
				class'UR_GeoscapeSync'.static.Join();
			}
			return;
		}
		if (GeoscapeSeenTime == 0)
		{
			GeoscapeSeenTime = Elapsed;
			GeoscapeTimesBefore = Spike.NumHostTimes;
			AddModMapControls(`HQPRES.StrategyMap2D);
		}
		if (Elapsed - GeoscapeSeenTime < 18)
			return;
		bCheckedGeoscape = true;
		// under another window, the listener leaves it for when it is back on top: done here as then
		Info("client avenger: the geoscape checked, top screen " $ PC.Pres.ScreenStack.GetCurrentClass() $ ", map visible " $ `HQPRES.StrategyMap2D.bIsVisible);
		if (!`HQPRES.StrategyMap2D.bIsVisible)
		{
			Listener = new class'UR_StrategyClientListener';
			Listener.ApplyTo(`HQPRES.StrategyMap2D);
		}
		Geoscape = `GAME.GetGeoscape();
		Pass("client avenger: the host's geoscape opened here too");
		ScanFound = "";
		CheckModMapControls(`HQPRES.StrategyMap2D);
		// a place picked here, like a click on it (playtest 5: the map stuck in flight): no flight, the map back (checked below)
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_ScanningSite', PickedSite)
		{
			if (PickedSite.ObjectID != class'UIUtilities_Strategy'.static.GetXComHQ().CurrentLocation.ObjectID && PickedSite.CanBeScanned())
				break;
			PickedSite = none;
		}
		if (PickedSite != none)
		{
			PickedSite.ConfirmSelection();
			PickedSiteTime = Elapsed;
		}
		Check(class'UR_StrategyClientListener'.static.CountActiveControls(`HQPRES.StrategyMap2D, ScanFound,, true) == 0,
			"client avenger: the geoscape's scan buttons do not answer here (" $ ScanFound $ "), "
			$ CountVisibleScanButtons(`HQPRES.StrategyMap2D, 0) $ " shown (their meter)");
		Check(Geoscape.m_fTimeScale == 0, "client avenger: our geoscape's time does not run (" $ Geoscape.m_fTimeScale $ ")");
		// (the test save's campaign is at its final mission: the game does not run the time then, the host sends its clock
		// once; the clock running is checked in a real game)
		ClockCheckTime = Elapsed;
	}
	if (ClockCheckTime > 0)
	{
		Geoscape = `GAME.GetGeoscape();
		// (a time just received is shown at the next frame)
		if (!(Spike.bClientHostTime && Geoscape.m_kDateTime.m_iDay == Spike.ClientHostTime.m_iDay && int(Geoscape.m_kDateTime.m_fTime) == int(Spike.ClientHostTime.m_fTime))
			&& Elapsed - ClockCheckTime < 1)
			return;
		ClockCheckTime = 0;
		Check(Spike.bClientHostTime && Geoscape.m_kDateTime.m_iDay == Spike.ClientHostTime.m_iDay && int(Geoscape.m_kDateTime.m_fTime) == int(Spike.ClientHostTime.m_fTime),
			"client avenger: our clock is the host's (" $ Spike.NumHostTimes $ " time(s) received, " $ (Spike.NumHostTimes - GeoscapeTimesBefore) $ " on the geoscape, day " $ Geoscape.m_kDateTime.m_iDay $ " " $ int(Geoscape.m_kDateTime.m_fTime) $ " s)");
		return;
	}
	if (PickedSiteTime > 0 && Elapsed - PickedSiteTime > 3)
	{
		PickedSiteTime = 0;
		Check(`HQPRES.StrategyMap2D != none && `HQPRES.StrategyMap2D.m_eUIState != eSMS_Flight && !class'UIUtilities_Strategy'.static.GetXComHQ().IsCurrentlyInFlight(),
			"client avenger: a place picked on the geoscape: no flight here, the map back to normal (state " $ (`HQPRES.StrategyMap2D != none ? string(`HQPRES.StrategyMap2D.m_eUIState) : "no map") $ ")");
	}
	if (Spike.ClientPostMissionTarget == class'UR_PostMission'.const.STAGE_GEOSCAPE)
		return;
	if (GeoscapeLeftTime == 0)
		GeoscapeLeftTime = Elapsed;
	if (Elapsed - GeoscapeLeftTime < 5 || WindowUnderDialogStep < 4 && Elapsed - GeoscapeLeftTime < 15)
		return; // (the mission windows' checks need it, WindowUnderDialogTick)
	// the host left: ours stays (we leave when we want), and we leave
	bCheckedGeoscapeClosed = true;
	Check(`HQPRES.StrategyMap2D != none, "client avenger: our geoscape stays open after the host left it (we leave when we want)");
	if (`HQPRES.StrategyMap2D != none)
		`HQPRES.StrategyMap2D.CloseScreen();
}

/// Client on the host's Avenger, level 3 step 5: the host's squad screen opens here while the host is on it; the launch
/// greyed; the slots shared out between the players: ours editable, the others locked; one of our soldiers taken out of
/// our slot then put back (sent to the host, which applies it on its screen); a slot of the host refused here.
function ClientSquadTick(XComPlayerController PC)
{
	local UR_UISquadSelect Squad;
	local UISquadSelect_ListItem Item;
	local StateObjectReference NoUnit;
	local int Idx, NumOurs, NumOursOk, NumOthers, NumOthersOk, Forwarded;
	local array<int> Players;
	local UIPersonnel_SquadSelect Picker;
	local array<StateObjectReference> Units;
	local UISquadSelect_ListItem OurFreeItem;

	if (bCheckedSquad)
		return;
	Squad = UR_UISquadSelect(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	if (Squad == none)
	{
		if (OwnSquadSize == 0)
			OwnSquadSize = class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission;
		class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission = 3; // (a mod's squad size of ours, not the host's: #28)
	}
	if (Squad == none || (!Squad.bIsVisible && SquadStep != 3)) // (3: the game's soldier list over it)
	{
		SquadSeenTime = 0;
		return;
	}
	if (SquadSeenTime == 0)
		SquadSeenTime = Elapsed;
	switch (SquadStep)
	{
	case 0:
		if (Elapsed - SquadSeenTime < 15)
			return; // the walk-up of the squad, the host's plan
		SquadSlotTested = -1;
		SquadHostSlot = -1;
		Pass("client avenger: the host's squad screen opened here too (step 5)");
		Check(Squad.LaunchButton != none && (Squad.LaunchButton.IsDisabled || !Squad.LaunchButton.bIsVisible), "client avenger: its launch button is greyed or gone (READY instead)");
		for (Idx = 0; Idx < Squad.m_kSlotList.ItemCount; ++Idx)
		{
			Item = UISquadSelect_ListItem(Squad.m_kSlotList.GetItem(Idx));
			if (Item == none || Item.SlotIndex >= Squad.SoldierSlotCount)
				continue;
			if (Squad.IsOurSlot(Item.SlotIndex))
			{
				++NumOurs;
				if (!Item.bDisabledLoadout && !Item.bDisabledDismiss && !Item.bHitTestDisabled)
					++NumOursOk;
				if (SquadSlotTested < 0 && Item.GetUnitRef().ObjectID > 0 && class'UR_StrategyClientListener'.static.IsOwnSoldier(Item.GetUnitRef().ObjectID))
				{
					SquadSlotTested = Item.SlotIndex;
					SquadUnitTested = Item.GetUnitRef().ObjectID;
				}
				if (OurFreeItem == none && (Item.GetUnitRef().ObjectID <= 0 || !class'UR_StrategyClientListener'.static.IsOwnSoldier(Item.GetUnitRef().ObjectID)))
					OurFreeItem = Item;
			}
			else
			{
				++NumOthers;
				if (Item.bDisabledLoadout && Item.bHitTestDisabled)
					++NumOthersOk;
				if (SquadHostSlot < 0)
					SquadHostSlot = Item.SlotIndex;
			}
		}
		Info("client avenger: squad slots: " $ Squad.SoldierSlotCount $ ", ours " $ NumOurs $ ", the others' " $ NumOthers);
		CheckBigSquad("client avenger", Squad, GetSpike().ClientSquadSlots); // (the host's, not our settings')
		if (GetSpike().SquadOwners.Length == 0)
			CheckSlotsGrouped("client avenger", Squad); // (a mod's squad: its soldiers' places)
		CheckSquadItemsSearch("client avenger", Squad);
		Check(UR_UISquadSelect_ListItem(Squad.m_kSlotList.GetItem(0)) != none, "client avenger: the squad's slots use our entry (the names in their player's colour)");
		// the slots shared out between the players as evenly as possible (UR_Ownership.SquadSlotOwner)
		class'UR_Ownership'.static.GetAssignableSlots(Players);
		if (GetSpike().SquadOwners.Length > 0)
			Check(NumOurs > 0 && NumOursOk == NumOurs, "client avenger: our slots of a mod's squad, editable (" $ NumOursOk $ "/" $ NumOurs $ ")");
		else
			Check(Players.Length > 0 && NumOurs >= Squad.SoldierSlotCount / Players.Length && NumOurs <= (Squad.SoldierSlotCount + Players.Length - 1) / Players.Length
			&& NumOursOk == NumOurs, "client avenger: our share of the squad's slots (" $ Squad.SoldierSlotCount $ " for " $ Players.Length $ " players), editable ("
			$ NumOursOk $ "/" $ NumOurs $ ")");
		Check(NumOthers > 0 && NumOthersOk == NumOthers, "client avenger: the host's slots are locked (" $ NumOthersOk $ "/" $ NumOthers $ ")");
		// a slot of the host: refused here, nothing sent
		Forwarded = GetSpike().NumStrategyForwarded;
		Squad.m_iSelectedSlot = SquadHostSlot;
		Squad.ChangeSlot(NoUnit);
		Check(GetSpike().NumStrategyForwarded == Forwarded, "client avenger: a slot of the host cannot be changed here");
		if (SquadSlotTested < 0 && OurFreeItem != none)
		{
			// none of ours in our slots (the final mission's plan): one put in through the game's soldier list, as a player
			SquadSlotTested = OurFreeItem.SlotIndex;
			SquadUnitTested = 0;
			OurFreeItem.OnClickedSelectUnitButton();
			SquadStep = 3;
			SquadStepTime = Elapsed;
			return;
		}
		if (SquadSlotTested < 0)
		{
			Info("client avenger: none of our soldiers in our slots, the slot change is not tested");
			bCheckedSquad = true;
			return;
		}
		// one of our soldiers out of our slot
		Squad.m_iSelectedSlot = SquadSlotTested;
		Squad.ChangeSlot(NoUnit);
		SquadStep = 1;
		SquadStepTime = Elapsed;
		return;
	case 1:
		if (InStr("," $ GetSpike().ClientSquadKey $ ",", "," $ SquadUnitTested $ ",") != INDEX_NONE)
		{
			if (Elapsed - SquadStepTime > 15)
			{
				Fail("client avenger: our soldier did not leave our slot within 15 s (squad " $ GetSpike().ClientSquadKey $ ")");
				bCheckedSquad = true;
			}
			return;
		}
		Pass("client avenger: our soldier taken out of our slot, done by the host (" $ int(Elapsed - SquadStepTime) $ " s)");
		// put back through the game's soldier list, as a player clicks (#135: the playtest's boxes went empty after it)
		for (Idx = 0; Idx < Squad.m_kSlotList.ItemCount; ++Idx)
		{
			Item = UISquadSelect_ListItem(Squad.m_kSlotList.GetItem(Idx));
			if (Item != none && Item.SlotIndex == SquadSlotTested)
				break;
		}
		if (Idx >= Squad.m_kSlotList.ItemCount)
		{
			Squad.m_iSelectedSlot = SquadSlotTested;
			NoUnit.ObjectID = SquadUnitTested;
			Squad.ChangeSlot(NoUnit);
			SquadStep = 2;
		}
		else
		{
			Item.OnClickedSelectUnitButton();
			SquadStep = 3;
		}
		SquadStepTime = Elapsed;
		return;
	case 3:
		Picker = UIPersonnel_SquadSelect(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIPersonnel_SquadSelect'));
		if (Picker == none || !Picker.bIsInited || Elapsed - SquadStepTime < 2)
		{
			if (Elapsed - SquadStepTime > 15)
			{
				Fail("client avenger: the game's soldier list did not open from our slot");
				bCheckedSquad = true;
			}
			return;
		}
		Units = Picker.GetCurrentData();
		for (Idx = 0; SquadUnitTested == 0 && Idx < Units.Length; ++Idx)
		{
			if (class'UR_StrategyClientListener'.static.IsOwnSoldier(Units[Idx].ObjectID))
				SquadUnitTested = Units[Idx].ObjectID;
		}
		Idx = Units.Find('ObjectID', SquadUnitTested);
		if (!Check(Idx != INDEX_NONE, "client avenger: our soldier is in the game's soldier list of our slot"))
		{
			Picker.CloseScreen();
			bCheckedSquad = true;
			return;
		}
		// what a click on its row does (UIPersonnel.OnSoldierSelected), without its row (the list builds its rows later)
		Picker.onSelectedDelegate(Units[Idx]);
		if (Picker.m_bRemoveWhenUnitSelected)
			Picker.CloseScreen();
		SquadStep = 2;
		SquadStepTime = Elapsed;
		return;
	case 2:
		if (InStr("," $ GetSpike().ClientSquadKey $ ",", "," $ SquadUnitTested $ ",") == INDEX_NONE)
		{
			if (Elapsed - SquadStepTime > 15)
			{
				Fail("client avenger: our soldier did not come back in our slot within 15 s (squad " $ GetSpike().ClientSquadKey $ ")");
				bCheckedSquad = true;
			}
			return;
		}
		Pass("client avenger: our soldier put back in our slot, done by the host (" $ int(Elapsed - SquadStepTime) $ " s)");
		bCheckedSquad = true;
		return;
	}
}

/// Client, the host's squad screen (UR_SquadReady): once our slots are checked, READY (the host waits for us), then the
/// mission leaves and we follow the host to the geoscape.
function ClientReadyTick(XComPlayerController PC)
{
	local UISquadSelect Squad;
	local UIButton Ready;

	if (bCheckedReadyFollow)
		return;
	Squad = UISquadSelect(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	if (!bClickedReady)
	{
		if (!bCheckedSquad || Squad == none || !Squad.bIsVisible)
			return;
		Ready = UIButton(Squad.GetChildByName('UR_ReadyButton', false));
		if (!Check(Ready != none && Ready.bIsVisible && !Ready.IsDisabled, "client avenger: the squad screen has our READY button"))
		{
			bCheckedReadyFollow = true;
			return;
		}
		Check(InStr(UIText(Squad.GetChildByName('UR_ReadyLine', false)).HtmlText, class'UR_Players'.static.SlotHtmlColor(0)) != INDEX_NONE,
			"client avenger: the squad screen says who is ready and who is waited for (" $ UIText(Squad.GetChildByName('UR_ReadyLine', false)).HtmlText $ ")");
		Check(UR_UISquadSelect(Squad).DescribeEmptyBoxes() == "", "client avenger: every soldier of the host's squad shows in its box (shown empty: " $ UR_UISquadSelect(Squad).DescribeEmptyBoxes() $ ")");
		Ready.OnClickedDelegate(Ready);
		bClickedReady = true;
		ReadyClickedTime = Elapsed;
		return;
	}
	if (!GetSpike().ClientSquadLaunched && DepartureSeenTime == 0) // (false again at the host's next stage)
	{
		ClientReadyLockTick(UR_UISquadSelect(Squad));
		if (Elapsed - ReadyClickedTime > 120)
		{
			Fail("client avenger: the mission did not leave 120 s after our READY");
			bCheckedReadyFollow = true;
		}
		return;
	}
	// (the test's mission leaves from the Avenger, not the geoscape: no flight to follow there; from the geoscape,
	// UR_PostMission takes us there)
	if (DepartureSeenTime == 0)
	{
		// #102: shown again only when the host's squad changed (it was every second while waiting: ~50 here)
		Check(GetSpike().NumEmptySquadBoxes == 0, "client avenger: no redraw of the squad screen left a soldier's box empty (" $ GetSpike().NumEmptySquadBoxes $ " did, see the log)");
		Check(GetSpike().NumClientSquadRebuilds <= 10, "client avenger: the squad screen rebuilt for the host's squad " $ GetSpike().NumClientSquadRebuilds $ " time(s) (at most 10)");
		if (ReadyLockStep < 3)
			Info("client avenger: the mission left before the READY lock was checked (step " $ ReadyLockStep $ ")");
		DepartureSeenTime = Elapsed;
		Pass("client avenger: everyone ready, the mission left (" $ int(Elapsed - ReadyClickedTime) $ " s; host on the geoscape: "
		$ (GetSpike().ClientPostMissionTarget == class'UR_PostMission'.const.STAGE_GEOSCAPE) $ ", us: " $ (`HQPRES.StrategyMap2D != none) $ ")");
		return;
	}
	// The departure's animation (about 10 s), then the host's next stage: our squad screen must not show again (playtest 6:
	// at the end of the animation the game cancelled the squad here and showed the screen again).
	if (Squad != none && Squad.bIsVisible && !bSquadCameBack)
	{
		bSquadCameBack = true;
		Fail("client avenger: our squad screen showed again after the departure (" $ int(Elapsed - DepartureSeenTime) $ " s after it)");
	}
	// (until 2 s after the host's next stage: the host then creates the mission and the connection goes)
	if (NextStageTime == 0 && GetSpike().ClientPostMissionShown != class'UR_PostMission'.const.STAGE_DEPARTURE)
		NextStageTime = Elapsed;
	if (NextStageTime == 0 || Elapsed - NextStageTime < 2)
		return;
	bCheckedReadyFollow = true;
	if (!bSquadCameBack)
		Pass("client avenger: after the departure, our squad screen stayed closed (" $ int(Elapsed - DepartureSeenTime) $ " s)");
}

/// Client, READY pressed (#64): our slots lock like the other players'; READY taken back unlocks them; READY again.
/// (The mission may leave first, the host being ready already: then not checked, an INFO line.)
function ClientReadyLockTick(UR_UISquadSelect Squad)
{
	local UIButton Ready;

	if (Squad == none || ReadyLockStep >= 3 || Elapsed - ReadyClickedTime < 1.5)
		return;
	Ready = UIButton(Squad.GetChildByName('UR_ReadyButton', false));
	if (ReadyLockStep == 0)
	{
		Check(Squad.bLockedReady && SlotsLocked(Squad, true, true), "client avenger: READY locks our slots too");
		ReadyLockStep = 1;
		Ready.OnClickedDelegate(Ready); // taken back
		ReadyClickedTime = Elapsed;
		return;
	}
	if (ReadyLockStep == 1)
	{
		Check(!Squad.bLockedReady && SlotsLocked(Squad, true, false), "client avenger: READY taken back unlocks our slots");
		ReadyLockStep = 2;
		Ready.OnClickedDelegate(Ready); // ready again: the mission can leave
		ReadyClickedTime = Elapsed;
		return;
	}
	ReadyLockStep = 3;
}

/// Screens of this class on the stack.
static function int CountScreens(XComPlayerController PC, class<UIScreen> ScreenClass)
{
	local int Idx, Count;

	for (Idx = 0; Idx < PC.Pres.ScreenStack.Screens.Length; ++Idx)
	{
		if (ClassIsChildOf(PC.Pres.ScreenStack.Screens[Idx].Class, ScreenClass))
			++Count;
	}
	return Count;
}

/// #28, client: another mod's screen: its button greyed, its own clickable panel deaf, its close button left; then closed.
function CheckModScreen(UR_TestModScreen Screen)
{
	local UIButton Action, CloseButton;

	if (!Check(Screen != none, "client avenger: another mod's screen opens"))
		return;
	Action = UIButton(Screen.GetChildByName('TestAction', false));
	CloseButton = UIButton(Screen.GetChildByName('TestClose', false));
	Check(Action != none && Action.IsDisabled && Screen.GetChildByName('TestPanel').bHitTestDisabled, "client avenger: another mod's screen is view only (its button, its own panel)");
	Check(CloseButton != none && !CloseButton.IsDisabled && !CloseButton.bHitTestDisabled, "client avenger: another mod's screen can still be closed");
	Check(InStr(class'UR_ModCompat'.static.ReportText(), "mod screen opened: ") != INDEX_NONE, "client avenger: another mod's screen is in the compatibility journal");
	Screen.CloseScreen();
	// its screen closed: only the call stack tells whose change it is
	class'UR_TestModScreen'.static.SubmitChange();
	Check(InStr(class'UR_ModCompat'.static.ReportText(), "change blocked: CC AUTOTEST: a mod's change (XComGameState_HeadquartersXCom) from UnitedResistance.UR_TestModScreen") != INDEX_NONE,
		"client avenger: another mod's blocked change is listed in the compatibility journal, with its class");
}

/// #28: a squad screen's slots found among its panels (a mod's screen without the game's list): the same ones.
function CheckSquadItemsSearch(string Who, UISquadSelect Squad)
{
	local array<UISquadSelect_ListItem> Listed, Found;
	local UISquadSelect_ListItem Item;
	local int NumSame;

	class'UR_ModCompat'.static.GetSquadItems(Squad, Listed);
	class'UR_ModCompat'.static.FindSquadItems(Squad, Found, 0);
	foreach Listed(Item)
	{
		if (Found.Find(Item) != INDEX_NONE)
			++NumSame;
	}
	Check(Listed.Length > 0 && NumSame == Listed.Length && Found.Length == Listed.Length,
		Who $ ": the squad's slots found without the game's list (" $ Found.Length $ " of " $ Listed.Length $ ")");
}

/// Host (#144), a partial history starts (UR_HistorySender.StartTransfer): once, with every player on our open Avenger, 10
/// of its pieces are not given to the network, as measured on 2026-12-25. The clients must ask for them and go on.
function LosePieces(UR_HistorySender Sender)
{
	local UR_NetSpike Spike;
	local int Slot;

	Spike = GetSpike();
	if (bLostPieces || !FromAvenger || `TACTICALRULES != none || Sender.XferTotal < 300 || class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) == 0)
		return;
	for (Slot = 1; Slot < Spike.AvengerOpening.Length; ++Slot)
	{
		if (Spike.AvengerOpening[Slot] != 0)
			return;
	}
	bLostPieces = true;
	Sender.TestLoseFrom = 100;
	Sender.TestLoseCount = 10;
	Info("avenger: 10 pieces of the history's transfer #" $ Sender.XferId $ " lost on purpose (100 to 109 of " $ Sender.XferTotal $ ")");
}

/// Each player's slots side by side on this squad screen, the slot count and the owners in the log (host and clients alike).
function CheckSlotsGrouped(string Who, UISquadSelect Squad)
{
	local array<UISquadSelect_ListItem> Items, Sorted;
	local UISquadSelect_ListItem Item;
	local array<int> Players;
	local string Owners;
	local int Idx, Owner, LastOwner, NumGroups;

	class'UR_ModCompat'.static.GetSquadItems(Squad, Items);
	foreach Items(Item)
	{
		if (Item.bDisabled || Item.SlotIndex < 0 || Item.SlotIndex >= Squad.SoldierSlotCount)
			continue;
		Idx = 0;
		while (Idx < Sorted.Length && class'UR_ModCompat'.static.PlaceFromLeft(Sorted[Idx]) <= class'UR_ModCompat'.static.PlaceFromLeft(Item))
		{
			++Idx;
		}
		Sorted.InsertItem(Idx, Item);
	}
	LastOwner = -1;
	foreach Sorted(Item)
	{
		Owner = class'UR_Ownership'.static.SquadSlotOwner(Item.SlotIndex, Squad.SoldierSlotCount);
		if (Owner != LastOwner)
			++NumGroups;
		LastOwner = Owner;
		Owners $= " " $ Item.SlotIndex $ ":" $ Owner;
	}
	class'UR_Ownership'.static.GetAssignableSlots(Players);
	Info(Who $ ": slots from the left (slot:player), " $ Squad.SoldierSlotCount $ ":" $ Owners);
	Check(Sorted.Length == Squad.SoldierSlotCount && NumGroups == Min(Players.Length, Squad.SoldierSlotCount),
		Who $ ": each player's slots side by side on the squad screen (" $ NumGroups $ " groups, " $ Players.Length $ " players)");
}

/// Host's squad screen (#28): the gear taken back to the storage as the screens' buttons do: from the game's button (every
/// soldier out of the squad), and from the squad's soldiers of the other players (a mod's button).
function GearTakeOff(UISquadSelect Squad)
{
	local XComGameState_HeadquartersXCom HQ;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local array<EInventorySlot> Slots;
	local int Idx;

	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	GearUnits.Length = 0;
	GearBefore.Length = 0;
	GearAfter.Length = 0;
	for (Idx = 0; Idx < HQ.Crew.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(HQ.Crew[Idx].ObjectID));
		if (Unit == none || !Unit.IsSoldier() || Unit.IsDead() || Unit.IsOnCovertAction() || Unit.IsInjured() || Unit.IsTraining())
			continue;
		GearUnits.AddItem(Unit.ObjectID);
		GearBefore.AddItem(DescribeGear(Unit.ObjectID));
	}
	if (Squad.UpdateState != none)
		Squad.StoreGameStateChanges();
	Slots.AddItem(eInvSlot_Armor);
	Slots.AddItem(eInvSlot_PrimaryWeapon);
	Slots.AddItem(eInvSlot_SecondaryWeapon);
	Slots.AddItem(eInvSlot_HeavyWeapon);
	Slots.AddItem(eInvSlot_Utility);
	Slots.AddItem(eInvSlot_GrenadePocket);
	Slots.AddItem(eInvSlot_AmmoPocket);
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR AUTOTEST: the squad's gear taken off");
	for (Idx = 0; Idx < GearUnits.Length; ++Idx)
	{
		if (HQ.Squad.Find('ObjectID', GearUnits[Idx]) == INDEX_NONE || class'UR_Ownership'.static.OwnerSlotOf(GearUnits[Idx]) == class'UR_Players'.const.HOST_SLOT)
			continue;
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', GearUnits[Idx]));
		Unit.MakeItemsAvailable(NewGameState, false, Slots);
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	Squad.OnStripItemsDialogCallback('eUIAction_Accept');
	for (Idx = 0; Idx < GearUnits.Length; ++Idx)
		GearAfter.AddItem(DescribeGear(GearUnits[Idx]));
}

/// The other players' soldiers have their gear again; ours stay as the button left them.
function CheckGearTakenOff()
{
	local int Idx, NumTaken, NumMissing, NumOurs, NumOursChanged;
	local string Text;

	for (Idx = 0; Idx < GearUnits.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.OwnerSlotOf(GearUnits[Idx]) == class'UR_Players'.const.HOST_SLOT)
		{
			NumOurs += GearAfter[Idx] != GearBefore[Idx] ? 1 : 0;
			NumOursChanged += GearAfter[Idx] != DescribeGear(GearUnits[Idx]) ? 1 : 0;
			continue;
		}
		NumTaken += GearAfter[Idx] != GearBefore[Idx] ? 1 : 0;
		if (DescribeGear(GearUnits[Idx]) == GearBefore[Idx])
			continue;
		++NumMissing;
		Text $= " [" $ GearUnits[Idx] $ " had " $ GearBefore[Idx] $ ", has " $ DescribeGear(GearUnits[Idx]) $ "]";
	}
	if (NumTaken == 0)
		Info("avenger: the other players' soldiers had no gear to lose, not tested");
	else
		Check(NumMissing == 0, "avenger: the gear buttons leave the other players' soldiers theirs (" $ NumTaken $ " lost some, " $ NumMissing $ " without it now" $ Text $ ")");
	Check(NumOursChanged == 0, "avenger: our own soldiers' gear stays in the storage (" $ NumOurs $ " lost some, " $ NumOursChanged $ " changed since)");
}

/// A soldier's gear ("slot:template", sorted), without its backpack.
static function string DescribeGear(int UnitID)
{
	local XComGameState_Unit Unit;
	local array<XComGameState_Item> Items;
	local array<string> Texts;
	local XComGameState_Item Item;
	local string Text;
	local int Idx;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	Items = Unit.GetAllInventoryItems(, true);
	foreach Items(Item)
	{
		if (Item.InventorySlot == eInvSlot_Backpack)
			continue;
		Text = int(Item.InventorySlot) $ ":" $ Item.GetMyTemplateName();
		Idx = 0;
		while (Idx < Texts.Length && Texts[Idx] < Text)
		{
			++Idx;
		}
		Texts.InsertItem(Idx, Text);
	}
	JoinArray(Texts, Text, " ");
	return Text;
}

/// Our slots on this squad screen (or the other players': bOurs false) all have their mouse off (bLocked), or all on.
static function bool SlotsLocked(UISquadSelect Squad, bool bOurs, bool bLocked)
{
	local array<UISquadSelect_ListItem> Items;
	local UISquadSelect_ListItem Item;
	local int NumChecked;

	class'UR_ModCompat'.static.GetSquadItems(Squad, Items);
	foreach Items(Item)
	{
		if (Item.SlotIndex < 0 || Item.SlotIndex >= Squad.SoldierSlotCount
			|| (class'UR_Ownership'.static.SquadSlotOwner(Item.SlotIndex, Squad.SoldierSlotCount) == class'UR_Ownership'.static.GetLocalOwner()) != bOurs)
			continue;
		++NumChecked;
		if (Item.bHitTestDisabled != bLocked)
			return false;
	}
	return NumChecked > 0;
}

/// Host, READY pressed (#64), once its squad screen applied it: our slots locked, the navigation help gone.
function HostCheckReadyLock(UISquadSelect Squad)
{
	local UINavigationHelp NavHelp;

	if (bHostCheckedReadyLock || !GetSpike().bHostNavHidden)
		return;
	bHostCheckedReadyLock = true;
	Check(SlotsLocked(Squad, true, true), "avenger: READY locks our own slots");
	if (GetSpike().bSquadLaunched)
		return; // (the launch changes the help)
	NavHelp = `HQPRES.m_kAvengerHUD.NavHelp;
	Check(!NavHelp.bBackButton && NavHelp.m_arrButtonClickDelegates.Length == 0, "avenger: READY hides the squad screen's navigation help (back, strip, build)");
}

/// #16: a slot of engineers or scientists to test: empty, with a free unit for it (returned), else filled with a unit that
/// can leave it (returned). 0 if none.
function int FindStaffTestSlot(XComGameState_HeadquartersXCom XComHQ, out StaffUnitInfo UnitInfo, out int FacilityID)
{
	local XComGameState_FacilityXCom Facility;
	local XComGameState_StaffSlot Slot;
	local XComGameState_Unit Unit;
	local array<StaffUnitInfo> Units;
	local StaffUnitInfo Candidate;
	local StateObjectReference Ref;
	local int Idx, FilledID, FilledFacilityID;
	local StaffUnitInfo FilledUnit;

	foreach XComHQ.Facilities(Ref)
	{
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		for (Idx = 0; Facility != none && Idx < Facility.StaffSlots.Length; ++Idx)
		{
			Slot = Facility.GetStaffSlot(Idx);
			if (Slot == none || Slot.IsSoldierSlot() || Slot.IsLocked())
				continue;
			if (Slot.IsSlotFilled())
			{
				if (FilledID == 0 && !Slot.IsSlotFilledWithGhost() && Slot.CanBeEmptied() && Slot.GetAssignedStaff() != none)
				{
					FilledID = Slot.ObjectID;
					FilledUnit.UnitRef = Slot.GetAssignedStaffRef();
					FilledFacilityID = Facility.ObjectID;
				}
				continue;
			}
			Units = Slot.GetValidUnitsForSlot();
			foreach Units(Candidate)
			{
				Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Candidate.UnitRef.ObjectID));
				if (!Candidate.bGhostUnit && Unit != none && Unit.StaffingSlot.ObjectID == 0)
				{
					UnitInfo = Candidate;
					FacilityID = Facility.ObjectID;
					return Slot.ObjectID;
				}
			}
		}
	}
	UnitInfo = FilledUnit;
	FacilityID = FilledFacilityID;
	return FilledID;
}

/// An item of our inventory the black market buys (its prices), 0 if none.
function int FindSellableItem()
{
	local XComGameState_BlackMarket Market;
	local XComGameState_Item Item;
	local StateObjectReference Ref;
	local int Idx;

	Market = class'UIUtilities_Strategy'.static.GetBlackMarket();
	foreach class'UIUtilities_Strategy'.static.GetXComHQ().Inventory(Ref)
	{
		Item = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		for (Idx = 0; Item != none && Idx < Market.BuyPrices.Length; ++Idx)
		{
			if (Market.BuyPrices[Idx].ItemRef.ObjectID == Item.ObjectID && Item.Quantity > 0)
				return Item.ObjectID;
		}
	}
	return 0;
}

/// #16: the staff slots of the facility screen open (its container).
function UIStaffContainer FindStaffContainer(XComPlayerController PC)
{
	local UIFacility Screen;

	Screen = UIFacility(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIFacility'));
	return Screen != none ? Screen.m_kStaffSlotContainer : none;
}

/// #16: the list of a slot opened, as a click on it does (UIStaffSlot.HandleClick).
function bool OpenStaffList(XComPlayerController PC, int SlotID)
{
	local UIStaffContainer Container;
	local UIStaffSlot Slot;

	Container = FindStaffContainer(PC);
	if (Container == none)
		return false;
	foreach Container.StaffSlots(Slot)
	{
		if (Slot != none && Slot.StaffSlotRef.ObjectID == SlotID)
		{
			Container.ShowDropDown(Slot);
			return Container.m_kPersonnelDropDown != none;
		}
	}
	return false;
}

/// #104, client (91 to 98 and 89, after #16): our soldier put in a free soldier slot from its list (the game's window, then an
/// intent), taken out with a click on the slot; a soldier of the host's refused.
function SoldierSlotClientTick(XComPlayerController PC)
{
	local XComGameState_StaffSlot StaffSlot;
	local XComGameState_FacilityXCom Facility;
	local XComGameState_Unit Unit;
	local string Found;
	local int Idx, NumStates;

	switch (AvClientStep)
	{
	case 91:
		// #104: our soldier put in a free soldier slot from its list (the game's window, then an intent), taken out with a
		// click on the slot; a soldier of the host's refused
		if (Elapsed - AvClientTime < 1)
			return;
		AvSoldierSlotID = SoldierTestSlot(GetSpike().LocalSlot, AvSoldierID);
		if (AvSoldierSlotID == 0)
		{
			Info("client avenger: no free soldier slot for one of our soldiers (" $ SoldierSlotsText() $ "), soldier slots not tested");
			AvClientStep = 2;
			break;
		}
		StaffSlot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(AvSoldierSlotID));
		Info("client avenger: soldier slot " $ StaffSlot.GetMyTemplateName() $ " for our " $ class'UR_Intents'.static.DescribeObject(AvSoldierID));
		Facility = StaffSlot.GetFacility();
		Facility.GetMyTemplate().SelectFacilityFn(Facility.GetReference(), true);
		AvClientStep = 92;
		AvClientTime = Elapsed;
		break;
	case 92:
		if (Elapsed - AvClientTime < 3)
			return;
		if (!Check(OpenStaffList(PC, AvSoldierSlotID), "client avenger: the soldier slot's list opens"))
		{
			AvClientStep = 98;
			break;
		}
		Found = OthersInStaffList(FindStaffContainer(PC).m_kPersonnelDropDown, AvSoldierID);
		Check(Found == "", "client avenger: the soldier slot's list shows only our soldiers, ours in it (" $ Found $ ")");
		AvClientStep = 93;
		AvClientTime = Elapsed;
		break;
	case 93:
		if (Elapsed - AvClientTime < 1)
			return;
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		AvStaffUnit.UnitRef.ObjectID = AvSoldierID;
		AvStaffUnit.PairUnitRef.ObjectID = 0;
		FindStaffContainer(PC).m_kPersonnelDropDown.onSelectedDelegate(AvStaffUnit);
		// the game's window "start the training?", accepted like its button
		Check(PC.Pres.ScreenStack.GetCurrentScreen() != none && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox'),
			"client avenger: our soldier picked: the game's window asks first");
		if (PC.Pres.ScreenStack.GetCurrentScreen() != none && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox'))
			UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnAccept();
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
			"client avenger: its answer sends an intent, nothing changed here (intents " $ (GetSpike().NumIntentsSent - AvIntentSent)
			$ ", states " $ (`XCOMHISTORY.GetNumGameStates() - NumStates) $ ")");
		AvClientStep = 94;
		AvClientTime = Elapsed;
		break;
	case 94:
		StaffSlot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(AvSoldierSlotID));
		if (StaffSlot.GetAssignedStaffRef().ObjectID != AvSoldierID)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not put our soldier in the slot within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = 98;
			}
			return;
		}
		Pass("client avenger: the host put our soldier in the soldier slot after " $ int(Elapsed - AvClientTime) $ " s");
		AvClientStep = 95;
		AvClientTime = Elapsed;
		break;
	case 95:
		if (!IsNoticeShown(class'UR_Intents'.default.m_strSoldierAssigned, false) && Elapsed - AvClientTime < 5)
			return;
		Check(IsNoticeShown(class'UR_Intents'.default.m_strSoldierAssigned, false), "client avenger: the soldier slot's notice shows");
		for (Idx = 0; Idx < 3 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert') != none; ++Idx)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert').CloseScreen();
		// (the facility's slots drawn again with the new history: the listener hooks them at its next poll)
		AvClientStep = 89;
		AvClientTime = Elapsed;
		break;
	case 89:
		if (Elapsed - AvClientTime < 2)
			return;
		// taken out: a click on the slot, the game's window "stop the training?"
		AvIntentSent = GetSpike().NumIntentsSent;
		AvStatesBefore = `XCOMHISTORY.GetNumGameStates();
		Check(ClickStaffSlot(PC, AvSoldierSlotID) && PC.Pres.ScreenStack.GetCurrentScreen() != none && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox'),
			"client avenger: a click on our soldier's slot: the game's window asks first");
		AvClientStep = 88;
		AvClientTime = Elapsed;
		break;
	case 88:
		// (answered like a player, a moment later)
		if (Elapsed - AvClientTime < 1.5)
			return;
		if (PC.Pres.ScreenStack.GetCurrentScreen() != none && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox'))
			UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnAccept();
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == AvStatesBefore,
			"client avenger: taking our soldier out sends an intent, nothing changed here (intents " $ (GetSpike().NumIntentsSent - AvIntentSent)
			$ ", states " $ (`XCOMHISTORY.GetNumGameStates() - AvStatesBefore) $ ")");
		AvClientStep = 96;
		AvClientTime = Elapsed;
		break;
	case 96:
		StaffSlot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(AvSoldierSlotID));
		if (StaffSlot.IsSlotFilled())
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not take our soldier out within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = 98;
			}
			return;
		}
		Pass("client avenger: the host took our soldier out of the slot after " $ int(Elapsed - AvClientTime) $ " s");
		// a soldier of the host's: refused, the host named
		Unit = HostSoldierForSlot(StaffSlot);
		if (Unit == none)
		{
			Info("client avenger: no soldier of the host's for this slot, its refusal not tested");
			AvClientStep = 98;
			break;
		}
		AvIntentRefused = GetSpike().NumIntentsRefused;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_SOLDIER_SLOT, class'UR_Intents'.const.VERB_ASSIGN, AvSoldierSlotID, Unit.ObjectID $ ":0");
		AvClientStep = 97;
		AvClientTime = Elapsed;
		break;
	case 97:
		if (GetSpike().NumIntentsRefused == AvIntentRefused)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not refuse a soldier of its own in our intent within 20 s");
				AvClientStep = 98;
			}
			return;
		}
		StaffSlot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(AvSoldierSlotID));
		Check(GetSpike().LastIntentRefusal == class'UR_Intents'.const.REASON_OTHER_PLAYER && !StaffSlot.IsSlotFilled(),
			"client avenger: a soldier of the host's in a slot: refused, its player named (" $ GetSpike().LastIntentRefusal $ ")");
		AvClientStep = 98;
		AvClientTime = Elapsed;
		break;
	case 98:
		if (Elapsed - AvClientTime < 2)
			return;
		for (Idx = 0; Idx < 3 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIDialogueBox') != none && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox'); ++Idx)
			UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnCancel();
		for (Idx = 0; Idx < 4 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIFacility') != none; ++Idx)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIFacility').CloseScreen();
		AvClientStep = GetSpike().LocalSlot <= 1 ? 120 : 2; // #17 next (player 2's test)
		AvClientTime = Elapsed;
		break;
	}
}

/// #17, client (120 to 129, after #104): the covert actions' screen: our soldier put in a slot from the slot's list (the
/// others' soldiers greyed there), a soldier of the host's refused, the launch of an action not ready refused, the screen
/// closed: the host takes our soldier back.
function CovertClientTick(XComPlayerController PC)
{
	local UR_UICovertActions Screen;
	local UIPersonnel_CovertAction Picker;
	local UIPersonnel_ListItem Item;
	local XComGameState_CovertAction Action;
	local XComGameState_StaffSlot Slot;
	local XComGameState_Unit Unit;
	local StateObjectReference UnitRef;
	local int Idx, NumOthers, NumStates;

	Screen = UR_UICovertActions(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UICovertActions'));
	switch (AvClientStep)
	{
	case 120:
		if (Elapsed - AvClientTime < 1)
			return;
		XComHQPresentationLayer(PC.Pres).UICovertActions();
		AvClientStep = 121;
		AvClientTime = Elapsed;
		break;
	case 121:
		if (Elapsed - AvClientTime < 3)
			return;
		if (!Check(Screen != none, "client avenger: the covert actions' screen opens, ours") || Screen.IsCovertActionInProgress())
		{
			Info("client avenger: a covert action in progress (or no screen): their preparation not tested");
			AvClientStep = 129;
			break;
		}
		// an action with a free slot one of our soldiers fits
		AvCovertSlotID = 0;
		for (Idx = 0; Idx < Screen.arrActions.Length && AvCovertSlotID == 0; ++Idx)
		{
			if (Screen.arrActions[Idx].bStarted || !Screen.IsActionInfluenceMet(Idx))
				continue;
			AvCovertSlotID = CovertTestSlot(Screen.arrActions[Idx], AvCovertUnitID);
			if (AvCovertSlotID != 0)
				Action = Screen.arrActions[Idx];
		}
		if (AvCovertSlotID == 0)
		{
			Info("client avenger: no covert action slot for one of our soldiers, their preparation not tested");
			AvClientStep = 129;
			break;
		}
		AvCovertActionID = Action.ObjectID;
		if (Screen.ActionRef.ObjectID != AvCovertActionID)
			Screen.SelectAction(Action);
		Check(GetSpike().CovertViewSent == AvCovertActionID, "client avenger: the covert action shown told to the host (" $ GetSpike().CovertViewSent $ ")");
		// its slot's button: the slot's list (ours only)
		for (Idx = 0; Idx < Screen.SlotContainer.ActionSlots.Length; ++Idx)
		{
			if (UICovertActionStaffSlot(Screen.SlotContainer.ActionSlots[Idx]) != none
				&& UICovertActionStaffSlot(Screen.SlotContainer.ActionSlots[Idx]).StaffSlotRef.ObjectID == AvCovertSlotID)
				Screen.ClickSlot(Screen.SlotContainer.ActionSlots[Idx], "theButton");
		}
		AvClientStep = 122;
		AvClientTime = Elapsed;
		break;
	case 122:
		if (Elapsed - AvClientTime < 2)
			return;
		Picker = UIPersonnel_CovertAction(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIPersonnel_CovertAction'));
		if (!Check(Picker != none, "client avenger: a covert action slot's button opens its soldier list"))
		{
			AvClientStep = 129;
			break;
		}
		for (Idx = 0; Picker.m_kList != none && Idx < Picker.m_kList.ItemCount; ++Idx)
		{
			Item = UIPersonnel_ListItem(Picker.m_kList.GetItem(Idx));
			if (Item != none && !Item.IsDisabled && !class'UR_StrategyClientListener'.static.IsOwnSoldier(Item.UnitRef.ObjectID))
				++NumOthers;
		}
		Check(NumOthers == 0, "client avenger: the covert action slot's list greys the other players' soldiers (" $ NumOthers $ " not)");
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		UnitRef.ObjectID = AvCovertUnitID;
		Picker.onSelectedDelegate(UnitRef);
		Picker.CloseScreen();
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
			"client avenger: our soldier picked for a covert action sends an intent, nothing changed here");
		AvClientStep = 123;
		AvClientTime = Elapsed;
		break;
	case 123:
		Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(AvCovertSlotID));
		if (Slot.GetAssignedStaffRef().ObjectID != AvCovertUnitID)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not put our soldier on the covert action within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = 129;
			}
			return;
		}
		Pass("client avenger: the host put our soldier on the covert action after " $ int(Elapsed - AvClientTime) $ " s");
		AvClientStep = 124;
		AvClientTime = Elapsed;
		break;
	case 124:
		// (the host checks it may not take it out meanwhile: HostCovertTick)
		if (Elapsed - AvClientTime < 4)
			return;
		Check(IsNoticeShown(class'UR_Intents'.default.m_strCovertAssigned, false), "client avenger: the covert action's notice shows");
		Unit = HostSoldierForSlot(XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(AvCovertSlotID)));
		if (Unit == none)
		{
			Info("client avenger: no soldier of the host's for the covert action slot, its refusal not tested");
			AvClientStep = 126;
			break;
		}
		AvIntentRefused = GetSpike().NumIntentsRefused;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_COVERT_SLOT, class'UR_Intents'.const.VERB_ASSIGN, AvCovertSlotID, string(Unit.ObjectID));
		AvClientStep = 125;
		AvClientTime = Elapsed;
		break;
	case 125:
		if (GetSpike().NumIntentsRefused == AvIntentRefused)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not refuse a soldier of its own on the covert action within 20 s");
				AvClientStep = 126;
			}
			return;
		}
		Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(AvCovertSlotID));
		Check(GetSpike().LastIntentRefusal == class'UR_Intents'.const.REASON_OTHER_PLAYER && Slot.GetAssignedStaffRef().ObjectID == AvCovertUnitID,
			"client avenger: a soldier of the host's on the covert action: refused, its player named, ours stays (" $ GetSpike().LastIntentRefusal $ ")");
		AvClientStep = 126;
		AvClientTime = Elapsed;
		break;
	case 126:
		if (Elapsed - AvClientTime < 2)
			return;
		// the launch of an action whose slots are not all filled: refused, nothing launched
		Action = XComGameState_CovertAction(`XCOMHISTORY.GetGameStateForObjectID(AvCovertActionID));
		if (Action.CanBeginAction())
		{
			Info("client avenger: the covert action could start as it is, its launch not tested (it would run)");
			AvClientStep = 128;
			break;
		}
		AvIntentRefused = GetSpike().NumIntentsRefused;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_COVERT_LAUNCH, class'UR_Intents'.const.VERB_START, AvCovertActionID, "");
		AvClientStep = 127;
		AvClientTime = Elapsed;
		break;
	case 127:
		if (GetSpike().NumIntentsRefused == AvIntentRefused && Elapsed - AvClientTime < 20)
			return;
		Check(GetSpike().NumIntentsRefused > AvIntentRefused && !class'XComGameState_HeadquartersResistance'.static.IsCovertActionInProgress(),
			"client avenger: a covert action not ready: its launch refused (" $ GetSpike().LastIntentRefusal $ "), nothing launched");
		AvClientStep = 128;
		AvClientTime = Elapsed;
		break;
	case 128:
		// the screen closed: the host takes our soldier back
		if (Screen != none)
			Screen.CloseScreen();
		Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(AvCovertSlotID));
		if (Slot.GetAssignedStaffRef().ObjectID == AvCovertUnitID)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: our soldier still on the covert action 20 s after we left it");
				AvClientStep = 129;
			}
			return;
		}
		Pass("client avenger: we left the covert action: our soldier back after " $ int(Elapsed - AvClientTime) $ " s (view sent " $ GetSpike().CovertViewSent $ ")");
		AvClientStep = 129;
		AvClientTime = Elapsed;
		break;
	case 129:
		if (Screen != none)
			Screen.CloseScreen();
		for (Idx = 0; Idx < 2 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIPersonnel_CovertAction') != none; ++Idx)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIPersonnel_CovertAction').CloseScreen();
		AvClientStep = 2;
		AvClientTime = Elapsed;
		break;
	}
}

/// #17: a free soldier slot of this covert action and one of our soldiers it takes (the lowest ID, free), 0 if none.
static function int CovertTestSlot(XComGameState_CovertAction Action, out int UnitID)
{
	local XComGameState_StaffSlot Slot;
	local array<XComGameState_Unit> Units;
	local StaffUnitInfo UnitInfo;
	local int Idx, UnitIdx;

	GetCrewUnits(Units);
	for (Idx = 0; Idx < Action.StaffSlots.Length; ++Idx)
	{
		Slot = Action.GetStaffSlot(Idx);
		if (Slot == none || !Slot.IsSoldierSlot() || Slot.IsSlotFilled() || !Action.ShouldStaffSlotBeDisplayed(Idx))
			continue;
		for (UnitIdx = 0; UnitIdx < Units.Length; ++UnitIdx)
		{
			if (!Units[UnitIdx].IsSoldier() || Units[UnitIdx].StaffingSlot.ObjectID != 0
				|| !class'UR_StrategyClientListener'.static.IsOwnSoldier(Units[UnitIdx].ObjectID))
				continue;
			UnitInfo.UnitRef = Units[UnitIdx].GetReference();
			if (Slot.ValidUnitForSlot(UnitInfo))
			{
				UnitID = Units[UnitIdx].ObjectID;
				return Slot.ObjectID;
			}
		}
	}
	return 0;
}

/// #104: a free soldier slot (respec, traits; by object ID) and this player's soldier for it (the lowest ID), 0 if none.
static function int SoldierTestSlot(int Player, out int UnitID)
{
	local array<int> Slots;
	local int Idx;

	Slots = FreeSoldierSlots();
	for (Idx = 0; Idx < Slots.Length; ++Idx)
	{
		UnitID = SoldierForSlot(XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(Slots[Idx])), Player);
		if (UnitID != 0)
			return Slots[Idx];
	}
	UnitID = 0;
	return 0;
}

/// #104: the free soldier slots a test may fill (respec, traits: no choice to make), by object ID.
static function array<int> FreeSoldierSlots()
{
	local XComGameState_StaffSlot Slot;
	local array<int> IDs;
	local int Idx;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_StaffSlot', Slot)
	{
		if (Slot.Facility.ObjectID == 0 || !Slot.IsSoldierSlot() || Slot.IsLocked() || Slot.IsSlotFilled()
			|| (Slot.GetMyTemplateName() != 'AWCSoldierStaffSlot' && Slot.GetMyTemplateName() != 'InfirmarySoldierStaffSlot'))
			continue;
		for (Idx = 0; Idx < IDs.Length && IDs[Idx] < Slot.ObjectID; ++Idx);
		IDs.InsertItem(Idx, Slot.ObjectID);
	}
	return IDs;
}

/// #104: this player's soldier the slot takes (the lowest ID, not in the squad), 0 if none.
static function int SoldierForSlot(XComGameState_StaffSlot Slot, int Player)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local StateObjectReference Ref;
	local StaffUnitInfo UnitInfo;
	local int BestID;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach XComHQ.Crew(Ref)
	{
		UnitInfo.UnitRef = Ref;
		if (class'UR_Ownership'.static.OwnerSlotOf(Ref.ObjectID) != Player || XComHQ.Squad.Find('ObjectID', Ref.ObjectID) != INDEX_NONE
			|| !Slot.ValidUnitForSlot(UnitInfo) || (BestID != 0 && Ref.ObjectID > BestID))
			continue;
		BestID = Ref.ObjectID;
	}
	return BestID;
}

static function XComGameState_Unit HostSoldierForSlot(XComGameState_StaffSlot Slot)
{
	return XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierForSlot(Slot, class'UR_Players'.const.HOST_SLOT)));
}

/// #104: the soldier slots there are (when none is free for a test).
static function string SoldierSlotsText()
{
	local XComGameState_StaffSlot Slot;
	local string Text;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_StaffSlot', Slot)
	{
		if (Slot.Facility.ObjectID != 0 && Slot.IsSoldierSlot())
			Text $= (Text == "" ? "" : ", ") $ Slot.GetMyTemplateName() $ (Slot.IsLocked() ? " locked" : (Slot.IsSlotFilled() ? " filled" : " free"));
	}
	return Text == "" ? "none" : Text;
}

/// #104: the soldiers of the slot's list that are not ours, and ours if missing ("" when right).
static function string OthersInStaffList(UIPersonnel_DropDown DropDown, int OurUnitID)
{
	local string Text;
	local int Idx;
	local bool bOurs;

	for (Idx = 0; Idx < DropDown.m_staff.Length; ++Idx)
	{
		if (DropDown.m_staff[Idx].UnitRef.ObjectID == OurUnitID)
			bOurs = true;
		if (DropDown.m_staff[Idx].UnitRef.ObjectID != 0 && !class'UR_StrategyClientListener'.static.IsOwnSoldier(DropDown.m_staff[Idx].UnitRef.ObjectID))
			Text $= " " $ DropDown.m_staff[Idx].UnitRef.ObjectID;
	}
	if (Text != "")
		Text = "others:" $ Text;
	if (!bOurs)
		Text $= (Text == "" ? "" : ", ") $ "ours missing, " $ DropDown.m_staff.Length $ " entries";
	return Text;
}

/// #104: a click on the facility's slot, as the mouse does (its handler: ours once the listener hooked it).
function bool ClickStaffSlot(XComPlayerController PC, int SlotID)
{
	local UIStaffContainer Container;
	local UIStaffSlot Slot;

	Container = FindStaffContainer(PC);
	if (Container == none)
		return false;
	foreach Container.StaffSlots(Slot)
	{
		if (Slot != none && Slot.StaffSlotRef.ObjectID == SlotID && Slot.OnMouseEventDelegate != none)
		{
			Slot.OnMouseEventDelegate(Slot, class'UIUtilities_Input'.const.FXS_L_MOUSE_UP);
			return true;
		}
	}
	return false;
}

/// -FromAvenger: on the Avenger (the save), launch a mission like the player: a mission of the geoscape
/// (XComGameState_MissionSite.SelectSquad, as a click on it), the squad screen's Launch button, then the Skyranger
/// arrival screen's Confirm. The mission loads, then the usual flow (shared by itself, -CampaignEnd).
/// Client on the host's Avenger (level 3, steps 1 and 2): the line says it is read only; the research screen's
/// entries are greyed and a click on one only warns; the armory's actions are greyed.
function AvengerClientTick(XComPlayerController PC)
{
	local XComHQPresentationLayer HQPres;
	local UIDialogueBox Dialog;
	local UIChooseResearch Research;
	local UIChooseProject Project;
	local UIArmory_MainMenu Armory;
	local XComGameState_FacilityXCom Facility;
	local UIFacility_ProvingGround Proving;
	local UIInventory_BuildItems Build;
	local XComGameState_HeadquartersRoom Room;
	local UIChooseFacility ChooseFacility;
	local UIChooseUpgrade ChooseUpgrade;
	local UIFacilityGrid Grid;
	local UIRoom RoomScreen;
	local XComGameState_StaffSlot StaffSlot;
	local StaffUnitInfo EmptyStaff;
	local UIRecruitSoldiers RecruitScreen;
	local UIBlackMarket_Buy MarketBuy;
	local UIEventQueue_ListItem QueueItem;
	local XComGameState_Tech Tech;
	local array<StateObjectReference> Available;
	local StateObjectReference Ref;
	local XComGameState_HeadquartersXCom XComHQ;
	local int Idx, NumEnabled, NumStates, NumBlocked;
	local UIArmory_Loadout Loadout;
	local UICustomize Customize;
	local string Found;
	local XComGameState_Unit Unit;

	// #105, last (the recruit is ours: the tests of our soldiers before it would pick it)
	if (AvClientStep == AV_CLIENT_DONE && !bAvRecruitTested)
	{
		bAvRecruitTested = true;
		// (player 2's test: the host denies spending after one recruit)
		if (GetSpike().LocalSlot <= 1)
		{
			AvClientStep = 67;
			AvClientTime = Elapsed;
		}
	}
	// #18: the host's orders window first (it blocks), then with 2 clients the concurrency rounds (the host starts each one)
	if (AvClientStep == 0 && OrdersClientTick(PC))
		return;
	if (AvClientStep == 0 && ClientConcurrencyTick(PC))
		return;
	if (AvClientStep >= 120 && AvClientStep <= 129)
	{
		CovertClientTick(PC);
		return;
	}
	if (AvClientStep >= AV_CLIENT_DONE)
		return;
	if (AvClientStep == 88 || AvClientStep == 89 || (AvClientStep >= 91 && AvClientStep <= 98))
	{
		SoldierSlotClientTick(PC);
		return;
	}
	HQPres = XComHQPresentationLayer(PC.Pres);
	switch (AvClientStep)
	{
	case 0:
		if (Elapsed - AvClientTime < 8 || HQPres.IsBusy())
			return;
		// Banners shown while a screen is open (the game stops ageing them there): they still go away.
		HQPres.m_kEventNotices.Deactivate();
		class'UR_Intents'.static.Banner(NOTICE_TEST $ " 1", "", eUIState_Normal);
		class'UR_Intents'.static.Banner(NOTICE_TEST $ " 2", "", eUIState_Normal);
		AvClientStep = 90;
		AvClientTime = Elapsed;
		break;
	case 90:
		if (Elapsed - AvClientTime < 12)
			return;
		Check(CountTestNotices(HQPres) == 0, "client avenger: banners shown on a screen go away on their own ("
			$ CountTestNotices(HQPres) $ " left after 12 s)");
		class'UR_Intents'.static.Banner(NOTICE_TEST $ " 3", "", eUIState_Normal);
		Check(CountTestNotices(HQPres) == 1, "client avenger: a new banner does not bring the old ones back ("
			$ CountTestNotices(HQPres) $ " shown)");
		HQPres.m_kEventNotices.Activate();
		HQPres.UIChooseResearch(true);
		AvClientStep = 1;
		AvClientTime = Elapsed;
		break;
	case 1:
		if (Elapsed - AvClientTime < 2)
			return;
		Research = UIChooseResearch(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseResearch'));
		if (!Check(Research != none, "client avenger: the research screen opens (" $ (Research != none ? Research.List.ItemCount : -1) $ " entries)"))
		{
			AvClientStep = 2;
			break;
		}
		// 3.0 (#12, #13): research is allowed by default: the screen is active, its confirmation an intent (UR_Intents).
		Check(class'UR_StrategyClientListener'.static.IsIntentScreen(Research), "client avenger: the research screen is active (allowed by the host)");
		if (GetSpike().LocalSlot > 1)
		{
			Info("client avenger: starting a research is player 2's test (we are player " $ (GetSpike().LocalSlot + 1) $ ")");
			Research.CloseScreen();
			AvClientStep = 2;
			AvClientTime = Elapsed;
			break;
		}
		Idx = AffordableProject(Research, true);
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		Info("client avenger: research screen: " $ Research.m_arrRefs.Length $ " project(s), " $ XComHQ.GetAvailableTechsForResearch().Length
			$ " available, current " $ (XComHQ.GetCurrentResearchTech() != none ? class'UR_Intents'.static.DescribeObject(XComHQ.GetCurrentResearchTech().ObjectID) : "none")
			$ ", Shadow Chamber project " $ XComHQ.HasActiveShadowProject());
		if (Idx < 0)
		{
			Research.CloseScreen();
			AvClientTime = Elapsed;
			if (XComHQ.GetCurrentResearchTech() == none)
			{
				Info("client avenger: nothing to research that we can afford, research intent not tested");
				AvClientStep = 36;
				break;
			}
			// Still the host's checks: the research in progress asked again is refused (33).
			Info("client avenger: nothing to research that we can afford, only the refusal tested");
			AvNumRefused = GetSpike().NumIntentsRefused;
			class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_RESEARCH, class'UR_Intents'.const.VERB_START, XComHQ.GetCurrentResearchTech().ObjectID);
			AvClientStep = 33;
			break;
		}
		AvIntentTech = Research.m_arrRefs[Idx].ObjectID;
		AvIntentSent = GetSpike().NumIntentsSent;
		AvIntentNotices = GetSpike().NumIntentNotices;
		AvNumAccepted = GetSpike().NumIntentsAccepted;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		Research.List.OnItemDoubleClicked(Research.List, Idx); // the entry's confirmation (button, double click, Enter)
		// another research in progress: the game's switch window first, accepted like its button
		if (PC.Pres.ScreenStack.GetCurrentScreen() != none && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox') && UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).ShowingDialog())
		{
			Info("client avenger: another research runs, the switch window asks first (accepted)");
			UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnAccept();
		}
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
			"client avenger: confirming the research " $ class'UR_Intents'.static.DescribeObject(AvIntentTech) $ " sends an intent to the host, nothing changed here");
		Check(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseResearch') == none, "client avenger: the research screen closes once the research is chosen");
		AvClientStep = 32;
		AvClientTime = Elapsed;
		break;
	case 32:
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		if (XComHQ.GetCurrentResearchTech() == none || XComHQ.GetCurrentResearchTech().ObjectID != AvIntentTech
			|| GetSpike().NumIntentsAccepted == AvNumAccepted || GetSpike().NumIntentNotices == AvIntentNotices)
		{
			if (Elapsed - AvClientTime > 20)
			{
				AvClientTime = Elapsed;
				Fail("client avenger: the research we chose did not become the host's within 20 s (current "
					$ (XComHQ.GetCurrentResearchTech() != none ? class'UR_Intents'.static.DescribeObject(XComHQ.GetCurrentResearchTech().ObjectID) : "none")
					$ ", " $ (GetSpike().NumIntentsAccepted - AvNumAccepted) $ " accepted, " $ GetSpike().NumIntentsRefused $ " refused ("
					$ GetSpike().LastIntentRefusal $ "), " $ (GetSpike().NumIntentNotices - AvIntentNotices) $ " notice(s))");
				AvClientStep = 36;
			}
			return;
		}
		Pass("client avenger: the host started our research, back with its history and its notice after " $ int(Elapsed - AvClientTime) $ " s");
		// The same again: refused, the reason said.
		AvNumRefused = GetSpike().NumIntentsRefused;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_RESEARCH, class'UR_Intents'.const.VERB_START, AvIntentTech);
		AvClientStep = 33;
		AvClientTime = Elapsed;
		break;
	case 33:
		if (GetSpike().NumIntentsRefused == AvNumRefused)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: the host did not answer the research already in progress within 15 s");
				AvClientStep = 2;
			}
			return;
		}
		Check(GetSpike().LastIntentRefusal == class'UR_Intents'.const.REASON_ALREADY_CURRENT,
			"client avenger: the research already in progress is refused, the reason said (" $ GetSpike().LastIntentRefusal $ ")");
		AvClientStep = 80;
		AvClientTime = Elapsed;
		break;
	case 80:
		// a Shadow Chamber project from its screen (the host made one available again: HostSetupIntentTargets)
		if (Elapsed - AvClientTime < 1)
			return;
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		if (!XComHQ.HasFacilityByName('ShadowChamber') || XComHQ.HasActiveShadowProject())
		{
			Info("client avenger: no Shadow Chamber, or a project in it already, its projects not tested");
			AvClientStep = 36;
			break;
		}
		HQPres.UIChooseShadowProject();
		AvClientStep = 81;
		AvClientTime = Elapsed;
		break;
	case 81:
		if (Elapsed - AvClientTime < 2)
			return;
		Research = UIChooseResearch(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseResearch'));
		if (!Check(Research != none && Research.bShadowChamber && class'UR_StrategyClientListener'.static.IsIntentScreen(Research),
			"client avenger: the Shadow Chamber's projects open, active"))
		{
			AvClientStep = 36;
			break;
		}
		Idx = AffordableProject(Research, true);
		if (Idx < 0)
		{
			Info("client avenger: no Shadow Chamber project we can afford (" $ Research.m_arrRefs.Length $ "), not tested");
			Research.CloseScreen();
			AvClientStep = 36;
			break;
		}
		AvIntentTech = Research.m_arrRefs[Idx].ObjectID;
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		Research.List.OnItemDoubleClicked(Research.List, Idx);
		if (PC.Pres.ScreenStack.GetCurrentScreen() != none && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox') && UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).ShowingDialog())
			UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnAccept();
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
			"client avenger: confirming the Shadow Chamber project " $ class'UR_Intents'.static.DescribeObject(AvIntentTech) $ " sends an intent, nothing changed here");
		AvClientStep = 82;
		AvClientTime = Elapsed;
		break;
	case 82:
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		if (XComHQ.GetCurrentShadowProject() == none || XComHQ.GetCurrentShadowProject().ProjectFocus.ObjectID != AvIntentTech)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not start our Shadow Chamber project within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = 36;
			}
			return;
		}
		Pass("client avenger: the host started our Shadow Chamber project after " $ int(Elapsed - AvClientTime) $ " s");
		Research = UIChooseResearch(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseResearch'));
		if (Research != none)
			Research.CloseScreen();
		AvClientStep = 36;
		AvClientTime = Elapsed;
		break;
	case 36:
		if (Elapsed - AvClientTime < 1)
			return;
		if (!class'UIUtilities_Strategy'.static.GetXComHQ().HasFacilityByName('ProvingGround'))
		{
			Info("client avenger: no proving ground on this Avenger, its projects not tested");
			AvClientStep = 2;
			AvClientTime = Elapsed;
			break;
		}
		HQPres.UIChooseProject();
		AvClientStep = 34;
		AvClientTime = Elapsed;
		break;
	case 34:
		if (Elapsed - AvClientTime < 2)
			return;
		Project = UIChooseProject(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseProject'));
		if (!Check(Project != none && class'UR_StrategyClientListener'.static.IsIntentScreen(Project), "client avenger: the proving ground's screen opens, active"))
		{
			AvClientStep = 2;
			break;
		}
		Idx = AffordableProject(Project, false);
		if (Idx < 0)
		{
			Info("client avenger: no proving ground project we can afford, not tested");
			Project.CloseScreen();
			AvClientStep = 38;
			AvClientTime = Elapsed;
			break;
		}
		AvIntentTech = Project.m_arrRefs[Idx].ObjectID;
		AvIntentSent = GetSpike().NumIntentsSent;
		AvIntentNotices = GetSpike().NumIntentNotices;
		AvNumAccepted = GetSpike().NumIntentsAccepted;
		Project.List.OnItemDoubleClicked(Project.List, Idx);
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1, "client avenger: confirming the proving ground project " $ class'UR_Intents'.static.DescribeObject(AvIntentTech) $ " sends an intent");
		AvClientStep = 35;
		AvClientTime = Elapsed;
		break;
	case 35:
		if (GetSpike().NumIntentsAccepted == AvNumAccepted || GetSpike().NumIntentNotices == AvIntentNotices)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the proving ground project was not started by the host within 20 s (" $ GetSpike().NumIntentsRefused $ " refused ("
					$ GetSpike().LastIntentRefusal $ "))");
				AvClientStep = 2;
			}
			return;
		}
		Pass("client avenger: the host started our proving ground project, the notice here after " $ int(Elapsed - AvClientTime) $ " s ("
			$ class'UIUtilities_Strategy'.static.GetXComHQ().GetFacilityByName('ProvingGround').BuildQueue.Length $ " project(s) in its queue)");
		if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseProject') != none)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseProject').CloseScreen();
		AvClientStep = 37;
		AvClientTime = Elapsed;
		break;
	case 37:
		// The host's pop-up of the project (an instant one: the item received) comes here too: closed like a player would.
		if (Elapsed - AvClientTime < 2)
			return;
		for (Idx = 0; Idx < 3 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert') != none; ++Idx)
		{
			Info("client avenger: the host's pop-up of our project closed here (" $ UIAlert(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert')).eAlertName $ ")");
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert').CloseScreen();
		}
		AvClientStep = 38;
		AvClientTime = Elapsed;
		break;
	case 38:
		// The proving ground's queue (start + reorder: one right, cancel: another): two projects that take time, asked
		// directly (their confirmation tested above), then moved and cancelled from the facility's queue.
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		Facility = XComHQ.GetFacilityByName('ProvingGround');
		if (Facility == none || GetSpike().LocalSlot > 1)
		{
			AvClientStep = 43;
			break;
		}
		AvNumAccepted = GetSpike().NumIntentsAccepted;
		NumEnabled = 0;
		Available = XComHQ.GetAvailableProvingGroundProjects();
		foreach Available(Ref)
		{
			Tech = XComGameState_Tech(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			if (Facility.BuildQueue.Length + NumEnabled >= 2 || Tech == none || Tech.IsInstant()
				|| !XComHQ.MeetsRequirmentsAndCanAffordCost(Tech.GetMyTemplate().Requirements, Tech.GetMyTemplate().Cost, XComHQ.ProvingGroundCostScalars, XComHQ.ProvingGroundPercentDiscount))
				continue;
			class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_PROVING, class'UR_Intents'.const.VERB_START, Ref.ObjectID);
			++NumEnabled;
		}
		Info("client avenger: proving ground queue: " $ Facility.BuildQueue.Length $ " project(s), " $ NumEnabled $ " more asked");
		AvClientStep = 39;
		AvClientTime = Elapsed;
		break;
	case 39:
		Facility = class'UIUtilities_Strategy'.static.GetXComHQ().GetFacilityByName('ProvingGround');
		if (Facility.BuildQueue.Length < 2 && Elapsed - AvClientTime < 15)
			return;
		for (Idx = 0; Idx < 3 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert') != none; ++Idx)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert').CloseScreen();
		if (Facility.BuildQueue.Length == 0)
		{
			Info("client avenger: the proving ground's queue is empty, moving and cancelling not tested");
			AvClientStep = 43;
			break;
		}
		HQPres.UIFacility(class'UIFacility_ProvingGround', Facility.GetReference(), true);
		AvClientStep = 40;
		AvClientTime = Elapsed;
		break;
	case 40:
		if (Elapsed - AvClientTime < 2)
			return;
		Proving = UIFacility_ProvingGround(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIFacility_ProvingGround'));
		Facility = class'UIUtilities_Strategy'.static.GetXComHQ().GetFacilityByName('ProvingGround');
		if (!Check(Proving != none && Proving.m_NewBuildQueue.List.ItemCount == Facility.BuildQueue.Length,
			"client avenger: the proving ground opens, its queue shown (" $ (Proving != none ? Proving.m_NewBuildQueue.List.ItemCount : -1) $ " of " $ Facility.BuildQueue.Length $ ")"))
		{
			AvClientStep = 43;
			break;
		}
		AvIntentSent = GetSpike().NumIntentsSent;
		AvNumAccepted = GetSpike().NumIntentsAccepted;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		AvQueueMoved = 0;
		if (Facility.BuildQueue.Length >= 2)
		{
			AvQueueMoved = Facility.BuildQueue[0].ObjectID;
			QueueItem = UIEventQueue_ListItem(Proving.m_NewBuildQueue.List.GetItem(0));
			QueueItem.OnDownButtonClicked(0); // the item's down button
			Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
				"client avenger: the queue's down button sends an intent, nothing changed here");
		}
		else
			Info("client avenger: one project in the proving ground's queue, moving not tested");
		AvClientStep = 41;
		AvClientTime = Elapsed;
		break;
	case 41:
		Facility = class'UIUtilities_Strategy'.static.GetXComHQ().GetFacilityByName('ProvingGround');
		if (AvQueueMoved > 0 && Facility.BuildQueue.Find('ObjectID', AvQueueMoved) != 1)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: the host did not move the project down within 15 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvQueueMoved = 0;
			}
			return;
		}
		if (AvQueueMoved > 0)
			Pass("client avenger: the host moved our project down the proving ground's queue after " $ int(Elapsed - AvClientTime) $ " s");
		Proving = UIFacility_ProvingGround(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIFacility_ProvingGround'));
		if (Proving == none || Proving.m_NewBuildQueue.List.ItemCount == 0)
		{
			AvClientStep = 43;
			break;
		}
		Check(Proving.m_NewBuildQueue.List.ItemCount == Facility.BuildQueue.Length, "client avenger: the queue shown follows the host's (" $ Proving.m_NewBuildQueue.List.ItemCount $ ")");
		Idx = Proving.m_NewBuildQueue.List.ItemCount - 1;
		AvQueueCancelled = Facility.BuildQueue[Idx].ObjectID;
		AvQueueSupplies = class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies();
		AvIntentSent = GetSpike().NumIntentsSent;
		UIEventQueue_ListItem(Proving.m_NewBuildQueue.List.GetItem(Idx)).OnCancelButtonClicked(Idx); // the item's cancel button
		if (PC.Pres.ScreenStack.GetCurrentScreen() != none && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox') && UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).ShowingDialog())
		{
			Pass("client avenger: cancelling asks first, with the game's window (accepted)");
			UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnAccept();
		}
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1, "client avenger: the queue's cancel button sends an intent");
		AvClientStep = 42;
		AvClientTime = Elapsed;
		break;
	case 42:
		Facility = class'UIUtilities_Strategy'.static.GetXComHQ().GetFacilityByName('ProvingGround');
		if (Facility.BuildQueue.Find('ObjectID', AvQueueCancelled) != INDEX_NONE)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: the host did not cancel the project within 15 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = 43;
			}
			return;
		}
		Pass("client avenger: the host cancelled our project after " $ int(Elapsed - AvClientTime) $ " s (supplies " $ AvQueueSupplies $ " -> "
			$ class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies() $ ", " $ Facility.BuildQueue.Length $ " project(s) left)");
		if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIFacility_ProvingGround') != none)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIFacility_ProvingGround').CloseScreen();
		AvClientStep = 43;
		AvClientTime = Elapsed;
		break;
	case 43:
		// #14: engineering (an item built by an intent), the black market (refused: the Avenger is not there).
		if (GetSpike().LocalSlot > 1)
		{
			AvClientStep = 2;
			break;
		}
		HQPres.UIBuildItem();
		AvClientStep = 44;
		AvClientTime = Elapsed;
		break;
	case 44:
		if (Elapsed - AvClientTime < 2)
			return;
		Build = UIInventory_BuildItems(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIInventory_BuildItems'));
		if (!Check(Build != none && class'UR_StrategyClientListener'.static.IsIntentScreen(Build), "client avenger: engineering opens, active"))
		{
			AvClientStep = 2;
			break;
		}
		AvBuiltItem = '';
		for (Idx = 0; Idx < Build.List.ItemCount; ++Idx)
		{
			if (UIInventory_ListItem(Build.List.GetItem(Idx)) != none && Build.CanBuildItem(UIInventory_ListItem(Build.List.GetItem(Idx)).ItemTemplate))
				break;
		}
		if (Idx >= Build.List.ItemCount)
		{
			Info("client avenger: nothing we can build on this tab, engineering not tested");
			Build.CloseScreen();
			AvClientStep = 46;
			break;
		}
		AvBuiltItem = UIInventory_ListItem(Build.List.GetItem(Idx)).ItemTemplate.DataName;
		AvBuiltCount = class'UIUtilities_Strategy'.static.GetXComHQ().GetNumItemInInventory(AvBuiltItem);
		AvIntentSent = GetSpike().NumIntentsSent;
		AvIntentNotices = GetSpike().NumIntentNotices;
		AvNumAccepted = GetSpike().NumIntentsAccepted;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		Build.List.OnItemDoubleClicked(Build.List, Idx); // the entry's build button
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
			"client avenger: building " $ AvBuiltItem $ " sends an intent, nothing changed here");
		AvClientStep = 45;
		AvClientTime = Elapsed;
		break;
	case 45:
		// (its history too: arriving later, it would redraw the next screens under the next checks)
		if (GetSpike().NumIntentsAccepted == AvNumAccepted || GetSpike().NumIntentNotices == AvIntentNotices
			|| class'UIUtilities_Strategy'.static.GetXComHQ().GetNumItemInInventory(AvBuiltItem) <= AvBuiltCount)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not build our item within 20 s (" $ GetSpike().LastIntentRefusal $ ", inventory "
					$ class'UIUtilities_Strategy'.static.GetXComHQ().GetNumItemInInventory(AvBuiltItem) $ ")");
				AvClientStep = 46;
			}
			return;
		}
		Pass("client avenger: the host built our " $ AvBuiltItem $ " after " $ int(Elapsed - AvClientTime) $ " s (inventory " $ AvBuiltCount $ " -> "
			$ class'UIUtilities_Strategy'.static.GetXComHQ().GetNumItemInInventory(AvBuiltItem) $ ")");
		if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIInventory_BuildItems') != none)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIInventory_BuildItems').CloseScreen();
		AvClientStep = 46;
		AvClientTime = Elapsed;
		break;
	case 46:
		for (Idx = 0; Idx < 3 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert') != none; ++Idx)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert').CloseScreen();
		if (class'UR_Intents'.static.OpenMarketHere() != none)
		{
			// (the host set it up: HostSetupIntentTargets) the market from the Command shortcuts, then a purchase, a sale
			Idx = GetSpike().GetMarketShortcut().EntryIndex();
			if (Check(Idx != INDEX_NONE, "client avenger: the black market is in the Command shortcuts while the Avenger is there"))
			{
				// the game rebuilds its shortcuts and shows the list from them (playtest: our entry shown, then gone)
				HQPres.m_kAvengerHUD.Shortcuts.CurrentCategory = eUIAvengerShortcutCat_CommandersQuarters;
				HQPres.m_kAvengerHUD.Shortcuts.UpdateCategories();
				HQPres.m_kAvengerHUD.Shortcuts.DoShowList(eUIAvengerShortcutCat_CommandersQuarters);
				AvClientStep = 79;
			}
			else
				AvClientStep = 76;
			AvClientTime = Elapsed;
			break;
		}
		AvNumRefused = GetSpike().NumIntentsRefused;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_MARKET_BUY, class'UR_Intents'.const.VERB_START, 1);
		AvClientStep = 47;
		AvClientTime = Elapsed;
		break;
	case 47:
		if (GetSpike().NumIntentsRefused == AvNumRefused)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: the host did not answer the black market purchase within 15 s");
				AvClientStep = 2;
			}
			return;
		}
		Check(GetSpike().LastIntentRefusal == class'UR_Intents'.const.REASON_NOT_AT_MARKET,
			"client avenger: buying at the black market away from it is refused, the reason said (" $ GetSpike().LastIntentRefusal $ ")");
		AvClientStep = 48;
		AvClientTime = Elapsed;
		break;
	case 79:
		if (Elapsed - AvClientTime < 3)
			return;
		Idx = GetSpike().GetMarketShortcut().EntryIndex();
		Check(Idx != INDEX_NONE && GetSpike().GetMarketShortcut().IsShown(HQPres.m_kAvengerHUD.Shortcuts, GetSpike().GetMarketShortcut().m_strLabel) && HQPres.m_kAvengerHUD.Shortcuts.List.bIsVisible,
			"client avenger: the black market stays in the Command list shown, 3 s after the game rebuilt it");
		if (Idx != INDEX_NONE)
			HQPres.m_kAvengerHUD.Shortcuts.OnListItemCallback(HQPres.m_kAvengerHUD.Shortcuts.List, Idx);
		AvClientStep = 76;
		AvClientTime = Elapsed;
		break;
	case 76:
		if (Elapsed - AvClientTime < 2)
			return;
		Check(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket') != none, "client avenger: the Command shortcut opens the black market");
		if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket') != none)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket').CloseScreen();
		CheckLeaderboard(HQPres, GetSpike().GetMarketShortcut().m_strBoardLabel, class'UR_UILeaderboard'.const.KIND_FEATS);
		CheckLeaderboard(HQPres, GetSpike().GetMarketShortcut().m_strCareersLabel, class'UR_UILeaderboard'.const.KIND_CAREERS);
		HQPres.UIBlackMarketBuy();
		AvClientStep = 70;
		AvClientTime = Elapsed;
		break;
	case 70:
		if (Elapsed - AvClientTime < 2)
			return;
		MarketBuy = UIBlackMarket_Buy(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket_Buy'));
		if (!Check(MarketBuy != none && class'UR_StrategyClientListener'.static.IsIntentScreen(MarketBuy), "client avenger: the black market's purchases open, active"))
		{
			AvClientStep = 48;
			break;
		}
		AvMarketCount = class'UIUtilities_Strategy'.static.GetBlackMarket().GetForSaleList().Length;
		for (Idx = 0; Idx < MarketBuy.arrItems.Length && !MarketBuy.CanAffordItem(Idx); ++Idx);
		if (Idx >= MarketBuy.arrItems.Length)
		{
			Info("client avenger: nothing at the black market we can afford (" $ MarketBuy.arrItems.Length $ "), purchase not tested");
			MarketBuy.CloseScreen();
			AvClientStep = 72;
			break;
		}
		AvIntentSent = GetSpike().NumIntentsSent;
		MarketBuy.List.OnItemDoubleClicked(MarketBuy.List, Idx);
		// the game's window first, accepted like its button
		if (PC.Pres.ScreenStack.GetCurrentScreen() != none && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox'))
			UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnAccept();
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1, "client avenger: a purchase at the black market asks first, then sends an intent");
		AvClientStep = 71;
		AvClientTime = Elapsed;
		break;
	case 71:
		if (class'UIUtilities_Strategy'.static.GetBlackMarket().GetForSaleList().Length >= AvMarketCount)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not sell us the black market's item within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = 72;
			}
			return;
		}
		Pass("client avenger: the host bought our black market item after " $ int(Elapsed - AvClientTime) $ " s");
		AvClientStep = 83;
		AvClientTime = Elapsed;
		break;
	case 83:
		if (!IsNoticeShown(class'UR_Intents'.default.m_strBought, true) && Elapsed - AvClientTime < 5)
			return;
		Check(IsNoticeShown(class'UR_Intents'.default.m_strBought, true), "client avenger: the purchase's notice shows with its price, above the black market");
		MarketBuy = UIBlackMarket_Buy(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket_Buy'));
		if (MarketBuy != none)
			MarketBuy.CloseScreen();
		for (Idx = 0; Idx < 3 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert') != none; ++Idx)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert').CloseScreen();
		if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket') != none)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket').CloseScreen();
		class'UR_Intents'.static.KeepNoticesOnTop(class'UR_Intents'.static.EventNotices());
		Check(class'UR_Intents'.static.EventNotices().Movie.HighestDepthScreens.Find(class'UR_Intents'.static.EventNotices()) == INDEX_NONE,
			"client avenger: the banners back in their place once the black market is closed");
		AvClientStep = 72;
		AvClientTime = Elapsed;
		break;
	case 72:
		// a sale: one of the first item the market buys
		if (Elapsed - AvClientTime < 1)
			return;
		AvSaleItemID = FindSellableItem();
		if (AvSaleItemID == 0)
		{
			Info("client avenger: nothing the black market buys in our inventory, sale not tested");
			AvClientStep = 48;
			break;
		}
		AvSupplies = class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies();
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_MARKET_SELL, class'UR_Intents'.const.VERB_START, 0, AvSaleItemID $ ":1");
		AvClientStep = 73;
		AvClientTime = Elapsed;
		break;
	case 73:
		if (class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies() <= AvSupplies)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not sell our item within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = 48;
			}
			return;
		}
		Pass("client avenger: the host sold our item at the black market after " $ int(Elapsed - AvClientTime) $ " s (supplies "
			$ AvSupplies $ " -> " $ class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies() $ ")");
		if (Elapsed - AvClientTime < 18)
		{
			// (its notice comes with the result: a moment more)
			AvClientStep = 84;
			AvClientTime = Elapsed;
			break;
		}
		AvClientStep = 48;
		AvClientTime = Elapsed;
		break;
	case 84:
		if (!IsNoticeShown(class'UR_Intents'.default.m_strSold, false) && Elapsed - AvClientTime < 5)
			return;
		Check(IsNoticeShown(class'UR_Intents'.default.m_strSold, false) && IsNoticeShown("+" $ (class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies() - AvSupplies), false),
			"client avenger: the sale's notice shows its total (+" $ (class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies() - AvSupplies) $ ")");
		AvClientStep = 48;
		AvClientTime = Elapsed;
		break;
	case 74:
		// spending supplies denied by the host once we recruited (HostSpendingTick): our build refused, the reason said
		if (class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_SPEND_SUPPLIES))
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not deny spending supplies within 20 s");
				AvClientStep = AV_CLIENT_DONE;
			}
			return;
		}
		AvNumRefused = GetSpike().NumIntentsRefused;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_BUILD, class'UR_Intents'.const.VERB_START, 0, "BattleScanner");
		AvClientStep = 75;
		AvClientTime = Elapsed;
		break;
	case 75:
		if (GetSpike().NumIntentsRefused == AvNumRefused && Elapsed - AvClientTime < 15)
			return;
		Check(GetSpike().LastIntentRefusal == class'UR_Intents'.const.REASON_NO_SPEND_SUPPLIES,
			"client avenger: spending supplies denied, our build is refused, the reason said (" $ GetSpike().LastIntentRefusal $ ")");
		AvClientStep = AV_CLIENT_DONE;
		break;
	case 48:
		// #15: a facility built in a free room (its screen), its construction cancelled (the grid's CANCEL), an upgrade.
		if (Elapsed - AvClientTime < 1)
			return;
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		AvRoomID = 0;
		foreach XComHQ.Rooms(Ref)
		{
			Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			if (Room != none && !Room.HasFacility() && !Room.UnderConstruction && !Room.ConstructionBlocked && !Room.Locked && !Room.ClearingRoom)
			{
				AvRoomID = Room.ObjectID;
				break;
			}
		}
		if (AvRoomID == 0)
		{
			Info("client avenger: no free room, building a facility not tested");
			AvClientStep = 54;
			break;
		}
		HQPres.UIChooseFacility(Room.GetReference());
		AvRoomNext = 54;
		AvRoomCancelSent = 0;
		AvClientStep = 49;
		AvClientTime = Elapsed;
		break;
	case 49:
		if (Elapsed - AvClientTime < 2)
			return;
		ChooseFacility = UIChooseFacility(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseFacility'));
		if (!Check(ChooseFacility != none && class'UR_StrategyClientListener'.static.IsIntentScreen(ChooseFacility), "client avenger: a free room's facility screen opens, active"))
		{
			AvClientStep = 54;
			break;
		}
		for (Idx = 0; Idx < ChooseFacility.m_List.ItemCount && UIListItemString(ChooseFacility.m_List.GetItem(Idx)).bDisabled; ++Idx);
		if (Idx >= ChooseFacility.m_List.ItemCount)
		{
			Info("client avenger: no facility we can build, not tested");
			ChooseFacility.CloseScreen();
			AvClientStep = 54;
			break;
		}
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		Found = string(ChooseFacility.m_arrFacilities[Idx].DataName);
		ChooseFacility.m_List.OnItemDoubleClicked(ChooseFacility.m_List, Idx); // the entry's build button
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates
			&& PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseFacility') == none,
			"client avenger: building " $ Found $ " sends an intent, nothing changed here, the screen closes");
		AvClientStep = 50;
		AvClientTime = Elapsed;
		break;
	case 50:
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(AvRoomID));
		if (AvRoomCancelSent == 0)
		{
			if (!Room.UnderConstruction && !Room.ClearingRoom)
			{
				if (Elapsed - AvClientTime > 20)
				{
					Fail("client avenger: the host did not start our construction or clearing within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
					AvClientStep = AvRoomNext;
				}
				return;
			}
			Pass("client avenger: the host started our " $ (Room.ClearingRoom ? "room's clearing" : "facility's construction") $ " after " $ int(Elapsed - AvClientTime) $ " s");
			Grid = UIFacilityGrid(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIFacilityGrid'));
			for (Idx = 0; Grid != none && Idx < Grid.FacilityOverlays.Length && Grid.FacilityOverlays[Idx].RoomRef.ObjectID != AvRoomID; ++Idx);
			if (Grid == none || Idx >= Grid.FacilityOverlays.Length)
			{
				Info("client avenger: the room's overlay not found on the grid, cancelling not tested");
				AvClientStep = AvRoomNext;
				break;
			}
			AvQueueSupplies = class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies();
			AvIntentSent = GetSpike().NumIntentsSent;
			Grid.FacilityOverlays[Idx].CancelConstructionButton.OnClickedDelegate(Grid.FacilityOverlays[Idx].CancelConstructionButton);
			if (PC.Pres.ScreenStack.GetCurrentScreen() != none && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox') && UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).ShowingDialog())
				UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnAccept();
			Check(GetSpike().NumIntentsSent == AvIntentSent + 1, "client avenger: the room's CANCEL asks with the game's window, then sends an intent");
			AvRoomCancelSent = 1;
			AvClientTime = Elapsed;
			return;
		}
		if (Room.UnderConstruction || Room.ClearingRoom)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not cancel the construction within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = AvRoomNext;
			}
			return;
		}
		Pass("client avenger: the host cancelled it after " $ int(Elapsed - AvClientTime) $ " s (supplies " $ AvQueueSupplies $ " -> "
			$ class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies() $ ")");
		AvClientStep = AvRoomNext;
		AvClientTime = Elapsed;
		break;
	case 54:
		// #15: building in a room taken is refused; a room's clearing (UIRoom's EXCAVATE) then cancelled; removing a
		// facility that cannot be is refused.
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		AvRoomID = 0;
		foreach XComHQ.Rooms(Ref)
		{
			Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			if (Room != none && Room.HasFacility() && !Room.UnderConstruction)
			{
				AvRoomID = Room.ObjectID;
				break;
			}
		}
		AvNumRefused = GetSpike().NumIntentsRefused;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_FACILITY_BUILD, class'UR_Intents'.const.VERB_START, AvRoomID, "Laboratory");
		AvClientStep = 55;
		AvClientTime = Elapsed;
		break;
	case 55:
		if (GetSpike().NumIntentsRefused == AvNumRefused && Elapsed - AvClientTime < 15)
			return;
		Check(GetSpike().LastIntentRefusal == class'UR_Intents'.const.REASON_ROOM_TAKEN,
			"client avenger: building in a room already taken is refused, the reason said (" $ GetSpike().LastIntentRefusal $ ")");
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		AvRoomID = 0;
		foreach XComHQ.Rooms(Ref)
		{
			Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			if (Room != none && Room.HasSpecialFeature() && Room.ConstructionBlocked && !Room.ClearingRoom && !Room.Locked)
			{
				AvRoomID = Room.ObjectID;
				break;
			}
		}
		if (AvRoomID == 0)
		{
			Info("client avenger: no room to clear, clearing not tested");
			AvClientStep = 59;
			break;
		}
		class'UIUtilities_Strategy'.static.SelectRoom(Room.GetReference());
		AvClientStep = 56;
		AvClientTime = Elapsed;
		break;
	case 56:
		if (Elapsed - AvClientTime < 3)
			return;
		RoomScreen = UIRoom(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIRoom'));
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		// the game's way (playtest): an engineer put in the room, then the room left: "begin excavation?" accepted
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(AvRoomID));
		Unit = RoomEngineer(AvRoomID);
		if (RoomScreen != none && Room.GetBuildSlot(0) != none && Unit != none)
		{
			AvStaffSlotID = Room.GetBuildSlot(0).ObjectID;
			class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_STAFF_ASSIGN, class'UR_Intents'.const.VERB_ASSIGN, AvStaffSlotID, Unit.ObjectID $ ":0:0:0");
			AvClientStep = 77;
			AvClientTime = Elapsed;
			break;
		}
		if (RoomScreen != none && RoomScreen.ExcavateButton != none)
		{
			RoomScreen.ExcavateButton.OnClickedDelegate(RoomScreen.ExcavateButton);
			Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
				"client avenger: the room's EXCAVATE sends an intent, nothing changed here");
		}
		else
		{
			Info("client avenger: the room's screen has no EXCAVATE (" $ (RoomScreen != none ? "open" : "not open") $ "), the intent sent directly");
			if (RoomScreen != none)
				RoomScreen.CloseScreen();
			class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_FACILITY_BUILD, class'UR_Intents'.const.VERB_CLEAR, AvRoomID);
		}
		for (Idx = 0; Idx < 3 && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox'); ++Idx)
			UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnCancel();
		AvRoomNext = 59;
		AvRoomCancelSent = 0;
		AvClientStep = 50;
		AvClientTime = Elapsed;
		break;
	case 77:
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(AvRoomID));
		if (!Room.GetBuildSlot(0).IsSlotFilled())
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not put our engineer in the room to clear within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = 59;
			}
			return;
		}
		RoomScreen = UIRoom(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIRoom'));
		if (RoomScreen == none)
		{
			Fail("client avenger: the room's screen closed while staffing it");
			AvClientStep = 59;
			break;
		}
		if ((RoomScreen.ExcavateButton == none || RoomScreen.ExcavateButton.IsDisabled) && Elapsed - AvClientTime < 20)
			return;
		Check(RoomScreen.ExcavateButton != none && !RoomScreen.ExcavateButton.IsDisabled,
			"client avenger: EXCAVATE enabled once our engineer is in the room");
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		RoomScreen.CloseScreen(); // the room left staffed: the game asks first
		Check(PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox') && UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).ShowingDialog(),
			"client avenger: leaving the staffed room asks to begin the excavation");
		if (PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox'))
			UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnAccept();
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
			"client avenger: BEGIN EXCAVATION sends an intent, nothing changed here");
		AvClientStep = 78;
		AvClientTime = Elapsed;
		break;
	case 78:
		if (Elapsed - AvClientTime < 2)
			return;
		Check(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIRoom') == none && !PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox'),
			"client avenger: the room is left, no window asks again (current " $ PC.Pres.ScreenStack.GetCurrentScreen().Class.Name $ ")");
		for (Idx = 0; Idx < 3 && PC.Pres.ScreenStack.GetCurrentScreen().IsA('UIDialogueBox'); ++Idx)
			UIDialogueBox(PC.Pres.ScreenStack.GetCurrentScreen()).OnCancel();
		AvRoomNext = 59;
		AvRoomCancelSent = 0;
		AvClientStep = 50;
		AvClientTime = Elapsed;
		break;
	case 59:
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		AvFacilityID = 0;
		foreach XComHQ.Facilities(Ref)
		{
			Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			if (Facility != none && !Facility.CanRemove())
			{
				AvFacilityID = Facility.ObjectID;
				break;
			}
		}
		AvNumRefused = GetSpike().NumIntentsRefused;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_FACILITY_REMOVE, class'UR_Intents'.const.VERB_REMOVE, AvFacilityID);
		AvClientStep = 60;
		AvClientTime = Elapsed;
		break;
	case 60:
		if (GetSpike().NumIntentsRefused == AvNumRefused && Elapsed - AvClientTime < 15)
			return;
		Check(GetSpike().LastIntentRefusal == class'UR_Intents'.const.REASON_NOT_AVAILABLE,
			"client avenger: removing a facility that cannot be removed is refused (" $ GetSpike().LastIntentRefusal $ ")");
		AvClientStep = 51;
		AvClientTime = Elapsed;
		break;
	case 51:
		if (Elapsed - AvClientTime < 1)
			return;
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		AvFacilityID = 0;
		foreach XComHQ.Facilities(Ref)
		{
			Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			if (Facility != none && Facility.CanUpgrade()) // (not .Length on a returned array: 0 there)
			{
				AvFacilityID = Facility.ObjectID;
				break;
			}
		}
		if (AvFacilityID == 0)
		{
			Found = "";
			foreach XComHQ.Facilities(Ref)
			{
				Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
				if (Facility != none && Facility.GetMyTemplate().Upgrades.Length > 0)
					Found $= Facility.GetMyTemplateName() $ ":" $ Facility.Upgrades.Length $ "/" $ Facility.CanUpgrade() $ " ";
			}
			Info("client avenger: no facility to upgrade, not tested (built/can: " $ Found $ ")");
			AvClientStep = 61;
			break;
		}
		HQPres.UIFacilityUpgrade(Facility.GetReference());
		AvClientStep = 52;
		AvClientTime = Elapsed;
		break;
	case 52:
		if (Elapsed - AvClientTime < 2)
			return;
		ChooseUpgrade = UIChooseUpgrade(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseUpgrade'));
		if (!Check(ChooseUpgrade != none && class'UR_StrategyClientListener'.static.IsIntentScreen(ChooseUpgrade), "client avenger: a facility's upgrades open, active"))
		{
			AvClientStep = 61;
			break;
		}
		for (Idx = 0; Idx < ChooseUpgrade.m_List.ItemCount && UIListItemString(ChooseUpgrade.m_List.GetItem(Idx)).bDisabled; ++Idx);
		if (Idx >= ChooseUpgrade.m_List.ItemCount)
		{
			Info("client avenger: no upgrade we can afford, not tested");
			ChooseUpgrade.CloseScreen();
			AvClientStep = 61;
			break;
		}
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(AvFacilityID));
		AvBuiltCount = Facility.Upgrades.Length;
		AvIntentSent = GetSpike().NumIntentsSent;
		Found = string(ChooseUpgrade.m_arrUpgrades[Idx].DataName);
		ChooseUpgrade.m_List.OnItemDoubleClicked(ChooseUpgrade.m_List, Idx);
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1, "client avenger: the upgrade " $ Found $ " sends an intent");
		AvClientStep = 53;
		AvClientTime = Elapsed;
		break;
	case 53:
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(AvFacilityID));
		if (Facility.Upgrades.Length <= AvBuiltCount)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not upgrade the facility within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = 61;
			}
			return;
		}
		Pass("client avenger: the host upgraded the facility after " $ int(Elapsed - AvClientTime) $ " s");
		for (Idx = 0; Idx < 3 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert') != none; ++Idx)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert').CloseScreen();
		AvClientStep = 61;
		AvClientTime = Elapsed;
		break;
	case 61:
		// #16: an engineer or scientist put in a slot from the facility's list, and the slot emptied: a free one in an
		// empty slot first, else a slot's own unit taken out then put back.
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		AvStaffSlotID = FindStaffTestSlot(XComHQ, AvStaffUnit, AvFacilityID);
		if (AvStaffSlotID == 0)
		{
			Info("client avenger: no engineer or scientist slot to staff or empty, staffing not tested");
			AvClientStep = 2;
			break;
		}
		StaffSlot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(AvStaffSlotID));
		bAvStaffWantFilled = !StaffSlot.IsSlotFilled();
		AvStaffDone = 0;
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(AvFacilityID));
		Facility.GetMyTemplate().SelectFacilityFn(Facility.GetReference(), true);
		AvClientStep = 62;
		AvClientTime = Elapsed;
		break;
	case 62:
		if (Elapsed - AvClientTime < 3)
			return;
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		if (OpenStaffList(PC, AvStaffSlotID))
		{
			// the listener takes the list's choice within a poll
			AvClientStep = 63;
			AvClientTime = Elapsed;
			break;
		}
		Info("client avenger: the facility's staff list did not open, the intent sent directly");
		if (bAvStaffWantFilled)
			class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_STAFF_ASSIGN, class'UR_Intents'.const.VERB_ASSIGN, AvStaffSlotID, AvStaffUnit.UnitRef.ObjectID $ ":0:0:0");
		else
			class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_STAFF_MOVE, class'UR_Intents'.const.VERB_UNASSIGN, AvStaffSlotID);
		AvClientStep = 64;
		AvClientTime = Elapsed;
		break;
	case 63:
		if (Elapsed - AvClientTime < 1)
			return;
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		FindStaffContainer(PC).m_kPersonnelDropDown.onSelectedDelegate(bAvStaffWantFilled ? AvStaffUnit : EmptyStaff);
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
			"client avenger: " $ (bAvStaffWantFilled ? "picking a free unit" : "emptying a slot") $ " in a slot's list sends an intent, nothing changed here (intents "
			$ (GetSpike().NumIntentsSent - AvIntentSent) $ ", states " $ (`XCOMHISTORY.GetNumGameStates() - NumStates) $ ")");
		AvClientStep = 64;
		AvClientTime = Elapsed;
		break;
	case 64:
		StaffSlot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(AvStaffSlotID));
		if ((StaffSlot.GetAssignedStaffRef().ObjectID == AvStaffUnit.UnitRef.ObjectID) != bAvStaffWantFilled)
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not " $ (bAvStaffWantFilled ? "staff" : "empty") $ " the slot within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = 66;
			}
			return;
		}
		Pass("client avenger: the host " $ (bAvStaffWantFilled ? "put our unit in" : "emptied") $ " the slot after " $ int(Elapsed - AvClientTime) $ " s");
		if (bAvStaffWantFilled)
		{
			for (Idx = 0; Idx < PC.Pres.ScreenStack.Screens.Length; ++Idx)
			{
				if (UIAlert(PC.Pres.ScreenStack.Screens[Idx]) != none && class'UR_AlertSync'.static.IsStaffAlert(UIAlert(PC.Pres.ScreenStack.Screens[Idx]).eAlertName))
					break;
			}
			Check(Idx >= PC.Pres.ScreenStack.Screens.Length, "client avenger: no window of the game for the unit put in the slot (the notice says it)");
		}
		bAvStaffWantFilled = !bAvStaffWantFilled;
		AvStaffDone += 1;
		AvClientStep = AvStaffDone < 2 ? 62 : 66;
		AvClientTime = Elapsed - 2;
		break;
	case 66:
		// back to the grid
		for (Idx = 0; Idx < 4 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIFacility') != none; ++Idx)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIFacility').CloseScreen();
		AvClientStep = 91;
		AvClientTime = Elapsed;
		break;
	case 67:
		// #105: a recruit hired from the recruitment screen: the host hires it, for us
		if (Elapsed - AvClientTime < 1)
			return;
		HQPres.ScreenStack.Push(HQPres.Spawn(class'UIRecruitSoldiers', HQPres)); // as UIFacility_Armory.Recruit
		AvClientStep = 68;
		AvClientTime = Elapsed;
		break;
	case 68:
		if (Elapsed - AvClientTime < 2)
			return;
		RecruitScreen = UIRecruitSoldiers(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIRecruitSoldiers'));
		if (!Check(RecruitScreen != none && class'UR_StrategyClientListener'.static.IsIntentScreen(RecruitScreen),
			"client avenger: the recruitment screen opens, active (" $ (RecruitScreen != none ? PathName(RecruitScreen.Class) : "none") $ ")"))
		{
			AvClientStep = AV_CLIENT_DONE;
			break;
		}
		if (RecruitScreen.m_arrRecruits.Length == 0)
		{
			Info("client avenger: no recruit, recruiting not tested");
			RecruitScreen.CloseScreen();
			AvClientStep = AV_CLIENT_DONE;
			break;
		}
		AvRecruitID = RecruitScreen.m_arrRecruits[0].ObjectID;
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		RecruitScreen.OnRecruitSelected(RecruitScreen.List, 0);
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
			"client avenger: recruiting sends an intent, nothing changed here");
		AvClientStep = 69;
		AvClientTime = Elapsed;
		break;
	case 69:
		if (class'UIUtilities_Strategy'.static.GetXComHQ().Crew.Find('ObjectID', AvRecruitID) == INDEX_NONE
			|| class'UR_Ownership'.static.GetPlannedOwner(AvRecruitID) != class'UR_Ownership'.static.GetLocalOwner())
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the host did not recruit for us within 20 s (in the crew: "
					$ (class'UIUtilities_Strategy'.static.GetXComHQ().Crew.Find('ObjectID', AvRecruitID) != INDEX_NONE) $ ", player "
					$ class'UR_Ownership'.static.GetPlannedOwner(AvRecruitID) $ ", " $ GetSpike().LastIntentRefusal $ ")");
				AvClientStep = AV_CLIENT_DONE;
			}
			return;
		}
		Pass("client avenger: the host recruited our soldier after " $ int(Elapsed - AvClientTime) $ " s, ours");
		RecruitScreen = UIRecruitSoldiers(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIRecruitSoldiers'));
		if (RecruitScreen != none)
			RecruitScreen.CloseScreen();
		AvClientStep = 74;
		AvClientTime = Elapsed;
		break;
	case 2:
		if (Elapsed - AvClientTime < 1)
			return;
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		// a window left open by the steps before hides what opens under it (the listener greys a screen once it shows):
		// closed like a player would (pre-release series of 2026-12-15)
		Dialog = UIDialogueBox(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIDialogueBox'));
		if (Dialog != none && Dialog.ShowingDialog())
		{
			Info("client avenger: a window left open before the armory, closed: '" $ Dialog.m_arrData[Dialog.m_arrData.Length - 1].strTitle $ "'");
			Dialog.OnCancel();
			return;
		}
		// a soldier not ours, as the listener sees it (the squad's first may be empty or ours by now: the soldier slot test
		// took it out; a player id this game does not know counts as the host's slot, not as ours)
		if (CrewSoldierNotOurs() != none)
			HQPres.UIArmory_MainMenu(CrewSoldierNotOurs().GetReference(),,,,,, true);
		else if (XComHQ.Crew.Length > 0)
			HQPres.UIArmory_MainMenu(XComHQ.Squad.Length > 0 ? XComHQ.Squad[0] : XComHQ.Crew[0],,,,,, true);
		AvClientStep = 3;
		AvClientTime = Elapsed;
		break;
	case 3:
		// a history arriving redraws the armory: checked once it is applied and the listener greyed it again
		if (Elapsed - AvClientTime < 2 || bNetQueuesBusy || Elapsed - NetQuietTime < 1)
			return;
		Armory = UIArmory_MainMenu(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu'));
		if (Check(Armory != none && Armory.List.ItemCount > 0, "client avenger: the armory opens (" $ (Armory != none ? Armory.List.ItemCount : -1) $ " actions)"))
		{
			for (Idx = 0; Idx < Armory.List.ItemCount; ++Idx)
			{
				if (!UIListItemString(Armory.List.GetItem(Idx)).bDisabled)
					++NumEnabled;
			}
			Check(NumEnabled == 0, "client avenger: every armory action is greyed (" $ NumEnabled $ " not; soldier " $ Armory.GetUnitRef().ObjectID
				$ " of player " $ class'UR_Ownership'.static.OwnerSlotOf(Armory.GetUnitRef().ObjectID) $ ", " $ CountScreens(PC, class'UIArmory_MainMenu') $ " armory screen(s))");
			Armory.CloseScreen();
		}
		AvClientStep = 4;
		AvClientTime = Elapsed;
		break;
	case 4: case 5: case 6: case 7: case 8: case 9:
		// Other screens with actions: open one, then count what is still active (none expected).
		if (Elapsed - AvClientTime < 1)
			return;
		if (AvScreenOpened == "")
		{
			switch (AvClientStep)
			{
			case 4: AvScreenOpened = "UIBuildFacilities"; HQPres.UIBuildFacilities(true); break;
			case 5: AvScreenOpened = "UIInventory_BuildItems"; HQPres.UIBuildItem(); break;
			case 6: AvScreenOpened = "UIInventory_Storage"; HQPres.UIInventory_Storage(); break;
			case 7: AvScreenOpened = "UICovertActions"; HQPres.UICovertActions(); break;
			case 8: AvScreenOpened = "UIStrategyPolicy"; HQPres.UIStrategyPolicy(false, true); break;
			case 9: AvScreenOpened = "UIStrategyMap"; HQPres.UIEnterStrategyMap(); break;
			}
			AvClientTime = Elapsed;
			return;
		}
		if (Elapsed - AvClientTime < 3)
			return;
		if (AvScreenOpened == "UIStrategyMap")
		{
			// we may go and look alone (rule of 2026-12-05): open, its time paused, its places and scans deaf
			if (!bAvGeoscapeTwice)
			{
				Check(`HQPRES.StrategyMap2D != none && `GAME.GetGeoscape().m_fTimeScale == 0, "client avenger: the geoscape opened alone stays, its time paused");
				CheckScreenInactive(PC, AvScreenOpened);
				// playtest of 2026-12-11: entered again over itself, one geoscape screen must stay
				bAvGeoscapeTwice = true;
				`HQPRES.UIEnterStrategyMap();
				AvClientTime = Elapsed;
				return;
			}
			Check(CountScreens(PC, class'UIStrategyMap') == 1 && `HQPRES.StrategyMap2D != none,
				"client avenger: the geoscape entered again over itself, one geoscape screen (" $ CountScreens(PC, class'UIStrategyMap') $ ")");
			if (`HQPRES.StrategyMap2D != none)
				`HQPRES.StrategyMap2D.CloseScreen();
			Check(CountScreens(PC, class'UIStrategyMap') == 0, "client avenger: the geoscape left, no geoscape screen stays under the Avenger");
		}
		else if (AvScreenOpened == "UICovertActions")
		{
			// #17: every player's (its slots: CovertClientTick)
			Check(UR_UICovertActions(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UICovertActions')) != none,
				"client avenger: the covert actions' screen opens, ours (shared)");
			if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UICovertActions') != none)
				PC.Pres.ScreenStack.GetFirstInstanceOf(class'UICovertActions').CloseScreen();
		}
		else
			CheckScreenInactive(PC, AvScreenOpened);
		AvScreenOpened = "";
		++AvClientStep;
		AvClientTime = Elapsed;
		if (AvClientStep == 10)
			Info("client avenger: " $ GetSpike().NumStrategyBlocked $ " change(s) of our game blocked so far, " $ GetSpike().NumStrategyPartials $ " partial histories received");
		break;
	case 10:
		// Level 3, step 4: the host gave us the crew's first soldier (HostAvengerTick); we rename it like a screen
		// does (a change container submitted to the ruleset): it goes to the host, which applies it, and comes back.
		// The changes of a soldier (10 to 24) are player 2's test; players 3 and 4 only check the rest.
		if (GetSpike().LocalSlot > 1)
		{
			Info("client avenger: the changes of a soldier are player 2's test (we are player " $ (GetSpike().LocalSlot + 1) $ ")");
			AvClientStep = AV_CLIENT_DONE;
			break;
		}
		Unit = CrewSoldier(0);
		if (Unit == none || class'UR_Ownership'.static.GetStoredPlayerId(Unit) != class'UR_Settings'.static.GetPlayerId())
		{
			if (Elapsed - AvClientTime > 30)
			{
				Fail("client avenger: the host did not give us the crew's first soldier within 30 s");
				AvClientStep = AV_CLIENT_DONE;
			}
			return;
		}
		NumBlocked = GetSpike().NumStrategyBlocked;
		NumStates = GetSpike().NumStrategyForwarded;
		SubmitNickname(Unit, TEST_NICKNAME);
		Check(GetSpike().NumStrategyForwarded == NumStates + 1 && GetSpike().NumStrategyBlocked == NumBlocked,
			"client avenger: renaming our soldier " $ Unit.GetFullName() $ " goes to the host (not blocked)");
		AvClientStep = 11;
		AvClientTime = Elapsed;
		break;
	case 11:
		Unit = CrewSoldier(0);
		if (Unit.GetNickName(true) != TEST_NICKNAME || GetSpike().NumStrategyAccepted == 0)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: our soldier's new name did not come back from the host within 15 s (nickname '"
					$ Unit.GetNickName(true) $ "', " $ GetSpike().NumStrategyAccepted $ " accepted, " $ GetSpike().NumStrategyRefused $ " refused)");
				AvClientStep = AV_CLIENT_DONE;
			}
			return;
		}
		Pass("client avenger: the host applied the change of our soldier, back with its history after " $ int(Elapsed - AvClientTime) $ " s");
		// A soldier of the host: our ruleset blocks it...
		Unit = CrewSoldier(1);
		NumBlocked = GetSpike().NumStrategyBlocked;
		NumStates = GetSpike().NumStrategyForwarded;
		SubmitNickname(Unit, TEST_NICKNAME);
		Check(Unit != none && GetSpike().NumStrategyBlocked == NumBlocked + 1 && GetSpike().NumStrategyForwarded == NumStates,
			"client avenger: renaming a soldier of the host is blocked by our game");
		// ... and if it were sent anyway (a bug of ours), the host refuses it.
		ForceSendNickname(Unit, TEST_NICKNAME);
		AvClientStep = 12;
		AvClientTime = Elapsed;
		break;
	case 12:
		if (GetSpike().NumStrategyRefused == 0)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: the host did not answer the forced change of its soldier within 15 s");
				AvClientStep = AV_CLIENT_DONE;
			}
			return;
		}
		Check(CrewSoldier(1).GetNickName(true) != TEST_NICKNAME, "client avenger: the host refused the change of its own soldier (sent anyway), nothing changed");
		// The Avenger HQ alone (a change of the campaign, e.g. opening a mission window): blocked by our game.
		NumBlocked = GetSpike().NumStrategyBlocked;
		SubmitHQOnly();
		Check(GetSpike().NumStrategyBlocked == NumBlocked + 1, "client avenger: a change of the Avenger HQ alone is blocked by our game");
		Found = class'UR_ModCompat'.static.ReportText();
		Check(InStr(Found, " changes of the game itself blocked") != INDEX_NONE && InStr(Found, "AUTOTEST: HQ alone") == INDEX_NONE,
			"client avenger: the game's own blocked change is counted in the compatibility journal, not listed");
		// #28: another mod's screen (UR_TestModScreen): view only here
		PC.Pres.ScreenStack.Push(PC.Spawn(class'UR_TestModScreen', PC), PC.Pres.Get2DMovie());
		AvClientStep = 87;
		AvClientTime = Elapsed;
		break;
	case 87:
		if (Elapsed - AvClientTime < 3)
			return;
		CheckModScreen(UR_TestModScreen(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UR_TestModScreen')));
		// Our soldier's loadout, like the armory's button.
		HQPres.UIArmory_Loadout(CrewSoldier(0).GetReference());
		AvClientStep = 13;
		AvClientTime = Elapsed;
		break;
	case 13:
		if (Elapsed - AvClientTime < 3)
			return;
		Loadout = UIArmory_Loadout(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_Loadout'));
		if (!Check(Loadout != none, "client avenger: our soldier's loadout screen opens"))
		{
			AvClientStep = AV_CLIENT_DONE;
			break;
		}
		Check(class'UR_StrategyClientListener'.static.CountActiveControls(Loadout, Found) > 0,
			"client avenger: our soldier's loadout screen is active, not greyed (" $ Found $ ")");
		AvNumAccepted = GetSpike().NumStrategyAccepted;
		AvNumRefused = GetSpike().NumStrategyRefused;
		if (!EquipSomething(Loadout, CrewSoldier(0)))
		{
			Info("client avenger: nothing else to equip on our soldier, equipment not tested");
			Loadout.CloseScreen();
			AvClientStep = AV_CLIENT_DONE;
			break;
		}
		AvClientStep = 14;
		AvClientTime = Elapsed;
		break;
	case 14:
		Unit = CrewSoldier(0);
		if (!Unit.HasItemOfTemplateType(AvEquipTemplate) && GetSpike().NumStrategyRefused == AvNumRefused)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: the item equipped on our soldier (" $ AvEquipTemplate $ ") did not come back from the host within 15 s");
				AvClientStep = AV_CLIENT_DONE;
			}
			return;
		}
		Check(Unit.HasItemOfTemplateType(AvEquipTemplate) && GetSpike().NumStrategyAccepted > AvNumAccepted,
			"client avenger: equipping our soldier with " $ AvEquipTemplate $ " (slot " $ AvEquipSlot $ ") applied by the host, back after "
			$ int(Elapsed - AvClientTime) $ " s (refused: " $ (GetSpike().NumStrategyRefused - AvNumRefused) $ ", see the log)");
		Loadout = UIArmory_Loadout(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_Loadout'));
		if (Loadout != none)
			Loadout.CloseScreen();
		AvClientStep = 15;
		AvClientTime = Elapsed;
		break;
	case 15:
		// A change of our soldier built on an old version of the campaign (the soldier changed since): the host refuses it.
		if (Elapsed - AvClientTime < 2)
			return;
		Unit = CrewSoldier(0);
		AvNumRefused = GetSpike().NumStrategyRefused;
		ForceSendNickname(Unit, TEST_STALE_NICKNAME, Unit.GetParentGameState().HistoryIndex);
		AvClientStep = 16;
		AvClientTime = Elapsed;
		break;
	case 16:
		if (GetSpike().NumStrategyRefused == AvNumRefused)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: the host did not answer the change built on an old version within 15 s");
				AvClientStep = AV_CLIENT_DONE;
			}
			return;
		}
		Check(CrewSoldier(0).GetNickName(true) != TEST_STALE_NICKNAME, "client avenger: the host refused a change of our soldier built on an old version of the campaign");
		// Our soldier's customization (appearance, name...), opened from its armory like the menu's entry.
		HQPres.UIArmory_MainMenu(CrewSoldier(0).GetReference());
		AvClientStep = 17;
		AvClientTime = Elapsed;
		break;
	case 17:
		if (Elapsed - AvClientTime < 3)
			return;
		Armory = UIArmory_MainMenu(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu'));
		if (!Check(Armory != none, "client avenger: our soldier's armory opens"))
		{
			AvClientStep = 19;
			break;
		}
		PC.Pres.UICustomize_Menu(CrewSoldier(0), Armory.ActorPawn);
		AvClientStep = 18;
		AvClientTime = Elapsed;
		break;
	case 18:
		if (Elapsed - AvClientTime < 3)
			return;
		Customize = UICustomize(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UICustomize'));
		// a host's pop-up over it (the listener does hidden screens once they get the focus back): once it is gone
		if (Customize != none && PopupOver(PC, Customize, AvClientTime))
			return;
		if (Check(Customize != none, "client avenger: our soldier's customization opens"))
		{
			Check(class'UR_StrategyClientListener'.static.CountActiveControls(Customize, Found) > 0,
				"client avenger: our soldier's customization is active, not greyed (" $ Found $ ")");
			Customize.CloseScreen();
		}
		Armory = UIArmory_MainMenu(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu'));
		if (Armory != none)
			Armory.CloseScreen();
		AvClientStep = 19;
		AvClientTime = Elapsed;
		break;
	case 19:
		// A promotion (an ability bought), like the promotion screen's confirmation, if our soldier has one to choose.
		if (Elapsed - AvClientTime < 2)
			return;
		Unit = OwnPromotableSoldier();
		if (Unit == none)
		{
			Info("client avenger: none of our soldiers has an ability to choose, promotion not tested");
			AvClientStep = AV_CLIENT_DONE;
			break;
		}
		AvPromoUnitID = Unit.ObjectID;
		// Reactivity: the barracks list stays open meanwhile (filled over a few frames); the host's answer must rebuild it here.
		if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIPersonnel') == none)
		{
			HQPres.UIPersonnel(eUIPersonnel_Soldiers);
			AvClientTime = Elapsed;
			return;
		}
		AvNumRefreshes = GetSpike().NumScreenRefreshes;
		AvBarracksItem = BarracksFirstItem(PC);
		// (the entry's class stays the game's or a mod's, #28: its colour comes from a panel of ours added to it)
		CheckOwnerTints(AvBarracksItem);
		AvNumAbilities = Unit.m_SoldierProgressionAbilties.Length;
		AvNumAccepted = GetSpike().NumStrategyAccepted;
		if (!SubmitPromotion(Unit))
		{
			Info("client avenger: our soldier has no ability to choose (rank " $ Unit.GetRank() $ "), promotion not tested");
			AvClientStep = AV_CLIENT_DONE;
			break;
		}
		AvClientStep = 20;
		AvClientTime = Elapsed;
		break;
	case 20:
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(AvPromoUnitID));
		if (Unit.m_SoldierProgressionAbilties.Length == AvNumAbilities)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: the ability bought for our soldier did not come back from the host within 15 s ("
					$ (GetSpike().NumStrategyAccepted - AvNumAccepted) $ " accepted, see the log)");
				AvClientStep = AV_CLIENT_DONE;
			}
			return;
		}
		// a host's pop-up over the barracks: once it is gone, the list redrawn as it gets the focus back
		if (BarracksFirstItem(PC) != none && PopupOver(PC, BarracksFirstItem(PC).Screen, AvClientTime))
			return;
		Pass("client avenger: the promotion of our soldier applied by the host (" $ AvNumAbilities $ " -> " $ Unit.m_SoldierProgressionAbilties.Length
			$ " abilities), back after " $ int(Elapsed - AvClientTime) $ " s");
		Check(GetSpike().NumScreenRefreshes > AvNumRefreshes && AvBarracksItem != none && BarracksFirstItem(PC) != none && BarracksFirstItem(PC) != AvBarracksItem,
			"client avenger: the barracks list open here was rebuilt with the host's change, without leaving it ("
			$ (GetSpike().NumScreenRefreshes - AvNumRefreshes) $ " refresh(es))");
		AvClientStep = 26; // (the barracks list stays open 10 s more: a screenshot can show it)
		AvClientTime = Elapsed;
		break;
	case 26:
		if (Elapsed - AvClientTime < 10)
			return;
		if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIPersonnel') != none)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIPersonnel').CloseScreen();
		AvClientStep = 21;
		AvClientTime = Elapsed;
		break;
	case 21:
		// Dismissal: only its player may (the host runs it). Like the armory's "Dismiss" confirmed: XComHQ.FireStaff.
		if (Elapsed - AvClientTime < 2)
			return;
		PickDismissSoldiers();
		if (AvDismissID == 0)
		{
			Info("client avenger: no soldier of ours out of the squad to dismiss, dismissal not tested");
			AvClientStep = AV_CLIENT_DONE;
			break;
		}
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		if (AvHostSoldierID > 0)
			XComHQ.FireStaff(MakeRef(AvHostSoldierID)); // blocked here: not ours
		XComHQ.FireStaff(MakeRef(AvDismissID));
		AvClientStep = 22;
		AvClientTime = Elapsed;
		break;
	case 22:
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		if (XComHQ.Crew.Find('ObjectID', AvDismissID) != INDEX_NONE)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: our soldier was not dismissed by the host within 15 s (see the log)");
				AvClientStep = AV_CLIENT_DONE;
			}
			return;
		}
		Pass("client avenger: our soldier dismissed, done by the host (" $ int(Elapsed - AvClientTime) $ " s)");
		if (AvHostSoldierID > 0)
			Check(XComHQ.Crew.Find('ObjectID', AvHostSoldierID) != INDEX_NONE, "client avenger: a soldier of the host cannot be dismissed from here");
		AvClientStep = 23;
		AvClientTime = Elapsed;
		break;
	case 23:
		// Giving a soldier: the soldier detail's "player" button, on one of ours.
		if (Elapsed - AvClientTime < 2)
			return;
		// (first a soldier whose give is cancelled, then another one given: only the second one changes player)
		Unit = CrewSoldierOf(GetSpike().LocalSlot, AvGiveCancelID);
		if (Unit == none)
		{
			Info("client avenger: no soldier of ours left, giving not tested");
			AvClientStep = AV_CLIENT_DONE;
			break;
		}
		if (AvGiveCancelID == 0 && CrewSoldierOf(GetSpike().LocalSlot, Unit.ObjectID) != none)
			AvGiveCancelID = -Unit.ObjectID; // (negative: its give not cancelled yet)
		AvGiveID = Unit.ObjectID;
		HQPres.UIArmory_MainMenu(Unit.GetReference());
		AvClientStep = 24;
		AvClientTime = Elapsed;
		break;
	case 24:
		Armory = UIArmory_MainMenu(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu'));
		if (Elapsed - AvClientTime < 3)
			return;
		// a window of the host over the soldier detail (its geoscape's, measured): the player closes a mission window, an
		// alert waits for the host (ClientAlertTick)
		if (Armory != none && AvNumAccepted >= 0 && PC.Pres.ScreenStack.GetCurrentScreen() != Armory)
		{
			if (UIMission(PC.Pres.ScreenStack.GetCurrentScreen()) != none)
			{
				Info("client avenger: the host's " $ PC.Pres.ScreenStack.GetCurrentClass() $ " over our soldier's detail, closed");
				// the host's mission window came here (final mission: the game opens it on the host's geoscape by itself,
				// the host test's then opens none): its check done, closed by the player rather than with the host's
				if (!bCheckedMissionWindowShown && GetSpike().ClientAlertScreenNames.Find(string(PC.Pres.ScreenStack.GetCurrentScreen().Name)) != INDEX_NONE)
				{
					bCheckedMissionWindowShown = true;
					bCheckedMissionWindowClosed = true;
					Pass("client avenger: the host's mission window is shown here (" $ PC.Pres.ScreenStack.GetCurrentClass() $ ", over our soldier's detail: the player closes it)");
				}
				PC.Pres.ScreenStack.GetCurrentScreen().CloseScreen();
			}
			AvClientTime = Elapsed;
			return;
		}
		// (the host's mission window takes our screens with it when it goes, measured: open the soldier detail again)
		if (Armory == none && AvNumAccepted >= 0 && AvGiveReopened < 2)
		{
			++AvGiveReopened;
			Info("client avenger: our soldier's detail gone with the host's window, opened again");
			AvClientStep = 23;
			AvClientTime = Elapsed;
			break;
		}
		if (AvClientTime > 0 && Armory != none && class'UR_StrategyClientListener'.static.GiveEntry(Armory) != none && AvNumAccepted >= 0)
		{
			if (!Check(!class'UR_StrategyClientListener'.static.GiveEntry(Armory).bDisabled, "client avenger: our soldier's detail has an active player entry"))
			{
				Info("client avenger: the player entry greyed: on top " $ PC.Pres.ScreenStack.GetCurrentClass() $ ", ours "
					$ class'UR_StrategyClientListener'.static.IsOwnSoldier(Armory.GetUnitRef().ObjectID) $ " (unit " $ Armory.GetUnitRef().ObjectID
					$ ", picked " $ AvGiveID $ "), entries greyed " $ CountGreyedEntries(Armory.List) $ "/" $ Armory.List.ItemCount
					$ "; its player id '" $ class'UR_Ownership'.static.GetStoredPlayerId(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Armory.GetUnitRef().ObjectID)))
					$ "', ours '" $ class'UR_Settings'.static.GetPlayerId() $ "', its slot " $ class'UR_Ownership'.static.OwnerSlotOf(Armory.GetUnitRef().ObjectID)
					$ ", client " $ class'UR_HQGame'.static.IsStrategyClient() $ ", history " $ `XCOMHISTORY.GetCurrentHistoryIndex());
				Armory.CloseScreen();
				AvClientStep = AV_CLIENT_DONE;
				break;
			}
			Armory.List.OnItemClicked(Armory.List, Armory.List.GetItemIndex(class'UR_StrategyClientListener'.static.GiveEntry(Armory)));
			if (AvGiveCancelID == -AvGiveID && !bCareerChecked)
			{
				// #95: the CAREER button above the list opens the soldier's career sheet, closed again
				bCareerChecked = true;
				if (Check(UIButton(Armory.GetChildByName('UR_CareerButton', false)) != none, "client avenger: the soldier detail has a CAREER button"))
				{
					UIButton(Armory.GetChildByName('UR_CareerButton', false)).OnClickedDelegate(UIButton(Armory.GetChildByName('UR_CareerButton', false)));
					if (Check(UR_UICareer(PC.Pres.ScreenStack.GetCurrentScreen()) != none, "client avenger: CAREER opens the soldier's career sheet"))
						PC.Pres.ScreenStack.GetCurrentScreen().CloseScreen();
				}
				return;
			}
			if (AvGiveCancelID == -AvGiveID)
			{
				// the first one: Cancel on the give screen; it stays ours, then another one is given
				if (Check(UR_UIGiveSoldier(PC.Pres.ScreenStack.GetCurrentScreen()) != none && UIButton(PC.Pres.ScreenStack.GetCurrentScreen().GetChildByName('UR_GiveCancel', false)) != none,
					"client avenger: the give screen has Cancel"))
					UIButton(PC.Pres.ScreenStack.GetCurrentScreen().GetChildByName('UR_GiveCancel', false)).OnClickedDelegate(UIButton(PC.Pres.ScreenStack.GetCurrentScreen().GetChildByName('UR_GiveCancel', false)));
				Check(UR_UIGiveSoldier(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UR_UIGiveSoldier')) == none, "client avenger: Cancel closes the give screen");
				AvGiveCancelID = AvGiveID;
				Armory.CloseScreen();
				AvClientStep = 23;
				AvClientTime = Elapsed;
				return;
			}
			// to whom (UR_UIGiveSoldier): two players, one button
			if (Check(UR_UIGiveSoldier(PC.Pres.ScreenStack.GetCurrentScreen()) != none && UIButton(PC.Pres.ScreenStack.GetCurrentScreen().GetChildByName('UR_GiveTo0', false)) != none,
				"client avenger: the player entry asks to whom (a button per other player)"))
				UIButton(PC.Pres.ScreenStack.GetCurrentScreen().GetChildByName('UR_GiveTo0', false)).OnClickedDelegate(UIButton(PC.Pres.ScreenStack.GetCurrentScreen().GetChildByName('UR_GiveTo0', false)));
			AvNumAccepted = -1; // clicked
			AvClientTime = Elapsed;
			return;
		}
		if (class'UR_Ownership'.static.OwnerSlotOf(AvGiveID) == GetSpike().LocalSlot)
		{
			if (Elapsed - AvClientTime > 15)
			{
				Fail("client avenger: our soldier was not given to the next player within 15 s (see the log)");
				if (Armory != none)
					Armory.CloseScreen();
				AvClientStep = AV_CLIENT_DONE;
			}
			return;
		}
		Pass("client avenger: our soldier given to the next player with its button, done by the host (now the "
			$ class'UR_Players'.static.SlotName(class'UR_Ownership'.static.OwnerSlotOf(AvGiveID)) $ ")");
		if (AvGiveCancelID > 0)
			Check(class'UR_Ownership'.static.OwnerSlotOf(AvGiveCancelID) == GetSpike().LocalSlot, "client avenger: the soldier whose give was cancelled is still ours");
		if (Armory != none)
			Armory.CloseScreen();
		AvClientStep = 27;
		AvClientTime = Elapsed;
		break;
	case 27:
	case 29:
		// Soldier bonds (UR_SoldierBonds): 27, one of ours and one of the host's (both players confirm, the host's test
		// confirms once ours is in, HostBondTick); 29, two of ours (our confirmation alone).
		if (Elapsed - AvClientTime < 2)
			return;
		CloseDialogs(PC);
		if (!PickBondPair(AvClientStep == 27))
		{
			Info("client avenger: no pair of soldiers able to bond (" $ (AvClientStep == 27 ? "ours and the host's" : "both ours") $ "), not tested");
			AvClientStep = AvClientStep == 27 ? 29 : AV_CLIENT_DONE;
			AvClientTime = Elapsed;
			break;
		}
		AvBondNotices = GetSpike().NumBondNotices;
		HQPres.UISoldierBondConfirm(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(AvBondA)), XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(AvBondB)));
		if (!Check(UR_UISoldierBondConfirmScreen(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISoldierBondConfirmScreen')) != none,
			"client avenger: the bond confirmation is ours (UR_UISoldierBondConfirmScreen)"))
		{
			AvClientStep = AV_CLIENT_DONE;
			break;
		}
		Check(IsFreeTop(PC), "client avenger: the bond confirmation is not greyed here");
		UR_UISoldierBondConfirmScreen(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISoldierBondConfirmScreen')).ConfirmClicked(none);
		AvClientStep = AvClientStep == 27 ? 28 : 30;
		AvClientTime = Elapsed;
		break;
	case 28:
	case 30:
		if (!AreBonded(AvBondA, AvBondB))
		{
			if (Elapsed - AvClientTime > 20)
			{
				Fail("client avenger: the bond " $ AvBondA $ " - " $ AvBondB $ " was not formed within 20 s (see the log)");
				CloseDialogs(PC);
				AvClientStep = AvClientStep == 28 ? 29 : AV_CLIENT_DONE;
				AvClientTime = Elapsed;
			}
			return;
		}
		if (AvClientStep == 28)
			Pass("client avenger: a bond between our soldier and the host's formed once both players confirmed ("
				$ (GetSpike().NumBondNotices - AvBondNotices) $ " notice(s) here, " $ int(Elapsed - AvClientTime) $ " s)");
		else
			Pass("client avenger: a bond between two of our soldiers formed on our confirmation alone (" $ int(Elapsed - AvClientTime) $ " s)");
		if (AvClientStep == 28)
			Check(GetSpike().NumBondNotices - AvBondNotices >= 2, "client avenger: we were told the host's confirmation was awaited, then that the bond formed");
		CloseDialogs(PC);
		AvClientStep = AvClientStep == 28 ? 29 : AV_CLIENT_DONE;
		AvClientTime = Elapsed;
		break;
	}
}

/// Host, on the main menu in a session: the TWEAKS button opens the optional tweaks, every one on; a click switches
/// Pair Programming off (kept, its GTS unlock out of the list, no hacking help), another back on.
function CheckTweaksWindow()
{
	local UIButton Button;
	local UR_UITweaks Window;
	local int Tweak, SquadSize;
	local bool bAllOn;

	// (the tweaks a manual test left: the defaults tested)
	if (class'UR_Settings'.default.DisabledTweaks != "")
	{
		Info("host: the tweaks switched off before ('" $ class'UR_Settings'.default.DisabledTweaks $ "') switched on again");
		class'UR_Settings'.static.SetDisabledTweaks("");
		class'UR_Tweaks'.static.ApplyAcademy();
		class'UR_Tweaks'.static.SendTweaks();
	}
	Button = class'UR_ShellListener'.static.FindBoxButton('UR_TweaksButton');
	if (!Check(Button != none, "host: the box has a TWEAKS button once hosting"))
		return;
	Button.OnClickedDelegate(Button);
	Window = UR_UITweaks(`PRESBASE.ScreenStack.GetFirstInstanceOf(class'UR_UITweaks'));
	if (!Check(Window != none, "host: TWEAKS opens the tweaks window"))
		return;
	bAllOn = true;
	for (Tweak = 0; Tweak < class'UR_Tweaks'.const.NUM_TWEAKS; ++Tweak)
		bAllOn = bAllOn && class'UR_Tweaks'.static.IsOn(Tweak) && Window.GetChildByName(name("UR_Tweak" $ Tweak), false) != none;
	Check(bAllOn && HasAcademyUnlock() && HasAcademyUnlock(class'UR_Pincer'.const.PINCER_UNLOCK), "host: a line per tweak, every one on, Pair Programming and Pincer in the GTS");
	Button = UIButton(Window.GetChildByName(name("UR_Tweak" $ class'UR_Tweaks'.const.TWEAK_PAIR_PROGRAMMING), false));
	Button.OnClickedDelegate(Button);
	Check(!class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_PAIR_PROGRAMMING) && class'UR_Settings'.default.DisabledTweaks == "PairProgramming"
		&& !HasAcademyUnlock() && Button.Text == Window.m_strOff,
		"host: Pair Programming switched off: kept ('" $ class'UR_Settings'.default.DisabledTweaks $ "'), out of the GTS, shown '" $ Button.Text $ "'");
	Button.OnClickedDelegate(Button);
	Check(class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_PAIR_PROGRAMMING) && class'UR_Settings'.default.DisabledTweaks == "" && HasAcademyUnlock(),
		"host: Pair Programming switched on again, back in the GTS");
	Button = UIButton(Window.GetChildByName(name("UR_Tweak" $ class'UR_Tweaks'.const.TWEAK_PINCER), false));
	Button.OnClickedDelegate(Button);
	Check(!class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_PINCER) && class'UR_Settings'.default.DisabledTweaks == "Pincer"
		&& !HasAcademyUnlock(class'UR_Pincer'.const.PINCER_UNLOCK) && HasAcademyUnlock(), "host: Pincer switched off: out of the GTS, Pair Programming still in ('" $ class'UR_Settings'.default.DisabledTweaks $ "')");
	Button.OnClickedDelegate(Button);
	Check(class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_PINCER) && HasAcademyUnlock(class'UR_Pincer'.const.PINCER_UNLOCK), "host: Pincer switched on again, back in the GTS");
	Button = UIButton(Window.GetChildByName(name("UR_Tweak" $ class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS), false));
	if (class'UR_BiggerMissions'.static.IsSquadSizeModded())
	{
		Check(class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS) && !Button.IsDisabled && !HasAcademyUnlock(class'UR_BiggerMissions'.const.SQUAD_SIZE_0_UNLOCK),
			"host: another mod's squad size: bigger missions still on, without Squad Size 0 and III");
		Button.OnClickedDelegate(Button);
		Check(!class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS) && class'UR_Settings'.default.DisabledTweaks == "SquadSize", "host: another mod's squad size: bigger missions can be switched off");
		Button.OnClickedDelegate(Button);
		Check(class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS) && class'UR_Settings'.default.DisabledTweaks == "", "host: another mod's squad size: bigger missions switched on again");
	}
	else
	{
		Button.OnClickedDelegate(Button);
		Check(!HasAcademyUnlock(class'UR_BiggerMissions'.const.SQUAD_SIZE_0_UNLOCK) && class'UR_Settings'.default.DisabledTweaks == "SquadSize", "host: bigger missions switched off: Squad Size 0 out of the GTS");
		Button.OnClickedDelegate(Button);
		Check(HasAcademyUnlock(class'UR_BiggerMissions'.const.SQUAD_SIZE_0_UNLOCK) && class'UR_Settings'.default.DisabledTweaks == "", "host: bigger missions switched on again, Squad Size 0 back in the GTS");
		// #28: as a mod that changes the squad size does
		SquadSize = class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission;
		class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission = 10;
		class'UR_Tweaks'.static.ApplyAcademy();
		Window.UpdateButtons();
		Check(class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS) && !Button.IsDisabled && !HasAcademyUnlock(class'UR_BiggerMissions'.const.SQUAD_SIZE_0_UNLOCK)
			&& class'UR_Settings'.default.DisabledTweaks == "", "host: a mod changes the squad size: Squad Size 0 out of the GTS, bigger missions still on");
		class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission = SquadSize;
		class'UR_Tweaks'.static.ApplyAcademy();
		Window.UpdateButtons();
		Check(class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS) && !Button.IsDisabled && HasAcademyUnlock(class'UR_BiggerMissions'.const.SQUAD_SIZE_0_UNLOCK),
			"host: the game's squad size again: Squad Size 0 back");
	}
	Window.CloseScreen();
}

/// A mod's unlock (Pair Programming by default) in the GTS's list (every difficulty's template).
static function bool HasAcademyUnlock(optional name Unlock = class'UR_HackAssist'.const.PAIR_PROGRAMMING)
{
	local array<X2DataTemplate> Templates;
	local X2DataTemplate Template;

	class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindDataTemplateAllDifficulties('OfficerTrainingSchool', Templates);
	foreach Templates(Template)
	{
		if (X2FacilityTemplate(Template) == none || X2FacilityTemplate(Template).SoldierUnlockTemplates.Find(Unlock) == INDEX_NONE)
			return false;
	}
	return Templates.Length > 0;
}

/// Host, on the main menu in a session: the RIGHTS button opens the players' rights, a button per category, everything
/// allowed; a click goes to the next right (kept in the settings, the players told), back to everything at the end.
function CheckRightsWindow()
{
	local UIButton Button;
	local UR_UIIntentRights Window;
	local string Seen;
	local int Idx, Research, Proving, Construction;

	// (the rights a manual test left: the defaults tested)
	if (class'UR_Settings'.default.IntentRights != "")
	{
		Info("host: the rights kept from before ('" $ class'UR_Settings'.default.IntentRights $ "') put back to everything allowed");
		class'UR_Settings'.static.SetIntentRights("");
		class'UR_Intents'.static.SendRights();
	}
	Button = class'UR_ShellListener'.static.FindBoxButton('UR_RightsButton');
	if (!Check(Button != none, "host: the box has a RIGHTS button once hosting"))
		return;
	Button.OnClickedDelegate(Button);
	Window = UR_UIIntentRights(`PRESBASE.ScreenStack.GetFirstInstanceOf(class'UR_UIIntentRights'));
	if (!Check(Window != none && Window.Categories.Length > 0, "host: RIGHTS opens the players' rights window"))
		return;
	for (Idx = 0; Idx < Window.Categories.Length; ++Idx)
	{
		Seen $= (Idx == 0 ? "" : ", ") $ Window.Categories[Idx] $ "=" $ UIButton(Window.GetChildByName(name("UR_Right" $ Idx), false)).Text;
		if (class'UR_Intents'.static.RightOf(Window.Categories[Idx]) != class'UR_Intents'.const.RIGHT_FULL)
			Seen $= " (not allowed by default!)";
	}
	Check(InStr(Seen, "!") == INDEX_NONE, "host: a line per category, everything allowed (" $ Seen $ ")");
	Check(Window.GetChildByName('UR_RightsGroup0', false) != none && Window.GetChildByName('UR_RightsGroup1', false) != none
		&& Window.GetChildByName('UR_RightsGroup2', false) != none, "host: the lines in three groups, each under its title");
	Research = Window.Categories.Find(class'UR_Intents'.const.CAT_RESEARCH);
	Proving = Window.Categories.Find(class'UR_Intents'.const.CAT_PROVING);
	Construction = Window.Categories.Find(class'UR_Intents'.const.CAT_FACILITY_BUILD);
	Check(Window.Categories.Find(class'UR_Intents'.const.CAT_FACILITY_REMOVE) == INDEX_NONE && Construction != INDEX_NONE,
		"host: construction is one line (removing a facility is its last level)");
	if (Construction != INDEX_NONE)
	{
		Button = UIButton(Window.GetChildByName(name("UR_Right" $ Construction), false));
		Button.OnClickedDelegate(Button);
		Check(class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_BUILD) && class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_CANCEL)
			&& !class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_REMOVE),
			"host: construction: one click, build, clear and cancel, not remove (" $ Button.Text $ ")");
		Button.OnClickedDelegate(Button);
		Check(!class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_BUILD) && !class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_CANCEL),
			"host: construction: two clicks, not allowed (" $ Button.Text $ ")");
		Button.OnClickedDelegate(Button);
		Check(class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_REMOVE), "host: construction: three clicks, everything again");
	}
	if (Research != INDEX_NONE)
	{
		Button = UIButton(Window.GetChildByName(name("UR_Right" $ Research), false));
		Button.OnClickedDelegate(Button);
		Check(class'UR_Intents'.static.RightOf(class'UR_Intents'.const.CAT_RESEARCH) == class'UR_Intents'.const.RIGHT_START
			&& InStr(class'UR_Settings'.default.IntentRights, "research:1") != INDEX_NONE,
			"host: research: one click, start only (kept: '" $ class'UR_Settings'.default.IntentRights $ "', shown '" $ Button.Text $ "')");
		Button.OnClickedDelegate(Button);
		Check(!class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_RESEARCH), "host: research: two clicks, not allowed (" $ Button.Text $ ")");
		Button.OnClickedDelegate(Button);
		Check(class'UR_Intents'.static.RightOf(class'UR_Intents'.const.CAT_RESEARCH) == class'UR_Intents'.const.RIGHT_FULL, "host: research: three clicks, everything again");
	}
	if (Proving != INDEX_NONE)
	{
		// its levels: start and reorder, then cancel too
		Button = UIButton(Window.GetChildByName(name("UR_Right" $ Proving), false));
		Button.OnClickedDelegate(Button);
		Check(class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_PROVING) && !class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_PROVING_CANCEL),
			"host: proving ground: one click, start and reorder, not cancel (" $ Button.Text $ ")");
		Button.OnClickedDelegate(Button);
		Check(!class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_PROVING), "host: proving ground: two clicks, not allowed (" $ Button.Text $ ")");
		Button.OnClickedDelegate(Button);
		Check(class'UR_Intents'.static.RightOf(class'UR_Intents'.const.CAT_PROVING) == class'UR_Intents'.const.RIGHT_FULL
			&& class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_PROVING_CANCEL), "host: proving ground: three clicks, everything again");
	}
	// spending rights: recruiting is spending supplies, the black market's purchases intel
	class'UR_Intents'.static.SetRight(class'UR_Intents'.const.CAT_SPEND_SUPPLIES, class'UR_Intents'.const.RIGHT_NONE);
	class'UR_Intents'.static.SetRight(class'UR_Intents'.const.CAT_SPEND_INTEL, class'UR_Intents'.const.RIGHT_NONE);
	Check(!class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_RECRUIT) && !class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_MARKET_BUY)
		&& class'UR_Intents'.static.CheckSpending(class'UR_Intents'.const.CAT_RECRUIT, class'UR_Intents'.const.VERB_START, 0, "") == class'UR_Intents'.const.REASON_NO_SPEND_SUPPLIES
		&& class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_BUILD),
		"host: without supplies nor intel, no recruiting nor black market purchase; engineering left to materials");
	class'UR_Intents'.static.SetRight(class'UR_Intents'.const.CAT_SPEND_SUPPLIES, class'UR_Intents'.const.RIGHT_FULL);
	class'UR_Intents'.static.SetRight(class'UR_Intents'.const.CAT_SPEND_INTEL, class'UR_Intents'.const.RIGHT_FULL);
	Check(class'UR_Settings'.default.IntentRights == "", "host: everything allowed again, nothing kept ('" $ class'UR_Settings'.default.IntentRights $ "')");
	Window.CloseScreen();
}

/// Client, intent test: an entry of the research (or proving ground) screen we can afford, not the current research; -1 if none.
static function int AffordableProject(UISimpleCommodityScreen Screen, bool bResearch)
{
	local XComGameState_Tech CurrentTech;
	local int Idx;

	CurrentTech = bResearch ? class'UIUtilities_Strategy'.static.GetXComHQ().GetCurrentResearchTech() : none;
	for (Idx = 0; Idx < Screen.m_arrRefs.Length; ++Idx)
	{
		if (Screen.CanAffordItem(Idx) && (CurrentTech == none || CurrentTech.ObjectID != Screen.m_arrRefs[Idx].ObjectID))
			return Idx;
	}
	return -1;
}

/// Client, bond test: two soldiers without a bond, able to bond now: one of ours and one of the host's (bMixed), or
/// two of ours.
function bool PickBondPair(bool bMixed)
{
	local array<XComGameState_Unit> Units;
	local StateObjectReference BondRef;
	local int Idx, Other, NumOwn, NumOthers, NumEntries, BestCohesion, BondIndex;

	GetCrewUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (!Units[Idx].IsSoldier() || !class'UR_StrategyClientListener'.static.IsOwnSoldier(Units[Idx].ObjectID) || Units[Idx].HasSoldierBond(BondRef))
			continue;
		++NumOwn;
		for (Other = 0; Other < Units.Length; ++Other)
		{
			if (Other == Idx || !Units[Other].IsSoldier() || class'UR_StrategyClientListener'.static.IsOwnSoldier(Units[Other].ObjectID) == bMixed
				|| (bMixed && class'UR_Ownership'.static.OwnerSlotOf(Units[Other].ObjectID) != class'UR_Players'.const.HOST_SLOT))
				continue;
			++NumOthers;
			BondIndex = Units[Idx].AllSoldierBonds.Find('Bondmate', Units[Other].GetReference());
			if (BondIndex != INDEX_NONE)
			{
				++NumEntries;
				BestCohesion = Max(BestCohesion, Units[Idx].AllSoldierBonds[BondIndex].Cohesion);
			}
			if (!class'X2StrategyGameRulesetDataStructures'.static.CanHaveBondAtLevel(Units[Idx], Units[Other], 1))
				continue;
			AvBondA = Units[Idx].ObjectID;
			AvBondB = Units[Other].ObjectID;
			Info("client avenger: bond test between " $ Units[Idx].GetFullName() $ " (ours) and " $ Units[Other].GetFullName()
				$ (bMixed ? " (the host's)" : " (ours)"));
			return true;
		}
	}
	Info("client avenger: bond pairs: " $ NumOwn $ " soldier(s) of ours without a bond, " $ NumOthers $ " candidate pair(s), "
		$ NumEntries $ " with a bond entry, best cohesion " $ BestCohesion $ " (needed: " $ class'X2StrategyGameRulesetDataStructures'.default.CohesionThresholds[1] $ ")");
	return false;
}

static function bool AreBonded(int UnitID1, int UnitID2)
{
	local XComGameState_Unit Unit;
	local StateObjectReference BondRef;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID1));
	return Unit != none && Unit.HasSoldierBond(BondRef) && BondRef.ObjectID == UnitID2;
}

/// The top screen is not greyed by the read-only Avenger.
static function bool IsFreeTop(XComPlayerController PC)
{
	return class'UR_StrategyClientListener'.static.IsFreeScreen(PC.Pres.ScreenStack.GetCurrentScreen());
}

/// Closes the dialog boxes on screen (the bond notices), as with their button.
static function CloseDialogs(XComPlayerController PC)
{
	local UIDialogueBox DialogBox;
	local int Count;

	DialogBox = UIDialogueBox(PC.Pres.ScreenStack.GetScreen(class'UIDialogueBox'));
	while (DialogBox != none && DialogBox.ShowingDialog() && Count++ < 5)
		DialogBox.OnCancel();
}

/// Host, bond test: every pair of crew soldiers without a bond reaches the first bond's cohesion.
function PrepareBondCohesion()
{
	local array<XComGameState_Unit> Units;
	local XComGameState NewGameState;
	local XComGameState_Unit UnitA, UnitB;
	local StateObjectReference BondRef;
	local int Idx, Other, Count;

	GetCrewUnits(Units);
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: soldiers ready to bond");
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (!Units[Idx].IsSoldier() || Units[Idx].HasSoldierBond(BondRef))
			continue;
		for (Other = Idx + 1; Other < Units.Length; ++Other)
		{
			if (!Units[Other].IsSoldier() || Units[Other].HasSoldierBond(BondRef))
				continue;
			UnitA = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Units[Idx].ObjectID));
			UnitB = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Units[Other].ObjectID));
			class'X2StrategyGameRulesetDataStructures'.static.ModifySoldierCohesion(UnitA, UnitB, 1000, true);
			if (class'X2StrategyGameRulesetDataStructures'.static.CanHaveBondAtLevel(UnitA, UnitB, 1))
				++Count;
		}
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	Info("avenger: " $ Count $ " pair(s) of soldiers can bond, for the player's test");
	// The player's soldiers so far go (dismissed, given) before its bond test: three more, from the end of the crew.
	Count = 0;
	for (Idx = Units.Length - 1; Idx >= 0 && Count < 3; --Idx)
	{
		if (!Units[Idx].IsSoldier() || Units[Idx].HasSoldierBond(BondRef) || Units[Idx].AllSoldierBonds.Length == 0
			|| class'UIUtilities_Strategy'.static.GetXComHQ().Squad.Find('ObjectID', Units[Idx].ObjectID) != INDEX_NONE // (the host's: its armory is checked read only)
			|| class'UR_Ownership'.static.OwnerSlotOf(Units[Idx].ObjectID) != class'UR_Players'.const.HOST_SLOT)
			continue;
		class'UR_Ownership'.static.SetPlannedOwner(Units[Idx].ObjectID, 1);
		++Count;
	}
	Info("avenger: " $ Count $ " more soldier(s) for the player, for its bond test");
}

/// Host, bond test: a pair the player confirmed, with one of our soldiers: we confirm it too (our confirmation screen).
function HostBondTick(XComPlayerController PC)
{
	local UR_NetSpike Spike;
	local array<string> Parts;
	local int Idx, UnitID1, UnitID2;

	Spike = GetSpike();
	for (Idx = 0; Idx < Spike.BondConfirms.Length; ++Idx)
	{
		Parts = SplitString(Spike.BondConfirms[Idx], "|");
		UnitID1 = int(Parts[0]);
		UnitID2 = int(Parts[1]);
		if (int(Parts[2]) == class'UR_Players'.const.HOST_SLOT || Spike.BondConfirms.Find(UnitID1 $ "|" $ UnitID2 $ "|0") != INDEX_NONE
			|| (class'UR_Ownership'.static.OwnerSlotOf(UnitID1) != class'UR_Players'.const.HOST_SLOT && class'UR_Ownership'.static.OwnerSlotOf(UnitID2) != class'UR_Players'.const.HOST_SLOT))
			continue;
		CloseDialogs(PC); // (the player's proposal)
		Check(!AreBonded(UnitID1, UnitID2), "avenger: the bond the player confirmed waits for ours (" $ UnitID1 $ " - " $ UnitID2 $ ")");
		XComHQPresentationLayer(PC.Pres).UISoldierBondConfirm(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID1)),
			XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID2)));
		if (UISoldierBondConfirmScreen(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISoldierBondConfirmScreen')) != none)
			UISoldierBondConfirmScreen(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISoldierBondConfirmScreen')).ConfirmClicked(none);
		Check(AreBonded(UnitID1, UnitID2), "avenger: the bond formed at our confirmation, the player's second");
		CloseDialogs(PC); // (bond formed)
		return;
	}
}

/// Client, dismissal test: one of our soldiers out of the squad (not the first of the crew, renamed earlier), and one
/// of the host's out of the squad.
function PickDismissSoldiers()
{
	local array<XComGameState_Unit> Units;
	local XComGameState_HeadquartersXCom XComHQ;
	local int Idx;

	AvDismissID = 0;
	AvHostSoldierID = 0;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	GetCrewUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (!Units[Idx].IsSoldier() || XComHQ.Squad.Find('ObjectID', Units[Idx].ObjectID) != INDEX_NONE || Units[Idx].ObjectID == CrewSoldier(0).ObjectID)
			continue;
		if (AvDismissID == 0 && class'UR_StrategyClientListener'.static.IsOwnSoldier(Units[Idx].ObjectID))
			AvDismissID = Units[Idx].ObjectID;
		else if (AvHostSoldierID == 0 && class'UR_Ownership'.static.OwnerSlotOf(Units[Idx].ObjectID) == class'UR_Players'.const.HOST_SLOT)
			AvHostSoldierID = Units[Idx].ObjectID;
	}
}

static function StateObjectReference MakeRef(int ObjectID)
{
	local StateObjectReference Ref;

	Ref.ObjectID = ObjectID;
	return Ref;
}

/// #28, client, the geoscape just opened: a mod's own panel and its plain button among the map's (as a mod's listener adds
/// them when the screen opens).
function AddModMapControls(UIStrategyMap Map)
{
	local UR_TestModPanel Panel;

	Panel = Map.Spawn(class'UR_TestModPanel', Map.StrategyMapHUD);
	Panel.InitPanel('TestModPanel');
	Map.Spawn(class'UIButton', Map.StrategyMapHUD).InitButton('TestModButton', "MOD").SetPosition(300, 300);
}

/// Then: they no longer take the clicks, the game's own information buttons still do.
function CheckModMapControls(UIStrategyMap Map)
{
	local UIPanel Panel, Button;

	Panel = Map.StrategyMapHUD.GetChildByName('TestModPanel', false);
	Button = Map.StrategyMapHUD.GetChildByName('TestModButton', false);
	if (!Check(Panel != none && Button != none, "client avenger: a mod's controls on the geoscape"))
		return;
	Check(Panel.bHitTestDisabled && Button.bHitTestDisabled, "client avenger: a mod's panel and button on the geoscape do not answer here ("
		$ Panel.bHitTestDisabled $ ", " $ Button.bHitTestDisabled $ ")");
	Check((Map.StrategyMapHUD.m_kChosenInfoButton == none || !Map.StrategyMapHUD.m_kChosenInfoButton.bHitTestDisabled)
		&& (Map.StrategyMapHUD.m_kResistanceInfoButton == none || !Map.StrategyMapHUD.m_kResistanceInfoButton.bHitTestDisabled)
		&& (Map.DarkEventsButton == none || !Map.DarkEventsButton.bHitTestDisabled), "client avenger: the geoscape's own information buttons still answer");
	Panel.Remove();
	Button.Remove();
}

/// The visible scan buttons of the panel's tree (UIScanButton).
static function int CountVisibleScanButtons(UIPanel Panel, int Depth)
{
	local UIPanel Child;
	local int Count;

	if (Depth > 20)
		return 0;
	foreach Panel.ChildPanels(Child)
	{
		if (Child == none || Child.ParentPanel != Panel)
			continue;
		if (UIScanButton(Child) != none)
			Count += Child.bIsVisible ? 1 : 0;
		else
			Count += CountVisibleScanButtons(Child, Depth + 1);
	}
	return Count;
}

/// Every soldier entry of the list of this one has its player's colour (UR_OwnerTint), the class left to the game's rules.
function CheckOwnerTints(UIPanel FirstItem)
{
	local UIList List;
	local UR_OwnerTint Tint;
	local UIPersonnel_SoldierListItem Item;
	local int Idx, NumItems, NumTinted;

	if (!Check(UIPersonnel_SoldierListItem(FirstItem) != none && Left(PathName(FirstItem.Class), 17) != "UnitedResistance.",
		"client avenger: the soldier lists keep the game's entry, or a mod's (" $ (FirstItem != none ? PathName(FirstItem.Class) : "no entry") $ ")"))
		return;
	List = UIPersonnel(FirstItem.Screen).m_kList;
	for (Idx = 0; Idx < List.ItemCount; ++Idx)
	{
		Item = UIPersonnel_SoldierListItem(List.GetItem(Idx));
		if (Item == none)
			continue;
		++NumItems;
		Tint = class'UR_OwnerTint'.static.FindTint(Item);
		if (Tint != none && Tint.OwnerText != ""
			&& Tint.OwnerText == class'UR_Players'.static.SlotHtmlColor(class'UR_Ownership'.static.OwnerSlotOf(Item.UnitRef.ObjectID)))
			++NumTinted;
	}
	Check(NumItems > 0 && NumTinted == NumItems, "client avenger: each entry has its player's colour (" $ NumTinted $ "/" $ NumItems $ ")");
}

/// The first entry of the open barracks list, none if not open.
function UIPanel BarracksFirstItem(XComPlayerController PC)
{
	local UIPersonnel Barracks;

	Barracks = UIPersonnel(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIPersonnel'));
	if (Barracks == none || Barracks.m_kList == none || Barracks.m_kList.ItemCount == 0)
		return none;
	return Barracks.m_kList.GetItem(0);
}

/// Host, level 3 step 4: a crew soldier (not the first two: renamed by the player, kept by the host) with an ability to
/// choose goes to player 2; one with a class and room for a rank is ranked up first if none has one.
function GivePromotableSoldier()
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit, Candidate;
	local int Idx;

	for (Idx = 2; CrewSoldier(Idx) != none; ++Idx)
	{
		Unit = CrewSoldier(Idx);
		if (Unit.HasAvailablePerksToAssign())
		{
			Candidate = Unit;
			break;
		}
		if (Candidate == none && Unit.GetRank() >= 1 && Unit.GetSoldierClassTemplate() != none
			&& Unit.GetRank() < Unit.GetSoldierClassTemplate().GetMaxConfiguredRank())
			Candidate = Unit;
	}
	if (Candidate == none)
	{
		Info("avenger: no soldier to promote for the player, promotion not tested");
		return;
	}
	if (!Candidate.HasAvailablePerksToAssign())
	{
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: rank up a soldier");
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Candidate.ObjectID));
		Unit.RankUpSoldier(NewGameState, Unit.GetSoldierClassTemplate().DataName);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
		Info("avenger: " $ Unit.GetFullName() $ " ranked up (rank " $ Unit.GetRank() $ ") for the player's promotion");
	}
	class'UR_Ownership'.static.SetPlannedOwner(Candidate.ObjectID, 1);
}

/// Client: our first soldier with an ability to choose, none if none.
static function XComGameState_Unit OwnPromotableSoldier()
{
	local XComGameState_Unit Unit;
	local int Idx;

	for (Idx = 0; CrewSoldier(Idx) != none; ++Idx)
	{
		Unit = CrewSoldier(Idx);
		if (Unit.HasAvailablePerksToAssign() && class'UR_Ownership'.static.GetStoredPlayerId(Unit) == class'UR_Settings'.static.GetPlayerId())
			return Unit;
	}
	return none;
}

/// Level 3, step 4: buys the first ability our soldier may choose, like UIArmory_Promotion.ConfirmAbilitySelection.
/// False if it has none to choose.
static function bool SubmitPromotion(XComGameState_Unit Unit)
{
	local XComGameState NewGameState;
	local XComGameState_Unit UpdatedUnit;
	local int Rank, Branch;

	if (Unit == none || !Unit.HasAvailablePerksToAssign())
		return false;
	for (Rank = 0; Rank < Unit.GetRank(); ++Rank)
	{
		// BuySoldierProgressionAbility says yes, changing nothing, to an ability already bought: skip the ranks chosen.
		if (Unit.m_SoldierProgressionAbilties.Find('iRank', Rank) != INDEX_NONE)
			continue;
		for (Branch = 0; Branch < 4; ++Branch)
		{
			NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: soldier promotion");
			UpdatedUnit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
			if (UpdatedUnit.BuySoldierProgressionAbility(NewGameState, Rank, Branch))
			{
				`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
				return true;
			}
			`XCOMHISTORY.CleanupPendingGameState(NewGameState);
		}
	}
	return false;
}

/// A pop-up the test may close (an alert, an overlay, a dialog).
/// A screen of the host over this one (its alert, its mission window: their tests close them): true while it covers
/// it, up to 20 s since Since.
function bool PopupOver(XComPlayerController PC, UIScreen Screen, float Since)
{
	if (PC.Pres.ScreenStack.GetCurrentScreen() == Screen)
		return false;
	return Elapsed - Since < 20;
}

static function bool IsPopup(UIScreen Screen)
{
	return Screen != none && (class'UR_StrategyClientListener'.static.IsOverlayScreen(Screen) || UIDialogueBox(Screen) != none);
}

/// The screen (by class name) is open, nothing in it is active; then closed (except the geoscape: the host goes on).
function CheckScreenInactive(XComPlayerController PC, string ClassName)
{
	local UIScreen Screen;
	local string Found;
	local int Idx, Count;

	for (Idx = PC.Pres.ScreenStack.Screens.Length - 1; Idx >= 0; --Idx)
	{
		if (string(PC.Pres.ScreenStack.Screens[Idx].Class.Name) == ClassName || string(PC.Pres.ScreenStack.Screens[Idx].Class.Name) == ("UR_" $ ClassName))
			Screen = PC.Pres.ScreenStack.Screens[Idx];
	}
	if (Screen == none)
	{
		Info("client avenger: " $ ClassName $ " did not open (top screen " $ PC.Pres.ScreenStack.GetCurrentScreen().Class.Name $ "), not checked");
		return;
	}
	// A pop-up over it (measured: the policies' new card alert): the listener skips hidden screens (#74) and does them as
	// they get the focus back; the pop-ups closed, the screen checked as the player would see it.
	for (Idx = 0; Idx < 5 && UIStrategyMap(Screen) == none && PC.Pres.ScreenStack.GetCurrentScreen() != Screen && !Screen.bIsVisible
		&& IsPopup(PC.Pres.ScreenStack.GetCurrentScreen()); ++Idx)
	{
		Info("client avenger: " $ PC.Pres.ScreenStack.GetCurrentScreen().Class.Name $ " over " $ ClassName $ ", closed first");
		PC.Pres.ScreenStack.GetCurrentScreen().CloseScreen();
	}
	// 3.0: a screen of an action the host allows stays active (its confirmation an intent, tested above).
	if (class'UR_StrategyClientListener'.static.IsIntentScreen(Screen))
	{
		Check(class'UR_StrategyClientListener'.static.CountActiveControls(Screen, Found) > 0, "client avenger: " $ ClassName $ " stays active (the host allows it)");
		Screen.CloseScreen();
		return;
	}
	// The geoscape's map and its info buttons stay usable; its scan buttons (fly the Avenger, scan) shown but deaf.
	Count = class'UR_StrategyClientListener'.static.CountActiveControls(Screen, Found,, UIStrategyMap(Screen) != none);
	Check(Count == 0, "client avenger: nothing active on " $ ClassName $ (UIStrategyMap(Screen) != none ? " (scan buttons)" : "")
		$ " (" $ Count $ (Found != "" ? ": " $ Found : "") $ ")");
	if (UIStrategyMap(Screen) != none)
		Info("client avenger: scan buttons shown on the geoscape (their meter): " $ CountVisibleScanButtons(Screen, 0));
	if (UIStrategyMap(Screen) == none)
	{
		Screen.CloseScreen();
		return;
	}
	// The geoscape may open a mission by itself (measured: the final mission of a finished campaign): launch greyed,
	// its cancel button active (the window must close).
	for (Idx = PC.Pres.ScreenStack.Screens.Length - 1; Idx >= 0; --Idx)
	{
		if (UIMission(PC.Pres.ScreenStack.Screens[Idx]) != none)
		{
			Found = "";
			Count = class'UR_StrategyClientListener'.static.CountActiveControls(PC.Pres.ScreenStack.Screens[Idx], Found);
			Check(Count == 0 && CountCloseButtons(PC.Pres.ScreenStack.Screens[Idx]) > 0, "client avenger: the mission window "
				$ PC.Pres.ScreenStack.Screens[Idx].Class.Name $ ": launch greyed, cancel active (" $ Count $ " active, "
				$ CountCloseButtons(PC.Pres.ScreenStack.Screens[Idx]) $ " close button(s))");
			break;
		}
	}
}

/// Active "close" buttons (cancel, back, ignore) of the panel's tree.
static function int CountCloseButtons(UIPanel Panel, optional int Depth)
{
	local UIPanel Child;
	local int Count;

	if (Depth > 40)
		return 0;
	foreach Panel.ChildPanels(Child)
	{
		if (Child == none || Child.ParentPanel != Panel || !Child.bIsInited)
			continue;
		if (UIButton(Child) != none && !UIButton(Child).IsDisabled && Child.bIsVisible && class'UR_StrategyClientListener'.static.IsCloseButton(UIButton(Child)))
			++Count;
		else
			Count += CountCloseButtons(Child, Depth + 1);
	}
	return Count;
}

/// -FromAvenger, host: what the players' intents need and the test save lacks (3.0): resources, an item to research,
/// a free room and one to clear (facilities removed, the second given rubble), an upgrade to build again, the Avenger at
/// the open black market.
function HostSetupIntentTargets()
{
	HostRecruitsAtSetup = class'UIUtilities_Strategy'.static.GetResistanceHQ().Recruits.Length;
	ClearConcMarkers();
	Info("avenger: set up for the players' intents: " $ PrepareIntentTargets(NumClients >= 2 ? 4 : 0));
	Check(IsFacilityListed('RecoveryCenter'), "avenger: the training center is in the facilities to build (or built)");
}

/// The facility in the build list (UIChooseFacility's: GetBuildableFacilityTemplates), or built / being built already.
static function bool IsFacilityListed(name FacilityName)
{
	local array<X2FacilityTemplate> Buildable;
	local int Idx;

	if (class'UIUtilities_Strategy'.static.GetXComHQ().HasFacilityByName(FacilityName))
		return true;
	Buildable = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().GetBuildableFacilityTemplates();
	for (Idx = 0; Idx < Buildable.Length; ++Idx)
	{
		if (Buildable[Idx].DataName == FacilityName)
			return true;
	}
	return class'UIUtilities_Strategy'.static.GetXComHQ().IsBuildingFacility(X2FacilityTemplate(
		class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(FacilityName)));
}

/// A banner showing whose text has that sentence (its %PLAYER left out); with a price if asked.
static function bool IsNoticeShown(string Sentence, bool bWithPrice)
{
	local UIEventNotices Notices;
	local string Fragment;
	local int Idx;

	Notices = class'UR_Intents'.static.EventNotices();
	if (Notices == none || !Notices.bIsVisible || (bWithPrice && Notices.Movie.HighestDepthScreens.Find(Notices) == INDEX_NONE))
		return false; // (a purchase: on the black market's screen, the banners above it)
	Fragment = Repl(Sentence, "%PLAYER", "");
	Fragment = Mid(Fragment, InStr(Fragment, " ") + 1); // (the sentence's words after the player)
	for (Idx = 0; Idx < Notices.Notices.Length; ++Idx)
	{
		if (InStr(Notices.Notices[Idx].DisplayString $ Notices.Notices[Idx].Label, Fragment) != INDEX_NONE
			&& (!bWithPrice || InStr(Notices.Notices[Idx].Label, "<font size='" $ class'UR_Intents'.const.NOTICE_REPLACED_SIZE) != INDEX_NONE))
			return true;
	}
	return false;
}

/// An engineer for the room to clear: a free one, else one in another slot that can be emptied (moved); none if none.
static function XComGameState_Unit RoomEngineer(int RoomID)
{
	local XComGameState_Unit Unit, Busy;
	local StateObjectReference Ref;
	local XComGameState_StaffSlot Slot;

	foreach class'UIUtilities_Strategy'.static.GetXComHQ().Crew(Ref)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit == none || !Unit.IsEngineer() || !Unit.IsAlive())
			continue;
		if (Unit.StaffingSlot.ObjectID == 0)
			return Unit;
		Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(Unit.StaffingSlot.ObjectID));
		if (Busy == none && Slot != none && Slot.CanBeEmptied() && Slot.Room.ObjectID != RoomID)
			Busy = Unit;
	}
	return Busy;
}

static function int CountTestNotices(XComPresentationLayerBase Pres)
{
	local int Idx, Count;

	for (Idx = 0; Idx < Pres.m_kEventNotices.Notices.Length; ++Idx)
	{
		if (InStr(Pres.m_kEventNotices.Notices[Idx].DisplayString, NOTICE_TEST) != INDEX_NONE)
			++Count;
	}
	return Count;
}

/// Host on its Avenger, URTestSetup only (an early campaign tested by hand): engineers and scientists for the staff, the
/// researches the proving ground and the guerrilla school need, the power for them and the training center (their
/// construction then possible: the training center needs no research, but 3 power an early Avenger lacks); a room to
/// build in, cleared at once, if the Avenger has none. Ends with the facilities the build list shows.
static function string PrepareEarlyCampaign()
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local XComGameState_Tech Tech;
	local X2FacilityTemplate Template;
	local array<name> Facilities, Needed;
	local name FacilityName, TechName;
	local int Idx, Power;
	local string Done, FreeRoom;
	local XComGameState_HeadquartersRoom Room;
	local StateObjectReference Ref;
	local array<X2FacilityTemplate> Buildable;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR URTestSetup: early campaign");
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	// 1) two engineers, two scientists
	for (Idx = 0; Idx < 4; ++Idx)
	{
		Unit = class'X2StrategyElement_DefaultRewards'.static.CreatePersonnelUnit(NewGameState, Idx < 2 ? 'Engineer' : 'Scientist', '');
		XComHQ.AddToCrew(NewGameState, Unit);
	}
	// 2) the researches these facilities need, done
	Facilities.AddItem('ProvingGround');
	Facilities.AddItem('OfficerTrainingSchool');
	Facilities.AddItem('RecoveryCenter');
	foreach Facilities(FacilityName)
	{
		Template = X2FacilityTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(FacilityName));
		if (Template == none)
			continue;
		if (Template.iPower < 0)
			Power += -Template.iPower; // 3) the power to build all three
		foreach Template.Requirements.RequiredTechs(TechName)
		{
			if (!XComHQ.IsTechResearched(TechName) && Needed.Find(TechName) == INDEX_NONE)
				Needed.AddItem(TechName);
		}
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Tech', Tech)
	{
		if (Needed.Find(Tech.GetMyTemplateName()) == INDEX_NONE)
			continue;
		Tech = XComGameState_Tech(NewGameState.ModifyStateObject(class'XComGameState_Tech', Tech.ObjectID));
		Tech.TimesResearched = 1;
		XComHQ.TechsResearched.AddItem(Tech.GetReference());
		Done $= (Done == "" ? "" : ", ") $ Tech.GetMyTemplateName();
	}
	Power = XComHQ.GetPowerConsumed() + Power - XComHQ.GetPowerProduced();
	if (Power > 0)
		XComHQ.BonusPowerProduced += Power;
	// 4) a room to build in: an early Avenger's are rubble until cleared
	foreach XComHQ.Rooms(Ref)
	{
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Room != none && !Room.ConstructionBlocked && !Room.UnderConstruction && !Room.ClearingRoom
			&& Room.GetFacility() == none)
			FreeRoom = "free room " $ Room.ObjectID;
	}
	foreach XComHQ.Rooms(Ref)
	{
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (FreeRoom == "" && Room != none && Room.ConstructionBlocked && !Room.ClearingRoom && !Room.UnderConstruction && Room.GetFacility() == none)
		{
			Room = XComGameState_HeadquartersRoom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersRoom', Room.ObjectID));
			Room.ConstructionBlocked = false;
			Room.bSpecialRoomFeatureCleared = true;
			FreeRoom = "room " $ Room.ObjectID $ " cleared";
		}
	}
	XComHQ.HandlePowerOrStaffingChange(NewGameState);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	Buildable = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().GetBuildableFacilityTemplates();
	Done = "2 engineers and 2 scientists hired, researches done for the proving ground and the guerrilla school: "
		$ (Done != "" ? Done : "none needed") $ ", power +" $ Max(Power, 0) $ " for them and the training center, "
		$ (FreeRoom != "" ? FreeRoom : "no room to build in") $ "; to build:";
	for (Idx = 0; Idx < Buildable.Length; ++Idx)
		Done @= string(Buildable[Idx].DataName);
	return Done;
}

/// Host on its Avenger: what the players' intents need on a late campaign (the autotest's save, URTestSetup): resources,
/// two facilities removed (a free room, a room to clear), a facility's upgrade and a Shadow Chamber project to do
/// again, NumResearches researches to do again, the black market open (bAtMarket: the Avenger put there, the autotest; else only opened). Returns what was done.
static function string PrepareIntentTargets(int NumResearches, optional bool bAtMarket = true)
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BlackMarket Market;
	local XComGameState_FacilityXCom Facility;
	local XComGameState_HeadquartersRoom Room;
	local XComGameState_Item Item;
	local X2ItemTemplate ItemTemplate;
	local XComGameState_FacilityUpgrade Upgrade;
	local StateObjectReference Ref;
	local array<int> Removable;
	local string Detail, UpgradeName, ShadowName;
	local XComGameState_Tech Tech;
	local int UpgradeFacilityID;
	local int Idx, FreeRoomID, NumUndone;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	// 1) two facilities removed (the game's way, staff out first), not those that give power
	foreach XComHQ.Facilities(Ref)
	{
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		// (not those the other tests use)
		if (Facility != none && Facility.CanRemove() && Facility.GetPowerOutput() <= 0 && Removable.Length < 2
			&& Facility.GetMyTemplateName() != 'ProvingGround' && Facility.GetMyTemplateName() != 'ShadowChamber'
			&& Facility.GetMyTemplateName() != 'OfficerTrainingSchool')
			Removable.AddItem(Facility.ObjectID);
	}
	for (Idx = 0; Idx < Removable.Length; ++Idx)
	{
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Removable[Idx]));
		Room = Facility.GetRoom();
		if (class'UR_Intents'.static.RemoveFacility(Removable[Idx], Detail) == "" && Idx == 1)
			FreeRoomID = Room.ObjectID;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR autotest: intent targets");
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	// 2) resources
	XComHQ.AddResource(NewGameState, 'Supplies', 3000);
	XComHQ.AddResource(NewGameState, 'Intel', 500);
	XComHQ.AddResource(NewGameState, 'AlienAlloy', 200);
	XComHQ.AddResource(NewGameState, 'EleriumDust', 200);
	XComHQ.AddResource(NewGameState, 'EleriumCore', 5);
	// 3) an ADVENT datapad: its research available
	ItemTemplate = class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate('AdventDatapad');
	if (ItemTemplate != none)
	{
		Item = ItemTemplate.CreateInstanceFromTemplate(NewGameState);
		XComHQ.PutItemInInventory(NewGameState, Item);
	}
	// 3b) a Shadow Chamber project done, not done any more: available again (one that needs no item: a corpse...)
	for (Idx = XComHQ.TechsResearched.Length - 1; Idx >= 0; --Idx)
	{
		Tech = XComGameState_Tech(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.TechsResearched[Idx].ObjectID));
		if (Tech != none && Tech.GetMyTemplate().bShadowProject && !Tech.GetMyTemplate().bRepeatable
			&& Tech.GetMyTemplate().Requirements.RequiredItems.Length == 0 && Tech.GetMyTemplate().Cost.ArtifactCosts.Length == 0
			&& XComHQ.MeetsEnoughRequirementsToBeVisible(Tech.GetMyTemplate().Requirements))
		{
			Tech = XComGameState_Tech(NewGameState.ModifyStateObject(class'XComGameState_Tech', Tech.ObjectID));
			Tech.TimesResearched = 0;
			XComHQ.TechsResearched.Remove(Idx, 1);
			ShadowName = string(Tech.GetMyTemplateName());
			break;
		}
	}
	// 3c) researches done, not done any more (the concurrency rounds pick from them)
	for (Idx = XComHQ.TechsResearched.Length - 1; Idx >= 0 && NumUndone < NumResearches; --Idx)
	{
		Tech = XComGameState_Tech(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.TechsResearched[Idx].ObjectID));
		if (Tech != none && !Tech.GetMyTemplate().bShadowProject && !Tech.GetMyTemplate().bProvingGround && !Tech.GetMyTemplate().bRepeatable
			&& !Tech.GetMyTemplate().bBreakthrough && Tech.GetMyTemplate().Requirements.RequiredItems.Length == 0
			&& Tech.GetMyTemplate().Cost.ArtifactCosts.Length == 0 && XComHQ.MeetsEnoughRequirementsToBeVisible(Tech.GetMyTemplate().Requirements))
		{
			Tech = XComGameState_Tech(NewGameState.ModifyStateObject(class'XComGameState_Tech', Tech.ObjectID));
			Tech.TimesResearched = 0;
			XComHQ.TechsResearched.Remove(Idx, 1);
			++NumUndone;
		}
	}
	// 4) the second free room: rubble to clear
	if (FreeRoomID != 0)
	{
		Room = XComGameState_HeadquartersRoom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersRoom', FreeRoomID));
		Room.SpecialFeature = 'SpecialRoomFeature_AlienDebris';
		Room.ConstructionBlocked = true;
		Room.bSpecialRoomFeatureCleared = false;
	}
	// 5) a facility's last upgrade taken back: buildable again
	foreach XComHQ.Facilities(Ref)
	{
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Facility == none || Facility.Upgrades.Length == 0 || Facility.CanUpgrade())
			continue;
		Upgrade = XComGameState_FacilityUpgrade(`XCOMHISTORY.GetGameStateForObjectID(Facility.Upgrades[Facility.Upgrades.Length - 1].ObjectID));
		if (Upgrade != none && !Upgrade.GetMyTemplate().bHidden && XComHQ.MeetsEnoughRequirementsToBeVisible(Upgrade.GetMyTemplate().Requirements))
		{
			Facility = XComGameState_FacilityXCom(NewGameState.ModifyStateObject(class'XComGameState_FacilityXCom', Facility.ObjectID));
			Facility.Upgrades.Remove(Facility.Upgrades.Length - 1, 1);
			UpgradeName = string(Upgrade.GetMyTemplateName());
			UpgradeFacilityID = Facility.ObjectID;
			break;
		}
	}
	// 6) the Avenger at the open black market
	Market = class'UIUtilities_Strategy'.static.GetBlackMarket();
	if (Market != none)
	{
		Market = XComGameState_BlackMarket(NewGameState.ModifyStateObject(class'XComGameState_BlackMarket', Market.ObjectID));
		Market.OpenBlackMarket(NewGameState);
		Market.bNeedsOpenPopup = false;
		if (Market.ForSaleItems.Length == 0)
			Market.ResetBlackMarketGoods(NewGameState);
		if (bAtMarket)
			XComHQ.CurrentLocation = Market.GetReference(); // (the globe's Avenger does not move: the autotest only)
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	return Removable.Length $ " facility(ies) removed, room to clear " $ FreeRoomID
		$ ", Shadow Chamber project again " $ (ShadowName != "" ? ShadowName : "none")
		$ ", upgrade taken back " $ (UpgradeName != "" ? UpgradeName : "none") $ " (buildable: "
		$ (UpgradeFacilityID != 0 && XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(UpgradeFacilityID)).CanUpgrade()) $ ")"
		$ ", black market open here " $ (class'UR_Intents'.static.OpenMarketHere() != none) $ ", research(es) available "
		$ class'UIUtilities_Strategy'.static.GetXComHQ().GetAvailableTechsForResearch().Length $ " (" $ NumUndone $ " done again)";
}

//---------------------------------------------------------------------------------------
// -FromAvenger with 2 clients: concurrency. The host starts each round in its rights (CONC_GO, every client gets it in
// the same message): both players send their conflicting intents at once, the host runs them as they come. The host
// checks its rules, then gives its result (CONC_OK): each player's history must give the same.
//   1) two different researches at once: one current, the last one run;
//   2) the host starts a research, a player another one at the same moment: the player's (the last) wins;
//   3) the same free engineer put in two different slots: in one slot only, the same everywhere;
//   4) the same black market item bought by both: one purchase, the other refused, the intel spent once;
//   5) both build in the same free room: one construction, the other refused, the supplies spent once.
//---------------------------------------------------------------------------------------

/// The value of a marker in the host's rights; -1 if absent.
function int ConcMarker(string Marker)
{
	local array<string> Entries;
	local string Entry;

	ParseStringIntoArray(class'UR_NetSpike'.static.GetRole() == "host" ? class'UR_Settings'.default.IntentRights : GetSpike().HostIntentRights,
		Entries, ",", true);
	foreach Entries(Entry)
	{
		if (Left(Entry, Len(Marker) + 1) == (Marker $ ":"))
			return int(Mid(Entry, Len(Marker) + 1));
	}
	return -1;
}

/// Host: a marker set (Value >= 0) or removed, sent to every player with the rights.
function SetConcMarker(string Marker, int Value)
{
	local array<string> Entries;
	local string Entry, Text;

	ParseStringIntoArray(class'UR_Settings'.default.IntentRights, Entries, ",", true);
	foreach Entries(Entry)
	{
		if (Left(Entry, Len(Marker) + 1) != (Marker $ ":"))
			Text $= (Text == "" ? "" : ",") $ Entry;
	}
	if (Value >= 0)
		Text $= (Text == "" ? "" : ",") $ Marker $ ":" $ Value;
	class'UR_Settings'.static.SetIntentRights(Text);
	class'UR_Intents'.static.SendRights();
}

/// Host: every marker removed (also those of an interrupted run).
function ClearConcMarkers()
{
	local array<string> Entries;
	local string Entry, Text;

	ParseStringIntoArray(class'UR_Settings'.default.IntentRights, Entries, ",", true);
	foreach Entries(Entry)
	{
		if (Left(Entry, Len(CONC_GO)) != CONC_GO)
			Text $= (Text == "" ? "" : ",") $ Entry;
	}
	if (Text == class'UR_Settings'.default.IntentRights)
		return;
	class'UR_Settings'.static.SetIntentRights(Text);
	if (class'UR_NetSpike'.static.GetRole() == "host")
		class'UR_Intents'.static.SendRights();
}

/// Host: more time on the Avenger for the players' tests, delayed by the rounds.
function int ConcExtraTime()
{
	return 45 + (NumClients >= 2 ? 200 : 0); // (45: the orders' window, #18)
}

/// Researches a round may start (not the current one, affordable), by object ID: the same list on every side.
function array<int> ConcResearches()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local array<StateObjectReference> Available;
	local StateObjectReference Ref;
	local XComGameState_Tech Tech;
	local array<int> IDs;
	local int Idx, CurrentID;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Available = XComHQ.GetAvailableTechsForResearch();
	CurrentID = XComHQ.GetCurrentResearchTech() != none ? XComHQ.GetCurrentResearchTech().ObjectID : 0;
	foreach Available(Ref)
	{
		Tech = XComGameState_Tech(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Tech == none || Tech.ObjectID == CurrentID || Tech.GetMyTemplate().bShadowProject || Tech.GetMyTemplate().bProvingGround
			|| !XComHQ.MeetsRequirmentsAndCanAffordCost(Tech.GetMyTemplate().Requirements, Tech.GetMyTemplate().Cost, XComHQ.ResearchCostScalars))
			continue;
		for (Idx = 0; Idx < IDs.Length && IDs[Idx] < Tech.ObjectID; ++Idx);
		IDs.InsertItem(Idx, Tech.ObjectID);
	}
	return IDs;
}

/// The engineer of round 3: the first free one (by object ID) the game's lists offer in two empty slots.
function int ConcFreeEngineer()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local StateObjectReference Ref;
	local XComGameState_Unit Unit;
	local int BestID;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach XComHQ.Crew(Ref)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit != none && Unit.IsEngineer() && Unit.IsAlive() && Unit.StaffingSlot.ObjectID == 0 && (BestID == 0 || Unit.ObjectID < BestID)
			&& ConcEngineerSlots(Unit.ObjectID, false).Length >= 2)
			BestID = Unit.ObjectID;
	}
	return BestID;
}

/// The staff slots the engineer may go in: empty ones its list offers it in (or filled with an engineer, Filled),
/// without ghosts, by object ID.
function array<int> ConcEngineerSlots(int EngID, bool bFilled)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_FacilityXCom Facility;
	local XComGameState_StaffSlot Slot;
	local StateObjectReference Ref;
	local array<StaffUnitInfo> Units;
	local StaffUnitInfo Candidate;
	local array<int> IDs;
	local int Idx, Pos;
	local bool bOffered;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach XComHQ.Facilities(Ref)
	{
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		for (Idx = 0; Facility != none && Idx < Facility.StaffSlots.Length; ++Idx)
		{
			Slot = Facility.GetStaffSlot(Idx);
			if (Slot == none || Slot.IsSoldierSlot() || Slot.IsLocked() || Slot.MaxAdjacentGhostStaff > 0 || Slot.IsSlotFilledWithGhost())
				continue;
			if (bFilled)
			{
				if (!Slot.IsSlotFilled() || Slot.GetAssignedStaff() == none || !Slot.GetAssignedStaff().IsEngineer() || !Slot.CanBeEmptied())
					continue;
			}
			else
			{
				if (Slot.IsSlotFilled())
					continue;
				// (as the slot's list: UIPersonnel_DropDown)
				Units = Slot.GetValidUnitsForSlot();
				bOffered = false;
				foreach Units(Candidate)
				{
					if (!Candidate.bGhostUnit && Candidate.UnitRef.ObjectID == EngID)
						bOffered = true;
				}
				if (!bOffered)
					continue;
			}
			for (Pos = 0; Pos < IDs.Length && IDs[Pos] < Slot.ObjectID; ++Pos);
			IDs.InsertItem(Pos, Slot.ObjectID);
		}
	}
	return IDs;
}

/// Round 3 when no engineer has two empty slots: one empty slot (by object ID) its list offers two free engineers in.
function int ConcSharedSlot(out int EngA, out int EngB)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_FacilityXCom Facility;
	local XComGameState_StaffSlot Slot;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local array<StaffUnitInfo> Units;
	local StaffUnitInfo Candidate;
	local int Idx, A, B, BestSlot;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	EngA = 0;
	EngB = 0;
	foreach XComHQ.Facilities(Ref)
	{
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		for (Idx = 0; Facility != none && Idx < Facility.StaffSlots.Length; ++Idx)
		{
			Slot = Facility.GetStaffSlot(Idx);
			if (Slot == none || Slot.IsSoldierSlot() || Slot.IsLocked() || Slot.MaxAdjacentGhostStaff > 0 || Slot.IsSlotFilled()
				|| (BestSlot != 0 && Slot.ObjectID > BestSlot))
				continue;
			Units = Slot.GetValidUnitsForSlot();
			A = 0;
			B = 0;
			foreach Units(Candidate)
			{
				Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Candidate.UnitRef.ObjectID));
				if (Candidate.bGhostUnit || Unit == none || !Unit.IsEngineer() || Unit.StaffingSlot.ObjectID != 0)
					continue;
				if (A == 0 || Unit.ObjectID < A)
				{
					B = A;
					A = Unit.ObjectID;
				}
				else if (B == 0 || Unit.ObjectID < B)
					B = Unit.ObjectID;
			}
			if (B != 0)
			{
				BestSlot = Slot.ObjectID;
				EngA = A;
				EngB = B;
			}
		}
	}
	return BestSlot;
}

/// What the staff slots offer (when round 3 finds nothing to test).
function string ConcStaffText()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_FacilityXCom Facility;
	local XComGameState_StaffSlot Slot;
	local StateObjectReference Ref;
	local array<StaffUnitInfo> Units;
	local StaffUnitInfo Candidate;
	local string Text;
	local int Idx;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach XComHQ.Facilities(Ref)
	{
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		for (Idx = 0; Facility != none && Idx < Facility.StaffSlots.Length; ++Idx)
		{
			Slot = Facility.GetStaffSlot(Idx);
			if (Slot == none || Slot.IsSoldierSlot())
				continue;
			Text $= Slot.GetMyTemplateName() $ "(" $ Slot.ObjectID $ (Slot.IsLocked() ? " locked" : "") $ (Slot.IsSlotFilled() ? " filled" : "")
				$ (Slot.MaxAdjacentGhostStaff > 0 ? " ghosts" : "") $ ":";
			Units = Slot.GetValidUnitsForSlot();
			foreach Units(Candidate)
				Text $= " " $ Candidate.UnitRef.ObjectID $ (Candidate.bGhostUnit ? "g" : "");
			Text $= ") ";
		}
	}
	return Text;
}

/// The free room of round 5 (by object ID) and the facility both build there (the first by name the host would accept).
function int ConcFreeRoom(out name FacilityName)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersRoom Room;
	local StateObjectReference Ref;
	local array<X2FacilityTemplate> Buildable;
	local X2FacilityTemplate Template;
	local int RoomID, ScienceReq, EngineeringReq;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach XComHQ.Rooms(Ref)
	{
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Room != none && !Room.HasFacility() && !Room.UnderConstruction && !Room.ConstructionBlocked && !Room.Locked && !Room.ClearingRoom
			&& (RoomID == 0 || Room.ObjectID < RoomID))
			RoomID = Room.ObjectID;
	}
	FacilityName = '';
	Buildable = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().GetBuildableFacilityTemplates();
	foreach Buildable(Template)
	{
		// (UR_Intents.BuildFacility's checks)
		if (!XComHQ.MeetsRequirmentsAndCanAffordCost(Template.Requirements, Template.Cost, XComHQ.FacilityBuildCostScalars, XComHQ.GetPendingFacilityDiscountPercent(Template.DataName)))
			continue;
		if (Template.iPower < 0 && XComHQ.GetPowerConsumed() + Abs(Template.iPower) > XComHQ.GetPowerProduced())
			continue;
		if (Template.CalculateStaffingRequirementFn != none)
		{
			Template.CalculateStaffingRequirementFn(Template, ScienceReq, EngineeringReq);
			if (XComHQ.GetEngineeringScore(true) < EngineeringReq || XComHQ.GetScienceScore(true) < ScienceReq)
				continue;
		}
		if (FacilityName == '' || string(Template.DataName) < string(FacilityName))
			FacilityName = Template.DataName;
	}
	return RoomID;
}

/// The black market item of round 4: the first one we can afford.
function int ConcMarketItem(out int Price)
{
	local XComGameState_BlackMarket Market;
	local array<Commodity> ForSale;
	local StrategyCost Cost;
	local int Idx, CostIdx;

	Price = 0;
	Market = class'UR_Intents'.static.OpenMarketHere();
	if (Market == none)
		return 0;
	ForSale = Market.GetForSaleList();
	for (Idx = 0; Idx < ForSale.Length; ++Idx)
	{
		if (!class'UIUtilities_Strategy'.static.GetXComHQ().CanAffordCommodity(ForSale[Idx]))
			continue;
		Cost = class'XComGameState_HeadquartersXCom'.static.GetScaledStrategyCost(ForSale[Idx].Cost, ForSale[Idx].CostScalars, ForSale[Idx].DiscountPercent);
		for (CostIdx = 0; CostIdx < Cost.ResourceCosts.Length; ++CostIdx)
		{
			if (Cost.ResourceCosts[CostIdx].ItemTemplateName == 'Intel')
				Price += Cost.ResourceCosts[CostIdx].Quantity;
		}
		return ForSale[Idx].RewardRef.ObjectID;
	}
	return 0;
}

/// A round's targets, the same on every side (from the same history): set before anybody acts.
function ConcTargets(int Round)
{
	local array<int> IDs;
	local int Idx;

	switch (Round)
	{
	case 1:
		IDs = ConcResearches();
		ConcTechA = IDs.Length > 0 ? IDs[0] : 0;
		ConcTechB = IDs.Length > 1 ? IDs[1] : 0;
		break;
	case 3:
		ConcEngID = ConcFreeEngineer();
		ConcEngID2 = 0;
		ConcSlots = ConcEngineerSlots(ConcEngID, false);
		if (ConcEngID == 0)
		{
			// one slot, two engineers
			ConcSlots.Length = 0;
			Idx = ConcSharedSlot(ConcEngID, ConcEngID2);
			if (Idx != 0)
				ConcSlots.AddItem(Idx);
		}
		break;
	case 4:
		ConcRewardID = ConcMarketItem(ConcPrice);
		break;
	case 5:
		ConcRoomID = ConcFreeRoom(ConcFacility);
		break;
	case 6:
		ConcSoldierSlot = ConcSoldierTargets(ConcSoldierA, ConcSoldierB);
		break;
	case 7:
		ConcOrderTargets(ConcOrderA, ConcOrderB);
		break;
	}
}

/// Round 7: the two orders of the hand of lowest IDs, if the first wild card slot takes them (else none).
function ConcOrderTargets(out int CardA, out int CardB)
{
	local XComGameState_HeadquartersResistance ResHQ;
	local array<StateObjectReference> Cards, Slots;
	local XComGameState_StrategyCard InSlot;
	local StateObjectReference CardRef;

	CardA = 0;
	CardB = 0;
	ResHQ = class'UR_Intents'.static.GetResistanceHQ();
	Slots = ResHQ.GetWildCardSlots();
	if (Slots.Length == 0)
		return;
	InSlot = XComGameState_StrategyCard(`XCOMHISTORY.GetGameStateForObjectID(Slots[0].ObjectID));
	if (InSlot != none && !InSlot.CanBeRemoved())
		return;
	Cards = ResHQ.GetHandCards();
	foreach Cards(CardRef)
	{
		if (CardA == 0 || CardRef.ObjectID < CardA)
		{
			CardB = CardA;
			CardA = CardRef.ObjectID;
		}
		else if (CardB == 0 || CardRef.ObjectID < CardB)
			CardB = CardRef.ObjectID;
	}
	if (CardB == 0)
		CardA = 0;
}

/// Round 6: the first free soldier slot both players have a soldier for, and those soldiers (players 2 and 3).
function int ConcSoldierTargets(out int UnitA, out int UnitB)
{
	local array<int> Slots;
	local XComGameState_StaffSlot Slot;
	local int Idx;

	Slots = FreeSoldierSlots();
	for (Idx = 0; Idx < Slots.Length; ++Idx)
	{
		Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(Slots[Idx]));
		UnitA = SoldierForSlot(Slot, 1);
		UnitB = SoldierForSlot(Slot, 2);
		if (UnitA != 0 && UnitB != 0)
			return Slots[Idx];
	}
	UnitA = 0;
	UnitB = 0;
	return 0;
}

/// What a round left, compared between the host and the players (>= 0).
function int ConcValue(int Round)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_StaffSlot Slot;
	local XComGameState_HeadquartersRoom Room;
	local XComGameState_Unit Unit;
	local array<StateObjectReference> Slots;
	local int SlotID, Count, Value;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	switch (Round)
	{
	case 1:
	case 2:
		return XComHQ.GetCurrentResearchTech() != none ? XComHQ.GetCurrentResearchTech().ObjectID : 0;
	case 3:
		if (ConcEngID2 != 0)
		{
			// one slot, two engineers: one in it, the other free
			Slot = ConcSlots.Length > 0 ? XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(ConcSlots[0])) : none;
			if (Slot == none)
				return 0;
			SlotID = Slot.GetAssignedStaffRef().ObjectID;
			if (SlotID != ConcEngID && SlotID != ConcEngID2)
				return 0;
			Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SlotID == ConcEngID ? ConcEngID2 : ConcEngID));
			return Unit.StaffingSlot.ObjectID == 0 ? SlotID : 0;
		}
		// the slot the engineer is in, if in exactly one
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_StaffSlot', Slot)
		{
			if (ConcEngID != 0 && Slot.GetAssignedStaffRef().ObjectID == ConcEngID)
			{
				SlotID = Slot.ObjectID;
				++Count;
			}
		}
		return Count == 1 ? SlotID : 0;
	case 4:
		return XComHQ.GetIntel() + 1000 * class'UIUtilities_Strategy'.static.GetBlackMarket().GetForSaleList().Length;
	case 5:
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(ConcRoomID));
		return XComHQ.GetSupplies() * 10 + ((Room != none && Room.UnderConstruction) ? 1 : 0);
	case 7:
		// the order in the first wild card slot, if one of the two, the other back in the hand
		Slots = class'UR_Intents'.static.GetResistanceHQ().GetWildCardSlots();
		SlotID = Slots.Length > 0 ? Slots[0].ObjectID : 0;
		if (SlotID != ConcOrderA && SlotID != ConcOrderB)
			return 0;
		class'UR_Intents'.static.FindCardSlot(SlotID == ConcOrderA ? ConcOrderB : ConcOrderA, Count, Value);
		return Value == INDEX_NONE ? SlotID : 0;
	case 6:
		// the soldier in the slot, if one of the two
		Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(ConcSoldierSlot));
		SlotID = Slot != none ? Slot.GetAssignedStaffRef().ObjectID : 0;
		return (SlotID == ConcSoldierA || SlotID == ConcSoldierB) ? SlotID : 0;
	}
	return 0;
}

/// Host: what a round needs that the players' tests may have taken (round 3: a free engineer, two empty slots).
function ConcPrepare(int Round)
{
	local XComGameState_StaffSlot Slot;
	local array<int> Filled;
	local int Idx, EngA, EngB;

	if (Round == 6)
	{
		ConcGiveSoldiers();
		return;
	}
	if (Round == 7)
	{
		// the orders: only while the host's window of the end of the month is open (it opens on the players too)
		`HQPRES.UIStrategyPolicy(true, true);
		return;
	}
	if (Round != 3)
		return;
	Filled = ConcEngineerSlots(0, true);
	for (Idx = 0; Idx < Filled.Length && ConcFreeEngineer() == 0 && ConcSharedSlot(EngA, EngB) == 0; ++Idx)
	{
		Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(Filled[Idx]));
		Slot.EmptySlot();
		class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
	}
	Info("concurrency, round 3: free engineer " $ ConcFreeEngineer() $ ", " $ ConcEngineerSlots(ConcFreeEngineer(), false).Length
		$ " empty slot(s) for it; else slot " $ ConcSharedSlot(EngA, EngB) $ " for " $ EngA $ " and " $ EngB
		$ " (" $ Idx $ " of " $ Filled.Length $ " engineer slot(s) emptied)");
	if (ConcFreeEngineer() == 0 && ConcSharedSlot(EngA, EngB) == 0)
		Info("concurrency, round 3: the staff slots: " $ ConcStaffText());
}

/// Host, round 6: a soldier of ours for each player without one for a free soldier slot (given back after the round).
function ConcGiveSoldiers()
{
	local array<int> Slots;
	local XComGameState_StaffSlot Slot;
	local int Player, UnitID;

	ConcGivenSoldiers.Length = 0;
	Slots = FreeSoldierSlots();
	if (Slots.Length == 0)
	{
		Info("concurrency, round 6: no free soldier slot (" $ SoldierSlotsText() $ ")");
		return;
	}
	Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(Slots[0]));
	for (Player = 1; Player <= 2; ++Player)
	{
		if (SoldierForSlot(Slot, Player) != 0)
			continue;
		UnitID = SoldierForSlot(Slot, class'UR_Players'.const.HOST_SLOT);
		if (UnitID == 0)
			continue;
		class'UR_Ownership'.static.SetPlannedOwner(UnitID, Player);
		ConcGivenSoldiers.AddItem(UnitID);
	}
	Info("concurrency, round 6: slot " $ Slot.GetMyTemplateName() $ ", " $ ConcGivenSoldiers.Length $ " soldier(s) of ours given for it");
}

/// Host, after round 6: the slot emptied, the soldiers given back.
function ConcTakeSoldiersBack()
{
	local XComGameState_StaffSlot Slot;
	local int UnitID;

	Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(ConcSoldierSlot));
	if (Slot != none && Slot.IsSlotFilled())
	{
		Slot.EmptySlotStopProject();
		class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
	}
	foreach ConcGivenSoldiers(UnitID)
		class'UR_Ownership'.static.SetPlannedOwner(UnitID, class'UR_Players'.const.HOST_SLOT);
	ConcGivenSoldiers.Length = 0;
}

/// Host: the rounds, once both players are on the Avenger.
function HostConcurrencyTick()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersRoom Room;
	local array<int> IDs;
	local int Expected, Replaced, Value, Idx;
	local string Detail;

	if (ConcStep < 0 || NumClients < 2 || !bHostIntentSetup)
		return;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	switch (ConcStep)
	{
	case 0:
		if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) < NumClients || ConcTime == 0 || HostOrdersStep < 3 || HostInstantStep < 3)
		{
			ConcTime = Elapsed;
			return;
		}
		// (their Avengers loaded, their tests waiting for the rounds)
		if (Elapsed - ConcTime < 15)
			return;
		ConcRound = 1;
		ConcStep = 1;
		return;
	case 1:
		ConcPrepare(ConcRound);
		ConcStep = 2;
		ConcTime = Elapsed;
		return;
	case 2:
		// (what was prepared in the players' histories)
		if (Elapsed - ConcTime < 5)
			return;
		ConcTargets(ConcRound);
		ConcDone = GetSpike().NumIntentsApplied + GetSpike().NumIntentsRefused;
		ConcApplied = GetSpike().NumIntentsApplied;
		ConcRefused = GetSpike().NumIntentsRefused;
		ConcResource = ConcRound == 4 ? XComHQ.GetIntel() : XComHQ.GetSupplies();
		ConcForSale = class'UIUtilities_Strategy'.static.GetBlackMarket().GetForSaleList().Length;
		if (ConcRound == 5 && ConcFacility != '')
			ConcPrice = FacilityCost(ConcFacility);
		Info("concurrency, round " $ ConcRound $ ": targets " $ ConcTargetText(ConcRound));
		if (ConcRound == 2)
		{
			// the host first, in the same frame as the players' signal
			IDs = ConcResearches();
			ConcHostTech = IDs.Length > 0 ? IDs[0] : 0;
			SetConcMarker(CONC_GO $ ConcRound, ConcHostTech);
			Check(ConcHostTech != 0 && class'UR_Intents'.static.StartResearch(false, ConcHostTech, Replaced, Detail) == "",
				"concurrency, round 2: the host starts a research itself (" $ class'UR_Intents'.static.DescribeObject(ConcHostTech) $ ")");
		}
		else
			SetConcMarker(CONC_GO $ ConcRound, 0);
		ConcStep = 3;
		ConcTime = Elapsed;
		return;
	case 3:
		Expected = ConcRound == 2 ? 1 : 2;
		if ((ConcRound == 6 && ConcSoldierSlot == 0) || (ConcRound == 7 && ConcOrderA == 0))
			Expected = 0;
		if (GetSpike().NumIntentsApplied + GetSpike().NumIntentsRefused - ConcDone < Expected)
		{
			if (Elapsed - ConcTime > 25)
			{
				Fail("concurrency, round " $ ConcRound $ ": " $ (GetSpike().NumIntentsApplied + GetSpike().NumIntentsRefused - ConcDone)
					$ " of the " $ Expected $ " intents came within 25 s");
				ConcStep = 4;
				ConcTime = Elapsed;
				SetConcMarker(CONC_OK $ ConcRound, ConcValue(ConcRound));
			}
			return;
		}
		ConcCheckRound(ConcRound);
		SetConcMarker(CONC_OK $ ConcRound, ConcValue(ConcRound));
		ConcStep = 4;
		ConcTime = Elapsed;
		return;
	case 4:
		// (the players compare their histories)
		if (Elapsed - ConcTime < 10)
			return;
		if (ConcRound == 5)
		{
			// the room free again for the player's own test
			Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(ConcRoomID));
			Value = ConcRoomID;
			if (Room != none && Room.UnderConstruction)
				class'UR_Intents'.static.CancelFacility(Value, Detail);
		}
		if (ConcRound == 6)
			ConcTakeSoldiersBack();
		if (ConcRound == 7)
			CloseOrders(UIStrategyPolicy(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UIStrategyPolicy')));
		if (ConcRound < CONC_ROUNDS)
		{
			++ConcRound;
			ConcStep = 1;
			return;
		}
		for (Idx = 1; Idx <= CONC_ROUNDS; ++Idx)
		{
			SetConcMarker(CONC_GO $ Idx, -1);
			SetConcMarker(CONC_OK $ Idx, -1);
		}
		Check(class'UR_Settings'.default.IntentRights == "", "concurrency: the rounds done, the rights as they were ('" $ class'UR_Settings'.default.IntentRights $ "')");
		ConcStep = -1;
		return;
	}
}

function string ConcTargetText(int Round)
{
	switch (Round)
	{
	case 1: return class'UR_Intents'.static.DescribeObject(ConcTechA) $ " and " $ class'UR_Intents'.static.DescribeObject(ConcTechB);
	case 2: return "the host's research, then a player's";
	case 3: return "engineer " $ class'UR_Intents'.static.DescribeObject(ConcEngID) $ (ConcEngID2 != 0 ? " and " $ class'UR_Intents'.static.DescribeObject(ConcEngID2) : "")
		$ ", " $ ConcSlots.Length $ " slot(s)";
	case 4: return "item " $ class'UR_Intents'.static.DescribeObject(ConcRewardID) $ " (" $ ConcPrice $ " intel)";
	case 5: return "room " $ ConcRoomID $ ", " $ ConcFacility $ " (" $ ConcPrice $ " supplies)";
	case 7: return "orders " $ ConcOrderA $ " and " $ ConcOrderB $ " in the first wild card slot";
	case 6: return "soldier slot " $ ConcSoldierSlot $ ", soldiers " $ class'UR_Intents'.static.DescribeObject(ConcSoldierA) $ " and "
		$ class'UR_Intents'.static.DescribeObject(ConcSoldierB);
	}
	return "";
}

/// The supplies a facility costs here (as XComHQ.AddFacilityProject pays it).
function int FacilityCost(name FacilityName)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local X2FacilityTemplate Template;
	local StrategyCost Cost;
	local int Idx, Total;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Template = X2FacilityTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(FacilityName));
	Cost = class'XComGameState_HeadquartersXCom'.static.GetScaledStrategyCost(Template.Cost, XComHQ.FacilityBuildCostScalars,
		XComHQ.GetPendingFacilityDiscountPercent(FacilityName));
	for (Idx = 0; Idx < Cost.ResourceCosts.Length; ++Idx)
	{
		if (Cost.ResourceCosts[Idx].ItemTemplateName == 'Supplies')
			Total += Cost.ResourceCosts[Idx].Quantity;
	}
	return Total;
}

/// Host: the round's rules, once its intents are answered.
function ConcCheckRound(int Round)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local XComGameState_HeadquartersRoom Room;
	local int Applied, Refused, CurrentID;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Applied = GetSpike().NumIntentsApplied - ConcApplied;
	Refused = GetSpike().NumIntentsRefused - ConcRefused;
	CurrentID = XComHQ.GetCurrentResearchTech() != none ? XComHQ.GetCurrentResearchTech().ObjectID : 0;
	switch (Round)
	{
	case 1:
		Check(Applied == 2 && (CurrentID == ConcTechA || CurrentID == ConcTechB) && CurrentID == GetSpike().LastIntentObjectID,
			"concurrency, round 1: two researches at once: both run, one current, the last one run ("
			$ Applied $ " run, current " $ class'UR_Intents'.static.DescribeObject(CurrentID) $ ", last " $ class'UR_Intents'.static.DescribeObject(GetSpike().LastIntentObjectID) $ ")");
		break;
	case 2:
		Check(Applied == 1 && CurrentID != ConcHostTech && CurrentID == GetSpike().LastIntentObjectID,
			"concurrency, round 2: the host's research and a player's at the same moment: the player's (the last) is current ("
			$ class'UR_Intents'.static.DescribeObject(CurrentID) $ ", the host's " $ class'UR_Intents'.static.DescribeObject(ConcHostTech) $ ")");
		break;
	case 3:
		if (ConcEngID2 != 0)
		{
			Check(ConcSlots.Length == 1 && ConcValue(3) != 0, "concurrency, round 3: two engineers put in the same slot at once: one in it, the other free ("
				$ Applied $ " run, " $ Refused $ " refused, in it " $ ConcValue(3) $ ")");
			break;
		}
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(ConcEngID));
		Check(ConcEngID != 0 && ConcSlots.Length >= 2 && ConcValue(3) != 0 && Unit.StaffingSlot.ObjectID == ConcValue(3),
			"concurrency, round 3: the same engineer put in two slots at once: in one slot only (" $ Applied $ " run, " $ Refused
			$ " refused, slot " $ ConcValue(3) $ ", the unit's " $ (Unit != none ? Unit.StaffingSlot.ObjectID : -1) $ ")");
		break;
	case 4:
		Check(ConcRewardID != 0 && Applied == 1 && Refused == 1 && ConcResource - XComHQ.GetIntel() == ConcPrice
			&& ConcForSale - class'UIUtilities_Strategy'.static.GetBlackMarket().GetForSaleList().Length == 1,
			"concurrency, round 4: the same black market item bought by both: one purchase, one refusal, the intel spent once ("
			$ Applied $ " run, " $ Refused $ " refused, intel " $ ConcResource $ " -> " $ XComHQ.GetIntel() $ ", price " $ ConcPrice $ ")");
		break;
	case 5:
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(ConcRoomID));
		Check(ConcRoomID != 0 && ConcFacility != '' && Applied == 1 && Refused == 1 && Room.UnderConstruction && ConcResource - XComHQ.GetSupplies() == ConcPrice,
			"concurrency, round 5: both build in the same room: one construction, one refusal, the supplies spent once ("
			$ Applied $ " run, " $ Refused $ " refused, supplies " $ ConcResource $ " -> " $ XComHQ.GetSupplies() $ ", cost " $ ConcPrice $ ")");
		break;
	case 6:
		if (ConcSoldierSlot == 0)
		{
			Info("concurrency, round 6: no free soldier slot for both players' soldiers, not run");
			break;
		}
		Check(Applied == 1 && Refused == 1 && ConcValue(6) != 0,
			"concurrency, round 6: both players put their soldier in the same slot: one in it, the other refused ("
			$ Applied $ " run, " $ Refused $ " refused, in it " $ class'UR_Intents'.static.DescribeObject(ConcValue(6)) $ ")");
		break;
	case 7:
		if (ConcOrderA == 0)
		{
			Info("concurrency, round 7: no two orders for a wild card slot, not run");
			break;
		}
		Check(Applied == 2 && ConcValue(7) != 0, "concurrency, round 7: both players play an order in the same slot: both run, the last one in it, the other in the hand ("
			$ Applied $ " run, " $ Refused $ " refused, in it " $ ConcValue(7) $ ")");
		break;
	}
}

/// Client: the number of players besides the host in the session.
function int CountClientSlots()
{
	local int Slot, Count;

	for (Slot = 1; Slot < GetSpike().PlayerStates.Length; ++Slot)
	{
		if (GetSpike().PlayerStates[Slot] != class'UR_Players'.const.STATE_EMPTY)
			++Count;
	}
	return Count;
}

/// Client: the round's intent, sent as soon as the host's signal comes (false: none from us this round).
function bool ConcSend(int Round)
{
	local array<int> IDs;
	local int Mine, Idx, CurrentID;

	Mine = GetSpike().LocalSlot - 1; // player 2: 0, player 3: 1
	if (Mine > 1)
		return false;
	ConcTargets(Round);
	switch (Round)
	{
	case 1:
		Idx = Mine == 0 ? ConcTechA : ConcTechB;
		if (Idx == 0)
			return false;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_RESEARCH, class'UR_Intents'.const.VERB_START, Idx);
		return true;
	case 2:
		// player 2 only: another research than the host's (its start may be here already, or not yet)
		if (Mine != 0)
			return false;
		IDs = ConcResearches();
		CurrentID = class'UIUtilities_Strategy'.static.GetXComHQ().GetCurrentResearchTech() != none
			? class'UIUtilities_Strategy'.static.GetXComHQ().GetCurrentResearchTech().ObjectID : 0;
		for (Idx = 0; Idx < IDs.Length && (IDs[Idx] == ConcMarker(CONC_GO $ Round) || IDs[Idx] == CurrentID); ++Idx);
		if (Idx >= IDs.Length)
			return false;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_RESEARCH, class'UR_Intents'.const.VERB_START, IDs[Idx]);
		return true;
	case 3:
		if (ConcEngID2 != 0)
		{
			class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_STAFF_ASSIGN, class'UR_Intents'.const.VERB_ASSIGN, ConcSlots[0],
				(Mine == 0 ? ConcEngID : ConcEngID2) $ ":0:0:0");
			return true;
		}
		if (ConcEngID == 0 || ConcSlots.Length <= Mine)
			return false;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_STAFF_ASSIGN, class'UR_Intents'.const.VERB_ASSIGN, ConcSlots[Mine], ConcEngID $ ":0:0:0");
		return true;
	case 4:
		if (ConcRewardID == 0)
			return false;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_MARKET_BUY, class'UR_Intents'.const.VERB_START, ConcRewardID);
		return true;
	case 5:
		if (ConcRoomID == 0 || ConcFacility == '')
			return false;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_FACILITY_BUILD, class'UR_Intents'.const.VERB_START, ConcRoomID, string(ConcFacility));
		return true;
	case 7:
		if (ConcOrderA == 0)
			return false;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_ORDERS, class'UR_Intents'.const.VERB_ASSIGN, Mine == 0 ? ConcOrderA : ConcOrderB, "0:0");
		return true;
	case 6:
		if (ConcSoldierSlot == 0)
			return false;
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_SOLDIER_SLOT, class'UR_Intents'.const.VERB_ASSIGN, ConcSoldierSlot,
			(Mine == 0 ? ConcSoldierA : ConcSoldierB) $ ":0");
		return true;
	}
	return false;
}

/// Client: the rounds (true while they run: the other tests wait).
function bool ClientConcurrencyTick(XComPlayerController PC)
{
	local int Value, Idx;
	local bool bRefused;

	if (AvConcRound > CONC_ROUNDS)
		return false;
	if (AvConcRound == 0)
	{
		if (CountClientSlots() < 2)
		{
			AvConcRound = CONC_ROUNDS + 1;
			return false;
		}
		AvConcRound = 1;
		AvConcPhase = 0;
		AvConcTime = Elapsed;
		AvConcNotices = GetSpike().NumIntentNotices;
		AvConcHostNotices = GetSpike().NumHostNotices;
	}
	switch (AvConcPhase)
	{
	case 0:
		if (ConcMarker(CONC_GO $ AvConcRound) < 0)
		{
			if (Elapsed - AvConcTime > 150)
			{
				Fail("client concurrency: the host did not start round " $ AvConcRound $ " within 150 s");
				AvConcRound = CONC_ROUNDS + 1;
			}
			return true;
		}
		AvConcAnswers = GetSpike().NumIntentsAccepted + GetSpike().NumIntentsRefused;
		AvConcRefused = GetSpike().NumIntentsRefused;
		bAvConcSent = ConcSend(AvConcRound);
		AvConcPhase = 1;
		AvConcTime = Elapsed;
		return true;
	case 1:
		if (bAvConcSent && GetSpike().NumIntentsAccepted + GetSpike().NumIntentsRefused == AvConcAnswers)
		{
			if (Elapsed - AvConcTime > 20)
			{
				Fail("client concurrency, round " $ AvConcRound $ ": the host did not answer our intent within 20 s");
				AvConcPhase = 2;
				AvConcTime = Elapsed;
			}
			return true;
		}
		if (bAvConcSent)
		{
			bRefused = GetSpike().NumIntentsRefused > AvConcRefused;
			Info("client concurrency, round " $ AvConcRound $ ": our intent " $ (bRefused ? "refused (" $ GetSpike().LastIntentRefusal $ ")" : "run"));
			if (bRefused && AvConcRound == 4)
				Check(GetSpike().LastIntentRefusal == class'UR_Intents'.const.REASON_NOT_AVAILABLE,
					"client concurrency, round 4: the item the other player bought first: refused, the reason said (" $ GetSpike().LastIntentRefusal $ ")");
			if (bRefused && AvConcRound == 6)
				Check(GetSpike().LastIntentRefusal == class'UR_Intents'.const.REASON_OTHER_PLAYER,
					"client concurrency, round 6: the slot the other player's soldier took first: refused, its player named (" $ GetSpike().LastIntentRefusal $ ")");
			if (bRefused && AvConcRound == 5)
				Check(GetSpike().LastIntentRefusal == class'UR_Intents'.const.REASON_ROOM_TAKEN,
					"client concurrency, round 5: the room the other player took first: refused, the reason said (" $ GetSpike().LastIntentRefusal $ ")");
			if (bRefused && (AvConcRound <= 3 || AvConcRound == 7))
				Fail("client concurrency, round " $ AvConcRound $ ": our intent refused (" $ GetSpike().LastIntentRefusal $ ")");
		}
		AvConcPhase = 2;
		AvConcTime = Elapsed;
		return true;
	case 2:
		Value = ConcMarker(CONC_OK $ AvConcRound);
		if (Value < 0 || ConcValue(AvConcRound) != Value)
		{
			if (Elapsed - AvConcTime > 35)
			{
				Fail("client concurrency, round " $ AvConcRound $ ": our history does not give the host's result within 35 s (ours "
					$ ConcValue(AvConcRound) $ ", the host's " $ Value $ ")");
				AvConcPhase = 3;
			}
			return true;
		}
		// the notices are held until the history that holds their change is applied (UR_Intents.ShowHeldNotices): a few
		// frames after the result, so waited for a little
		if (AvConcResultTime <= 0)
		{
			Pass("client concurrency, round " $ AvConcRound $ ": our history gives the host's result (" $ Value $ ")");
			AvConcResultTime = Elapsed;
		}
		if (Elapsed - AvConcResultTime < 5 && ((AvConcRound == 2 && GetSpike().NumHostNotices <= AvConcHostNotices)
			|| (AvConcRound == 1 && GetSpike().NumIntentNotices - AvConcNotices < 2)))
			return true;
		AvConcResultTime = 0;
		if (AvConcRound == 2)
			Check(GetSpike().NumHostNotices > AvConcHostNotices, "client concurrency, round 2: the host's own research told here ("
				$ (GetSpike().NumHostNotices - AvConcHostNotices) $ " notice(s) of the host)");
		if (AvConcRound == 1)
			Check(GetSpike().NumIntentNotices - AvConcNotices >= 2, "client concurrency, round 1: both players' notices received here ("
				$ (GetSpike().NumIntentNotices - AvConcNotices) $ ")");
		AvConcPhase = 3;
		return true;
	case 3:
		// the next round; the host's pop-ups of these intents closed
		for (Idx = 0; Idx < 3 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert') != none; ++Idx)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert').CloseScreen();
		++AvConcRound;
		AvConcPhase = 0;
		AvConcTime = Elapsed;
		AvConcNotices = GetSpike().NumIntentNotices;
		AvConcHostNotices = GetSpike().NumHostNotices;
		if (AvConcRound > CONC_ROUNDS)
		{
			AvClientTime = Elapsed;
			return false;
		}
		return true;
	}
	return true;
}

/// -FromAvenger, host, #154, #18: the end of the month as the game plays it: the ADVENT operations, closed after a few
/// seconds, open the resistance orders. Opened once the players are on the Avenger (shared,
/// blocking them), closed once a player played and took back an order (OrdersClientTick), without confirming them.
function HostOrdersTick(XComPlayerController PC)
{
	local UR_UIStrategyPolicy Screen;

	if (HostOrdersStep >= 3)
		return;
	Screen = UR_UIStrategyPolicy(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIStrategyPolicy'));
	switch (HostOrdersStep)
	{
	case 0:
		if (!bHostIntentSetup || HostAvengerSince == 0 || Elapsed - HostAvengerSince < 8
			|| class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) < NumClients)
			return;
		if (!bHostMonthEndShown)
		{
			bHostMonthEndShown = true;
			HostOrdersTime = Elapsed;
			Info("avenger: the host opens the end of the month's ADVENT operations");
			XComHQPresentationLayer(PC.Pres).UIAdventOperations(true);
			return;
		}
		if (Elapsed - HostOrdersTime < 6)
			return;
		if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAdventOperations') != none)
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAdventOperations').CloseScreen(); // (the game opens the orders)
		Screen = UR_UIStrategyPolicy(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIStrategyPolicy'));
		if (!Check(Screen != none && Screen.IsShared(), "avenger: the end of the month's resistance orders open, ours, shared"))
		{
			HostOrdersStep = 3;
			return;
		}
		HostOrdersScreen = Screen;
		HostOrdersApplied = GetSpike().NumIntentsApplied;
		HostOrdersTime = Elapsed;
		HostOrdersStep = 1;
		return;
	case 1:
		if (Screen == none)
		{
			// (Long War of the Chosen turns the orders off: it closes the window as it opens)
			if (HostOrdersScreen != none && HostOrdersScreen.ClosedByMod != "" && Elapsed - HostOrdersTime < 3)
				Info("avenger: the resistance orders closed at once by another mod (" $ HostOrdersScreen.ClosedByMod $ "), not tested");
			else
				Fail("avenger: our resistance orders closed before the players' moves");
			HostOrdersStep = 3;
			return;
		}
		if (GetSpike().NumIntentsApplied - HostOrdersApplied < 2 && Elapsed - HostOrdersTime < 75)
			return;
		Info("avenger: " $ (GetSpike().NumIntentsApplied - HostOrdersApplied) $ " move(s) of the players' orders run here");
		Check(Screen.SlotsKey == Screen.ReadSlotsKey(), "avenger: our orders screen shows the players' moves");
		CloseOrders(Screen);
		HostOrdersStep = 2;
		HostOrdersTime = Elapsed;
		return;
	case 2:
		// (the players' windows close with ours)
		if (Elapsed - HostOrdersTime < 8)
			return;
		HostOrdersStep = 3;
		return;
	}
}

/// Host, #17: a player's soldier on a covert action: the host may not take it out, and leaving the action (someone
/// still on it) leaves it there.
function HostCovertTick(XComPlayerController PC)
{
	local XComGameState_CovertAction Action;
	local XComGameState_StaffSlot Slot;
	local string Reason, Detail;
	local int Idx, ObjectID;

	if (HostCovertStep >= 1 || Elapsed - HostCovertTime < 1)
		return;
	HostCovertTime = Elapsed;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_CovertAction', Action)
	{
		for (Idx = 0; !Action.bStarted && Idx < Action.StaffSlots.Length; ++Idx)
		{
			Slot = Action.GetStaffSlot(Idx);
			if (Slot == none || !Slot.IsSlotFilled() || class'UR_Ownership'.static.OwnerSlotOf(Slot.GetAssignedStaffRef().ObjectID) == class'UR_Players'.const.HOST_SLOT)
				continue;
			HostCovertStep = 1;
			Check(class'UR_CovertActions'.static.IsViewed(GetSpike(), Action.ObjectID), "avenger: a player's soldier on a covert action the player looks at");
			// our screen on it too: its soldier is not ours to take out
			class'UR_CovertActions'.static.HostSetViewing(class'UR_Players'.const.HOST_SLOT, Action.ObjectID);
			ObjectID = Slot.ObjectID;
			Reason = class'UR_CovertActions'.static.Run(class'UR_Players'.const.HOST_SLOT, class'UR_Intents'.const.CAT_COVERT_SLOT,
				class'UR_Intents'.const.VERB_UNASSIGN, ObjectID, "", Detail);
			Check(Reason == class'UR_Intents'.const.REASON_OTHER_PLAYER, "avenger: the host may not take a player's soldier off a covert action (" $ Reason $ ", " $ Detail $ ")");
			class'UR_CovertActions'.static.HostSetViewing(class'UR_Players'.const.HOST_SLOT, 0);
			Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(Slot.ObjectID));
			Check(Slot.IsSlotFilled(), "avenger: the host leaving the covert action leaves the player's soldier there (the player still on it)");
			return;
		}
	}
}

/// #132: an event of the instant project, noted.
function EventListenerReturn OnInstantProjectEvent(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	InstantEvents $= (InstantEvents != "" ? ", " : "") $ Event;
	return ELR_NoInterrupt;
}

/// #132: the ammo tech after the purchase, and its projects still in the HQ's list.
static function string DescribeAmmoProject(XComGameState_Tech Tech)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersProjectResearch Project;
	local string Text;
	local int Idx;
	local array<string> Cards;

	Tech = XComGameState_Tech(`XCOMHISTORY.GetGameStateForObjectID(Tech.ObjectID));
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Text = "tech researched " $ Tech.TimesResearched $ " time(s), " $ Tech.ItemRewards.Length $ " reward(s) (" $ (Tech.ItemRewards.Length > 0 ? string(Tech.ItemRewards[0].DataName) : "-")
		$ "), instant " $ Tech.IsInstant();
	if (Tech.GetMyTemplate().RewardDeck != '')
	{
		class'X2CardManager'.static.GetCardManager().GetAllCardsInDeck(Tech.GetMyTemplate().RewardDeck, Cards);
		for (Idx = 0; Idx < Cards.Length; ++Idx)
			Text $= (Idx == 0 ? ", deck: " : " ") $ Cards[Idx] $ (class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(name(Cards[Idx])) == none ? "(no item)" : "");
	}
	for (Idx = 0; Idx < XComHQ.Projects.Length; ++Idx)
	{
		Project = XComGameState_HeadquartersProjectResearch(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Projects[Idx].ObjectID));
		if (Project != none && Project.ProjectFocus.ObjectID == Tech.ObjectID)
			Text $= ", project still listed (instant " $ Project.bInstant $ ", " $ Project.ProjectPointsRemaining $ " points)";
	}
	return Text;
}

/// #136: an uninstalled mod's ammo card (MISSING_AMMO_CARD, put in the deck before the save loads): drawn, the game gives
/// no item and shows no window. Removed as the save loads (UR_ModCompat.RemoveMissingRewardCards).
function CheckNoMissingAmmoCards()
{
	local array<string> Cards;
	local string Card, MissingCards;

	class'X2CardManager'.static.GetCardManager().GetAllCardsInDeck('ExperimentalAmmoRewards', Cards);
	foreach Cards(Card)
	{
		if (class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(name(Card)) == none)
			MissingCards $= (MissingCards != "" ? ", " : "") $ Card;
	}
	Check(Cards.Length > 0 && MissingCards == "", "avenger: no experimental ammo card without an item (" $ Cards.Length $ " cards" $ (MissingCards != "" ? ", missing: " $ MissingCards : "") $ ")");
}

/// #132: every alert made, on the stack or not.
static function string DescribeAlertActors(Actor Any)
{
	local UIAlert Alert;
	local string Names;

	foreach Any.AllActors(class'UIAlert', Alert)
		Names $= (Names != "" ? ", " : "") $ Alert.eAlertName $ (Alert.bIsRemoved ? " (removed)" : "");
	return Names != "" ? Names : "none";
}

/// Host (playtest of 2026-12-14): an experimental ammo started from the game's proving ground screen while a resistance
/// order makes it instant (XComHQ.bInstantRandomAmmo): its "item received" window here, the players told.
/// #132 (the window sometimes never made, the item given): what the purchase did, logged for the next failure.
function HostInstantTick(XComPlayerController PC)
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local UIChooseProject Screen;
	local XComGameState_Tech Tech;
	local UIAlert Alert;
	local int Idx;
	local Object ThisObj;

	if (HostInstantStep >= 3 || HostOrdersStep < 3)
		return;
	Screen = UIChooseProject(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseProject'));
	switch (HostInstantStep)
	{
	case 0:
		// alerts left open (the month's order cards) keep the item's window queued behind them, as in the game alone:
		// closed first, as the host would (pre-release series of 2026-12-15)
		Alert = UIAlert(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert'));
		if (Alert != none)
		{
			Info("avenger: an alert left open before the instant project, closed (" $ Alert.eAlertName $ ")");
			Alert.CloseScreen();
			return;
		}
		CheckNoMissingAmmoCards();
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR autotest: instant experimental ammo");
		XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
		XComHQ.bInstantRandomAmmo = true;
		XComHQ.AddResource(NewGameState, 'EleriumCore', 2);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
		XComHQPresentationLayer(PC.Pres).UIChooseProject();
		Screen = UIChooseProject(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIChooseProject'));
		for (Idx = 0; Screen != none && Idx < Screen.m_arrRefs.Length; ++Idx)
		{
			Tech = XComGameState_Tech(`XCOMHISTORY.GetGameStateForObjectID(Screen.m_arrRefs[Idx].ObjectID));
			if (Tech != none && Tech.GetMyTemplateName() == 'ExperimentalAmmo')
				break;
		}
		if (Screen == none || Idx >= Screen.m_arrRefs.Length)
		{
			Info("avenger: no experimental ammo to start here (" $ (Screen != none ? Screen.m_arrRefs.Length $ " project(s)" : "no project screen") $ "), skipped");
			HostInstantStep = 2;
			HostInstantTime = Elapsed;
			return;
		}
		if (!Screen.CanAffordItem(Idx))
		{
			Info("avenger: this campaign cannot pay for the experimental ammo, skipped");
			Screen.CloseScreen();
			HostInstantStep = 2;
			HostInstantTime = Elapsed;
			return;
		}
		HostInstantNotices = GetSpike().NumHostNoticesSent;
		Info("avenger: experimental ammo bought, instant: " $ Tech.IsInstant() $ " (order flag " $ class'UIUtilities_Strategy'.static.GetXComHQ().bInstantRandomAmmo
			$ ", paused project: " $ class'UIUtilities_Strategy'.static.GetXComHQ().HasPausedProject(Screen.m_arrRefs[Idx]) $ ", affordable: " $ Screen.CanAffordItem(Idx) $ ")");
		// #132: the game's steps between the project's end and its window (the research report comes right before it)
		ThisObj = self;
		InstantEvents = "";
		`XEVENTMGR.RegisterForEvent(ThisObj, 'ResearchCompleted', OnInstantProjectEvent, ELD_Immediate);
		`XEVENTMGR.RegisterForEvent(ThisObj, 'OnResearchReport', OnInstantProjectEvent, ELD_Immediate);
		Screen.OnPurchaseClicked(Screen.List, Idx);
		`XEVENTMGR.UnRegisterFromEvent(ThisObj, 'ResearchCompleted');
		`XEVENTMGR.UnRegisterFromEvent(ThisObj, 'OnResearchReport');
		Info("avenger: after the instant purchase: events " $ (InstantEvents != "" ? InstantEvents : "none") $ ", " $ DescribeAmmoProject(Tech)
			$ ", alerts made: " $ DescribeAlertActors(PC) $ ", screens: " $ DescribeScreenStack() $ ", queued: " $ DescribeQueuedPopups());
		HostInstantStep = 1;
		HostInstantTime = Elapsed;
		return;
	case 1:
		for (Idx = 0; Idx < PC.Pres.ScreenStack.Screens.Length; ++Idx)
		{
			Alert = UIAlert(PC.Pres.ScreenStack.Screens[Idx]);
			if (Alert != none && (Alert.eAlertName == 'eAlert_ItemReceivedProvingGround' || Alert.eAlertName == 'eAlert_ItemReceived' || Alert.eAlertName == 'eAlert_ProvingGroundProjectComplete') && !Alert.bIsRemoved)
				break;
		}
		if (Idx >= PC.Pres.ScreenStack.Screens.Length)
			Alert = none;
		// as in the game alone: the project's window is queued, shown once its screen is left (measured: nothing while
		// the project screen is open), so left after a moment
		if (Alert == none && Elapsed - HostInstantTime >= 2 && UIChooseProject(PC.Pres.ScreenStack.GetCurrentScreen()) != none)
			UIChooseProject(PC.Pres.ScreenStack.GetCurrentScreen()).CloseScreen();
		if ((Alert == none || GetSpike().NumHostNoticesSent == HostInstantNotices) && Elapsed - HostInstantTime < 8)
			return;
		// another screen of this test on top (the player's soldier's customization): the game shows its queued pop-ups
		// once back on the Avenger's view, as in the game alone
		if (Alert == none && UIChooseProject(PC.Pres.ScreenStack.GetCurrentScreen()) == none && InStr(DescribeQueuedPopups(), "ItemReceived") != INDEX_NONE)
		{
			Pass("avenger: an instant experimental ammo started on the game's screen: its item window waits for the Avenger's view ("
				$ PC.Pres.ScreenStack.GetCurrentScreen().Class.Name $ " on top; queued: " $ DescribeQueuedPopups() $ ")");
			Check(GetSpike().NumHostNoticesSent > HostInstantNotices, "avenger: the players are told of the instant project");
			HostInstantStep = 2;
			HostInstantTime = Elapsed;
			return;
		}
		Check(Alert != none && Alert == PC.Pres.ScreenStack.GetCurrentScreen(), "avenger: an instant experimental ammo started on the game's screen shows the item received on top once its screen is left ("
			$ (Alert != none ? "at " $ Idx : "no window") $ ", screens: " $ DescribeScreenStack() $ ", alerts: " $ DescribeAlerts(PC) $ ", queued: " $ DescribeQueuedPopups() $ ")");
		Check(GetSpike().NumHostNoticesSent > HostInstantNotices, "avenger: the players are told of the instant project");
		HostInstantStep = 2;
		HostInstantTime = Elapsed;
		return;
	case 2:
		// closed as the host would (the orders' card popups too), back as it was
		Alert = UIAlert(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert'));
		if (Alert != none)
		{
			Alert.CloseScreen();
			return;
		}
		if (Screen != none)
			Screen.CloseScreen();
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR autotest: instant experimental ammo, back");
		XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
		XComHQ.bInstantRandomAmmo = false;
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
		HostInstantStep = 3;
		return;
	}
}

/// Host: the orders' window closed as its Continue does, without confirming the orders (the test save as it was) nor
/// the covert actions' screen that follows it.
static function CloseOrders(UIStrategyPolicy Screen)
{
	if (Screen == none)
		return;
	Screen.bResistanceReport = false;
	Screen.CloseScreen();
}

/// Client, #18: the host's orders window open here, shared: it cannot be closed here; player 2 plays an order of the
/// hand in a free slot, then takes it back (intents); it closes with the host's. True while it runs (the rest waits).
function bool OrdersClientTick(XComPlayerController PC)
{
	local UR_UIStrategyPolicy Screen;
	local UIStrategyPolicy_Card Card, Target;
	local int NumStates, Owner, SlotIndex;

	if (AvOrdersStep >= 9)
		return false;
	Screen = UR_UIStrategyPolicy(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIStrategyPolicy'));
	if (Screen != none && Screen.bIsRemoved)
		Screen = none;
	switch (AvOrdersStep)
	{
	case 0:
		if (AvOrdersTime == 0)
			AvOrdersTime = Elapsed;
		if (Screen == none && bAvOrdersSeen)
		{
			// (the host's test tells whether another mod did it, or fails)
			Info("client avenger: the host's resistance orders closed as they opened, not tested here");
			AvOrdersStep = 9;
			AvClientTime = Elapsed;
			return false;
		}
		bAvOrdersSeen = Screen != none;
		if (Screen == none || !Screen.bIsInited)
		{
			if (Elapsed - AvOrdersTime > 60)
			{
				Fail("client avenger: the host's resistance orders did not open here within 60 s");
				AvOrdersStep = 9;
				AvClientTime = Elapsed;
				return false;
			}
			return true;
		}
		Check(Screen.IsSharedClient(), "client avenger: the host's resistance orders open here, shared");
		AvOrdersStep = 1;
		AvOrdersTime = Elapsed;
		return true;
	case 1:
		if (Elapsed - AvOrdersTime < 2)
			return true;
		if (Screen == none)
		{
			Fail("client avenger: the host's resistance orders gone before our test");
			AvOrdersStep = 9;
			return false;
		}
		Screen.CloseScreen();
		Screen.OnClickedContinue();
		Check(!Screen.bIsRemoved && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIStrategyPolicy') == Screen
			&& class'UR_StrategyClientListener'.static.FindDismissButton() == none,
			"client avenger: the orders cannot be closed here (no CLOSE button, closing and Continue refused)");
		Check(IsNoticeShown(class'UR_Intents'.default.m_strOrdersHostCloses, false), "client avenger: a refused closing says the host closes them");
		AvOrdersStep = 6;
		AvOrdersTime = Elapsed;
		if (GetSpike().LocalSlot != 1)
			return true;
		if (!FindOrderMove(Screen, Card, Target))
		{
			Info("client avenger: no order of the hand for a free slot, the moves not tested");
			return true;
		}
		AvOrdersCard = Card.CardRef.ObjectID;
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		Screen.SelectCard(Card);   // picked up
		Screen.SelectCard(Target); // dropped on the free slot
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
			"client avenger: an order played here sends an intent, nothing changed here (intents " $ (GetSpike().NumIntentsSent - AvIntentSent)
			$ ", states " $ (`XCOMHISTORY.GetNumGameStates() - NumStates) $ ")");
		AvOrdersStep = 2;
		return true;
	case 2:
		class'UR_Intents'.static.FindCardSlot(AvOrdersCard, Owner, SlotIndex);
		if (SlotIndex == INDEX_NONE)
		{
			if (Elapsed - AvOrdersTime > 20)
			{
				Fail("client avenger: the host did not play our order within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvOrdersStep = 6;
			}
			return true;
		}
		Pass("client avenger: the host played our order after " $ int(Elapsed - AvOrdersTime) $ " s");
		AvOrdersStep = 3;
		AvOrdersTime = Elapsed;
		return true;
	case 3:
		if (Elapsed - AvOrdersTime < 2)
			return true;
		Card = Screen != none ? ShownOrder(Screen, AvOrdersCard) : none;
		Check(Card != none, "client avenger: our orders screen shows the order in its slot");
		Check(IsNoticeShown(class'UR_Intents'.default.m_strOrderPlayed, false), "client avenger: the order's notice shows");
		AvOrdersStep = 6;
		AvOrdersTime = Elapsed;
		if (Card == none)
			return true;
		AvIntentSent = GetSpike().NumIntentsSent;
		NumStates = `XCOMHISTORY.GetNumGameStates();
		Screen.SelectCard(Card);
		Screen.DropCardBackInToHand(Card);
		Check(GetSpike().NumIntentsSent == AvIntentSent + 1 && `XCOMHISTORY.GetNumGameStates() == NumStates,
			"client avenger: an order dropped on the hand sends an intent, nothing changed here");
		AvOrdersStep = 4;
		return true;
	case 4:
		class'UR_Intents'.static.FindCardSlot(AvOrdersCard, Owner, SlotIndex);
		if (SlotIndex != INDEX_NONE)
		{
			if (Elapsed - AvOrdersTime > 20)
			{
				Fail("client avenger: the host did not take our order back within 20 s (" $ GetSpike().LastIntentRefusal $ ")");
				AvOrdersStep = 6;
			}
			return true;
		}
		Pass("client avenger: the host took our order back to the hand after " $ int(Elapsed - AvOrdersTime) $ " s");
		AvOrdersStep = 6;
		AvOrdersTime = Elapsed;
		return true;
	case 6:
		// closed with the host's
		if (Screen != none)
		{
			if (Elapsed - AvOrdersTime > 100)
			{
				Fail("client avenger: the orders did not close with the host's within 100 s");
				AvOrdersStep = 9;
				AvClientTime = Elapsed;
				return false;
			}
			return true;
		}
		Pass("client avenger: the orders closed here with the host's");
		AvOrdersStep = 7;
		AvOrdersTime = Elapsed;
		return true;
	case 7:
		// #154: our ADVENT operations, still open under the orders, closed: our game must not open orders of its own
		if (Elapsed - AvOrdersTime < 2)
			return true;
		AvOrdersStep = 8;
		AvOrdersTime = Elapsed;
		if (Check(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAdventOperations') != none, "client avenger: the end of the month's ADVENT operations still open here"))
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAdventOperations').CloseScreen();
		return true;
	case 8:
		if (Elapsed - AvOrdersTime < 3)
			return true;
		if (!Check(Screen == none, "client avenger: closing the ADVENT operations opens no resistance orders here (#154)"))
			Screen.CloseScreen();
		// one our game opens by itself all the same: the player can close it
		XComHQPresentationLayer(PC.Pres).UIStrategyPolicy(true, true);
		Screen = UR_UIStrategyPolicy(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIStrategyPolicy'));
		AvOrdersStep = 5;
		AvOrdersTime = Elapsed;
		Check(Screen != none, "client avenger: resistance orders opened by our own game");
		return true;
	case 5:
		if (Elapsed - AvOrdersTime < 2)
			return true;
		if (Screen != none)
		{
			Screen.CloseScreen();
			Check(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIStrategyPolicy') == none, "client avenger: orders that are not the host's can be closed here (#154)");
		}
		AvOrdersStep = 9;
		AvClientTime = Elapsed;
		return false;
	}
	return true;
}

/// #18: an order of the hand and a free slot it may go in (its faction's, or a wild card slot).
static function bool FindOrderMove(UIStrategyPolicy Screen, out UIStrategyPolicy_Card Card, out UIStrategyPolicy_Card Target)
{
	local XComGameState_ResistanceFaction Faction;
	local int HandIdx, Column, Idx;

	for (HandIdx = 0; HandIdx < Screen.Hand.GetItemCount(); ++HandIdx)
	{
		Card = UIStrategyPolicy_Card(Screen.Hand.GetItem(HandIdx));
		if (Card == none || Card.CardRef.ObjectID == 0 || !Card.CanInspectCard())
			continue;
		for (Column = 0; Column < Screen.Columns.Length; ++Column)
		{
			Faction = Screen.GetColumnFaction(Column);
			if (Faction != none && Faction.GetMyTemplateName() != Card.AssociatedFactionName)
				continue;
			for (Idx = 0; Idx < Screen.Columns[Column].GetItemCount(); ++Idx)
			{
				Target = UIStrategyPolicy_Card(Screen.Columns[Column].GetItem(Idx));
				if (Target != none && !Target.bLocked && Target.CardRef.ObjectID == 0)
					return true;
			}
		}
	}
	Card = none;
	Target = none;
	return false;
}

/// #18: the card of a slot showing this order, none if not shown.
static function UIStrategyPolicy_Card ShownOrder(UIStrategyPolicy Screen, int CardID)
{
	local UIStrategyPolicy_Card Card;
	local int Column, Idx;

	for (Column = 0; Column < Screen.Columns.Length; ++Column)
	{
		for (Idx = 0; Idx < Screen.Columns[Column].GetItemCount(); ++Idx)
		{
			Card = UIStrategyPolicy_Card(Screen.Columns[Column].GetItem(Idx));
			if (Card != none && Card.CardRef.ObjectID == CardID)
				return Card;
		}
	}
	return none;
}

/// -FromAvenger, host: once the player has recruited (its last test), spending supplies is denied; its build refused,
/// allowed again (the settings back as they were).
function HostSpendingTick()
{
	switch (HostSpendStep)
	{
	case 0:
		if (!bHostIntentSetup || class'UIUtilities_Strategy'.static.GetResistanceHQ().Recruits.Length >= HostRecruitsAtSetup)
			return;
		HostRefusedAtDeny = GetSpike().NumIntentsRefused;
		class'UR_Intents'.static.SetRight(class'UR_Intents'.const.CAT_SPEND_SUPPLIES, class'UR_Intents'.const.RIGHT_NONE);
		Info("avenger: the player recruited: spending supplies denied");
		HostSpendStep = 1;
		return;
	case 1:
		if (GetSpike().NumIntentsRefused == HostRefusedAtDeny)
			return;
		class'UR_Intents'.static.SetRight(class'UR_Intents'.const.CAT_SPEND_SUPPLIES, class'UR_Intents'.const.RIGHT_FULL);
		Check(class'UR_Settings'.default.IntentRights == "", "avenger: spending supplies allowed again once the player's build was refused");
		HostSpendStep = 2;
		return;
	}
}

/// Host on its Avenger: the game's staff info (the "engineer unassigned" warning's click) opens, Escape closes it, the
/// Avenger takes input again (playtest: the host stopped answering after one; checked on the Avenger only).
function HostStaffInfoTick(XComPlayerController PC)
{
	local XComGameState_Unit Unit;
	local UIAlert Alert;
	local StateObjectReference Ref;

	if (!bHostIntentSetup || HostStaffInfoStep >= 3 || WaitTime < 8)
		return;
	Alert = UIAlert(PC.Pres.ScreenStack.GetCurrentScreen());
	switch (HostStaffInfoStep)
	{
	case 0:
		if (PC.Pres.ScreenStack.GetCurrentClass() != class'UIFacilityGrid')
			return; // (another screen of the test in front: later)
		foreach class'UIUtilities_Strategy'.static.GetXComHQ().Crew(Ref)
		{
			Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			if (Unit != none && Unit.IsEngineer())
				break;
			Unit = none;
		}
		if (Unit == none)
		{
			Info("avenger: no engineer, the staff info not tested");
			HostStaffInfoStep = 3;
			return;
		}
		`HQPRES.UIStaffInfo(Unit.GetReference());
		HostStaffInfoStep = 1;
		HostStaffInfoTime = Elapsed;
		return;
	case 1:
		if ((Alert == none || Alert.eAlertName != 'eAlert_StaffInfo') && Elapsed - HostStaffInfoTime < 5)
			return;
		if (!Check(Alert != none && Alert.eAlertName == 'eAlert_StaffInfo', "avenger: the staff info opens on top"))
		{
			HostStaffInfoStep = 3;
			return;
		}
		HostStaffInfoName = string(Alert.Name);
		Alert.OnUnrealCommand(class'UIUtilities_Input'.const.FXS_KEY_ESCAPE, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
		HostStaffInfoStep = 2;
		HostStaffInfoTime = Elapsed;
		return;
	case 2:
		if (Elapsed - HostStaffInfoTime < 2)
			return;
		Check(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert') == none && PC.Pres.ScreenStack.GetCurrentClass() == class'UIFacilityGrid'
			&& PC.Pres.ScreenStack.GetCurrentScreen().bIsFocused,
			"avenger: Escape closes the staff info, the Avenger's grid has the input again (" $ PC.Pres.ScreenStack.GetCurrentClass() $ ")");
		Check(GetSpike().HostAlertIds.Find(HostStaffInfoName) == INDEX_NONE, "avenger: the staff info stays the host's, not sent to the players");
		HostStaffInfoStep = 3;
		return;
	}
}

static function int CountGreyedEntries(UIList List)
{
	local int Idx, Count;

	for (Idx = 0; Idx < List.ItemCount; ++Idx)
	{
		if (UIListItemString(List.GetItem(Idx)) != none && UIListItemString(List.GetItem(Idx)).bDisabled)
			++Count;
	}
	return Count;
}

static function XComGameState_Unit FirstEngineer()
{
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;

	foreach class'UIUtilities_Strategy'.static.GetXComHQ().Crew(Ref)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit != none && Unit.IsEngineer())
			return Unit;
	}
	return none;
}

function AvengerLaunchTick()
{
	local XComPlayerController PC;
	local UIAlert Alert;
	local XComGameState_MissionSite Mission, Chosen;
	local UISquadSelect SquadScreen;
	local UISkyrangerArrives ArrivalScreen;
	local string Reason;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (LongMovie)
	{
		HostLongMovieTick(PC);
		return;
	}
	if (AvengerLatecomer && HostAvengerLatecomerTick())
		return;
	HostBondTick(PC);
	// (once the host's Avenger runs: its states would not be added while it loads)
	if (!bHostIntentSetup && AvStep == 0 && WaitTime > 4 && `HQPRES != none && `HQPRES.m_kAvengerHUD != none)
	{
		bHostIntentSetup = true;
		HostSetupIntentTargets();
	}
	if (FormedSquad && !bListedOwners && AvStep == 0 && WaitTime > 4)
	{
		bListedOwners = true;
		Info("formed squad: the soldiers' players in " $ SaveFile $ ": " $ DescribeStoredOwners());
	}
	HostSpendingTick();
	HostOrdersTick(PC);
	HostInstantTick(PC);
	HostCovertTick(PC);
	HostConcurrencyTick();
	HostStaffInfoTick(PC);
	// A player's project may raise its pop-up here (an instant proving ground project: the item received): closed like
	// the host would, so that it does not cover the screens this test opens.
	// (within a few seconds of the intent: an intent without pop-up must not close the alerts that come later)
	if (GetSpike().NumIntentsApplied > HostIntentsSeen)
	{
		HostIntentsSeen = GetSpike().NumIntentsApplied;
		HostIntentTime = PC.WorldInfo.RealTimeSeconds;
	}
	if (HostIntentTime > 0 && PC.WorldInfo.RealTimeSeconds - HostIntentTime < 4 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert') != none)
	{
		Info("avenger: the pop-up of a player's project shown here (" $ UIAlert(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert')).eAlertName $ "), closed");
		PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert').CloseScreen();
	}
	if (AvStep >= 50)
	{
		HostFormedTick(PC);
		return;
	}
	switch (AvStep)
	{
	case 0:
		if (WaitTime < 15)
			return;
		// Level 3: the player opens our Avenger and checks it is read only (AvengerClientTick, then the step 4 spike): give it 100 s.
		if (HostAvengerSince == 0 && class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) > 0)
		{
			HostAvengerSince = Elapsed;
			Pass("avenger: the player got our Avenger (" $ GetSpike().NumStrategyShares $ " share(s))");
			// Level 3, step 4: the crew's first soldier is the player's, it renames it (AvengerClientTick).
			if (CrewSoldier(0) != none)
				class'UR_Ownership'.static.SetPlannedOwner(CrewSoldier(0).ObjectID, 1);
			// And a soldier with a promotion to choose (ranked up here if needed): the player buys an ability.
			GivePromotableSoldier();
			// Soldier bonds: every pair of soldiers without a bond can bond now (the player tests it, HostBondTick).
			PrepareBondCohesion();
		}
		// Reactivity: the player's soldier's customization stays open here while the player renames it (AvengerClientTick).
		if (HostAvengerSince > 0 && HostCustomizeStep == 0 && Elapsed - HostAvengerSince > 2)
		{
			HostCustomizeStep = 1;
			XComHQPresentationLayer(PC.Pres).UIArmory_MainMenu(CrewSoldier(0).GetReference());
		}
		else if (HostCustomizeStep == 1 && Elapsed - HostAvengerSince > 6 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu') != none)
		{
			HostCustomizeStep = 2;
			PC.Pres.UICustomize_Menu(CrewSoldier(0), UIArmory_MainMenu(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu')).ActorPawn);
		}
		// The host's narrative moments (room cinematics, advisors' lines) play on the players' games too.
		if (HostAvengerSince > 0 && !bHostNarrativePlayed && Elapsed - HostAvengerSince > 30)
		{
			bHostNarrativePlayed = true;
			Check(PC.Pres.UINarrative(XComNarrativeMoment(DynamicLoadObject(TEST_NARRATIVE, class'XComNarrativeMoment'))),
				"avenger: we play a narrative moment (" $ TEST_NARRATIVE $ ")");
		}
		// (the player's 3.0 intents take about a minute more: research, market, rooms, staff before its soldiers)
		if (WaitTime < 250 + ConcExtraTime() && (HostAvengerSince == 0 || Elapsed - HostAvengerSince < 200 + ConcExtraTime()))
			return;
		// (3.0's soldier slots and orders came before the player's renaming: waited for, within limits)
		if (!bAvChangesChecked && HostAvengerSince > 0 && CrewSoldier(0) != none && CrewSoldier(0).GetNickName(true) != TEST_NICKNAME
			&& Elapsed - HostAvengerSince < 320 + ConcExtraTime())
			return;
		if (ConcStep > 0 && WaitTime < 600)
			return;
		// the renaming in: the player's forced renaming of ours follows (refused), then its loadout change; the host waits
		// for them (its customization, its barracks: about 45 s) before changing the campaign or leaving for the geoscape (pre-release series of 2026-12-15: checked too early, the
		// player's next changes refused as built on an older campaign)
		if (HostAvengerSince > 0 && !bAvChangesChecked && CrewSoldier(0) != none && CrewSoldier(0).GetNickName(true) == TEST_NICKNAME)
		{
			if (AvRenameSeenTime == 0)
				AvRenameSeenTime = Elapsed;
			if (Elapsed - AvRenameSeenTime < 50 || (GetSpike().NumStrategyRefused == 0 && Elapsed - AvRenameSeenTime < 60))
				return;
		}
		if (HostAvengerSince > 0 && !bAvChangesChecked)
		{
			if (Check(HostCustomizeStep == 2 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UICustomize') != none && PC.Pres.m_kCustomizeManager != none,
				"avenger: the player's soldier's customization is open here"))
			{
				Check(PC.Pres.GetCustomizationUnit().GetNickName(true) == TEST_NICKNAME,
					"avenger: it shows the player's renaming without leaving it (" $ PC.Pres.GetCustomizationUnit().GetNickName(true) $ ")");
				PC.Pres.ScreenStack.GetFirstInstanceOf(class'UICustomize').CloseScreen();
			}
			CheckArmoryLookRefresh(PC, CrewSoldier(0));
			if (PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu') != none)
				PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu').CloseScreen();
			Check(GetSpike().NumStrategyApplied > 0 && GetSpike().NumStrategyRefused > 0 && CrewSoldier(0).GetNickName(true) == TEST_NICKNAME,
				"avenger: the player's change of its soldier was applied (" $ GetSpike().NumStrategyApplied $ "), the one of our soldier refused ("
				$ GetSpike().NumStrategyRefused $ ")");
			Info("avenger: the players' intents run here: " $ GetSpike().NumIntentsApplied $ ", refused: " $ GetSpike().NumIntentsRefused
				$ " (current research " $ (class'UIUtilities_Strategy'.static.GetXComHQ().GetCurrentResearchTech() != none
				? class'UR_Intents'.static.DescribeObject(class'UIUtilities_Strategy'.static.GetXComHQ().GetCurrentResearchTech().ObjectID) : "none") $ ", "
				$ class'UIUtilities_Strategy'.static.GetXComHQ().GetAvailableTechsForResearch().Length $ " research(es) available)");
			bAvChangesChecked = true;
		}
		if (PlotMap != "" && PlotMissionID == 0)
		{
			PlotMissionID = SpawnGuerrillaOp(PlotMap);
			WaitTime = 10; // look again in 5 s
			return;
		}
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
		{
			if (PlotMissionID != 0 && Mission.ObjectID != PlotMissionID)
				continue;
			if (Mission.Available)
				Info("avenger: mission " $ Mission.GetMissionSource().DataName $ " available, can launch: " $ Mission.CanLaunchMission(Reason)
					$ (Reason != "" ? " (" $ Reason $ ")" : "") $ ", map " $ Mission.GeneratedMission.Plot.MapName);
			Reason = "";
			if (Mission.Available && Mission.CanLaunchMission() && (Mission.GetMissionSource().DataName != 'MissionSource_Final') != FinalMission
				&& (Chosen == none || FinalMission))
				Chosen = Mission;
		}
		if (Chosen == none && NumSpawnedMissions < 5)
		{
			// Only story missions (a finished campaign): add a guerrilla op like the game's SpawnMission cheat. Its
			// random situation may forbid the squad (e.g. "sergeants or lower only"): add another one then.
			++NumSpawnedMissions;
			Info("avenger: no ordinary mission on the geoscape, adding a guerrilla op (SpawnMission cheat)");
			SpawnGuerrillaOp();
			WaitTime = 10; // look again in 5 s
			return;
		}
		if (!Check(Chosen != none, "avenger: a mission can be launched from the geoscape"))
		{
			Finish();
			return;
		}
		if (!bAvGeoscapeDone)
		{
			// Level 3: the geoscape is the host's; the player follows it, with our clock (UR_PostMission).
			bAvGeoscapeDone = true;
			AvMissionID = Chosen.ObjectID; // its window is opened on the geoscape (G2)
			Info("avenger: the host goes to the geoscape and lets the time run");
			XComHQPresentationLayer(PC.Pres).UIEnterStrategyMap();
			AvStep = 30;
			NextPhase();
			return;
		}
		AvMissionID = Chosen.ObjectID;
		// #96: the GTS's squad sizes; 0 and III bought, the squad screen has their slots
		CheckSquadSizeUnlocks();
		if (SquadSlots > 0) // (as a mod that changes the squad size, #28)
			class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission += SquadSlots - class'X2StrategyGameRulesetDataStructures'.static.GetMaxSoldiersAllowedOnMission(Chosen);
		AvBaseSlots = class'X2StrategyGameRulesetDataStructures'.static.GetMaxSoldiersAllowedOnMission(Chosen);
		if (!NoBigSquad)
			BuySquadSizeUnlocks();
		Info("avenger: launching " $ Chosen.GetMissionSource().DataName $ " (" $ Chosen.GeneratedMission.Plot.MapName $ ")");
		if (FormedSquad)
		{
			AvStep = 50; // HostFormedTick
			NextPhase();
			return;
		}
		Chosen.SelectSquad();
		AvStep = 1;
		NextPhase();
		return;
	case 1:
		SquadScreen = UISquadSelect(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
		if (SquadScreen == none || WaitTime < 5)
		{
			if (WaitTime > 60)
			{
				Fail("avenger: no squad screen 60 s after selecting the mission");
				Finish();
			}
			return;
		}
		if (!Check(SquadScreen.CanLaunchMission(), "avenger: the squad screen can launch the mission"))
		{
			Finish();
			return;
		}
		// The co-op split of the squad, given like the soldier page's PLAYER entry (UR_UIGiveSoldier.Give).
		Check(SquadScreen.GetChildByName('UR_SquadCoopButton', false) == none, "avenger: no CO-OP SOLDIERS button on the squad screen any more");
		Info("avenger: the squad screen is " $ PathName(SquadScreen.Class) $ ", the game's slot list " $ (SquadScreen.m_kSlotList != none ? string(SquadScreen.m_kSlotList.ItemCount) : "none"));
		CheckSquadItemsSearch("avenger", SquadScreen);
		Check(SlotsLocked(SquadScreen, true, false) && SlotsLocked(SquadScreen, false, true), "avenger: on our squad screen, our slots answer, the other players' are locked");
		CheckBigSquad("avenger", SquadScreen, AvBaseSlots + (class'UR_BiggerMissions'.static.CanGrowSquad(SquadScreen.GetMissionState()) ? 2 : 0));
		CheckSlotsGrouped("avenger", SquadScreen);
		GearTakeOff(SquadScreen);
		AvStep = 10;
		NextPhase();
		return;
	case 30: // on the geoscape: nobody waited for (rule of 2026-12-05); the player comes to look when it wants (after 12 s)
		if (WaitTime < 4)
			return;
		if (!bAvGeoscapeWaitChecked)
		{
			bAvGeoscapeWaitChecked = true;
			Check(XComHQPresentationLayer(PC.Pres).StrategyMap2D.GetChildByName('UR_GeoWait', false) == none,
				"avenger: on the geoscape, the time does not wait for the players");
		}
		if (GetSpike().GeoscapeReadySlots.Find(1) == INDEX_NONE)
		{
			if (WaitTime > 90)
			{
				Fail("avenger: the player did not come to the geoscape within 90 s");
				AvStep = 31;
				NextPhase();
			}
			return;
		}
		Pass("avenger: the player came to the geoscape by itself (" $ int(WaitTime) $ " s)");
		AvStep = 31;
		NextPhase();
		return;
	case 31:
		// An alert (G1, UR_AlertSync): shown here, then closed: the player sees it, then sees it close.
		// (not within the seconds a player's intent closes the alerts here: its pop-up, above)
		if (!bAvAlertShown && WaitTime > 2 && PC.WorldInfo.RealTimeSeconds - HostIntentTime >= 5)
		{
			bAvAlertShown = true;
			Info("avenger: the host gets an alert (force understrength)");
			XComHQPresentationLayer(PC.Pres).UIForceUnderstrength();
		}
		if (bAvAlertShown && !bAvAlertClosed && WaitTime > 14 && UIAlert(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert')) != none)
		{
			bAvAlertClosed = true;
			Info("avenger: the host closes its alert");
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert').CloseScreen();
		}
		// A mission window (G2): opened here like a click on the mission, then closed.
		if (!bAvMissionWindowShown && WaitTime > 17)
		{
			bAvMissionWindowShown = true;
			Info("avenger: the host opens the mission's window");
			XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(AvMissionID)).MissionSelected();
		}
		if (bAvMissionWindowShown && !bAvMissionWindowClosed && WaitTime > 30 && UIMission(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIMission')) != none)
		{
			bAvMissionWindowClosed = true;
			Info("avenger: the host closes the mission's window");
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIMission').CloseScreen();
		}
		// A screen of the end of the month (G4): the ADVENT operations, opened then closed.
		if (!bAvHostScreenShown && WaitTime > 32)
		{
			bAvHostScreenShown = true;
			Info("avenger: the host opens the ADVENT operations");
			OpenModOperations(XComHQPresentationLayer(PC.Pres));
		}
		if (bAvHostScreenShown && !bAvHostScreenClosed && WaitTime > 44 && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAdventOperations') != none)
		{
			bAvHostScreenClosed = true;
			Info("avenger: the host closes the ADVENT operations");
			PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAdventOperations').CloseScreen();
		}
		// The staff info (the "engineer unassigned" warning's click) on the geoscape: opens, Escape closes it, the
		// geoscape takes input again (playtest: the host stopped answering after one)
		// (on top of the geoscape or of the mission window the game opens there by itself, measured)
		if (GeoStaffInfoStep == 0 && WaitTime > 46)
		{
			GeoStaffInfoStep = 1;
			GeoStaffInfoUnder = PC.Pres.ScreenStack.GetCurrentClass().Name;
			if (FirstEngineer() != none)
				`HQPRES.UIStaffInfo(FirstEngineer().GetReference());
		}
		if (GeoStaffInfoStep == 1 && WaitTime > 49)
		{
			GeoStaffInfoStep = 2;
			// (a queued pop-up: the game holds it while the mission window it opens there by itself is up, measured)
			Alert = UIAlert(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert'));
			if (Alert == none && UIMission(PC.Pres.ScreenStack.GetCurrentScreen()) != none)
				Info("avenger: the staff info held by the game under its mission window " $ PC.Pres.ScreenStack.GetCurrentClass());
			else if (Check(Alert != none && Alert.eAlertName == 'eAlert_StaffInfo',
				"avenger: the staff info opens on the geoscape (" $ PC.Pres.ScreenStack.GetCurrentClass() $ " on top)"))
				Alert.OnUnrealCommand(class'UIUtilities_Input'.const.FXS_KEY_ESCAPE, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
		}
		if (GeoStaffInfoStep == 2 && WaitTime > 52)
		{
			GeoStaffInfoStep = 3;
			// (final mission: closing its window, opened by the game on the geoscape, took the host back to the Avenger, measured)
			Check(UIAlert(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAlert')) == none
				&& (PC.Pres.ScreenStack.IsInStack(class'UIStrategyMap') || GeoStaffInfoUnder == 'UIFacilityGrid')
				&& PC.Pres.ScreenStack.GetCurrentClass().Name == GeoStaffInfoUnder
				&& PC.Pres.ScreenStack.GetCurrentScreen().bIsFocused && PC.Pres.ScreenStack.GetCurrentScreen().bIsVisible,
				"avenger: Escape closes the staff info, the screen under it has the input again, shown (" $ PC.Pres.ScreenStack.GetCurrentClass()
				$ " / " $ GeoStaffInfoUnder $ ", focused " $ PC.Pres.ScreenStack.GetCurrentScreen().bIsFocused $ ", visible " $ PC.Pres.ScreenStack.GetCurrentScreen().bIsVisible $ ")");
		}
		if (WaitTime < 54)
		{
			`GAME.GetGeoscape().m_fTimeScale = 1800; // 30 min a second, like a scan
			return;
		}
		`GAME.GetGeoscape().Pause();
		XComHQPresentationLayer(PC.Pres).StrategyMap2D.CloseScreen();
		AvStep = 32;
		NextPhase();
		return;
	case 32: // back on the Avenger: the soldier detail of the player's soldier (greyed here, its "player" button)
		if (WaitTime < 10)
			return;
		// the renamed soldier back to the squad screen's split (not before: the player gives its soldier meanwhile)
		if (class'UR_Ownership'.static.OwnerSlotOf(CrewSoldier(0).ObjectID) != class'UR_Players'.const.HOST_SLOT)
			class'UR_Ownership'.static.SetPlannedOwner(CrewSoldier(0).ObjectID, class'UR_Players'.const.HOST_SLOT);
		if (CrewSoldierOf(1) == none && CrewSoldier(1) != none)
			class'UR_Ownership'.static.SetPlannedOwner(CrewSoldier(1).ObjectID, 1); // (the player dismissed its other one)
		if (!Check(CrewSoldierOf(1) != none, "avenger: the player has a soldier"))
		{
			AvStep = 0;
			WaitTime = 200;
			return;
		}
		XComHQPresentationLayer(PC.Pres).UIArmory_MainMenu(CrewSoldierOf(1).GetReference());
		AvStep = 33;
		NextPhase();
		return;
	case 33:
		if (WaitTime < 4)
			return;
		HostCheckPlayerSoldierDetail(PC);
		AvStep = 0;
		WaitTime = 200;
		return;
	case 10: // plan: one soldier in two to player 2, given like the soldier page's PLAYER entry
		if (WaitTime < 3)
			return;
		CheckGearTakenOff();
		if (SquadSlots > 0)
			FillSquad(UISquadSelect(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect')));
		PlanSquadByGiving();
		if (ModLooks)
			DressSquadInModLooks();
		AvStep = 11;
		NextPhase();
		return;
	case 11:
		// #135: the host changes its own slots while the player looks (playtest of 2026-12-21: its boxes drawn empty)
		if (WaitTime >= 12 + 6 * HostSlotChanges && HostSlotChanges < 6)
			HostChangeOwnSlot(UISquadSelect(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect')));
		if (WaitTime < 50) // the client gets the plan (UR_Plan) and shows it; it sees our squad screen and changes its slots (step 5)
			return;
		// The launch is everyone's READY (UR_SquadReady): ours, then the mission leaves once the player is ready too.
		SquadScreen = UISquadSelect(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
		if (!bHostClickedReady)
		{
			bHostClickedReady = true;
			Check(SquadScreen.GetChildByName('UR_ReadyButton', false) != none && !SquadScreen.LaunchButton.bIsVisible,
				"avenger: the squad screen has a READY button instead of the launch");
			class'UR_SquadReady'.static.ToggleHostReady();
		}
		HostCheckReadyLock(SquadScreen);
		if (!GetSpike().bSquadLaunched)
		{
			if (WaitTime > 170)
			{
				Fail("avenger: the mission did not leave 120 s after our READY (waiting for: " $ UIText(SquadScreen.GetChildByName('UR_ReadyLine', false)).Text $ ")");
				SquadScreen.OnLaunchMission(none);
				AvStep = 2;
				NextPhase();
			}
			return;
		}
		Pass("avenger: everyone ready, the mission left by itself");
		AvStep = 2;
		NextPhase();
		return;
	case 2:
		ArrivalScreen = UISkyrangerArrives(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISkyrangerArrives'));
		if (ArrivalScreen == none && WaitTime > 3)
			CloseHelpWindow(PC.Pres); // a mod's first time help keeps the Skyranger on the Avenger
		if (ArrivalScreen == none && WaitTime > 20)
		{
			// The flight needs the geoscape's time to run (not on the Avenger's view): do what the arrival screen's
			// button does (UISkyrangerArrives.OnLaunchClicked: ConfirmMission).
			Info("avenger: no Skyranger arrival screen after 20 s, confirming the mission directly");
			XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(AvMissionID)).ConfirmMission();
			AvStep = 3;
			NextPhase();
			return;
		}
		if (ArrivalScreen == none || WaitTime < 3)
			return;
		Pass("avenger: the Skyranger reached the mission after " $ int(WaitTime) $ " s");
		Info("avenger: the arrival screen's buttons: '" $ ArrivalScreen.Button1.Text $ "' / '" $ ArrivalScreen.Button2.Text $ "'");
		ArrivalScreen.OnLaunchClicked(none);
		AvStep = 3; // the mission loads: HostTick goes on in it
		NextPhase();
		return;
	}
}

//---------------------------------------------------------------------------------------
// -FormedSquad (#28): a mod's lasting squad, edited, sent away, launched days later
//---------------------------------------------------------------------------------------

/// The mod that has all of this for real (Long War of the Chosen) runs: its own screens instead of the test's.
static function bool HasInfiltrationMod()
{
	return class<UIScreen>(DynamicLoadObject("LW_Overhaul.UIMission_LWLaunchDelayedMission", class'Class', true)) != none;
}

/// Host, instead of AvengerLaunchTick's squad screen steps (AvStep 50 and up), then its mission.
function HostFormedTick(XComPlayerController PC)
{
	local XComHQPresentationLayer Pres;
	local UISquadSelect Squad;
	local UISkyrangerArrives Arrival;
	local UIScreen Top;
	local XComGameState_MissionSite Mission;
	local Object ThisObj;

	ThisObj = self;
	Pres = XComHQPresentationLayer(PC.Pres);
	Squad = UISquadSelect(Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	Mission = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(AvMissionID));
	switch (AvStep)
	{
	case 50: // the owners, then a mod's squad screen that only edits a squad
		PrepareFormedOwners();
		// (not the squad to come: the same soldiers written again are no sign of a mod, UR_FormedSquad)
		SetHQSquad("AUTOTEST: the mission of the squad screen", OtherSoldiers, true);
		Top = Pres.Spawn(HasInfiltrationMod() ? class<UIScreen>(DynamicLoadObject("LW_Overhaul.UIPersonnel_SquadBarracks", class'Class')) : class'UR_TestModScreen', Pres);
		Pres.ScreenStack.Push(Top);
		EditorUnder = Top;
		Pres.UISquadSelect();
		AvStep = 51;
		NextPhase();
		return;
	case 51:
		if (Squad == none || !Squad.bIsInited)
			return;
		if (!HasInfiltrationMod())
			Squad.LaunchButton.OnClickedDelegate = OnTestSaveSquad; // (as the mod does)
		AvStep = 52;
		NextPhase();
		return;
	case 52:
		if (WaitTime < 6)
			return;
		Check(class'UR_ModCompat'.static.IsSquadEditor(Squad), "formed squad: a mod's squad editor is recognised (" $ Squad.Class $ " over " $ EditorUnder.Class $ ")");
		Check(Squad.GetChildByName('UR_ReadyButton', false) == none && Squad.LaunchButton.bIsVisible, "formed squad: the squad editor has no READY, its own button stays");
		Check(!SlotsLocked(Squad, false, true) && GetSpike().HostPostMissionStage != class'UR_PostMission'.const.STAGE_SQUAD && GetSpike().FormedUnits.Length == 0,
			"formed squad: the squad editor locks no slot and does not take the players to a squad screen");
		Squad.CloseScreen();
		Pres.ScreenStack.PopUntil(EditorUnder);
		EditorUnder.CloseScreen();
		AvStep = 53;
		NextPhase();
		return;
	case 53:
		if (WaitTime < 5)
			return;
		Pres.UIEnterStrategyMap(); // (the Skyranger flies there)
		AvStep = 54;
		NextPhase();
		return;
	case 54:
		if (WaitTime < 6)
			return;
		if (!HasInfiltrationMod())
			`XEVENTMGR.RegisterForEvent(ThisObj, 'EnterSquadSelect', OnEnterSquadSelect, ELD_Immediate);
		Mission.ConfirmSelection(); // (as a click on its window: the Skyranger's destination, then the squad screen; not SelectSquad alone, whose flight then never ends)
		AvStep = 55;
		NextPhase();
		return;
	case 55:
		if (WaitTime < 6)
			return;
		`XEVENTMGR.UnRegisterFromEvent(ThisObj, 'EnterSquadSelect');
		if (!Check(Squad != none, "formed squad: the squad screen opens"))
		{
			Finish();
			return;
		}
		if (HasInfiltrationMod())
			FormedSoldiers = GetSpike().FormedUnits;
		CheckFormedSquad(Squad, "at the opening");
		CheckSquadItemsSearch("formed squad", Squad);
		AvStep = HasInfiltrationMod() ? 57 : 56;
		NextPhase();
		return;
	case 56: // the player has tested its slots (ClientSquadTick): another squad picked on the open screen
		if (WaitTime < 50)
			return;
		SetHQSquad("AUTOTEST: another squad picked", OtherSoldiers, false);
		Squad.XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		Squad.UpdateData();
		FormedSoldiers = OtherSoldiers;
		AvStep = 57;
		NextPhase();
		return;
	case 57:
		if (WaitTime < (HasInfiltrationMod() ? 50 : 8))
			return;
		if (!bHostClickedReady)
		{
			bHostClickedReady = true;
			CheckFormedSquad(Squad, HasInfiltrationMod() ? "after the player's changes" : "after another squad picked");
			Check(Squad.GetChildByName('UR_ReadyButton', false) != none && !Squad.LaunchButton.bIsVisible, "formed squad: READY instead of the launch");
			CopySquad(FormedSoldiers);
			class'UR_SquadReady'.static.ToggleHostReady();
		}
		if (!GetSpike().bSquadLaunched)
		{
			if (WaitTime > 120)
			{
				Fail("formed squad: no departure 110 s after our READY");
				Finish();
			}
			return;
		}
		Pass("formed squad: everyone ready, the Skyranger leaves");
		AvStep = 58;
		NextPhase();
		return;
	case 58:
		Arrival = UISkyrangerArrives(Pres.ScreenStack.GetFirstInstanceOf(class'UISkyrangerArrives'));
		if (Arrival == none)
		{
			if (WaitTime > 20)
				CloseHelpWindow(Pres);
			// (this save's final mission opens its window on the geoscape, which stops the time)
			if (WaitTime > 16 && Pres.StrategyMap2D != none)
				`GAME.GetGeoscape().m_fTimeScale = class'XGGeoscape'.const.ONE_MINUTE;
			if (WaitTime > 90)
			{
				Fail("formed squad: the Skyranger did not arrive within 90 s (screens " $ DescribeScreenStack() $ ")");
				Mission.DestinationReached();
			}
			return;
		}
		if (ArrivalSeenTime == 0)
		{
			ArrivalSeenTime = Elapsed;
			Pass("formed squad: the Skyranger arrived after " $ int(WaitTime) $ " s");
			if (!HasInfiltrationMod())
			{
				Arrival.Button1.SetText("INFILTRATE");
				Arrival.Button1.OnClickedDelegate = OnTestInfiltrate;
			}
			return;
		}
		if (Elapsed - ArrivalSeenTime < 8) // (the player reads the choices)
			return;
		Info("formed squad: the arrival's choices told to the players: " $ GetSpike().HostArrivalKey);
		Check(GetSpike().HostArrivalKey != "", "formed squad: the players know the host's choices on the arrival");
		Arrival.Button1.OnClickedDelegate(Arrival.Button1);
		InfiltrationStart = `STRATEGYRULES.GameTime;
		AvStep = 59;
		NextPhase();
		return;
	case 59: // the squad is away: days pass
		if (WaitTime < 6)
			return;
		if (!bCheckedAway)
		{
			bCheckedAway = true;
			Check(!GetSpike().bSquadLaunched && Pres.ScreenStack.GetFirstInstanceOf(class'UISkyrangerArrives') == none && class'UIUtilities_Strategy'.static.GetXComHQ().Squad.Length == 0,
				"formed squad: the squad stays on the spot, the players are free again");
			CheckOwnersKept("once the squad is away");
			if (TwoSquads && FirstMissionID == 0)
			{
				FirstMissionID = AvMissionID;
				FirstSoldiers = FormedSoldiers;
				SpawnGuerrillaOp();
				AvStep = 64;
				NextPhase();
				return;
			}
		}
		Top = Pres.ScreenStack.GetCurrentScreen();
		if (WaitTime < 26)
		{
			if (UIAlert(Top) != none)
				Top.CloseScreen();
			`GAME.GetGeoscape().m_fTimeScale = 2 * 3600; // (even under a mission's window)
			return;
		}
		`GAME.GetGeoscape().Pause();
		if (UIAlert(Top) != none)
		{
			Top.CloseScreen();
			return;
		}
		CheckOwnersKept(class'X2StrategyGameRulesetDataStructures'.static.DifferenceInHours(`STRATEGYRULES.GameTime, InfiltrationStart) $ " game hours later");
		if (!Check(Mission != none && Mission.Available, "formed squad: its mission is still there"))
		{
			Finish();
			return;
		}
		if (FirstMissionID > 0) // (two squads away: the first one's mission is launched)
		{
			AvMissionID = FirstMissionID;
			FormedSoldiers = FirstSoldiers;
			Mission = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(AvMissionID));
			if (!Check(Mission != none && Mission.Available, "formed squad: the first squad's mission is still there"))
			{
				Finish();
				return;
			}
		}
		// (a save made while the squad is away: loaded by another run, its owners listed at AvStep 0)
		Info("formed squad: saving '" $ INFILTRATION_SAVE $ "', the soldiers' players: " $ DescribeStoredOwners());
		`ONLINEEVENTMGR.SetPlayerDescription(INFILTRATION_SAVE);
		`ONLINEEVENTMGR.SaveGame(`AUTOSAVEMGR.GetNextSaveID(), false, false, OnInfiltrationSaved);
		OpenDelayedMission(Pres);
		AvStep = 60;
		NextPhase();
		return;
	case 60: // launched from its window, given up once, launched again
		if (WaitTime < 3)
			return;
		LaunchDelayedMission(Pres);
		if (!Check(class'UR_MissionReady'.static.FindWindow(Pres) != none && !GetSpike().bSquadLaunched, "formed squad: the launch from the mission's window waits for the players"))
		{
			AvStep = 3; // the mission loads
			NextPhase();
			return;
		}
		AvStep = 61;
		NextPhase();
		return;
	case 61:
		if (WaitTime < 6)
			return;
		Check(class'UR_MissionReady'.static.FindWindow(Pres).ReadyButton.Text == class'UR_SquadReady'.default.m_strNotReady && InStr(GetSpike().SquadReadySent, "|") > 0,
			"formed squad: the launch was our READY, the player is waited for (" $ GetSpike().SquadReadySent $ ")");
		class'UR_MissionReady'.static.FindWindow(Pres).OnCancelClicked(none);
		Check(class'UR_MissionReady'.static.FindWindow(Pres) == none && Pres.ScreenStack.GetFirstInstanceOf(class'UIMission') != none, "formed squad: the launch given up, back to the mission's window");
		AvStep = 62;
		NextPhase();
		return;
	case 62:
		if (WaitTime < 6)
			return;
		CheckOwnersKept("before the launch");
		LaunchDelayedMission(Pres);
		AvStep = 63;
		NextPhase();
		return;
	case 63:
		if (!GetSpike().bSquadLaunched)
		{
			if (WaitTime > 60)
			{
				Fail("formed squad: no launch 60 s after ours (" $ GetSpike().SquadReadySent $ ")");
				Finish();
			}
			return;
		}
		if (LeaveAtReady)
			Check(class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) == 0, "formed squad: the player left instead of its READY, the mission starts without it (" $ int(WaitTime) $ " s)");
		else
			Pass("formed squad: everyone ready, the mission starts (" $ int(WaitTime) $ " s)");
		NumPlannedForClient = CountFormedOf(1);
		AvStep = 3; // the mission loads: HostTick goes on in it
		NextPhase();
		return;
	case 64: // TwoSquads: another mission for a second squad
		if (WaitTime < 6)
			return;
		`GAME.GetGeoscape().Pause();
		Top = Pres.ScreenStack.GetCurrentScreen();
		if (UIAlert(Top) != none || UIMission(Top) != none || UITutorialBox(Top) != none)
		{
			Top.CloseScreen();
			return;
		}
		Mission = FindOtherMission(FirstMissionID);
		if (Mission == none)
		{
			if (++NumSecondTries > 5)
			{
				Fail("formed squad: no mission for a second squad");
				Finish();
				return;
			}
			SpawnGuerrillaOp();
			NextPhase();
			return;
		}
		AvMissionID = Mission.ObjectID;
		Info("formed squad: a second squad for " $ Mission.GetMissionSource().DataName);
		Mission.ConfirmSelection();
		AvStep = 65;
		NextPhase();
		return;
	case 65:
		if (WaitTime < 6)
			return;
		if (!Check(Squad != none, "formed squad: the squad screen opens for the second squad"))
		{
			Finish();
			return;
		}
		PickSecondSquad();
		SetHQSquad("AUTOTEST: the second squad", FormedSoldiers, false);
		Squad.XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		Squad.UpdateData();
		AvStep = 66;
		NextPhase();
		return;
	case 66:
		if (WaitTime < 10)
			return;
		if (!bSecondReady)
		{
			bSecondReady = true;
			CheckFormedSquad(Squad, "for the second squad");
			class'UR_SquadReady'.static.ToggleHostReady();
		}
		if (!GetSpike().bSquadLaunched)
		{
			if (WaitTime > 90)
			{
				Fail("formed squad: no departure of the second squad 80 s after our READY");
				Finish();
			}
			return;
		}
		Pass("formed squad: the second squad leaves");
		ArrivalSeenTime = 0;
		bCheckedAway = false;
		AvStep = 58;
		NextPhase();
		return;
	}
}

/// TwoSquads: a mission a squad can be sent to, other than the first squad's.
static function XComGameState_MissionSite FindOtherMission(int OtherThanID)
{
	local XComGameState_MissionSite Mission;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		if (Mission.ObjectID != OtherThanID && Mission.Available && Mission.CanLaunchMission() && Mission.GetMissionSource().DataName != 'MissionSource_Final')
			return Mission;
	}
	return none;
}

/// TwoSquads: three soldiers who stayed.
function PickSecondSquad()
{
	local array<XComGameState_Unit> Units;
	local XComGameState_Unit Unit;

	FormedSoldiers.Length = 0;
	GetCrewUnits(Units);
	foreach Units(Unit)
	{
		if (FormedSoldiers.Length < 3 && Unit.IsSoldier() && Unit.CanGoOnMission() && FirstSoldiers.Find(Unit.ObjectID) == INDEX_NONE)
			FormedSoldiers.AddItem(Unit.ObjectID);
	}
}

/// The owners (three in four to the player, the second to a player who is not there), the squads of the test.
function PrepareFormedOwners()
{
	local array<XComGameState_Unit> Units;
	local XComGameState_Unit Unit;
	local array<int> UnitIDs;
	local array<string> PlayerIds;
	local int Idx;

	Idx = 0;
	GetCrewUnits(Units);
	foreach Units(Unit)
	{
		if (!Unit.IsSoldier() || !Unit.CanGoOnMission())
			continue;
		if (FormedSoldiers.Length < 4)
			FormedSoldiers.AddItem(Unit.ObjectID);
		else if (OtherSoldiers.Length < 3)
			OtherSoldiers.AddItem(Unit.ObjectID);
		UnitIDs.AddItem(Unit.ObjectID);
		PlayerIds.AddItem(Idx == 1 ? ABSENT_PLAYER_ID : (Idx % 4 == 1 ? "" : GetSpike().PlayerIds[1]));
		++Idx;
	}
	if (OtherSoldiers.Length > 0)
		OtherSoldiers.AddItem(FormedSoldiers[1]); // (the absent player's soldier goes on the mission)
	AbsentUnit = FormedSoldiers[1];
	class'UR_Ownership'.static.StorePlannedPlayers(UnitIDs, PlayerIds);
	Check(FormedSoldiers.Length == 4 && OtherSoldiers.Length > 1, "formed squad: soldiers for two squads (" $ Idx $ ")");
	Check(class'UR_Ownership'.static.OwnerSlotOf(AbsentUnit) == class'UR_Players'.const.HOST_SLOT, "formed squad: the soldier of a player who is not there is ours to play");
	OwnersBefore = DescribeStoredOwners();
}

/// Every soldier's player id, as stored in the campaign.
static function string DescribeStoredOwners()
{
	local array<XComGameState_Unit> Units;
	local XComGameState_Unit Unit;
	local string Text;

	GetCrewUnits(Units);
	foreach Units(Unit)
	{
		if (Unit.IsSoldier())
			Text $= Unit.ObjectID $ "=" $ class'UR_Ownership'.static.GetStoredPlayerId(Unit) $ " ";
	}
	return Text;
}

/// (a new recruit adds an entry: the soldiers of before are looked for one by one)
function CheckOwnersKept(string When)
{
	local array<string> Entries;
	local string Now, Entry;
	local int NumLost;

	Now = " " $ DescribeStoredOwners();
	ParseStringIntoArray(OwnersBefore, Entries, " ", true);
	foreach Entries(Entry)
	{
		if (InStr(Now, " " $ Entry $ " ") == INDEX_NONE)
			++NumLost;
	}
	Check(Entries.Length > 0 && NumLost == 0, "formed squad: the soldiers keep their players " $ When $ " (" $ NumLost $ " of " $ Entries.Length $ " lost)");
}

/// The squad of the campaign's HQ written as a mod would, its mission too if bMission.
function SetHQSquad(string Change, array<int> UnitIDs, bool bMission)
{
	local XComGameState NewGameState;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState(Change);
	WriteSquad(NewGameState, UnitIDs, bMission);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
}

function WriteSquad(XComGameState NewGameState, array<int> UnitIDs, bool bMission)
{
	local XComGameState_HeadquartersXCom HQ;
	local int Idx;

	HQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID));
	HQ.Squad.Length = 0;
	HQ.Squad.Length = UnitIDs.Length;
	for (Idx = 0; Idx < UnitIDs.Length; ++Idx)
		HQ.Squad[Idx].ObjectID = UnitIDs[Idx];
	if (bMission)
		HQ.MissionRef.ObjectID = AvMissionID;
}

function EventListenerReturn OnEnterSquadSelect(Object EventData, Object EventSource, XComGameState GameState, name EventID, Object CallbackData)
{
	WriteSquad(GameState, FormedSoldiers, false);
	return ELR_NoInterrupt;
}

function OnInfiltrationSaved(bool bWasSuccessful)
{
	Check(bWasSuccessful, "formed squad: the campaign saved while the squad is away");
}

function OnTestSaveSquad(UIButton Button)
{
}

/// The squad left on the spot, the Skyranger back, as the mod's own click.
function OnTestInfiltrate(UIButton Button)
{
	local array<int> NoUnits;

	NoUnits.Length = 0;
	XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(AvMissionID)).InteractionComplete(true);
	Button.Screen.CloseScreen();
	SetHQSquad("AUTOTEST: the squad infiltrates", NoUnits, false);
}

/// The window of the mission the squad waits at: the mod's, else the test's.
function OpenDelayedMission(XComHQPresentationLayer Pres)
{
	local UIMission Window;

	Window = UIMission(Pres.Spawn(HasInfiltrationMod() ? class<UIScreen>(DynamicLoadObject("LW_Overhaul.UIMission_LWLaunchDelayedMission", class'Class')) : class'UR_TestModMission', Pres));
	Window.MissionRef.ObjectID = AvMissionID;
	Window.bInstantInterp = false;
	Pres.ScreenStack.Push(Window);
}

function LaunchDelayedMission(XComHQPresentationLayer Pres)
{
	local UIMission Window;

	Window = UIMission(Pres.ScreenStack.GetFirstInstanceOf(class'UIMission'));
	Info("formed squad: the host launches from " $ (Window != none ? string(Window.Class) : "no window"));
	if (HasInfiltrationMod())
	{
		Window.ConfirmButton.OnClickedDelegate(Window.ConfirmButton);
		return;
	}
	SetHQSquad("AUTOTEST: the squad on the spot", FormedSoldiers, true);
	XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(AvMissionID)).ConfirmMission();
}

static function CopySquad(out array<int> UnitIDs)
{
	local StateObjectReference Ref;

	UnitIDs.Length = 0;
	foreach class'UIUtilities_Strategy'.static.GetXComHQ().Squad(Ref)
	{
		if (Ref.ObjectID > 0)
			UnitIDs.AddItem(Ref.ObjectID);
	}
}

function int CountFormedOf(int Slot)
{
	local int Idx, Count;

	for (Idx = 0; Idx < FormedSoldiers.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.OwnerSlotOf(FormedSoldiers[Idx]) == Slot)
			++Count;
	}
	return Count;
}

/// Host's squad screen: nobody of the formed squad lost, each slot its soldier's player's, the free ones to the player with the fewest.
function CheckFormedSquad(UISquadSelect Squad, string When)
{
	local array<int> InSquad, Places;
	local int Idx, NumLost, NumWrong, NumFormedClient;
	local string Owners;

	CopySquad(InSquad);
	for (Idx = 0; Idx < FormedSoldiers.Length; ++Idx)
	{
		if (InSquad.Find(FormedSoldiers[Idx]) == INDEX_NONE)
			++NumLost;
	}
	Check(FormedSoldiers.Length > 0 && NumLost == 0, "formed squad: nobody taken out of it " $ When $ " (" $ FormedSoldiers.Length $ " soldiers, " $ NumLost $ " lost)");
	NumWrong = CountWrongSlotOwners(Squad, Owners);
	Check(GetSpike().SquadOwners.Length == Squad.SoldierSlotCount && NumWrong == 0, "formed squad: each slot is its soldier's player's " $ When $ " (slot:player=soldier's:" $ Owners $ ")");
	Places.Length = 2;
	for (Idx = 0; Idx < Squad.SoldierSlotCount; ++Idx)
		++Places[Min(1, class'UR_Ownership'.static.SquadSlotOwner(Idx, Squad.SoldierSlotCount))];
	NumFormedClient = CountFormedOf(1);
	Check(Places[1] == Max(NumFormedClient, Min(Squad.SoldierSlotCount / 2, Squad.SoldierSlotCount - (FormedSoldiers.Length - NumFormedClient))),
		"formed squad: the free slots go to the player with the fewest places " $ When $ " (ours " $ Places[0] $ ", player 2 " $ Places[1] $ ")");
	Check(SlotsLocked(Squad, true, false) && SlotsLocked(Squad, false, true), "formed squad: our slots answer, the player's are locked " $ When);
}

static function int CountWrongSlotOwners(UISquadSelect Squad, out string Owners)
{
	local XComGameState_HeadquartersXCom HQ;
	local int Slot, Owner, UnitID, NumWrong;

	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	for (Slot = 0; Slot < Squad.SoldierSlotCount; ++Slot)
	{
		UnitID = Slot < HQ.Squad.Length ? HQ.Squad[Slot].ObjectID : 0;
		Owner = class'UR_Ownership'.static.SquadSlotOwner(Slot, Squad.SoldierSlotCount);
		Owners $= " " $ Slot $ ":" $ Owner $ "=" $ (UnitID > 0 ? string(class'UR_Ownership'.static.OwnerSlotOf(UnitID)) : "-");
		if (UnitID > 0 && class'UR_Ownership'.static.OwnerSlotOf(UnitID) != Owner)
			++NumWrong;
	}
	return NumWrong;
}

/// TwoSquads: the squad screen again, once the first squad left: our READY.
function ClientSecondSquadTick(UR_UISquadSelect Squad)
{
	local UIButton Ready;

	if (Squad == none || !Squad.bIsVisible)
	{
		bClientSquadGone = bClientSquadGone || (DepartureSeenTime > 0 && Squad == none);
		ClientSecondSquadTime = 0;
		return;
	}
	if (!bClientSquadGone)
		return;
	if (ClientSecondSquadTime == 0)
		ClientSecondSquadTime = Elapsed;
	if (Elapsed - ClientSecondSquadTime < 25)
		return;
	ClientSecondSquadTime = -1;
	Ready = UIButton(Squad.GetChildByName('UR_ReadyButton', false));
	if (Check(Ready != none && Ready.bIsVisible && !Ready.IsDisabled, "client avenger: our READY for a second squad"))
		Ready.OnClickedDelegate(Ready);
}

/// Client, any run: the formed squad's slots, the arrival's choices, the window of a mission launched without the squad screen.
function ClientFormedTick(XComPlayerController PC)
{
	local UR_UISquadSelect Squad;
	local UR_UIWaitLaunch WaitLaunch;
	local UR_UIMissionReady Window;
	local string Key, Owners;
	local int NumWrong;

	Squad = UR_UISquadSelect(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	if (Squad != none && Squad.bIsVisible && GetSpike().SquadOwners.Length > 0)
	{
		Key = GetSpike().ClientSquadKey $ "|" $ class'UR_Ownership'.static.JoinSlots(GetSpike().SquadOwners);
		if (Key != ClientFormedKey)
		{
			ClientFormedKey = Key;
			ClientFormedTime = Elapsed;
			bClientFormedChecked = false;
		}
		else if (!bClientFormedChecked && Elapsed - ClientFormedTime > 5)
		{
			bClientFormedChecked = true;
			NumWrong = CountWrongSlotOwners(Squad, Owners);
			Check(NumWrong == 0, "client avenger: a mod's squad, each slot its soldier's player's (slot:player=soldier's:" $ Owners $ ")");
		}
	}
	if (TwoSquads && ClientSecondSquadTime >= 0)
		ClientSecondSquadTick(Squad);
	WaitLaunch = UR_UIWaitLaunch(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UR_UIWaitLaunch'));
	if (!bClientArrivalSeen && WaitLaunch != none && WaitLaunch.Arrival.HtmlText != "")
	{
		bClientArrivalSeen = true;
		Pass("client avenger: the Skyranger's arrival and the host's choices shown, view only (" $ WaitLaunch.Arrival.HtmlText $ ")");
	}
	Window = class'UR_MissionReady'.static.FindWindow(XComHQPresentationLayer(PC.Pres));
	if (Window == none)
	{
		if (ClientLaunchStep == 1)
		{
			ClientLaunchStep = 2;
			Pass("client avenger: the host gave up its launch, the window closed here");
		}
		return;
	}
	if (ClientLaunchStep == 0)
	{
		ClientLaunchStep = 1;
		Check(WaitLaunch == none, "client avenger: the host launches the mission the squad waits at, our READY asked");
	}
	if (ClientLaunchStep == 2)
	{
		ClientLaunchStep = 3;
		ClientLaunchTime = Elapsed;
	}
	if (ClientLaunchStep == 3 && Elapsed - ClientLaunchTime > 5)
	{
		ClientLaunchStep = 4;
		if (LeaveAtReady)
		{
			Pass("client avenger: leaving instead of our READY");
			Finish(); // (it leaves the session)
			return;
		}
		Check(Window.ReadyButton.bIsVisible && Window.CancelButton == none && Window.Line.HtmlText != "", "client avenger: who is waited for, our READY, no way to give up the launch (" $ Window.Line.HtmlText $ ")");
		Window.OnReadyClicked(Window.ReadyButton);
	}
}

/// -SquadSlots: a soldier in every empty slot, as a player clicks.
function FillSquad(UISquadSelect Screen)
{
	local array<XComGameState_Unit> Units;
	local XComGameState_Unit Unit;
	local int Slot, NumFilled;

	GetCrewUnits(Units);
	for (Slot = 0; Slot < Screen.SoldierSlotCount; ++Slot)
	{
		if (Slot < Screen.XComHQ.Squad.Length && Screen.XComHQ.Squad[Slot].ObjectID > 0)
		{
			++NumFilled;
			continue;
		}
		foreach Units(Unit)
		{
			if (!Unit.IsSoldier() || !Unit.CanGoOnMission() || Screen.XComHQ.Squad.Find('ObjectID', Unit.ObjectID) != INDEX_NONE)
				continue;
			Screen.m_iSelectedSlot = Slot;
			Screen.ChangeSlot(Unit.GetReference());
			++NumFilled;
			break;
		}
	}
	Check(NumFilled == SquadSlots, "avenger: a soldier in each of the " $ SquadSlots $ " slots (" $ NumFilled $ ")");
}

/// -SquadSlots, in the mission: the whole squad is there, each soldier alone on its tile, on the ground.
function CheckSquadOnMap(string Who)
{
	local array<XComGameState_Unit> Units;
	local array<string> Tiles;
	local string Tile;
	local TTile FloorTile;
	local vector Position;
	local int Idx, NumWrong;

	if (SquadSlots <= 0)
		return;
	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		Tile = Units[Idx].TileLocation.X $ "," $ Units[Idx].TileLocation.Y $ "," $ Units[Idx].TileLocation.Z;
		Position = `XWORLD.GetPositionFromTileCoordinates(Units[Idx].TileLocation);
		if (Tiles.Find(Tile) != INDEX_NONE || !`XWORLD.GetFloorTileForPosition(Position, FloorTile) || Units[Idx].GetVisualizer() == none)
			++NumWrong;
		Tiles.AddItem(Tile);
	}
	JoinArray(Tiles, Tile, " ");
	Check(Units.Length == SquadSlots && NumWrong == 0, Who $ ": the squad of " $ SquadSlots $ " on the map, each soldier on its own tile (" $ Units.Length $ ", " $ NumWrong $ " wrong: " $ Tile $ ")");
}

/// #135: one of the host's own slots emptied, then its soldier put back (every other call), as a player clicks.
function HostChangeOwnSlot(UISquadSelect Screen)
{
	local int Idx;

	++HostSlotChanges;
	if (Screen == none)
		return;
	for (Idx = 0; Idx < Screen.XComHQ.Squad.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.SquadSlotOwner(Idx, Screen.SoldierSlotCount) == 0 && (HostSlotUnit.ObjectID > 0 ? Idx == HostSlotIndex : Screen.XComHQ.Squad[Idx].ObjectID > 0))
			break;
	}
	if (Idx >= Screen.XComHQ.Squad.Length)
		return;
	Screen.m_iSelectedSlot = Idx;
	if (HostSlotUnit.ObjectID > 0)
	{
		Info("avenger: the host puts its soldier back in slot " $ Idx);
		Screen.ChangeSlot(HostSlotUnit);
		HostSlotUnit.ObjectID = 0;
		return;
	}
	HostSlotIndex = Idx;
	HostSlotUnit = Screen.XComHQ.Squad[Idx];
	Info("avenger: the host empties its slot " $ Idx);
	Screen.ChangeSlot();
}

/// -FromAvenger, squad screen: the Co-op screen (planning mode) lists the squad; its soldiers go round the players, player 2
/// first, then the next players, then the host (2 players: one in two to player 2).
function PlanSquadByGiving()
{
	local array<XComGameState_Unit> Units;
	local array<int> Slots;
	local int Idx, NumWrong, Wanted, Slot;

	class'UR_Ownership'.static.GetSquadUnits(Units);
	// player 2, the next players, the host last (a soldier given earlier, e.g. for the promotion test on the Avenger, may
	// be in the squad: it goes to its turn's player)
	for (Slot = 1; Slot < GetSpike().PlayerStates.Length; ++Slot)
	{
		if (GetSpike().PlayerStates[Slot] != class'UR_Players'.const.STATE_EMPTY)
			Slots.AddItem(Slot);
	}
	Slots.AddItem(class'UR_Players'.const.HOST_SLOT);
	NumPlannedForClient = 0;
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		Wanted = Slots[Idx % Slots.Length];
		if (class'UR_Ownership'.static.GetPlannedOwner(Units[Idx].ObjectID) != Wanted)
			class'UR_UIGiveSoldier'.static.Give(Units[Idx].ObjectID, Wanted);
		if (class'UR_Ownership'.static.GetPlannedOwner(Units[Idx].ObjectID) != Wanted)
			++NumWrong;
		else if (Wanted == 1)
			++NumPlannedForClient;
	}
	Check(Units.Length > 0 && NumWrong == 0, "avenger: the squad's " $ Units.Length $ " soldier(s) shared between the " $ Slots.Length $ " players ("
		$ NumPlannedForClient $ " to player 2)");
	// Level 3, step 3: the plan is kept in the campaign, on the soldiers (unit values of the base game).
	Check(CountStoredFor(Units, GetSpike().PlayerIds[1]) == NumPlannedForClient,
		"avenger: the plan is stored on the soldiers, in the campaign (" $ CountStoredFor(Units, GetSpike().PlayerIds[1]) $ " with player 2's id)");
}

/// An action the host refuses: an ability that does not exist.
static function SendUnknownAction(int UnitID)
{
	local array<byte> Params;
	local array<TTile> NoTiles;

	class'UR_Actions'.static.AddInt(-1, Params); // ability
	class'UR_Actions'.static.AddInt(UnitID, Params);
	class'UR_Actions'.static.AddInt(0, Params); // target, other targets, locations
	class'UR_Actions'.static.AddInt(0, Params);
	class'UR_Actions'.static.AddInt(0, Params);
	NoTiles.Length = 0;
	class'UR_Actions'.static.AddTiles(NoTiles, Params); // path, waypoints
	class'UR_Actions'.static.AddTiles(NoTiles, Params);
	class'UR_Players'.static.SendToHost(class'UR_Actions'.const.CMD_ACTION, Params);
}

/// What makes the game ignore a click on an ability (UITacticalHUD_AbilityContainer.DirectConfirmAbility, SetAbilityByIndex).
static function string DescribeRefusedClick(XComTacticalController PC, UITacticalHUD HUD, int Index)
{
	local XGUnit Active;
	local GameRulesCache_Unit UnitCache;

	Active = PC.GetActiveUnit();
	`TACTICALRULES.GetGameRulesCache_Unit(PC.GetActiveUnitStateRef(), UnitCache);
	return "input " $ PC.GetInputState() $ ", actions " $ UnitCache.AvailableActions.Length $ ", mouse's ability " $ HUD.m_kAbilityHUD.m_iMouseTargetedAbilityIndex
		$ ", top screen " $ PC.Pres.ScreenStack.GetCurrentScreen() $ ", HUD visible " $ HUD.bIsVisible $ ", visualizer busy " $ class'XComGameStateVisualizationMgr'.static.VisualizerBusy()
		$ ", blocking " $ `XCOMVISUALIZATIONMGR.VisualizerBlockingAbilityActivation() $ ", soldier " $ (Active != none ? Active.ObjectID : 0)
		$ " moving " $ (Active != none && Active.m_bIsMoving) $ ", ability " $ Index $ " of " $ HUD.m_kAbilityHUD.m_arrAbilities.Length
		$ " (" $ HUD.m_kMouseControls.CommandAbilities.Length $ " commands), current " $ HUD.m_kAbilityHUD.m_iCurrentIndex;
}

/// Client: the cursor put near the soldier, then its move (step 2).
function StartMoveTest(XComTacticalController PC, XComGameState_Unit Unit)
{
	StartTile = Unit.TileLocation;
	if (!PointCursorNear(PC, Unit))
	{
		Abort("no reachable tile found near " $ Unit.GetFullName());
		return;
	}
	GotoStep(2);
}

/// -MindControl (#127), host, once the players are in the mission: an alien mind-controls one of the host's soldiers the
/// way the Community Highlander does it in a multiplayer game (UR_TestMindControlEffect: the game does not move it to the
/// alien's group, UR_MindControl must). No XCOM turn may be skipped (the alien AI ended every one); the next XCOM turn,
/// the control ends and the soldier is back in the XCOM group, with its action points.
/// #111: a mission with something to hack (the hacking save): Pair Programming bought, and another Specialist put next
/// to the first one able to hack (state and pawn, before the share), its help tested by the client.
function BuyPairProgrammingForHack()
{
	local array<XComGameState_Unit> Units;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Helper;
	local XComWorldData World;
	local TTile Tile, FloorTile;
	local array<TTile> Path;
	local XGUnit HackerPawn;
	local vector Position;
	local int Idx, HelperIdx, DX, DY;

	if (class'UR_HackAssist'.static.HasPairProgramming())
		return;
	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length && !CanHackNow(Units[Idx]); ++Idx)
	{
	}
	if (Idx >= Units.Length)
		return;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: Pair Programming bought");
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID));
	XComHQ.AddSoldierUnlockTemplate(NewGameState, X2SoldierUnlockTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager()
		.FindStrategyElementTemplate(class'UR_HackAssist'.const.PAIR_PROGRAMMING)), true);
	// another Specialist next to the hacker, on a free floor tile (one the hacker could step onto)
	World = class'XComWorldData'.static.GetWorldData();
	HackerPawn = XGUnit(Units[Idx].GetVisualizer());
	for (HelperIdx = 0; HelperIdx < Units.Length; ++HelperIdx)
	{
		if (HelperIdx == Idx || Units[HelperIdx].GetSoldierClassTemplateName() != class'UR_HackAssist'.const.SPECIALIST_CLASS)
			continue;
		for (DX = -1; DX <= 1 && Helper == none; ++DX)
		{
			for (DY = -1; DY <= 1 && Helper == none; ++DY)
			{
				Tile = Units[Idx].TileLocation;
				Tile.X += DX;
				Tile.Y += DY;
				Position = World.GetPositionFromTileCoordinates(Tile);
				if ((DX == 0 && DY == 0) || !World.GetFloorTileForPosition(Position, FloorTile) || !class'UR_Pings'.static.IsNear(FloorTile, Units[Idx].TileLocation)
					|| HackerPawn == none || HackerPawn.m_kReachableTilesCache == none || !HackerPawn.m_kReachableTilesCache.BuildPathToTile(FloorTile, Path) || Path.Length < 2)
					continue;
				Helper = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Units[HelperIdx].ObjectID));
				Position = World.GetPositionFromTileCoordinates(FloorTile);
				Helper.SetVisibilityLocationFromVector(Position);
			}
		}
		break;
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	if (Helper != none)
		Helper.SyncVisualizer();
	Check(class'UR_HackAssist'.static.HasPairProgramming(), "host: Pair Programming bought for the hacking test");
	Check(Helper != none, "host: a Specialist put next to " $ Units[Idx].GetFullName() $ " for the hacking test" $ (Helper != none ? " (" $ Helper.GetFullName() $ ")" : ""));
}

function HostMindControlTick()
{
	local XComGameState_Unit Unit, Alien;
	local int TurnIndex;

	switch (MCStep)
	{
	case 0:
		if (class'UR_TurnSync'.static.CheckXComTurn() != "" || !class'XComGameStateVisualizationMgr'.static.VisualizerIdleAndUpToDateWithHistory())
			return;
		Unit = PickMindControlTarget();
		Alien = PickMindController();
		if (Unit == none || Alien == none)
		{
			Info("mind control: no host soldier or no alien to test it with");
			MCStep = 9;
			return;
		}
		MCUnitID = Unit.ObjectID;
		MCAlienID = Alien.ObjectID;
		MCTurnIndex = class'UR_TurnSync'.static.FindTurnBegin(-1, true);
		MCIndex = `XCOMHISTORY.GetCurrentHistoryIndex();
		if (!Check(ApplyTestMindControl(Unit, Alien) == 'AA_Success', "mind control: " $ Unit.GetFullName() $ " mind-controlled by "
			$ Alien.GetMyTemplateName() $ " (the Highlander's way in multiplayer)"))
		{
			MCStep = 9;
			return;
		}
		Unit = GetUnitState(MCUnitID);
		Check(Unit.GetTeam() == eTeam_Alien && class'UR_MindControl'.static.IsInGroupOf(Unit, GetUnitState(MCAlienID)) && !IsInXComGroup(Unit),
			"mind control: the soldier is on the aliens' team, moved from the XCOM group to its controller's (" $ DescribeGroup(Unit) $ ")");
		MCStep = 1;
		MCTime = Elapsed;
		return;
	case 1:
		if (Elapsed - MCTime < 8)
			return;
		if (bHostEndedTurn)
			Info("mind control: the turn was ended by the players meanwhile, no check of the turn it began in");
		else
			Check(CountXComSkips(MCIndex) == 0 && class'UR_TurnSync'.static.FindTurnBegin(-1, true) == MCTurnIndex,
				"mind control: the XCOM turn goes on (" $ CountXComSkips(MCIndex) $ " end(s) of an XCOM turn since)");
		MCStep = 2;
		return;
	case 2:
		// The next XCOM turn, the one the alien AI ended at once (#127)
		TurnIndex = class'UR_TurnSync'.static.FindTurnBegin(-1, true);
		if (TurnIndex <= MCTurnIndex)
			return;
		MCNewTurnIndex = TurnIndex;
		MCTime = Elapsed;
		MCStep = 3;
		return;
	case 3:
		if (Elapsed - MCTime < 8)
			return;
		Unit = GetUnitState(MCUnitID);
		if (!Check(Unit.IsAlive() && Unit.GetTeam() == eTeam_Alien, "mind control: the soldier is alive and still controlled at the next XCOM turn ("
			$ Unit.GetCurrentStat(eStat_HP) $ " HP, " $ TeamName(Unit.GetTeam()) $ ")"))
		{
			MCStep = 9;
			return;
		}
		Check(CountXComSkips(MCNewTurnIndex) == 0 && class'UR_TurnSync'.static.CheckXComTurn() == "",
			"mind control: the next XCOM turn is not skipped, 8 s after it began (" $ CountXComSkips(MCNewTurnIndex) $ " end(s) since)");
		MCStep = 5;
		return;
	case 5:
		// The release once player 2's turn steps are over (it leaves to reconnect): it may be shooting at the soldier,
		// an enemy until then (a target no longer valid after it)
		if (Player2Losses == 0 && Elapsed - MCTime < 90)
			return;
		Unit = GetUnitState(MCUnitID);
		if (!RemoveTestMindControl(Unit))
			Info("mind control: the control already ended by itself");
		Unit = GetUnitState(MCUnitID);
		Check(Unit.GetTeam() == eTeam_XCom && IsInXComGroup(Unit) && Unit.ActionPoints.Length > 0,
			"mind control ended: the soldier is back in the XCOM group, with its action points (" $ DescribeGroup(Unit) $ ", "
			$ Unit.ActionPoints.Length $ " points)");
		MCStep = 4;
		MCTime = Elapsed;
		return;
	case 4:
		if (Elapsed - MCTime < 8)
			return;
		Check(CountXComSkips(MCNewTurnIndex) == 0 && class'UR_TurnSync'.static.CheckXComTurn() == "",
			"mind control ended: the XCOM turn goes on (" $ CountXComSkips(MCNewTurnIndex) $ " end(s) since)");
		MCStep = 9;
		return;
	}
}

/// A host soldier, not the selected one (the scenario's checks use it).
static function XComGameState_Unit PickMindControlTarget()
{
	local array<XComGameState_Unit> Units;
	local XComGameState_Unit Picked;
	local int Idx;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID) == class'UR_Players'.const.HOST_SLOT && Units[Idx].IsSoldier())
			Picked = Units[Idx];
	}
	return Picked;
}

/// A living alien in play.
static function XComGameState_Unit PickMindController()
{
	local XComGameState_Unit Unit;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() == eTeam_Alien && Unit.IsAlive() && !Unit.bRemovedFromPlay && !Unit.GetMyTemplate().bIsCosmetic)
			return Unit;
	}
	return none;
}

/// Mindspin's mind control, applied in an ability game state whose source is the alien (no such ability: nothing to
/// visualize), with the Highlander's multiplayer behaviour (UR_TestMindControlEffect).
static function name ApplyTestMindControl(XComGameState_Unit Unit, XComGameState_Unit Alien)
{
	local X2AbilityTemplate Template;
	local XComGameStateContext_Ability Context;
	local XComGameState NewGameState;
	local XComGameState_Unit Target;
	local EffectAppliedData Data;
	local UR_TestMindControlEffect Effect;
	local name Result;
	local int Idx;

	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate('Mindspin');
	for (Idx = 0; Idx < Template.AbilityTargetEffects.Length && X2Effect_MindControl(Template.AbilityTargetEffects[Idx]) == none; ++Idx) {}
	if (Idx >= Template.AbilityTargetEffects.Length)
		return 'AA_NoMindspin';
	Context = XComGameStateContext_Ability(class'XComGameStateContext_Ability'.static.CreateXComGameStateContext());
	Context.InputContext.AbilityTemplateName = 'URTestMindControl';
	Context.InputContext.SourceObject = Alien.GetReference();
	Context.InputContext.PrimaryTarget = Unit.GetReference();
	NewGameState = `XCOMHISTORY.CreateNewGameState(true, Context);
	Data.PlayerStateObjectRef = Alien.ControllingPlayer;
	Data.SourceStateObjectRef = Alien.GetReference();
	Data.TargetStateObjectRef = Unit.GetReference();
	Data.AbilityInputContext = Context.InputContext;
	Data.EffectRef.SourceTemplateName = 'Mindspin';
	Data.EffectRef.LookupType = TELT_AbilityTargetEffects;
	Data.EffectRef.TemplateEffectLookupArrayIndex = Idx;
	Effect = new class'UR_TestMindControlEffect';
	Effect.iNumTurns = X2Effect_MindControl(Template.AbilityTargetEffects[Idx]).iNumTurns;
	Target = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	// (the alien AI moves it under the players' overwatch: it must live until the next XCOM turn)
	Target.SetBaseMaxStat(eStat_HP, MC_TEST_HP);
	Target.SetCurrentStat(eStat_HP, MC_TEST_HP);
	Result = Effect.ApplyEffect(Data, Target, NewGameState);
	if (Result != 'AA_Success')
	{
		`XCOMHISTORY.CleanupPendingGameState(NewGameState);
		return Result;
	}
	`TACTICALRULES.SubmitGameState(NewGameState);
	return Result;
}

/// The control ends the way the game ends it when it runs out. False: no control any more.
static function bool RemoveTestMindControl(XComGameState_Unit Unit)
{
	local XComGameState_Effect EffectState;
	local XComGameState NewGameState;

	EffectState = Unit.GetUnitAffectedByEffectState(class'X2Effect_MindControl'.default.EffectName);
	if (EffectState == none)
		return false;
	NewGameState = `XCOMHISTORY.CreateNewGameState(true, class'XComGameStateContext_EffectRemoved'.static.CreateEffectRemovedContext(EffectState));
	EffectState.RemoveEffect(NewGameState, NewGameState);
	`TACTICALRULES.SubmitGameState(NewGameState);
	return true;
}

/// In the group of the other XCOM soldiers.
static function bool IsInXComGroup(XComGameState_Unit Unit)
{
	local array<XComGameState_Unit> Units;
	local int Idx;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (Units[Idx].ObjectID != Unit.ObjectID)
			return class'UR_MindControl'.static.IsInGroupOf(Unit, Units[Idx]);
	}
	return false;
}

/// "group 2444 (3 members)" (or "no group").
static function string DescribeGroup(XComGameState_Unit Unit)
{
	local XComGameState_AIGroup Group;

	Group = class'UR_MindControl'.static.FindGroup(Unit.ObjectID);
	if (Group == none)
		return "no group";
	return "group " $ Group.ObjectID $ ", " $ Group.m_arrMembers.Length $ " members";
}

/// Ends of an XCOM turn (eGameRule_SkipTurn, the End turn button's and the AI's) after AfterIndex.
static function int CountXComSkips(int AfterIndex)
{
	local XComGameStateHistory History;
	local XComGameStateContext_TacticalGameRule RuleContext;
	local XComGameState_Player PlayerState;
	local int Count;

	History = `XCOMHISTORY;
	foreach History.IterateContextsByClassType(class'XComGameStateContext_TacticalGameRule', RuleContext, , true, Max(0, AfterIndex + 1))
	{
		if (RuleContext.GameRuleType != eGameRule_SkipTurn)
			continue;
		PlayerState = XComGameState_Player(History.GetGameStateForObjectID(RuleContext.PlayerRef.ObjectID));
		if (PlayerState != none && PlayerState.TeamFlag == eTeam_XCom)
			++Count;
	}
	return Count;
}

static function XComGameState_Unit GetUnitState(int ObjectID)
{
	return XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(ObjectID));
}

/// #96: the game's Squad Size I (Sergeant) and II (Captain), ours 0 (25, Corporal) and III (100, Major) listed in the GTS
/// around them, 0 and III at twice the cost on Legend.
function CheckSquadSizeUnlocks()
{
	local X2StrategyElementTemplateManager Manager;
	local X2SoldierUnlockTemplate I, II, III, IV;
	local X2FacilityTemplate Academy;
	local array<X2DataTemplate> Variants;
	local X2DataTemplate Variant;
	local string LegendCosts;

	Manager = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager();
	I = X2SoldierUnlockTemplate(Manager.FindStrategyElementTemplate(class'UR_BiggerMissions'.const.SQUAD_SIZE_I_UNLOCK));
	II = X2SoldierUnlockTemplate(Manager.FindStrategyElementTemplate(class'UR_BiggerMissions'.const.SQUAD_SIZE_II_UNLOCK));
	III = X2SoldierUnlockTemplate(Manager.FindStrategyElementTemplate(class'UR_BiggerMissions'.const.SQUAD_SIZE_III_UNLOCK));
	IV = X2SoldierUnlockTemplate(Manager.FindStrategyElementTemplate(class'UR_BiggerMissions'.const.SQUAD_SIZE_0_UNLOCK)); // (Squad Size 0)
	Academy = X2FacilityTemplate(Manager.FindStrategyElementTemplate(class'UR_BiggerMissions'.const.ACADEMY));
	if (!Check(I != none && II != none && III != none && IV != none && Academy != none, "avenger: the GTS's Squad Size 0 to III found"))
		return;
	if (class'UR_BiggerMissions'.static.IsSquadSizeModded())
	{
		Check(Academy.SoldierUnlockTemplates.Find(III.DataName) == INDEX_NONE && Academy.SoldierUnlockTemplates.Find(IV.DataName) == INDEX_NONE,
			"avenger: another mod's squad size: Squad Size 0 and III out of the GTS");
		return;
	}
	Check(I.Requirements.RequiredHighestSoldierRank == 3 && II.Requirements.RequiredHighestSoldierRank == 5
		&& IV.Requirements.RequiredHighestSoldierRank == 2 && III.Requirements.RequiredHighestSoldierRank == 6,
		"avenger: GTS squad sizes: 0 at Corporal, I at Sergeant, II at Captain, III at Major (ranks " $ IV.Requirements.RequiredHighestSoldierRank
		$ " " $ I.Requirements.RequiredHighestSoldierRank $ " " $ II.Requirements.RequiredHighestSoldierRank $ " " $ III.Requirements.RequiredHighestSoldierRank $ ")");
	Check(Academy.SoldierUnlockTemplates.Find(IV.DataName) == Academy.SoldierUnlockTemplates.Find(I.DataName) - 1
		&& Academy.SoldierUnlockTemplates.Find(III.DataName) == Academy.SoldierUnlockTemplates.Find(II.DataName) + 1,
		"avenger: Squad Size 0 listed in the GTS before I, III after II");
	// Each difficulty's template: Legend (_Diff_3) at twice the cost
	Manager.FindDataTemplateAllDifficulties(IV.DataName, Variants);
	foreach Variants(Variant)
		LegendCosts $= " " $ Variant.Name $ "=" $ UnlockCost(X2SoldierUnlockTemplate(Variant));
	Manager.FindDataTemplateAllDifficulties(III.DataName, Variants);
	foreach Variants(Variant)
		LegendCosts $= " " $ Variant.Name $ "=" $ UnlockCost(X2SoldierUnlockTemplate(Variant));
	Check(InStr(LegendCosts, "UR_SquadSizeIVUnlock_Diff_1=25") != INDEX_NONE && InStr(LegendCosts, "UR_SquadSizeIVUnlock_Diff_3=50") != INDEX_NONE
		&& InStr(LegendCosts, "UR_SquadSizeIIIUnlock_Diff_1=100") != INDEX_NONE && InStr(LegendCosts, "UR_SquadSizeIIIUnlock_Diff_3=200") != INDEX_NONE,
		"avenger: Squad Size 0 and III cost 25 and 100, twice that on Legend (" $ LegendCosts $ " )");
	Check(X2SoldierUnlockTemplate(Manager.FindStrategyElementTemplate(class'UR_Pincer'.const.PINCER_UNLOCK)) != none
		&& Academy.SoldierUnlockTemplates.Find(class'UR_Pincer'.const.PINCER_UNLOCK) != INDEX_NONE, "avenger: Pincer listed in the GTS (" $ Academy.DataName $ "/" $ Academy.Name $ ": " $ JoinNames(Academy.SoldierUnlockTemplates) $ "; all difficulties: " $ HasAcademyUnlock(class'UR_Pincer'.const.PINCER_UNLOCK) $ ")");
}

static function int UnlockCost(X2SoldierUnlockTemplate Unlock)
{
	return (Unlock != none && Unlock.Cost.ResourceCosts.Length > 0) ? Unlock.Cost.ResourceCosts[0].Quantity : -1;
}

static function string JoinNames(array<name> Names)
{
	local string Text;
	local name Item;

	foreach Names(Item)
		Text $= (Text != "" ? " " : "") $ Item;
	return Text;
}

/// #96: Squad Size 0 and III bought, as the GTS does.
function BuySquadSizeUnlocks()
{
	local X2StrategyElementTemplateManager Manager;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;

	Manager = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager();
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: Squad Size 0 and III, Pincer bought");
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID));
	if (!XComHQ.HasSoldierUnlockTemplate(class'UR_BiggerMissions'.const.SQUAD_SIZE_III_UNLOCK))
		XComHQ.AddSoldierUnlockTemplate(NewGameState, X2SoldierUnlockTemplate(Manager.FindStrategyElementTemplate(class'UR_BiggerMissions'.const.SQUAD_SIZE_III_UNLOCK)), true);
	if (!XComHQ.HasSoldierUnlockTemplate(class'UR_Pincer'.const.PINCER_UNLOCK))
		XComHQ.AddSoldierUnlockTemplate(NewGameState, X2SoldierUnlockTemplate(Manager.FindStrategyElementTemplate(class'UR_Pincer'.const.PINCER_UNLOCK)), true);
	if (!SevenSlots && !XComHQ.HasSoldierUnlockTemplate(class'UR_BiggerMissions'.const.SQUAD_SIZE_0_UNLOCK))
		XComHQ.AddSoldierUnlockTemplate(NewGameState, X2SoldierUnlockTemplate(Manager.FindStrategyElementTemplate(class'UR_BiggerMissions'.const.SQUAD_SIZE_0_UNLOCK)), true);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	Check(class'UR_BiggerMissions'.static.SquadSizeBonus() == (SevenSlots ? 1 : 2) && class'UR_Pincer'.static.IsActive(), "avenger: Squad Size 0 and III, Pincer bought for the test (" $ AvBaseSlots $ " slots before)");
}

/// #96, the squad screen with Squad Size 0 and III: the mission's +2 sitrep (unless its squad is fixed or limited), its
/// slots (ExpectedSlots, or from the mission: -1), all displayed in the pawns' order, the scene's extra pawn locations.
function CheckBigSquad(string Who, UISquadSelect Squad, int ExpectedSlots)
{
	local array<UISquadSelect_ListItem> Items;
	local XComGameState_MissionSite Mission;
	local bool bGrows, bGameList;
	local int Slot, TestSquadSize;

	class'UR_ModCompat'.static.GetSquadItems(Squad, Items);
	bGameList = Squad.m_kSlotList != none && Squad.m_kSlotList.ItemCount > 0; // (else a mod's screen, which places its slots itself)
	// (the history's HQ: a client's screen soon has none of its own, #102)
	Mission = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(class'UIUtilities_Strategy'.static.GetXComHQ().MissionRef.ObjectID));
	if (SevenSlots)
	{
		Info(Who $ ": Squad Size III only, " $ Squad.SoldierSlotCount $ " squad slots, " $ Items.Length $ " in the list (the +2 checks are for 0 and III)");
		return;
	}
	// (client: as the host sees it, without the squad size the test gave our game)
	TestSquadSize = class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission;
	if (OwnSquadSize > 0)
		class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission = OwnSquadSize;
	bGrows = class'UR_BiggerMissions'.static.CanGrowSquad(Mission);
	class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission = TestSquadSize;
	if (SquadSlots > 0 && class'UR_HQGame'.static.IsStrategyClient())
		bGrows = false; // (the test's squad size is the host's only: its tweak is blocked there)
	Check((Mission.GeneratedMission.SitReps.Find(class'UR_BiggerMissions'.const.SQUAD_PLUS_2_SITREP) != INDEX_NONE) == bGrows,
		Who $ ": the mission has the +2 soldiers sitrep: " $ (bGrows ? "yes" : "no, fixed or limited squad"));
	if (ExpectedSlots < 0)
		ExpectedSlots = class'X2StrategyGameRulesetDataStructures'.static.GetMaxSoldiersAllowedOnMission(Mission);
	Check(Squad.SoldierSlotCount == ExpectedSlots && Items.Length >= Squad.SoldierSlotCount
		&& (!bGameList || (Squad.MaxDisplayedSlots >= Squad.SoldierSlotCount && Squad.SlotListOrder.Length >= Squad.SoldierSlotCount)),
		Who $ ": " $ Squad.SoldierSlotCount $ " squad slots (" $ ExpectedSlots $ " expected), " $ Items.Length $ " in the list, up to "
		$ Squad.MaxDisplayedSlots $ " displayed, slots' order of " $ Squad.SlotListOrder.Length);
	// Scaled down to the screen's width (UR_BiggerMissions.FitSlotList): its middle on the screen's (anchored bottom center)
	if (bGameList && Squad.GetTotalSlots() * class'UR_BiggerMissions'.const.SLOT_WIDTH > Squad.Movie.UI_RES_X - 20)
		Check(Abs(Squad.m_kSlotList.X + (Squad.Movie.UI_RES_X - 20) / 2.0) <= 1,
			Who $ ": the scaled slot list centered on the screen (x " $ int(Squad.m_kSlotList.X) $ ", " $ -(Squad.Movie.UI_RES_X - 20) / 2 $ " expected)");
	for (Slot = class'UR_BiggerMissions'.const.PAWN_LOCATIONS; Slot < Squad.SoldierSlotCount; ++Slot)
		Check(class'UR_BiggerMissions'.static.FindPawnLocation(Squad, Slot) != none, Who $ ": the scene has pawn location " $ (Slot + 1));
}

/// #96: every living enemy has the HP bonus, rounded to one of the two whole numbers around HPBonusPercent of its HP.
/// The HP listed (host and client: the same).
function CheckEnemyHPBonus(string Who)
{
	local XComGameState_Unit Unit;
	local XComGameState_Effect Effect;
	local string HPs;
	local float Exact;
	local int NumEnemies, NumBonus, NumRounded, Bonus;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if ((Unit.GetTeam() != eTeam_Alien && Unit.GetTeam() != eTeam_TheLost) || !Unit.IsAlive() || Unit.bRemovedFromPlay)
			continue;
		++NumEnemies;
		Effect = Unit.GetUnitAffectedByEffectState(class'UR_BiggerMissions'.const.HP_BONUS_ABILITY);
		if (Effect == none || Effect.StatChanges.Length == 0)
			continue;
		++NumBonus;
		Bonus = Effect.StatChanges[0].StatAmount;
		Exact = (Unit.GetMaxStat(eStat_HP) - Bonus) * class'UR_BiggerMissions'.default.HPBonusPercent / 100.0;
		if (Bonus == FFloor(Exact) || Bonus == FFloor(Exact) + 1)
			++NumRounded;
		HPs $= (HPs != "" ? " " : "") $ Unit.ObjectID $ ":" $ int(Unit.GetMaxStat(eStat_HP)) $ "(+" $ Bonus $ ")";
	}
	Check(NumEnemies > 0 && NumBonus == NumEnemies && NumRounded == NumBonus, Who $ ": every enemy has +" $ class'UR_BiggerMissions'.default.HPBonusPercent
		$ "% HP (" $ NumBonus $ " of " $ NumEnemies $ ", " $ NumRounded $ " rounded right)");
	Info(Who $ ": enemies' max HP: " $ HPs);
}

/// -LongMovie, host: the same movie 1) as the game plays it, on both games, 2) here only, announced, 3) on the client's
/// game only, 4) here without a word (what cut the client before UR_NarrativeMgr): it must come back by itself; then
/// tools/autotest.ps1 kills our game, the client must notice as fast as ever.
function HostLongMovieTick(XComPlayerController PC)
{
	local UR_NetSpike Spike;
	local XComNarrativeMoment Moment;
	local float Now;
	local bool bAllHere;

	Spike = GetSpike();
	Now = PC.WorldInfo.RealTimeSeconds;
	Moment = XComNarrativeMoment(DynamicLoadObject(LONG_MOVIE, class'XComNarrativeMoment'));
	bAllHere = class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) == NumClients;
	switch (LMStep)
	{
	case 0: // the client's Avenger open and calm
		if (!bAllHere || LMTime == 0)
		{
			LMTime = Now;
			if (WaitTime > 300)
			{
				Fail("long movie: the client did not get our Avenger");
				Finish();
			}
			return;
		}
		if (Now - LMTime < 45)
			return;
		LMShares = Spike.NumStrategyShares;
		++LMRound;
		Info("long movie: " $ Moment.strBink $ ", round " $ LMRound);
		if (LMRound == 2) // (as if already sent: the client does not play it)
			Spike.HostNarrativeKeys.AddItem(PathName(Moment) $ "|None");
		LMStart = Now;
		LMWall = class'UR_HitchLogger'.static.WallMs(PC);
		Check(PC.Pres.UINarrative(Moment), "long movie: round " $ LMRound $ ", the movie is queued");
		LMStep = 1;
		return;
	case 1:
		if (Now - LMStart < 2 || (IsMovieQueued(PC.Pres.m_kNarrativeUIMgr, Moment) && Now - LMStart < 240))
			return;
		LMWall = (class'UR_HitchLogger'.static.WallMs(PC) - LMWall) / 1000;
		Check(LMWall > 45, "long movie: round " $ LMRound $ ", our game was held " $ LMWall $ " s");
		LMTime = Now;
		LMStep = 2;
		return;
	case 2: // longer than the host's own limit for a silent player
		if (Now - LMTime < 50)
			return;
		Check(bAllHere && Spike.NumAvengerGone == 0 && Spike.NumStrategyShares == LMShares,
			"long movie: round " $ LMRound $ ", the client is still on our Avenger 50 s later (" $ class'UR_Players'.static.DescribeStates() $ ")");
		LMTime = Now;
		LMStep = LMRound < 2 ? 0 : 3;
		return;
	case 3: // the client's own movie
		if (Spike.PlayerHeld.Length > 1 && Spike.PlayerHeld[1] != 0)
		{
			LMStart = Now;
			LMStep = 4;
		}
		else if (Now - LMTime > 90)
		{
			Fail("long movie: the client did not say that a movie holds its game");
			LMStep = 5;
			LMTime = Now;
		}
		return;
	case 4:
		if (Spike.PlayerHeld[1] != 0 && Now - LMStart < 200)
			return;
		Check(Now - LMStart > 45 && bAllHere && Spike.NumAvengerGone == 0, "long movie: the client's game held " $ int(Now - LMStart) $ " s, it stays in the session");
		LMTime = Now;
		LMStep = 5;
		return;
	case 5:
		if (Now - LMTime < 15)
			return;
		LMShares = Spike.NumStrategyShares;
		LMStart = Now;
		LMWall = class'UR_HitchLogger'.static.WallMs(PC);
		Info("long movie: played without a word");
		PC.Pres.UIPlayMovie(Moment.strBink, true);
		LMStep = 6;
		return;
	case 6:
		if (!bAllHere || Spike.NumStrategyShares == LMShares)
		{
			if (Now - LMStart > 400)
			{
				Fail("long movie: the client cut by the movie did not come back (" $ class'UR_Players'.static.DescribeStates() $ ")");
				Finish();
			}
			return;
		}
		Pass("long movie: the client cut by a movie without a word came back by itself, our Avenger sent again " $ (class'UR_HitchLogger'.static.WallMs(PC) - LMWall) / 1000 $ " s after its start");
		LMTime = Now;
		LMStep = 7;
		return;
	case 7:
		if (Now - LMTime < 60)
			return;
		WriteResult();
		class'UR_Log'.static.Add("AUTOTEST long movie: ready to be killed");
		LMStep = 8;
		return;
	}
}

static function bool IsMovieQueued(UINarrativeMgr Mgr, XComNarrativeMoment Moment)
{
	local int Idx;

	for (Idx = 0; Idx < Mgr.PendingConversations.Length; ++Idx)
	{
		if (Mgr.PendingConversations[Idx].NarrativeMoment == Moment)
			return true;
	}
	for (Idx = 0; Idx < Mgr.m_arrConversations.Length; ++Idx)
	{
		if (Mgr.m_arrConversations[Idx].NarrativeMoment == Moment)
			return true;
	}
	return false;
}

/// -LongMovie, client.
function ClientLongMovieTick(UR_NetSpike Spike, XComPlayerController PC)
{
	local float Now;
	local int Idx, NumPlayed;

	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	switch (LMStep)
	{
	case 0: // the host's two movies
		if (Spike.NumAvengerSilences == 0 && (Spike.NumHostHolds < 2 || Spike.bHostHeld))
			return;
		if (LMTime == 0)
			LMTime = Now;
		if (Now - LMTime < 60) // (the host's own check first)
			return;
		for (Idx = 0; Idx < Spike.NarrativesPlayed.Length; ++Idx)
		{
			if (Spike.NarrativesPlayed[Idx] ~= LONG_MOVIE)
				++NumPlayed;
		}
		Check(NumPlayed == 1, "long movie: the host's first movie played here too, not the second (" $ NumPlayed $ ")");
		Check(Spike.NumAvengerSilences == 0, "long movie: the host never taken for lost during its movies (" $ Spike.NumAvengerSilences $ ")");
		Check(Spike.NumHeldNotices >= 3, "long movie: told that the host watches a movie (" $ Spike.NumHeldNotices $ " banner(s))");
		class'UR_NarrativeSync'.static.Play(PC.Pres, XComNarrativeMoment(DynamicLoadObject(LONG_MOVIE, class'XComNarrativeMoment')));
		LMStep = 1;
		return;
	case 1: // the host's movie without a word
		if (Spike.NumAvengerSilences == 0 && !Spike.bRejoinPending)
			return;
		Info("long movie: the host silent without a word, taken for lost");
		LMTime = Elapsed;
		LMStep = 2;
		return;
	case 2:
		if (Elapsed - LMTime > 400)
		{
			Fail("long movie: we did not get back on the host's Avenger");
			Finish();
			return;
		}
		if (PC == none || XComHQPresentationLayer(PC.Pres) == none || !class'UR_Latency'.static.IsOnOpenAvenger(Spike))
			return;
		Pass("long movie: back on the host's Avenger by ourselves " $ int(Elapsed - LMTime) $ " s after the cut");
		LMMeasure = Now;
		LMStep = 3;
		return;
	case 3: // the host's game killed
		if (!Spike.bRejoinPending && class'UR_Latency'.static.IsOnOpenAvenger(Spike))
		{
			LMMeasure = Spike.LastMeasureTime;
			return;
		}
		Check(Now - LMMeasure < 40, "long movie: the host's killed game noticed " $ int(Now - LMMeasure) $ " s after its last sign");
		LMStep = 4;
		Finish();
		return;
	}
}

/// -PincerFlank (#139: a client crashed at its first move in a campaign mission; an enemy becoming Outflanked had never
/// happened in a test), host: once the client is synchronized, Flanking bought, then a soldier of ours and one of the
/// client's put on both sides of a visible enemy (the game's teleport cheat): Outflanked here, and the client must show it
/// and keep running. True while it runs (the rest of the host's test waits).
function bool HostPincerFlankTick()
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Enemy;

	if (`TACTICALRULES == none || PincerStep >= 4)
		return PincerStep >= 4;
	switch (PincerStep)
	{
	case 0:
		if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) < NumClients || WaitTime < 10)
			return false;
		XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
		if (!XComHQ.HasSoldierUnlockTemplate(class'UR_Pincer'.const.PINCER_UNLOCK))
		{
			NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR_AutoTest: Flanking bought");
			XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
			XComHQ.AddSoldierUnlockTemplate(NewGameState, X2SoldierUnlockTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager()
				.FindStrategyElementTemplate(class'UR_Pincer'.const.PINCER_UNLOCK)), true);
			`TACTICALRULES.SubmitGameState(NewGameState);
		}
		Check(class'UR_Pincer'.static.IsActive(), "pincer: Flanking active for the test (campaign mission, client synchronized)");
		PincerFirstFrame = `XCOMHISTORY.GetNumGameStates();
		PincerStep = 1;
		NextPhase();
		return true;
	case 1:
		if (WaitTime < 3)
			return true;
		if (PincerTries >= 12)
		{
			Fail("pincer: no enemy could be Outflanked in " $ PincerTries $ " tries");
			PincerStep = 4;
			Finish();
			return true;
		}
		if (!PlacePincer(PincerTries++))
		{
			NextPhase();
			return true;
		}
		PincerStep = 2;
		NextPhase();
		return true;
	case 2:
		if (WaitTime < 3)
			return true;
		Enemy = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PincerTargetID));
		if (!class'UR_Pincer'.static.IsPincered(Enemy))
		{
			Info("pincer: enemy " $ PincerTargetID $ " not Outflanked after the move (try " $ PincerTries $ "), another try");
			PincerStep = 1;
			NextPhase();
			return true;
		}
		Pass("pincer: enemy " $ PincerTargetID $ " (" $ Enemy.GetMyTemplateName() $ ") Outflanked on the host (try " $ PincerTries $ ")");
		Check(CountQueuedAlertFrames(PincerFirstFrame) == 0, "pincer: its flyover added no game state to the history (" $ CountQueuedAlertFrames(PincerFirstFrame)
			$ " 'Queued UI Alert' frame(s): the whole HQ sent to the players with the next move)");
		PincerStep = 3;
		NextPhase();
		return true;
	case 3:
		if (WaitTime < 40)
			return true;
		Check(class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) == NumClients,
			"pincer: the client still synchronized 40 s after the Outflanked enemy (" $ class'UR_Players'.static.DescribeStates() $ ")");
		CheckBiggerMissionsTweak();
		PincerStep = 4;
		Finish();
		return true;
	}
	return true;
}

/// Host, the scenario's end, the bigger missions tweak off, then on: the enemies' HP sitrep of a mission that starts, a
/// kill's XP, and the militia of a client whose soldiers are all dead.
function CheckBiggerMissionsTweak()
{
	local array<XComGameState_Unit> Units;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit, Killer, Enemy;
	local int NumDead, CreditsOff, CreditsOn, MilitiaOff, MilitiaOn;
	local bool bHPOff, bHPOn, bNeeded;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	foreach Units(Unit)
	{
		if (Killer == none && Unit.IsSoldier() && class'UR_Ownership'.static.GetOwner(Unit.ObjectID) == class'UR_Players'.const.HOST_SLOT)
			Killer = Unit;
	}
	Enemy = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PincerTargetID));
	if (!Check(Killer != none && Enemy != none, "bigger missions: a soldier of ours and an enemy for the test"))
		return;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR_AutoTest: the client's soldiers dead");
	foreach Units(Unit)
	{
		if (class'UR_Ownership'.static.GetOwner(Unit.ObjectID) != 1)
			continue;
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
		Unit.SetCurrentStat(eStat_HP, 0);
		++NumDead;
	}
	`TACTICALRULES.SubmitGameState(NewGameState);

	class'UR_Tweaks'.static.SetOn(class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS, false);
	bHPOff = GetsTougherEnemies();
	CreditsOff = CountScaledCredits(Killer.ObjectID, Enemy.ObjectID);
	AnnounceXComTurn();
	bNeeded = class'UR_Militia'.static.NeedsMilitia(1);
	MilitiaOff = CountMilitia(1);

	class'UR_Tweaks'.static.SetOn(class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS, true);
	bHPOn = GetsTougherEnemies();
	CreditsOn = CountScaledCredits(Killer.ObjectID, Enemy.ObjectID);
	AnnounceXComTurn();
	AnnounceXComTurn();
	MilitiaOn = CountMilitia(1);

	Check(!bHPOff && bHPOn, "bigger missions: a mission's enemies with more HP only with the tweak on (off " $ bHPOff $ ", on " $ bHPOn $ ")");
	Check(CreditsOff == 0 && CreditsOn == 1, "bigger missions: a kill counts whole with the tweak off, less with it on (reduced: off " $ CreditsOff $ ", on " $ CreditsOn $ ")");
	Check(NumDead > 0 && bNeeded && MilitiaOff == 0 && MilitiaOn == 1 && CountMilitia(class'UR_Players'.const.HOST_SLOT) == 0,
		"bigger missions: the client's " $ NumDead $ " soldier(s) dead: no militia with the tweak off (" $ MilitiaOff $ "), one with it on, once (" $ MilitiaOn $ ")");
}

/// This mission, as if it left the Avenger now: the enemies' HP sitrep added (nothing kept in the history).
function bool GetsTougherEnemies()
{
	local XComGameState NewGameState;
	local XComGameState_BattleData Battle;
	local XComGameState_MissionSite Mission;
	local bool bTougher;

	Battle = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR_AutoTest: a mission starts");
	Mission = XComGameState_MissionSite(NewGameState.ModifyStateObject(class'XComGameState_MissionSite', Battle.m_iMissionID));
	Mission.GeneratedMission.SitReps.Length = 0;
	class'UR_BiggerMissions'.static.AddMissionSitReps(NewGameState, Mission);
	bTougher = Mission.GeneratedMission.SitReps.Find(class'UR_BiggerMissions'.const.TOUGHER_ENEMIES_SITREP) != INDEX_NONE;
	`XCOMHISTORY.CleanupPendingGameState(NewGameState);
	return bTougher;
}

/// That soldier gets a kill, as the game gives it: the changes of its XP that follow (UR_SharedKills.ScaleKillCredit).
function int CountScaledCredits(int KillerID, int EnemyID)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Killer, Enemy;
	local XComGameStateContext_ChangeContainer Context;
	local int Idx, FirstFrame, Count;

	FirstFrame = `XCOMHISTORY.GetNumGameStates();
	Enemy = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(EnemyID));
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR_AutoTest: a kill");
	Killer = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', KillerID));
	Killer.SimGetKill(Enemy.GetReference());
	`TACTICALRULES.SubmitGameState(NewGameState);
	class'UR_SharedKills'.static.OnUnitDied(Enemy, none, NewGameState, 'UnitDied', none);
	for (Idx = FirstFrame; Idx < `XCOMHISTORY.GetNumGameStates(); ++Idx)
	{
		Context = XComGameStateContext_ChangeContainer(`XCOMHISTORY.GetGameStateFromHistory(Idx).GetContext());
		if (Context != none && Context.ChangeInfo == "UR_SharedKills.ScaleKillCredit")
			++Count;
	}
	return Count;
}

/// What the militia hears at the start of each XCOM turn.
function AnnounceXComTurn()
{
	local XComGameState_Player Player;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Player', Player)
	{
		if (Player.GetTeam() == eTeam_XCom)
			break;
	}
	class'UR_Militia'.static.OnPlayerTurnBegun(Player, none, none, 'PlayerTurnBegun', none);
}

/// The militia that came for this player in the mission.
function int CountMilitia(int Slot)
{
	local XComGameState_Unit Unit;
	local int Count;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (class'UR_Militia'.static.MilitiaSlot(Unit) == Slot)
			++Count;
	}
	return Count;
}

/// -PincerFlank, host: a soldier of ours and one of the client's teleported on both sides of a visible enemy, the Nth
/// enemy and side tried; false when nothing fits this try.
function bool PlacePincer(int Try)
{
	local XComGameState_Unit Unit, Enemy, Ours, Theirs, Spare;
	local array<XComGameState_Unit> Enemies;
	local array<TTile> Offsets;
	local TTile Offset, TileA, TileB;
	local XComGameState NewGameState;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if ((Unit.GetTeam() == eTeam_Alien || Unit.GetTeam() == eTeam_TheLost) && Unit.IsAlive() && !Unit.bRemovedFromPlay && Unit.GetVisualizer() != none)
			Enemies.AddItem(Unit);
		else if (Unit.GetTeam() == eTeam_XCom && Unit.IsSoldier() && Unit.IsAlive() && !Unit.bRemovedFromPlay && !Unit.IsIncapacitated())
		{
			if (class'UR_Ownership'.static.GetOwner(Unit.ObjectID) == class'UR_Players'.const.HOST_SLOT)
			{
				if (Ours != none && Spare == none)
					Spare = Unit;
				Ours = Ours != none ? Ours : Unit;
			}
			else
				Theirs = Theirs != none ? Theirs : Unit;
		}
	}
	if (Theirs == none && Spare != none)
	{
		// (the save's soldiers all planned for the host: one given to the client)
		Info("pincer: " $ Spare.GetFullName() $ " given to the client");
		class'UR_Ownership'.static.GiveTo(Spare.ObjectID, 1);
		return false;
	}
	if (Enemies.Length == 0 || Ours == none || Theirs == none)
	{
		Info("pincer: no enemy or no soldier of each player (" $ Enemies.Length $ " enemies, ours " $ (Ours != none) $ ", theirs " $ (Theirs != none) $ ")");
		return false;
	}
	Enemy = Enemies[(Try / 4) % Enemies.Length];
	Offset.X = 3; Offset.Y = 0; Offsets.AddItem(Offset);
	Offset.X = 0; Offset.Y = 3; Offsets.AddItem(Offset);
	Offset.X = 2; Offset.Y = 2; Offsets.AddItem(Offset);
	Offset.X = 2; Offset.Y = -2; Offsets.AddItem(Offset);
	Offset = Offsets[Try % 4];
	TileA = Enemy.TileLocation; TileA.X += Offset.X; TileA.Y += Offset.Y;
	TileB = Enemy.TileLocation; TileB.X -= Offset.X; TileB.Y -= Offset.Y;
	if (!FreeFloorTile(TileA) || !FreeFloorTile(TileB))
	{
		Info("pincer: no free floor on both sides of enemy " $ Enemy.ObjectID $ " (try " $ Try $ ")");
		return false;
	}
	PincerTargetID = Enemy.ObjectID;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR_AutoTest: Pincer placement");
	XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = class'XComCheatManager'.static.CheatTeleport_BuildVisualization;
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Ours.ObjectID));
	Unit.bRequiresVisibilityUpdate = true;
	Unit.SetVisibilityLocation(TileA);
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Theirs.ObjectID));
	Unit.bRequiresVisibilityUpdate = true;
	Unit.SetVisibilityLocation(TileB);
	`TACTICALRULES.SubmitGameState(NewGameState);
	Info("pincer: " $ Ours.GetFullName() $ " (ours) and " $ Theirs.GetFullName() $ " (the client's) put on both sides of enemy " $ Enemy.ObjectID
		$ " (" $ Enemy.GetMyTemplateName() $ ", offset " $ Offset.X $ "," $ Offset.Y $ ", try " $ Try $ ")");
	return true;
}

/// The history's frames from FirstFrame on made by a queued UI popup (XComPresentationLayerBase.QueueDynamicPopup).
function int CountQueuedAlertFrames(int FirstFrame)
{
	local int Idx, Count;

	for (Idx = FirstFrame; Idx < `XCOMHISTORY.GetNumGameStates(); ++Idx)
	{
		if (InStr(`XCOMHISTORY.GetGameStateFromHistory(Idx).GetContext().SummaryString(), "Queued UI Alert") >= 0)
			++Count;
	}
	return Count;
}

/// A floor tile a unit can stand on, with nobody there (the floor found at or below it).
function bool FreeFloorTile(out TTile Tile)
{
	local vector Position;

	Position = `XWORLD.GetPositionFromTileCoordinates(Tile);
	if (!`XWORLD.GetFloorTileForPosition(Position, Tile, false))
		return false;
	return `XWORLD.CanUnitsEnterTile(Tile) && !`XWORLD.IsTileOccupied(Tile);
}

/// -PincerFlank, client: an enemy Outflanked here too (its flag's debuff and flyover, UR_UIUnitFlag), and the game still
/// running a while later.
function ClientPincerFlankTick()
{
	local XComGameState_Unit Unit;

	if (PincerStep >= 2)
		return;
	if (PincerStep == 0)
	{
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			if (class'UR_Pincer'.static.IsPincered(Unit))
			{
				Pass("client: enemy " $ Unit.ObjectID $ " (" $ Unit.GetMyTemplateName() $ ") Outflanked here too");
				PincerTargetID = Unit.ObjectID;
				PincerTime = Elapsed;
				PincerStep = 1;
				return;
			}
		}
		if (WaitTime > 240)
		{
			Fail("client: no enemy Outflanked here 240 s after synchronizing");
			PincerStep = 2;
			Finish();
		}
		return;
	}
	// (here until the host is done: it puts the soldiers around an enemy after our first Outflanked one, if any)
	if (Elapsed - PincerTime < 150 && class'UR_NetSpike'.static.GetNetMgr().HasClientConnection())
		return;
	Pass("client: still running " $ int(Elapsed - PincerTime) $ " s after the first Outflanked enemy, until the host was done (its flags refreshed every 0.5 s)");
	PincerStep = 2;
	Finish();
}

/// -ClientLogReport (#63), host: once every client is synchronized in the mission, a bug report sent as from the form
/// (to the test server): it must carry each client's log, whole. A client, CLIENT_REPORT_DELAY later (the host's done):
/// its report must carry the host's and the other clients' logs, gathered by the host.
function ClientLogReportTick()
{
	local UR_NetSpike Spike;
	local UR_BugReport Flow;
	local UIDialogueBox Dialog;
	local int NumOthers, Slot;
	local bool bHost;

	if (!ClientLogReport || ClientLogReportStep >= 2)
		return;
	Spike = GetSpike();
	bHost = class'UR_NetSpike'.static.GetRole() == "host";
	if (ClientLogReportStep == 0)
	{
		if (`TACTICALRULES == none || (bHost && class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) < NumClients))
			return;
		if (!bHost)
		{
			// (a player: from our first synchronized frame on)
			if (ClientLogReportTime == 0)
				ClientLogReportTime = Elapsed;
			if (Elapsed - ClientLogReportTime < CLIENT_REPORT_DELAY)
				return;
		}
		Spike.LastReportResult = "";
		Flow = new class'UR_BugReport';
		Flow.Send("autotest", (bHost ? "host" : "client") $ " logs (#63)", false, false, "127.0.0.1", 8099);
		TestClientLogs = Spike.ReportClientLogs;
		ClientLogReportTime = Elapsed;
		ClientLogReportStep = 1;
		// #108: the connection diagnostics of the report
		Check(bHost ? Spike.GetConnectionDiag().NumAccepted >= NumClients : InStr(Spike.GetConnectionDiag().LastAttempt, " welcomed ") >= 0,
			"report: connection diagnostics (" $ Spike.GetConnectionDiag().ReportText() $ ")");
		if (bHost)
		{
			Check(TestClientLogs != none && TestClientLogs.Logs.Length == NumClients, "report: the host asks its " $ NumClients $ " client(s) for their logs");
			return;
		}
		for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
		{
			if (Slot != Spike.LocalSlot && class'UR_ClientLogs'.static.IsAskable(Spike, Slot))
				++NumOthers;
		}
		Check(TestClientLogs != none && TestClientLogs.Logs.Length == NumOthers && TestClientLogs.Logs.Find('Slot', 0) != INDEX_NONE,
			"report: a player's report asks the host for the " $ NumOthers $ " other player(s)' logs, the host's included (" $ (TestClientLogs != none ? TestClientLogs.Logs.Length : -1) $ ")");
		return;
	}
	if (Spike.LastReportResult == "" && Elapsed - ClientLogReportTime < 60)
		return;
	ClientLogReportStep = 2;
	Dialog = UIDialogueBox(`PRES.ScreenStack.GetScreen(class'UIDialogueBox'));
	if (Dialog != none && Dialog.ShowingDialog())
		Dialog.OnAccept(); // (the report's "sent" window)
	Check(Left(Spike.LastReportResult, 7) == "sent OK" && TestClientLogs != none && TestClientLogs.IsComplete() && InStr(TestClientLogs.Describe(), "no answer") < 0,
		"report: sent with every " $ (bHost ? "client" : "other player") $ "'s whole log (" $ (TestClientLogs != none ? TestClientLogs.Describe() : "none") $ "; " $ Spike.LastReportResult
		$ ", " $ int(Elapsed - ClientLogReportTime) $ " s)");
}

/// #123: every enemy carries the Pincer rule (Pincer bought: active), the angle measured right; the Pincered enemies
/// listed (the positions decide: the same list expected on the host and the clients).
function CheckPincer(string Who)
{
	local XComGameState_Unit Unit;
	local string Pincered;
	local int NumEnemies, NumRule;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if ((Unit.GetTeam() != eTeam_Alien && Unit.GetTeam() != eTeam_TheLost) || !Unit.IsAlive() || Unit.bRemovedFromPlay)
			continue;
		++NumEnemies;
		if (Unit.IsUnitAffectedByEffectName(class'UR_Pincer'.const.PINCER_ABILITY))
			++NumRule;
		if (class'UR_Pincer'.static.IsPincered(Unit))
			Pincered $= (Pincered != "" ? " " : "") $ Unit.ObjectID;
	}
	Check(NumEnemies > 0 && NumRule == NumEnemies && class'UR_Pincer'.static.IsActive(), Who $ ": every enemy carries the Pincer rule, active (" $ NumRule $ " of " $ NumEnemies $ ")");
	Check(Round(class'UR_Pincer'.static.AngleBetween(vect(1, 0, 0), vect(-1, 0, 0))) == 180 && Round(class'UR_Pincer'.static.AngleBetween(vect(1, 0, 0), vect(0, 1, 0))) == 90
		&& class'UR_Pincer'.static.DamageBonus(5, true) == 1 && class'UR_Pincer'.static.DamageBonus(10, false) == 2, Who $ ": Pincer's angles (180, 90) and damage bonus (5: +1, 10: +2) right");
	Info(Who $ ": Pincered enemies: " $ (Pincered != "" ? Pincered : "none"));
}

/// #124, host: the militia's model found, nobody needs one with every squad standing, and a free tile found for each
/// player near the others' soldiers, never the same one (not spawned: the mission goes on as the test plays it). #143:
/// one again, further out, with every tile around these taken.
function CheckMilitia()
{
	local array<int> Slots;
	local array<TTile> Given, Around;
	local array<vector> Points, FloorPoints;
	local vector Spot, Point;
	local string Spots;
	local int Slot, NumNeed, NumSpots;

	class'UR_Players'.static.GetPlayingSlots(Slots);
	foreach Slots(Slot)
	{
		if (class'UR_Militia'.static.NeedsMilitia(Slot))
			++NumNeed;
		if (class'UR_Militia'.static.FindSpot(Slot, Spot, Given) && class'UR_Militia'.static.IsFree(Spot) && !class'UR_Militia'.static.IsAvoided(Spot, Given))
		{
			++NumSpots;
			Given.AddItem(`XWORLD.GetTileCoordinatesFromPosition(Spot));
			Points.AddItem(Spot);
			Spots $= (Spots != "" ? ", " : "") $ Slot $ ":" $ int(Spot.X) $ "," $ int(Spot.Y);
		}
	}
	Check(class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate(class'UR_Militia'.static.MilitiaTemplate()) != none
		&& NumNeed == 0 && Slots.Length > 1 && NumSpots == Slots.Length, "host: militia: model " $ class'UR_Militia'.static.MilitiaTemplate()
		$ " found, nobody needs one (" $ NumNeed $ "), a free tile for each of the " $ Slots.Length $ " players (" $ Spots $ ")");
	// (10 tiles around each: the whole usual search, UR_Militia.SEARCH_RADIUS from a point at most 5 tiles away)
	foreach Points(Spot)
	{
		FloorPoints.Length = 0;
		`XWORLD.GetFloorTilePositions(Spot, 10 * class'XComWorldData'.const.WORLD_StepSize, 1024, FloorPoints);
		foreach FloorPoints(Point)
		{
			Around.AddItem(`XWORLD.GetTileCoordinatesFromPosition(Point));
		}
	}
	NumNeed = Around.Length;
	NumSpots = 0;
	Spots = "";
	foreach Slots(Slot)
	{
		if (class'UR_Militia'.static.FindSpot(Slot, Spot, Around) && class'UR_Militia'.static.IsFree(Spot) && !class'UR_Militia'.static.IsAvoided(Spot, Around)
			&& IsReachedByOthers(Slot, Spot))
		{
			++NumSpots;
			Around.AddItem(`XWORLD.GetTileCoordinatesFromPosition(Spot));
			Spots $= (Spots != "" ? ", " : "") $ Slot $ ":" $ int(Spot.X) $ "," $ int(Spot.Y);
		}
	}
	Check(NumNeed > 0 && NumSpots == Slots.Length, "host: militia: a tile for each player further out, on foot from the others, with the " $ NumNeed $ " around taken (" $ Spots $ ")");
}

/// Host: a change shown by a function of an object that only the host has, as the Community Highlander's yell of a fleeing
/// civilian (a client's game closed on it).
function SubmitNoiseAlert()
{
	local XComGameState NewGameState;
	local UR_VisualizationHolder Holder;
	local array<XComGameState_Unit> Units;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	Holder = new class'UR_VisualizationHolder';
	Holder.OriginalFn = ShowNothing;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState(class'UR_ClientRuleset'.const.NOISE_ALERT);
	XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = Holder.CallOriginal;
	NewGameState.ModifyStateObject(class'XComGameState_Unit', Units[0].ObjectID);
	`TACTICALRULES.SubmitGameState(NewGameState);
	Info("host: a yell submitted, shown by an object of the host's (frame " $ `XCOMHISTORY.GetCurrentHistoryIndex() $ ")");
}

static function ShowNothing(XComGameState VisualizeGameState)
{
}

/// Client: that change came, our game went on.
function CheckNoiseAlert()
{
	local XComGameStateContext_ChangeContainer Context;
	local int Index, Count;

	for (Index = `XCOMHISTORY.FindStartStateIndex(); Index <= `XCOMHISTORY.GetCurrentHistoryIndex(); ++Index)
	{
		Context = XComGameStateContext_ChangeContainer(`XCOMHISTORY.GetGameStateFromHistory(Index).GetContext());
		if (Context != none && Context.ChangeInfo == class'UR_ClientRuleset'.const.NOISE_ALERT)
			++Count;
	}
	Check(Count > 0, "new turn: a change shown by an object of the host's did not stop our game (" $ Count $ " here)");
}

/// On foot from one of the other players' soldiers (not only the first: it may be boxed in by its squad).
static function bool IsReachedByOthers(int Slot, vector Spot)
{
	local array<XComGameState_Unit> Anchors;
	local XComGameState_Unit Anchor;

	class'UR_Militia'.static.FindAnchors(Slot, Anchors);
	foreach Anchors(Anchor)
	{
		if (class'UR_Militia'.static.IsReachable(Anchor, Spot))
			return true;
	}
	return false;
}

/// Living enemies (aliens, the Lost): a new mission created as a multiplayer game had none.
function int CountAliens()
{
	local XComGameState_Unit Unit;
	local int Count;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if ((Unit.GetTeam() == eTeam_Alien || Unit.GetTeam() == eTeam_TheLost) && Unit.IsAlive())
			++Count;
	}
	return Count;
}

/// "eTeam_XCom 4, eTeam_Alien 11..." (living units).
function string TeamCounts()
{
	local XComGameState_Unit Unit;
	local array<string> Teams;
	local array<int> Counts;
	local string Text, Team;
	local int Idx;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!Unit.IsAlive())
			continue;
		Team = string(Unit.GetTeam());
		Idx = Teams.Find(Team);
		if (Idx == INDEX_NONE)
		{
			Teams.AddItem(Team);
			Counts.AddItem(0);
			Idx = Teams.Length - 1;
		}
		++Counts[Idx];
	}
	for (Idx = 0; Idx < Teams.Length; ++Idx)
		Text $= (Text == "" ? "" : ", ") $ Teams[Idx] $ " " $ Counts[Idx];
	return Text;
}

/// -FromAvenger: a guerrilla op in the starting region, as the game's SpawnMission cheat
/// (XComHeadquartersCheatManager.SpawnMission 'MissionSource_GuerillaOp' 'Reward_Supplies'). MapName: on that map, with the
/// first kind of mission it allows (its objective tags). Returns the mission's id.
static function int SpawnGuerrillaOp(optional string MapName)
{
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersResistance ResHQ;
	local XComGameState_MissionSite MissionState;
	local X2MissionSourceTemplate MissionSource;
	local XComGameState_WorldRegion RegionState;
	local XComGameState_Reward RewardState;
	local array<XComGameState_Reward> MissionRewards;
	local X2RewardTemplate RewardTemplate;
	local X2StrategyElementTemplateManager StratMgr;

	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	ResHQ = XComGameState_HeadquartersResistance(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersResistance'));
	RegionState = XComGameState_WorldRegion(History.GetGameStateForObjectID(XComHQ.StartingRegion.ObjectID));
	StratMgr = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager();
	MissionSource = X2MissionSourceTemplate(StratMgr.FindStrategyElementTemplate('MissionSource_GuerillaOp'));
	RewardTemplate = X2RewardTemplate(StratMgr.FindStrategyElementTemplate('Reward_Supplies'));
	if (MissionSource == none || RewardTemplate == none)
		return 0;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: Spawn Mission");
	RewardState = RewardTemplate.CreateInstanceFromTemplate(NewGameState);
	RewardState.GenerateReward(NewGameState, ResHQ.GetMissionResourceRewardScalar(RewardState), RegionState.GetReference());
	MissionRewards.AddItem(RewardState);
	MissionState = XComGameState_MissionSite(NewGameState.CreateNewStateObject(class'XComGameState_MissionSite'));
	MissionState.BuildMission(MissionSource, RegionState.GetRandom2DLocationInRegion(), RegionState.GetReference(), MissionRewards, , false, , float(24 * 3600));
	if (MapName != "")
		SetMissionMap(MissionState, MapName);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	return MissionState.ObjectID;
}

/// -PlotMap: the mission on that map, a mission definition whose map tags it has.
static function SetMissionMap(XComGameState_MissionSite MissionState, string MapName)
{
	local PlotDefinition Plot;
	local MissionDefinition Mission;
	local string MapTag;

	Plot = `PARCELMGR.GetPlotDefinition(MapName);
	if (Plot.MapName == "")
	{
		class'UR_Log'.static.Add("AUTOTEST FAIL: no map '" $ MapName $ "' in this game (its mod missing?)");
		return;
	}
	foreach `TACTICALMISSIONMGR.arrMissions(Mission)
	{
		foreach Mission.RequiredPlotObjectiveTags(MapTag)
		{
			if (Plot.ObjectiveTags.Find(MapTag) == INDEX_NONE)
				continue;
			MissionState.GeneratedMission.Mission = Mission;
			MissionState.GeneratedMission.Plot = Plot;
			if (Plot.ValidBiomes.Length > 0)
				MissionState.GeneratedMission.Biome = `PARCELMGR.GetBiomeDefinition(Plot.ValidBiomes[0]);
			MissionState.GeneratedMission.SitReps.Length = 0;
			class'UR_Log'.static.Add("AUTOTEST INFO: mission " $ Mission.sType $ " on the map " $ Plot.MapName);
			return;
		}
	}
	class'UR_Log'.static.Add("AUTOTEST FAIL: no mission for the map '" $ MapName $ "'");
}

//---------------------------------------------------------------------------------------
// -ModLooks (#28): looks from mods the player may not have
//---------------------------------------------------------------------------------------

/// Host, the squad shared: the accessories, face paints and voices of the mods present; every third soldier wears an
/// outfit that only the host's game knows (copies of its own parts, under other names).
function DressSquadInModLooks()
{
	local array<XComGameState_Unit> Units;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local int Idx;

	class'UR_Ownership'.static.GetSquadUnits(Units);
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: looks from mods");
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Units[Idx].ObjectID));
		Unit.kAppearance.nmHelmet = FindModPart("Helmets", Unit.kAppearance.iGender, Unit.kAppearance.nmHelmet);
		Unit.kAppearance.nmFacePaint = FindModPart("Facepaint", Unit.kAppearance.iGender, Unit.kAppearance.nmFacePaint);
		Unit.kAppearance.nmVoice = FindModPart("Voice", Unit.kAppearance.iGender, Unit.kAppearance.nmVoice);
		if (Idx % 3 == 0 && Unit.GetMyTemplateName() == 'Soldier') // (a SPARK without a known torso has no body: the game has no basic one for it)
		{
			Unit.kAppearance.nmTorso = CopyPart("Torso", Unit.kAppearance.nmTorso);
			Unit.kAppearance.nmArms = CopyPart("Arms", Unit.kAppearance.nmArms);
			Unit.kAppearance.nmLegs = CopyPart("Legs", Unit.kAppearance.nmLegs);
			Unit.kAppearance.nmHead = CopyPart("Head", Unit.kAppearance.nmHead);
		}
		Unit.StoreAppearance();
		Info("looks: " $ Unit.GetFullName() $ ": helmet " $ Unit.kAppearance.nmHelmet $ ", face paint " $ Unit.kAppearance.nmFacePaint $ ", voice "
			$ Unit.kAppearance.nmVoice $ ", torso " $ Unit.kAppearance.nmTorso);
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
}

/// The last part of that kind for that gender (the mods' come after the game's), but no DLC's (UR_DlcParts); Current without one.
static function name FindModPart(string PartType, int Gender, name Current)
{
	local array<X2BodyPartTemplate> Templates;
	local X2BodyPartTemplate Template;
	local name Found;

	Found = Current;
	class'X2BodyPartTemplateManager'.static.GetBodyPartTemplateManager().GetUberTemplates(PartType, Templates);
	foreach Templates(Template)
	{
		if (IsModPart(Template) && !Template.SpecializedType && Template.CharacterTemplate == '' && int(Template.Gender) == Gender)
			Found = Template.DataName;
	}
	if (Found == Current && PartType == "Facepaint")
	{
		foreach Templates(Template)
		{
			if (InStr(Template.ArchetypeName, "ReplikantFP") == 0)
				Found = Template.DataName;
		}
	}
	return Found;
}

static function bool IsModPart(X2BodyPartTemplate Template)
{
	return InStr(Template.ArchetypeName, "CapnbubsAccessories.") == 0 || InStr(Template.ArchetypeName, "calisto_voice.") == 0
		|| InStr(Template.ArchetypeName, "Portal2Glados") == 0 || InStr(Template.ArchetypeName, "ReplikantFP") == 0;
}

/// A copy of a part under a name no other game knows (an outfit from a mod the player lacks).
static function name CopyPart(string PartType, name PartName)
{
	local X2BodyPartTemplateManager Manager;
	local X2BodyPartTemplate Source, Copy;
	local name CopyName;

	Manager = class'X2BodyPartTemplateManager'.static.GetBodyPartTemplateManager();
	Source = Manager.FindUberTemplate(PartType, PartName);
	if (Source == none)
		return PartName;
	CopyName = name("URTestMod_" $ PartName);
	Copy = new class'X2BodyPartTemplate' (Source);
	Copy.SetTemplateName(CopyName);
	Manager.AddUberTemplate(PartType, Copy, true);
	return CopyName;
}

/// Client without the map of -PlotMap: out of the session, a popup on the main menu says why (it used to wait forever).
function ClientMissingMapTick()
{
	local XComPlayerController PC;
	local UIDialogueBox Dialog;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC != none && PC.Pres != none && PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIShell') != none)
		Dialog = UIDialogueBox(PC.Pres.ScreenStack.GetScreen(class'UIDialogueBox'));
	if (Dialog == none && Elapsed - MissingMapStart < 60 && MissingMapStart > 0)
		return;
	if (MissingMapStart == 0)
	{
		MissingMapStart = Elapsed;
		return;
	}
	Check(PlotMap != "", "missing map: only on the map asked for by the test");
	Check(Dialog != none && Dialog.ShowingDialog(), "missing map: a popup on the main menu says that the mission's map is missing");
	Check(!GetSpike().IsJoiningOrConnected(), "missing map: out of the host's session");
	Finish();
}

/// Client, in the mission: every soldier has a body, whatever the looks this game does not know.
function CheckModLooks()
{
	local XComGameState_Unit Unit;
	local XComHumanPawn Pawn;
	local X2BodyPartTemplateManager Manager;
	local int NumSoldiers, NumBodies, NumUnknown;

	Manager = class'X2BodyPartTemplateManager'.static.GetBodyPartTemplateManager();
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!Unit.IsSoldier() || Unit.GetTeam() != eTeam_XCom || Unit.bRemovedFromPlay || XGUnit(Unit.GetVisualizer()) == none)
			continue;
		Pawn = XComHumanPawn(XGUnit(Unit.GetVisualizer()).GetPawn());
		if (Pawn == none)
			continue;
		++NumSoldiers;
		if (Manager.FindUberTemplate("Helmets", Unit.kAppearance.nmHelmet) == none || Manager.FindUberTemplate("Voice", Unit.kAppearance.nmVoice) == none
			|| Manager.FindUberTemplate("Torso", Unit.kAppearance.nmTorso) == none)
			++NumUnknown;
		if (HasBody(Pawn))
			++NumBodies;
		Info("looks: " $ Unit.GetFullName() $ ": torso " $ Unit.kAppearance.nmTorso $ " / the pawn's " $ Pawn.m_kAppearance.nmTorso $ ", body " $ HasBody(Pawn)
			$ ", helmet " $ Unit.kAppearance.nmHelmet $ ", voice " $ Unit.kAppearance.nmVoice);
	}
	Check(NumSoldiers > 0 && NumBodies == NumSoldiers, "looks: every soldier has a body, with the looks this game does not know too (" $ NumBodies $ " of "
		$ NumSoldiers $ ", " $ NumUnknown $ " with an unknown look)");
}

static function bool HasBody(XComHumanPawn Pawn)
{
	return Pawn.TorsoContent != none && Pawn.ArmsContent != none && Pawn.LegsContent != none && Pawn.HeadContent != none;
}

/// Host, the player's soldier's armory open (2.0 #10): its look changed as by the player (its change applied here, then the
/// screens refreshed as UR_StrategyChanges does), the armory's pawn shows it.
function CheckArmoryLookRefresh(XComPlayerController PC, XComGameState_Unit Unit)
{
	local XComGameState NewGameState;
	local XComGameState_Unit NewUnit;
	local UIArmory Armory;
	local int Tint, PreviousOwner;

	Armory = UIArmory(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu'));
	if (Armory != none && PC.Pres.ScreenStack.GetCurrentScreen() != Armory)
	{
		// (the game makes the pawn again when the armory gets the focus back: another mod's window may be over it)
		Info("avenger: windows over the armory, closed (pawn " $ (Armory.ActorPawn != none) $ ", screens " $ DescribeScreenStack() $ ")");
		PC.Pres.ScreenStack.PopUntil(Armory);
	}
	if (!Check(Armory != none && XComHumanPawn(Armory.ActorPawn) != none, "avenger: the player's soldier's armory shows its pawn"))
		return;
	// the player's soldier for this check (the player may have given it to us since: given back after, as the player's
	// give test waits for it; autotest of 2026-12-18, our check 0.4 s after its give)
	PreviousOwner = class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID);
	class'UR_Ownership'.static.SetPlannedOwner(Unit.ObjectID, class'UR_Players'.const.HOST_SLOT + 1);
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Unit.ObjectID));
	Tint = Unit.kAppearance.iArmorTint == 1 ? 2 : 1;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: the player's soldier's look");
	NewUnit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	NewUnit.kAppearance.iArmorTint = Tint;
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'UR_StrategyClientListener'.static.RefreshOpenScreens();
	Armory = UIArmory(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIArmory_MainMenu'));
	Check(Armory != none && XComHumanPawn(Armory.ActorPawn) != none && XComHumanPawn(Armory.ActorPawn).m_kAppearance.iArmorTint == Tint,
		"avenger: the player's soldier's armory shows its new look at once (armor colour " $ Tint $ ")");
	if (PreviousOwner != class'UR_Players'.const.HOST_SLOT + 1)
		class'UR_Ownership'.static.SetPlannedOwner(Unit.ObjectID, PreviousOwner);
}

/// The game's end-of-mission screen, if shown.
/// The first screen of that class in the stack, on any map (`PRES is the tactical presentation only).
static function UIScreen FindScreen(class<UIScreen> ScreenClass)
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? PC.Pres.ScreenStack.GetFirstInstanceOf(ScreenClass) : none;
}

/// The current mission's source (MissionSource_Final...), "" without one.
static function string GetMissionSourceName()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_MissionSite MissionState;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	MissionState = XComHQ != none ? XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.MissionRef.ObjectID)) : none;
	return MissionState != none ? string(MissionState.Source) : "";
}

static function UIMissionSummary MissionSummaryScreen()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UIMissionSummary(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIMissionSummary')) : none;
}

/// Client, once synchronized in the first mission (MEStep 1): back on the main menu when the host leaves it, still
/// in the session, then in the second mission.
function ClientMissionEndTick()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	switch (MEStep)
	{
	case 1: // in the first mission, until the host leaves it
		if (LoadInMission && Spike.NumSavePreloads >= 2 && !class'UR_ClientRuleset'.static.IsCoopClientActive())
		{
			// the host loads the save from the mission: its map opened in advance from ours, no main menu (playtest)
			Pass("mission end: the host loads a save from the mission, its map opened in advance here (" $ Spike.NumSavePreloads $ " save map(s) opened in advance)");
			MEStep = 3;
			NextPhase();
			return;
		}
		if (`TACTICALRULES != none)
		{
			if (CampaignEnd && SummarySkipReason == "")
				SummarySkipReason = GetMissionSourceName(); // after the final mission, no after-action screen (case 8)
			// the end's summary comes with the host's (UR_HostSync.CheckSummaryShown), not on a delay
			if (!bCheckedClientSummary && UR_ClientRuleset(`TACTICALRULES) != none && UR_ClientRuleset(`TACTICALRULES).bMissionEndShown)
			{
				bCheckedClientSummary = true;
				Check(UR_ClientRuleset(`TACTICALRULES).bHostSummaryShown, "mission end: the summary shown here when the host's came on screen");
				ClientSummaryTime = Elapsed;
			}
			// #125: the host's co-op poster taken here too, on our summary
			if (CampaignEnd && !bCheckedClientPoster && FindPoster() != none && FindPoster().bTaken)
			{
				bCheckedClientPoster = true;
				Pass("poster: the host's co-op poster taken here (" $ Spike.PosterUnitIDs.Length $ " soldier(s), " $ Spike.PosterFormation $ ", \"" $ Spike.PosterNames $ "\")");
			}
			if (ClientSummaryTime > 0 && Elapsed - ClientSummaryTime > 3)
			{
				ClientSummaryTime = 0;
				Check(class'UR_ClientRuleset'.static.VisibleCombatUI() == "", "mission end: no combat interface under the summary (3 s after it; shown: " $ class'UR_ClientRuleset'.static.VisibleCombatUI() $ ")");
			}
			if (WaitTime > 240)
			{
				Fail("mission end: still in the first mission after 240 s");
				Finish();
			}
			return;
		}
		if (CampaignEnd && !bCheckedClientPoster && SummarySkipReason != "MissionSource_Final" && SummarySkipReason != "MissionSource_LostAndAbandoned")
			Fail("poster: no co-op poster taken here before the Avenger (" $ Spike.PosterUnitIDs.Length $ " soldier(s) received)");
		// 2.0 #8: back with the host to its Avenger opened in advance, without the main menu
		MEStep = HostQuits ? 40 : ((CampaignEnd && !class'UR_Settings'.default.bNoMapPreload) ? 5 : 2);
		NextPhase();
		return;
	case 40: // -HostQuits: back on the main menu, out of the session, told why
		if (class'UR_ShellListener'.static.FindBox() == none || WaitTime < 3)
		{
			if (WaitTime > 120)
			{
				Fail("host quits: not on the main menu 120 s after the mission");
				Finish();
			}
			return;
		}
		Check(Spike.LocalSlot <= 0 && !Spike.bJoining && !Spike.bRejoinPending && Spike.TransferKind == 0,
			"host quits: back on the main menu, out of the session, not joining again (slot " $ Spike.LocalSlot $ ", joining " $ Spike.bJoining $ ")");
		Check(InStr(class'UR_ShellListener'.static.GetShownStatus(), class'UR_ShellListener'.default.m_strClosed) >= 0,
			"host quits: the main menu says the host ended the session (" $ class'UR_ShellListener'.static.GetShownStatus() $ ")");
		Check(class'UR_ShellListener'.static.FindBoxButton('UR_JoinButton') != none && class'UR_ShellListener'.static.FindBoxButton('UR_LeaveButton') == none,
			"host quits: the box shows JOIN again, no LEAVE");
		MEStep = 41;
		NextPhase();
		return;
	case 41: // and stays so (no reconnection to a host that is gone)
		if (WaitTime < 15)
			return;
		Check(Spike.LocalSlot <= 0 && !Spike.bJoining && FindScreen(class'UR_UITransfer') == none,
			"host quits: 15 s later, still out of the session, no transfer screen");
		Finish();
		return;
	case 2: // on the main menu, in the session again (the client joins the host's restarted server by itself)
		if (TransferCancel && !bTransferCancelled)
		{
			// the transfer screen over the main menu (on the way back with the host): Cancel, like the player
			if (FindScreen(class'UR_UITransfer') == none)
			{
				if (WaitTime > 60)
				{
					Fail("transfer cancel: no transfer screen within 60 s of the mission's end");
					Finish();
				}
				return;
			}
			bTransferCancelled = true;
			Info("transfer cancel: Cancel pressed on the transfer screen");
			UR_UITransfer(FindScreen(class'UR_UITransfer')).OnCancelClicked(none);
			Check(FindScreen(class'UR_UITransfer') == none, "transfer cancel: the transfer screen closed at once");
			NextPhase();
			return;
		}
		if (TransferCancel)
		{
			if (WaitTime < 10)
				return;
			Check(Spike.LocalSlot <= 0 && !Spike.bJoining && !Spike.bRejoinPending && Spike.TransferKind == 0 && !Spike.IsJoiningOrConnected(),
				"transfer cancel: out of the session 10 s later, not joining again (slot " $ Spike.LocalSlot $ ", joining " $ Spike.bJoining $ ")");
			Check(class'UR_ShellListener'.static.FindBoxButton('UR_JoinButton') != none && class'UR_ShellListener'.static.FindBoxButton('UR_LeaveButton') == none,
				"transfer cancel: the box shows JOIN again, no LEAVE");
			Finish();
			return;
		}
		if (Spike.PreloadMapName != "" || Spike.bIsSharedMissionClient)
		{
			// the host loaded the next save at once: its map opened in advance, the main menu left before its checks
			Info("mission end: the host's next save came before the main menu's checks, its map opened in advance");
			MEStep = CampaignEnd ? 5 : 3;
			NextPhase();
			return;
		}
		if (class'UR_ShellListener'.static.FindBox() == none || WaitTime < 3)
			return;
		if ((Spike.LocalSlot <= 0 || !class'UR_NetSpike'.static.GetNetMgr().HasClientConnection()
			|| class'UR_ShellListener'.static.GetShownRoster() == "") && WaitTime < 90)
			return; // joining again, then the box shows the players (a moment after the welcome)
		Check(class'UR_NetSpike'.static.GetNetMgr().HasClientConnection() && Spike.LocalSlot > 0 && !Spike.bIsSharedMissionClient,
			"mission end: back on the main menu, still connected as player " $ (Spike.LocalSlot + 1));
		Check(class'UR_ShellListener'.static.FindBoxButton('UR_LeaveButton') != none
			&& InStr(class'UR_ShellListener'.static.GetShownRoster(), class'UR_Players'.static.SlotHtmlColor(Spike.LocalSlot)) >= 0,
			"mission end: the box shows the session (LEAVE, players: " $ class'UR_ShellListener'.static.GetShownRoster() $ ")");
		MEStep = CampaignEnd ? 5 : 3; // -CampaignEnd: the host's Avenger next (the next mission is not automated)
		NextPhase();
		return;
	case 3: // the second mission
		if (!class'UR_ClientRuleset'.static.IsCoopClientActive())
		{
			if (WaitTime > 400)
			{
				Fail("mission end: not synchronized in the second mission after 400 s");
				Finish();
			}
			return;
		}
		Pass("mission end: synchronized in the second mission, shared by the host by itself");
		if (!LoadInMission && !class'UR_Settings'.default.bNoMapPreload)
			Check(Spike.NumSavePreloads >= 2, "mission end: the second save's map opened while the host loaded it (" $ Spike.NumSavePreloads $ " save map(s) opened in advance)");
		MEStep = 4;
		NextPhase();
		return;
	case 4:
		if (WaitTime > 8)
			Finish();
		return;
	case 5: // -CampaignEnd: the host's Avenger, once its after-action screen is over
		if (!Spike.bIsStrategyClient || XComHQPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres) == none)
		{
			if (WaitTime > 300)
			{
				Fail("mission end: the host's Avenger did not open 300 s after the first mission");
				Finish();
			}
			return;
		}
		Pass("mission end: the host's Avenger opened after the mission");
		// 2.0 #8: the host's Avenger opens in advance, without the main menu; with bNoMapPreload, the main menu hidden.
		if (class'UR_Settings'.default.bNoMapPreload)
			Check(GetSpike().NumTransferScreens >= 2, "mission end: on the way back with the host, our main menu hidden (" $ GetSpike().NumTransferScreens $ " transfer screen(s) in all)");
		else
			Check(GetSpike().NumAvengerPreloadsUsed >= 1 && GetSpike().NumTransferScreens == 0, "mission end: on the way back, the host's Avenger opened in advance, no main menu ("
				$ GetSpike().NumAvengerPreloadsUsed $ "/" $ GetSpike().NumAvengerPreloads $ " used, " $ GetSpike().NumTransferScreens $ " transfer screen(s) in all)");
		if (!class'UR_Settings'.default.bNoMapPreload && !class'UR_Settings'.default.bNoHistoryDelta)
			Check(GetSpike().NumDeltasUsed >= (FromAvenger ? 2 : 1) && GetSpike().NumDeltaFallbacks == 0, "mission end: on the way back" $ (FromAvenger ? " too" : "") $ ", only the history's changes came ("
				$ GetSpike().NumDeltasUsed $ " used, " $ GetSpike().NumDeltaFallbacks $ " whole history asked)");
		MEStep = 8;
		NextPhase();
		return;
	case 8: // the host's after-action screen here too (UR_PostMission), its Continue the host's
		if (SummarySkipReason == "MissionSource_Final")
		{
			Info("mission end: no after-action screen after the final mission (" $ SummarySkipReason $ ")");
			MEStep = 7;
			NextPhase();
			return;
		}
		if (AfterActionScreen() == none)
		{
			if (WaitTime > 60)
			{
				Fail("mission end: no after-action screen here 60 s after the Avenger opened");
				MEStep = 7;
				NextPhase();
			}
			return;
		}
		if (AfterActionSeenTime == 0)
			AfterActionSeenTime = Elapsed;
		if (Elapsed - AfterActionSeenTime < 12)
			return; // the squad's line-up first, then the screen's buttons
		Pass("mission end: the host's after-action screen is shown here too");
		CheckDebrief();
		SendTestChat();
		Check(ContinueGreyed(), "mission end: its Continue button is greyed here");
		AfterActionScreen().OnContinue();
		Check(AfterActionScreen() != none, "mission end: its Continue is the host's (the screen stays)");
		MEStep = 9;
		NextPhase();
		return;
	case 9: // it closes when the host's does, then the loot screen
		if (AfterActionScreen() != none)
		{
			if (WaitTime > 120)
			{
				Fail("mission end: the after-action screen did not close with the host's within 120 s");
				MEStep = 7;
				NextPhase();
			}
			return;
		}
		Pass("mission end: the after-action screen closed with the host's");
		Check(CountTestChats() >= 1, "chat: our message came back from the host (" $ CountTestChats() $ " test message(s) shown)");
		MEStep = 10;
		NextPhase();
		return;
	case 10:
		if (LootScreen() == none)
		{
			if (WaitTime > 30)
			{
				Fail("mission end: the host's loot screen was not shown here within 30 s");
				MEStep = 7;
				NextPhase();
			}
			return;
		}
		Pass("mission end: the host's loot screen is shown here too");
		Info("mission end: loot here: " $ class'UIUtilities_Strategy'.static.GetXComHQ().LootRecovered.Length $ " recovered, " $ LootScreen().List.ItemCount $ " entries");
		MEStep = 11;
		NextPhase();
		return;
	case 11:
		// an overlay: it stays when the host closes its own (rule of playtest 3); we close it, with our CLOSE button
		if (GetSpike().ClientPostMissionTarget == class'UR_PostMission'.const.STAGE_LOOT || WaitTime < 5)
		{
			if (WaitTime > 90)
			{
				Fail("mission end: the host did not leave its loot screen within 90 s");
				MEStep = 7;
				NextPhase();
			}
			return;
		}
		if (Check(LootScreen() != none, "mission end: the loot screen stays here after the host closed its own"))
		{
			// (its Continue: the player's, not greyed; and our CLOSE button)
			Check(`HQPRES.m_kAvengerHUD.NavHelp.ContinueButton == none || !`HQPRES.m_kAvengerHUD.NavHelp.ContinueButton.IsDisabled, "mission end: its Continue is not greyed here");
			if (Check(class'UR_StrategyClientListener'.static.FindDismissButton() != none, "mission end: it has a CLOSE button here"))
				class'UR_StrategyClientListener'.static.FindDismissButton().OnClickedDelegate(class'UR_StrategyClientListener'.static.FindDismissButton());
			MEStep = 12;
			NextPhase();
			return;
		}
		MEStep = 7;
		NextPhase();
		return;
	case 12:
		// (other windows of the host may come over it, e.g. the rewards recap: CLOSE closes the one on top, again)
		if (LootScreen() != none && WaitTime < 12)
		{
			if (int(WaitTime) % 2 == 0 && class'UR_StrategyClientListener'.static.FindDismissButton() != none)
				class'UR_StrategyClientListener'.static.FindDismissButton().OnClickedDelegate(class'UR_StrategyClientListener'.static.FindDismissButton());
			return;
		}
		Check(LootScreen() == none, "mission end: we closed it (and what came over it)");
		MEStep = 7;
		NextPhase();
		return;
	case 7: // still alive on it (crash measured after Gatecrasher, while the rooms filled with the crew)
		if (WaitTime < 35)
			return;
		if (!bAvengerAlivePassed)
		{
			bAvengerAlivePassed = true;
			Pass("mission end: still running on the host's Avenger 35 s later");
		}
		// (then here until the host is done, AVENGER_STAY_END at most: a player gone from its Avenger is removed, #138,
		// and the host checks we are all still there)
		if (WaitTime < AVENGER_STAY_END && class'UR_NetSpike'.static.GetNetMgr().HasClientConnection())
			return;
		MEStep = 4;
		NextPhase();
		return;
	}
}

/// (diagnosis) The classes of the screen stack, top first.
/// The game's queued pop-ups (XComHQ.QueuedDynamicPopups, shown on the Avenger's view): their names.
static function string DescribeQueuedPopups()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local string Names;
	local int Idx;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	for (Idx = 0; XComHQ != none && Idx < XComHQ.QueuedDynamicPopups.Length; ++Idx)
		Names $= (Names != "" ? ", " : "") $ XComHQ.QueuedDynamicPopups[Idx].SecondaryRoutingKey;
	return Names;
}

/// The alerts on the stack, top first: their names (a check's message).
static function string DescribeAlerts(XComPlayerController PC)
{
	local string Names;
	local int Idx;

	for (Idx = 0; Idx < PC.Pres.ScreenStack.Screens.Length; ++Idx)
	{
		if (UIAlert(PC.Pres.ScreenStack.Screens[Idx]) != none)
			Names $= (Names != "" ? ", " : "") $ UIAlert(PC.Pres.ScreenStack.Screens[Idx]).eAlertName;
	}
	return Names;
}

static function string DescribeScreenStack()
{
	local XComPlayerController PC;
	local string Text;
	local int Idx;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none || PC.Pres == none || PC.Pres.ScreenStack == none)
		return "none";
	for (Idx = 0; Idx < PC.Pres.ScreenStack.Screens.Length; ++Idx)
		Text $= (Idx > 0 ? ", " : "") $ PC.Pres.ScreenStack.Screens[Idx].Class.Name;
	return Text;
}

/// The Avenger HUD's Continue button is there, greyed (UR_PostMission.GreyContinue).
static function bool ContinueGreyed()
{
	local XComHQPresentationLayer Pres;

	Pres = `HQPRES;
	return Pres != none && Pres.m_kAvengerHUD != none && Pres.m_kAvengerHUD.NavHelp.ContinueButton != none
		&& Pres.m_kAvengerHUD.NavHelp.ContinueButton.IsDisabled;
}

static function UIInventory_LootRecovered LootScreen()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UIInventory_LootRecovered(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIInventory_LootRecovered')) : none;
}

static function UIAfterAction AfterActionScreen()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UIAfterAction(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIAfterAction')) : none;
}

/// #95: the debrief's numbers here (counted on the host, received on a client), its panel on the after-action screen.
function CheckDebrief()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	Check(Spike.bDebriefReady && Spike.DebriefIDs.Length > 0, "debrief: the mission's numbers are here (" $ Spike.DebriefIDs.Length $ " soldier(s))");
	Check(AfterActionScreen() != none && AfterActionScreen().GetChildByName('UR_Debrief', false) != none, "debrief: shown on the after-action screen");
}

/// #125, host, -CampaignEnd: one soldier to each client that has none before the victory, so that the poster has at
/// least 2 players (the host keeps one).
function GiveSoldiersForPoster()
{
	local array<XComGameState_Unit> Units;
	local int Slot, Idx, HostLeft;
	local bool bHasOne;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID) == class'UR_Players'.const.HOST_SLOT && Units[Idx].UnitIsValidForPhotobooth())
			++HostLeft;
	}
	for (Slot = 1; Slot <= NumClients; ++Slot)
	{
		bHasOne = false;
		for (Idx = 0; Idx < Units.Length; ++Idx)
		{
			if (class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID) == Slot && Units[Idx].UnitIsValidForPhotobooth())
				bHasOne = true;
		}
		for (Idx = 0; Idx < Units.Length && !bHasOne && HostLeft > 1; ++Idx)
		{
			if (class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID) != class'UR_Players'.const.HOST_SLOT || !Units[Idx].UnitIsValidForPhotobooth())
				continue;
			class'UR_Ownership'.static.GiveTo(Units[Idx].ObjectID, Slot);
			Info("poster: " $ Units[Idx].GetFullName() $ " given to player " $ (Slot + 1) $ " for the co-op poster");
			bHasOne = true;
			--HostLeft;
		}
	}
}

static function UR_CoopPoster FindPoster()
{
	local UR_CoopPoster Poster;

	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'UR_CoopPoster', Poster)
	{
		return Poster;
	}
	return none;
}

/// #125, host, on the summary: the co-op poster chosen, taken here and by every player, Continue given back.
/// #95, client on the Avenger: a leaderboard's Command shortcut opens it, its mode button cycles, closed again.
function CheckLeaderboard(XComHQPresentationLayer HQPres, string Label, int Kind)
{
	local UR_UILeaderboard Board;
	local int Idx;

	GetSpike().GetMarketShortcut().Tick(); // (its entries put back each frame: the game may have just rebuilt the list)
	Idx = HQPres.m_kAvengerHUD.Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Messages.Find('Label', Label);
	if (!Check(Idx != INDEX_NONE, "client avenger: the Command shortcuts have '" $ Label $ "'"))
		return;
	HQPres.m_kAvengerHUD.Shortcuts.OnListItemCallback(HQPres.m_kAvengerHUD.Shortcuts.List, Idx);
	Board = UR_UILeaderboard(HQPres.ScreenStack.GetFirstInstanceOf(class'UR_UILeaderboard'));
	if (!Check(Board != none && Board.Kind == Kind, "client avenger: '" $ Label $ "' opens its leaderboard"))
		return;
	Board.OnModeClicked(none);
	Check(Board.Mode == 1, "client avenger: the leaderboard's button changes its mode (" $ Board.Mode $ ")");
	Board.CloseScreen();
}

/// #95, host on the after-action screen: each highlight's winner counted on its career sheet (written with the records).
function CheckFeatCounts()
{
	local int Feat, Row, Score, Counted, Won;

	for (Feat = 0; Feat < class'UR_Debrief'.const.NUM_FEATS; ++Feat)
	{
		Row = class'UR_Debrief'.static.BestRow(GetSpike(), Feat, Score);
		if (Row == INDEX_NONE)
			continue;
		++Won;
		if (class'UR_CampaignRecords'.static.GetFeatCount(GetSpike().DebriefIDs[Row], Feat) > 0)
			++Counted;
	}
	if (Won == 0)
	{
		Info("debrief: no highlight won in this mission (nobody acted), their counts not tested");
		return;
	}
	Check(Counted == Won, "debrief: each highlight counted for its soldier's career (" $ Counted $ "/" $ Won $ ")");
}

function CheckHostPoster()
{
	local UR_CoopPoster Poster;

	Poster = FindPoster();
	if (!Check(Poster != none && GetSpike().PosterUnitIDs.Length >= 2, "poster: the host chose a co-op poster (" $ GetSpike().PosterUnitIDs.Length $ " soldier(s), "
		$ GetSpike().PosterFormation $ ", \"" $ GetSpike().PosterNames $ "\")"))
		return;
	Check(Poster.bTaken, "poster: taken on the host's summary");
	Check(Poster.IsEveryoneDone(GetSpike()), "poster: every player's poster taken (" $ GetSpike().PosterDoneSlots.Length $ "/" $ Poster.AwaitedSlots.Length $ ")");
	// (the debrief may still hold it, waiting for the players' after-action screens: checked there)
	Check(!Poster.bHolding, "poster: the host's Continue no longer held for the posters");
}

/// #99, client: a message typed in the chat, as the input's Enter does (UR_Chat.OnTyped).
function SendTestChat()
{
	local UR_Chat Chat;

	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'UR_Chat', Chat)
	{
		Chat.OnTyped(TEST_CHAT $ GetSpike().LocalSlot);
		Info("chat: sent \"" $ TEST_CHAT $ GetSpike().LocalSlot $ "\"");
		return;
	}
	Fail("chat: no chat actor on the Avenger (UR_ChatListener)");
}

/// #99: the test's chat messages shown here.
static function int CountTestChats()
{
	local UR_NetSpike Spike;
	local int Idx, Count;

	Spike = GetSpike();
	for (Idx = 0; Idx < Spike.ChatLines.Length; ++Idx)
	{
		if (InStr(Spike.ChatLines[Idx], TEST_CHAT) != INDEX_NONE)
			++Count;
	}
	return Count;
}

function Abort(string Reason)
{
	Fail("scenario aborted: " $ Reason);
	GotoStep(13);
}

function Finish()
{
	WriteResult();
	if (Role != "host")
		GetSpike().Leave();
	Quit(3);
}

//---------------------------------------------------------------------------------------
// Checks and helpers
//---------------------------------------------------------------------------------------

/// A frame longer than 80 ms (load screens excluded: over 1.5 s) kept with its time (#90: do the long frames come every
/// 15 s, the engine's purge of the destroyed objects?).
function RecordHitch(float RealTime)
{
	local float Frame;

	Frame = RealTime - LastRealTime;
	LastRealTime = RealTime;
	if (Frame < 0.08 || Frame > 1.5)
		return;
	++NumHitches;
	if (NumHitches <= 400)
		HitchList $= int(Elapsed * 10) / 10.0 $ ":" $ int(Frame * 1000) $ " ";
}

/// The "AUTOTEST RESULT" line (tools/autotest.ps1 reads it), and the camera summary.
function WriteResult()
{
	Info("hitches: " $ NumHitches $ " frames over 80 ms (purge interval " $ class'Engine'.static.GetEngine().TimeBetweenPurgingPendingKillObjects $ " s): " $ HitchList);
	class'UR_Log'.static.Add("AUTOTEST CAMERA SUMMARY (" $ Role $ "): " $ CamLogLines $ " camera changes logged, "
		$ CamEnemyTurnEnemyFocus $ " focus moves onto non-XCOM units during non-XCOM turns");
	if (Role == "client")
		Info("framing: cameras added on the source of abilities the MP rule did not frame: " $ GetSpike().NumFramingLookAts);
	class'UR_Log'.static.Add("AUTOTEST RESULT (" $ Role $ "): " $ NumPassed $ " passed, " $ NumFailed $ " failed, " $ int(Elapsed) $ " s");
}

/// Host: SaveFile loaded through the load screen, like the player (opened, its list read, the save picked, Accept,
/// the "progress lost" question accepted in a mission). True once the load started (a failure ends the test).
function bool LoadThroughScreen()
{
	local XComPlayerController PC;
	local UILoadGame Screen;
	local UIDialogueBox Dialog;
	local int Idx, SaveID;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Screen = UILoadGame(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UILoadGame'));
	Dialog = UIDialogueBox(PC.Pres.ScreenStack.GetScreen(class'UIDialogueBox'));
	switch (LoadScreenStep)
	{
	case 0:
		PC.Pres.UILoadScreen();
		LoadScreenStep = 1;
		LoadScreenTime = Elapsed;
		return false;
	case 1: // its list read
		if (Screen == none || !Screen.bIsInited || Screen.GetNumSaves() == 0 || Elapsed - LoadScreenTime < 2)
		{
			if (Elapsed - LoadScreenTime < 60)
				return false;
			Fail("load screen: not open with its saves after 60 s");
			LoadScreenStep = 0;
			Finish();
			return false;
		}
		SaveID = `ONLINEEVENTMGR.SaveNameToID(SaveFile);
		for (Idx = 0; Idx < Screen.GetNumSaves() && Screen.GetSaveID(Idx) != SaveID; ++Idx) {}
		// The test games run with -review: the game hides the saves of another language (UILoadGame.FilterSaveGameList; series
		// of 2026-12-22: the test games in English, the test saves made in French). Listed again with every language.
		if (Idx >= Screen.GetNumSaves() && Screen.m_bBlockingSavesFromOtherLanguages)
		{
			Info("load screen: '" $ SaveFile $ "' not among the " $ Screen.GetNumSaves() $ " saves of our language (" $ GetLanguage() $ "), listed again with every language");
			if (Dialog != none && Dialog.ShowingDialog())
				Dialog.OnAccept(); // (the game's "other languages hidden" notice)
			Screen.m_bBlockingSavesFromOtherLanguages = false;
			Screen.OnReadSaveGameListComplete(true);
			return false;
		}
		Check(UR_UILoadGame(Screen) != none, "load screen: ours (UR_UILoadGame: the players are told the save's map)");
		if (!Check(Idx < Screen.GetNumSaves(), "load screen: '" $ SaveFile $ "' listed (" $ Screen.GetNumSaves() $ " saves)"))
		{
			for (Idx = 0; Idx < Screen.GetNumSaves(); ++Idx)
				Info("load screen: listed '" $ Screen.m_arrSaveGames[Idx].Filename $ "'");
			LoadScreenStep = 0;
			Finish();
			return false;
		}
		Screen.SetSelection(Idx);
		Screen.OnAccept();
		LoadScreenStep = 2;
		LoadScreenTime = Elapsed;
		return false;
	case 2: // a question (progress lost, in a mission): Accept; then the load runs
		if (Dialog != none && Dialog.ShowingDialog() && Elapsed - LoadScreenTime > 1)
		{
			Info("load screen: the question accepted");
			Dialog.OnAccept();
			LoadScreenTime = Elapsed;
			return false;
		}
		if (Screen != none && !Screen.m_bLoadInProgress)
		{
			if (Elapsed - LoadScreenTime < 30)
				return false;
			Fail("load screen: the load did not start");
			LoadScreenStep = 0;
			Finish();
			return false;
		}
		Pass("load screen: '" $ SaveFile $ "' loading");
		LoadScreenStep = 0;
		return true;
	}
	return false;
}

function bool Check(bool bCondition, string What)
{
	if (bCondition)
		Pass(What);
	else
		Fail(What);
	return bCondition;
}

function Pass(string What)
{
	++NumPassed;
	class'UR_Log'.static.Add("AUTOTEST PASS: " $ What);
}

function Fail(string What)
{
	++NumFailed;
	class'UR_Log'.static.Add("AUTOTEST FAIL: " $ What);
}

function Info(string What)
{
	class'UR_Log'.static.Add("AUTOTEST INFO: " $ What);
}

static function XComGameState_Unit GetSelectedUnit(XComTacticalController PC)
{
	return XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PC.ControllingUnit.ObjectID));
}

static function XComGameState_Unit FindOtherActingUnit(int ExcludedID)
{
	local array<XComGameState_Unit> Units;
	local int Idx;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (Units[Idx].ObjectID != ExcludedID && class'UR_Ownership'.static.IsLocallyControlled(Units[Idx].ObjectID) && `TACTICALRULES.UnitHasActionsAvailable(Units[Idx]))
			return Units[Idx];
	}
	return none;
}

/// #111: the Specialist next to this hacker (the helper moved there, or the one it moved next to).
static function int FindPairPartner(int HackerID)
{
	local array<XComGameState_Unit> Assistants;

	class'UR_HackAssist'.static.GetHelpers(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(HackerID)), none, Assistants);
	return Assistants.Length > 0 ? Assistants[0].ObjectID : 0;
}

/// The preview hidden for one frame, by the game's own code (XComPathingPawn.Tick clears the path of a hidden pawn).
static function ClearPreview(XComTacticalController PC)
{
	PC.m_kPathingPawn.SetVisible(false);
	PC.m_kPathingPawn.Tick(0);
}

/// Put the 3D cursor on a reachable tile a few tiles away from the unit, like the mouse would.
/// bOtherTile: not the preview's last destination, and the preview updated at once (the game puts the cursor back under
/// the real mouse at the next frame).
function bool PointCursorNear(XComTacticalController PC, XComGameState_Unit Unit, optional bool bOtherTile)
{
	local XComWorldData World;
	local XGUnit Visualizer;
	local array<TTile> Path;
	local TTile Tile, FloorTile;
	local vector Position;
	local int Offsets[8], Idx;

	World = class'XComWorldData'.static.GetWorldData();
	Visualizer = XGUnit(Unit.GetVisualizer());
	if (Visualizer == none || Visualizer.m_kReachableTilesCache == none)
		return false;

	// (dx, dy) pairs
	Offsets[0] = 3; Offsets[1] = 0;
	Offsets[2] = 0; Offsets[3] = 3;
	Offsets[4] = -3; Offsets[5] = 0;
	Offsets[6] = 0; Offsets[7] = -3;
	for (Idx = 0; Idx < 8; Idx += 2)
	{
		Tile = Unit.TileLocation;
		Tile.X += Offsets[Idx];
		Tile.Y += Offsets[Idx + 1];
		Position = World.GetPositionFromTileCoordinates(Tile);
		if (!World.GetFloorTileForPosition(Position, FloorTile))
			continue;
		if (bOtherTile && SameTile(FloorTile, PC.m_kPathingPawn.LastDestinationTile))
			continue;
		if (Visualizer.m_kReachableTilesCache.BuildPathToTile(FloorTile, Path) && Path.Length > 1)
		{
			CursorTile = FloorTile;
			XCom3DCursor(PC.Pawn).CursorSetLocation(World.GetPositionFromTileCoordinates(FloorTile));
			Info("cursor put on (" $ FloorTile.X $ "," $ FloorTile.Y $ "," $ FloorTile.Z $ ") near " $ Unit.GetFullName());
			if (bOtherTile)
				PC.m_kPathingPawn.Tick(0);
			return true;
		}
	}
	return false;
}

static function bool PreviewStartsOn(XComTacticalController PC, TTile Tile)
{
	return PC.m_kPathingPawn.PathTiles.Length > 1 && SameTile(PC.m_kPathingPawn.PathTiles[0], Tile);
}

static function bool PreviewEndsOn(XComTacticalController PC, TTile Tile)
{
	local int Last;

	Last = PC.m_kPathingPawn.PathTiles.Length - 1;
	return Last > 0 && SameTile(PC.m_kPathingPawn.PathTiles[Last], Tile);
}

static function string PreviewDesc(XComTacticalController PC)
{
	local TTile First, Dest;

	Dest = PC.m_kPathingPawn.LastDestinationTile;
	if (PC.m_kPathingPawn.PathTiles.Length == 0)
		return "no path: last destination (" $ Dest.X $ "," $ Dest.Y $ "," $ Dest.Z $ "), pawn hidden " $ PC.m_kPathingPawn.bHidden $ ", mouse over the interface " $ XComInputBase(PC.PlayerInput).TestMouseConsumedByFlash()
			$ ", blocking " $ `XCOMVISUALIZATIONMGR.VisualizerBlockingAbilityActivation() $ ", state being built " $ `TACTICALRULES.BuildingLatentGameState
			$ ", camera hides it " $ `CAMERASTACK.ActiveCameraHidesBorder(); // (what hides it in ActiveUnit_Moving.Tick)
	First = PC.m_kPathingPawn.PathTiles[0];
	return PC.m_kPathingPawn.PathTiles.Length $ " tiles from (" $ First.X $ "," $ First.Y $ "," $ First.Z $ ") to (" $ Dest.X $ "," $ Dest.Y $ "," $ Dest.Z $ ")";
}

static function bool SameTile(TTile A, TTile B)
{
	return A.X == B.X && A.Y == B.Y && A.Z == B.Z;
}

/// Index (in the ability bar) of an available, self-targeted ability that needs a confirmation.
static function int FindSelfTargetAbility(UITacticalHUD TacticalHUD)
{
	local array<string> Priority;
	local int P, Idx;
	local X2AbilityTemplate Template;

	if (TacticalHUD == none || TacticalHUD.m_kAbilityHUD == none)
		return -1;
	Priority = SplitString(SELF_TARGET_PRIORITY, ",");
	for (P = 0; P <= Priority.Length; ++P)
	{
		for (Idx = 0; Idx < TacticalHUD.m_kAbilityHUD.m_arrAbilities.Length; ++Idx)
		{
			if (TacticalHUD.m_kAbilityHUD.m_arrAbilities[Idx].AvailableCode != 'AA_Success')
				continue;
			Template = GetAbilityTemplate(TacticalHUD, Idx);
			if (Template == none || Template.bBypassAbilityConfirm || X2AbilityTarget_Self(Template.AbilityTargetStyle) == none)
				continue;
			// First the preferred abilities in order, then any self-targeted one.
			if (P == Priority.Length || string(Template.DataName) == Priority[P])
				return Idx;
		}
	}
	return -1;
}

/// Work item 2: unit flags are the mod's, tagged "partner" exactly for the soldiers of the other player.
function CheckPartnerFlags(XComTacticalController PC)
{
	local UIUnitFlag Flag;
	local UR_UIUnitFlag OurFlag;
	local XComGameState_Unit Unit;
	local int NumFlags, NumWrong, NumPartners;

	foreach XComPresentationLayer(PC.Pres).m_kUnitFlagManager.m_arrFlags(Flag)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Flag.StoredObjectID));
		if (Unit == none || Unit.GetTeam() != eTeam_XCom)
			continue;
		++NumFlags;
		OurFlag = UR_UIUnitFlag(Flag);
		if (OurFlag == none || OurFlag.IsPartnerUnit() == class'UR_Ownership'.static.IsLocallyControlled(Unit.ObjectID))
			++NumWrong;
		else if (OurFlag.IsPartnerUnit())
			++NumPartners;
	}
	Check(NumFlags > 0 && NumWrong == 0 && NumPartners > 0, "unit flags tag the partner's soldiers (" $ NumPartners $ " partners, " $ NumWrong $ " wrong, " $ NumFlags $ " XCOM flags)");
}

/// A living XCOM soldier NOT controlled by the local player with an available ability (its ID in AbilityID).
static function XComGameState_Unit FindForeignUnitWithAbility(out int AbilityID)
{
	local array<XComGameState_Unit> Units;
	local GameRulesCache_Unit UnitCache;
	local AvailableAction Action;
	local int Idx;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.IsLocallyControlled(Units[Idx].ObjectID))
			continue;
		`TACTICALRULES.GetGameRulesCache_Unit(Units[Idx].GetReference(), UnitCache);
		foreach UnitCache.AvailableActions(Action)
		{
			if (Action.AvailableCode == 'AA_Success')
			{
				AbilityID = Action.AbilityObjectRef.ObjectID;
				return Units[Idx];
			}
		}
	}
	return none;
}

/// Close the dialog box shown on top, if any, as if the player clicked Cancel. Returns true if one was open.
static function bool CancelOpenDialog(XComTacticalController PC)
{
	local UIDialogueBox DialogBox;

	DialogBox = UIDialogueBox(PC.Pres.ScreenStack.GetScreen(class'UIDialogueBox'));
	if (DialogBox == none || !DialogBox.ShowingDialog())
		return false;
	DialogBox.OnCancel();
	return true;
}

/// A living XCOM soldier that can use one of the abilities (comma-separated template names) right now.
static function XComGameState_Unit FindUnitWithAbility(string AbilityNames, out int AbilityID, out name AbilityName)
{
	local array<XComGameState_Unit> Units;
	local array<string> Names;
	local GameRulesCache_Unit UnitCache;
	local AvailableAction Action;
	local XComGameState_Ability AbilityState;
	local int Idx;

	Names = SplitString(AbilityNames, ",");
	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (!class'UR_Ownership'.static.IsLocallyControlled(Units[Idx].ObjectID))
			continue; // work item 2: only our own soldiers
		`TACTICALRULES.GetGameRulesCache_Unit(Units[Idx].GetReference(), UnitCache);
		foreach UnitCache.AvailableActions(Action)
		{
			AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
			if (AbilityState != none && Action.AvailableCode == 'AA_Success'
				&& Names.Find(string(AbilityState.GetMyTemplateName())) != INDEX_NONE)
			{
				AbilityID = AbilityState.ObjectID;
				AbilityName = AbilityState.GetMyTemplateName();
				return Units[Idx];
			}
		}
	}
	return none;
}

/// (dev, host) The unit can hack right now (rules cache): the automated split gives it to the first client.
static function bool CanHackNow(XComGameState_Unit Unit)
{
	local array<string> Names;
	local GameRulesCache_Unit UnitCache;
	local AvailableAction Action;
	local XComGameState_Ability AbilityState;

	Names = SplitString(HACK_ABILITIES, ",");
	`TACTICALRULES.GetGameRulesCache_Unit(Unit.GetReference(), UnitCache);
	foreach UnitCache.AvailableActions(Action)
	{
		AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
		if (AbilityState != none && Action.AvailableCode == 'AA_Success' && Names.Find(string(AbilityState.GetMyTemplateName())) != INDEX_NONE)
			return true;
	}
	return false;
}

/// Put the 3D cursor on a floor tile 5 to 7 tiles from the unit, at least 5 tiles away from every XCOM
/// soldier (the grenade must not hurt the squad).
function bool PointCursorAwayFromSquad(XComTacticalController PC, XComGameState_Unit Unit)
{
	local XComWorldData World;
	local array<XComGameState_Unit> Squad;
	local TTile Tile, FloorTile;
	local vector Position;
	local int DX, DY, Idx;
	local bool bSafe;

	World = class'XComWorldData'.static.GetWorldData();
	class'UR_NetSpike'.static.GetXComUnits(Squad);
	for (DX = -7; DX <= 7; ++DX)
	{
		for (DY = -7; DY <= 7; ++DY)
		{
			if (Abs(DX) + Abs(DY) < 5 || Abs(DX) + Abs(DY) > 8)
				continue;
			Tile = Unit.TileLocation;
			Tile.X += DX;
			Tile.Y += DY;
			Position = World.GetPositionFromTileCoordinates(Tile);
			if (!World.GetFloorTileForPosition(Position, FloorTile))
				continue;
			bSafe = true;
			for (Idx = 0; Idx < Squad.Length && bSafe; ++Idx)
			{
				if (Abs(Squad[Idx].TileLocation.X - FloorTile.X) + Abs(Squad[Idx].TileLocation.Y - FloorTile.Y) < 5)
					bSafe = false;
			}
			if (!bSafe)
				continue;
			CursorTile = FloorTile;
			XCom3DCursor(PC.Pawn).CursorSetLocation(World.GetPositionFromTileCoordinates(FloorTile));
			Info("grenade aimed at (" $ FloorTile.X $ "," $ FloorTile.Y $ "," $ FloorTile.Z $ ")");
			return true;
		}
	}
	return false;
}

/// A living XCOM soldier whose shot ability is available with at least one target (from the rules cache).
static function XComGameState_Unit FindShooter(out int TargetID)
{
	local array<XComGameState_Unit> Units;
	local GameRulesCache_Unit UnitCache;
	local AvailableAction Action;
	local XComGameState_Ability AbilityState;
	local int Idx;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (!class'UR_Ownership'.static.IsLocallyControlled(Units[Idx].ObjectID))
			continue; // work item 2: only our own soldiers
		`TACTICALRULES.GetGameRulesCache_Unit(Units[Idx].GetReference(), UnitCache);
		foreach UnitCache.AvailableActions(Action)
		{
			AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
			if (AbilityState != none && IsShotAbility(AbilityState.GetMyTemplateName())
				&& Action.AvailableCode == 'AA_Success' && Action.AvailableTargets.Length > 0)
			{
				TargetID = Action.AvailableTargets[0].PrimaryTarget.ObjectID;
				return Units[Idx];
			}
		}
	}
	return none;
}

static function bool IsShotAbility(name TemplateName)
{
	return TemplateName == 'StandardShot' || TemplateName == 'SniperStandardFire' || TemplateName == 'PistolStandardShot';
}

/// Index in the ability bar of the selected unit's available shot ability, or -1.
static function int FindShotAbility(UITacticalHUD TacticalHUD)
{
	local int Idx;
	local X2AbilityTemplate Template;

	if (TacticalHUD == none || TacticalHUD.m_kAbilityHUD == none)
		return -1;
	for (Idx = 0; Idx < TacticalHUD.m_kAbilityHUD.m_arrAbilities.Length; ++Idx)
	{
		Template = GetAbilityTemplate(TacticalHUD, Idx);
		if (Template != none && IsShotAbility(Template.DataName)
			&& TacticalHUD.m_kAbilityHUD.m_arrAbilities[Idx].AvailableCode == 'AA_Success')
			return Idx;
	}
	return -1;
}

static function int GetUnitHP(int UnitID)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	return Unit != none ? int(Unit.GetCurrentStat(eStat_HP)) : -1;
}

static function X2AbilityTemplate GetAbilityTemplate(UITacticalHUD TacticalHUD, int Idx)
{
	local XComGameState_Ability AbilityState;

	AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(TacticalHUD.m_kAbilityHUD.m_arrAbilities[Idx].AbilityObjectRef.ObjectID));
	return AbilityState != none ? AbilityState.GetMyTemplate() : none;
}

static function string GetAbilityName(UITacticalHUD TacticalHUD, int Idx)
{
	local X2AbilityTemplate Template;

	Template = GetAbilityTemplate(TacticalHUD, Idx);
	return Template != none ? string(Template.DataName) : "?";
}

/// History index of the latest turn begin (XCOM or not) after AfterIndex, or -1 (see UR_TurnSync).
static function int FindTurnBegin(int AfterIndex, bool bXCom)
{
	return class'UR_TurnSync'.static.FindTurnBegin(AfterIndex, bXCom);
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}/// FindNetSpike reads the event manager's own list (2.0 #78): our entry must be in it, with the spike.
static function bool IsOurModEntryCached()
{
	local int Idx;

	for (Idx = 0; Idx < `ONLINEEVENTMGR.m_cachedDLCInfos.Length; ++Idx)
	{
		if (X2DownloadableContentInfo_UnitedResistance(`ONLINEEVENTMGR.m_cachedDLCInfos[Idx]) != none
			&& X2DownloadableContentInfo_UnitedResistance(`ONLINEEVENTMGR.m_cachedDLCInfos[Idx]).NetSpike != none)
			return true;
	}
	return false;
}


