//---------------------------------------------------------------------------------------
//  FILE:    UR_ClientRuleset.uc
//  PURPOSE: Client-side tactical ruleset (prototype level 1, work item 1).
//           - Inherits the MP ruleset: the MP replay visualizes the frames streamed by the host.
//           - Once "interactive", every submission coming from the local UI (abilities, moves,
//             end turn...) is intercepted: ability contexts are sent to the host (UR_Actions),
//             everything else is logged and dropped. Nothing is ever executed locally, so the
//             client history only ever contains frames from the host.
//---------------------------------------------------------------------------------------

class UR_ClientRuleset extends X2TacticalMPGameRuleset;

var bool bInteractive; // set once the mission is loaded and the replay is running
var bool bReplayStarted; // bInteractive was set once: from then on, a false one means the mission is being left
var int NumLoadBlocked;  // changes of our own game refused before the replay (IsBeforeReplay)

// EnsureSelectedUnit: last unit seen selected, and whether it could act then.
var int LastSelectedUnitID;
var bool bLastSelectedUnitCouldAct;

// CheckMissionEnd: history frames already searched, end frame seen, summary shown.
var int MissionEndCheckedIndex;
var bool bMissionEndSeen;
var bool bMissionEndShown;
var float MissionEndSeenTime;
var bool bActionRefused;     // EnsureNotMoving: the host refused an action of ours (UR_Actions.OnActionResult)
var bool bHostSummaryShown;  // the host's summary is on screen (UR_Players.CMD_SUMMARY_SHOWN)

// EnsureFreshTargets: the last history frame whose targets were read again, how many checks ago.
var int FreshTargetsFrame;
var int NumFreshTargets;

// EnsureBodiesOnTiles: the history's and the visualizer's frames (added), for how many checks they have been at rest.
var int BodiesFrame;
var int NumBodiesChecks;
var array<int> BodiesPut; // the units put back since these frames, once each

const BODIES_CHECKS = 8;        // at rest for this many checks in a row (CONTROL_CHECK_INTERVAL) before a body is moved
const BODIES_AGAIN = 4;         // then checked again every this many
const BODY_MAX_OFFSET = 48.0;   // from the middle of its tile (96 wide): half a tile, as X2Action_MoveEnd
const FRESH_TARGETS_CHECKS = 4; // read again once the visualizer is at rest, and this many checks later (CONTROL_CHECK_INTERVAL)
const MISSION_END_MAX_WAIT = 45.0; // CheckMissionEnd: seconds the summary waits for the host's (CMD_SUMMARY_SHOWN) at most

const CONTROL_CHECK_INTERVAL = 0.25;

// The base game's change for a fleeing civilian who yells (X2AIBTDefaultActions.DoNoiseAlert), see DropHostOnlyVisualizations.
const NOISE_ALERT = "BehaviorTree - DoNoiseAlert";

/// True on a co-op client once the mission is synchronized with the host (used by the class overrides).
static function bool IsCoopClientActive()
{
	local UR_ClientRuleset ClientRuleset;

	ClientRuleset = UR_ClientRuleset(`TACTICALRULES);
	return ClientRuleset != none && ClientRuleset.bInteractive;
}

/// Called by UR_NetSpike once the replay is running (true) or when the connection is lost (false).
function SetInteractive(bool bEnable)
{
	local XComTacticalController LocalController;

	bInteractive = bEnable;
	bReplayStarted = bReplayStarted || bEnable;
	LocalController = XComTacticalController(GetALocalPlayerController());
	if (bEnable)
	{
		// The replay never runs the turn logic, so the client never gets "its" player, unit and input:
		// check them regularly and fix them (see EnsurePlayerControl).
		EnsurePlayerControl();
		SetTimer(CONTROL_CHECK_INTERVAL, true, nameof(EnsurePlayerControl));
	}
	else
	{
		ClearTimer(nameof(EnsurePlayerControl));
	}
	class'UR_Log'.static.Add("ClientRuleset: interactive=" $ bEnable $ " (input state=" $ (LocalController != none ? string(LocalController.GetInputState()) : "none")
		$ ", controller=" $ (LocalController != none ? string(LocalController.Class.Name) : "none") $ ")");
	if (bEnable && UR_MPTacticalController(LocalController) == none)
		class'UR_NetSpike'.static.Say("WARNING: the controller is not UR_MPTacticalController (class override missing, or another mod replaces it?): end turn and some UI states may not work");
}

/// Timer: keep the local player in control of the XCOM squad.
function EnsurePlayerControl()
{
	local XComTacticalController LocalController;

	if (!bInteractive)
		return;
	LocalController = XComTacticalController(GetALocalPlayerController());
	if (LocalController == none)
		return;

	CheckMissionEnd();
	class'UR_Effect_Suppression'.static.SyncDescriptionValue(); // (audit S3: the description's suppression penalty)
	if (bMissionEndShown)
		return;
	EnsureControllingPlayer(LocalController);
	EnsureInputState(LocalController);
	EnsureSelectedUnit(LocalController);
	EnsureCombatUI(LocalController);
	EnsureNotMoving();
	EnsureFreshTargets();
	EnsureBodiesOnTiles();
}

/// When our turn starts, the game keeps the combat interface hidden until its next update, the selection of a soldier.
/// The frame that starts the turn can come here by itself, once the soldier is selected: updated now (hidden for the
/// whole turn otherwise, nothing could be aimed).
function EnsureCombatUI(XComTacticalController LocalController)
{
	local XComPresentationLayer TacticalPres;

	TacticalPres = `PRES;
	if (TacticalPres.m_kTacticalHUD == none || !TacticalPres.m_kTacticalHUD.m_bIgnoreShowUntilInternalUpdate
		|| TacticalPres.GetLastTurnOverlay() != eTurnOverlay_Local || LocalController.m_bInCinematicMode
		|| LocalController.GetActiveUnitStateRef().ObjectID <= 0 || class'XComGameStateVisualizationMgr'.static.VisualizerBusy())
		return;
	TacticalPres.m_kTacticalHUD.ForceUpdate(-1);
	class'UR_Log'.static.Add("ClientRuleset: our turn started after the selection, combat interface shown");
}

/// A move marks its soldier as moving at once, until its end is shown: never, when the host refused it, and the soldier
/// could neither move nor aim any more.
function EnsureNotMoving()
{
	local array<XComGameState_Unit> Units;
	local XGUnit Visualizer;
	local int Idx;

	if (!bActionRefused || class'XComGameStateVisualizationMgr'.static.VisualizerBusy())
		return;
	bActionRefused = false;
	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		Visualizer = XGUnit(Units[Idx].GetVisualizer());
		if (Visualizer == none || !Visualizer.m_bIsMoving)
			continue;
		Visualizer.m_bIsMoving = false;
		class'UR_Log'.static.Add("ClientRuleset: move refused by the host, " $ Units[Idx].GetFullName() $ " can act again");
	}
}

/// The host's changes come at once, and the game can start showing an enemy's shot before the end of its run (reaction
/// fire slows it down): the end is never shown, and the enemy stays short of its tile until its next move. Once
/// everything is shown, it is put back there.
function EnsureBodiesOnTiles()
{
	local XComGameState_Unit Unit;
	local int Frame;

	// (a frame with nothing to show can leave the visualizer's behind the history's: steady is enough)
	Frame = `XCOMHISTORY.GetCurrentHistoryIndex() + `XCOMVISUALIZATIONMGR.GetCurrenHistoryFrame();
	if (Frame != BodiesFrame || class'XComGameStateVisualizationMgr'.static.VisualizerBusy())
	{
		BodiesFrame = Frame;
		NumBodiesChecks = 0;
		BodiesPut.Length = 0;
		return;
	}
	if (++NumBodiesChecks < BODIES_CHECKS)
		return;
	NumBodiesChecks -= BODIES_AGAIN; // (a unit peeking out of its cover is left alone: seen again later)
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (BodiesPut.Find(Unit.ObjectID) != INDEX_NONE || !IsBodyOffTile(Unit))
			continue;
		BodiesPut.AddItem(Unit.ObjectID);
		PutBodyOnTile(Unit);
	}
}

/// Only a unit standing in plain sight, doing nothing: not one held or holding (bound, suppressing, carried, panicked...:
/// its idle state is another one), falling, in the air or hidden.
static function bool IsBodyOffTile(XComGameState_Unit Unit)
{
	local XGUnit Visualizer;
	local XComUnitPawn Pawn;
	local vector Offset;

	if (Unit.bRemovedFromPlay || !Unit.IsAlive() || Unit.IsIncapacitated() || Unit.IsBeingCarried() || Unit.GetMyTemplate().bIsCosmetic || Unit.GetMyTemplate().bIsTurret)
		return false;
	Visualizer = XGUnit(Unit.GetVisualizer());
	if (Visualizer == none || Visualizer.IdleStateMachine == none || Visualizer.GetPawn() == none)
		return false;
	Pawn = Visualizer.GetPawn();
	if (!Visualizer.IsVisible() || Pawn.bHidden || (Pawn.Physics != PHYS_Walking && Pawn.Physics != PHYS_RMAInteract) || Visualizer.m_bIsMoving
		|| !(Visualizer.IdleStateMachine.IsInState('Idle') || Visualizer.IdleStateMachine.IsInState('Crouch')))
		return false;
	Offset = GetTileLocation(Unit, Visualizer) - Pawn.Location;
	Offset.Z = 0;
	return VSizeSq(Offset) > BODY_MAX_OFFSET * BODY_MAX_OFFSET;
}

static function vector GetTileLocation(XComGameState_Unit Unit, XGUnit Visualizer)
{
	return `XWORLD.GetPositionFromTileCoordinates(Unit.TileLocation) + Visualizer.WorldSpaceOffset;
}

/// As XComUnitPawn.GameStateResetVisualizer does it.
static function PutBodyOnTile(XComGameState_Unit Unit)
{
	local XGUnit Visualizer;
	local XComUnitPawn Pawn;
	local TTile OldTile;
	local vector NewLocation;
	local bool bWasCollideWorld;

	Visualizer = XGUnit(Unit.GetVisualizer());
	Pawn = Visualizer.GetPawn();
	NewLocation = Pawn.Location;
	OldTile = `XWORLD.GetTileCoordinatesFromPosition(NewLocation);
	NewLocation = GetTileLocation(Unit, Visualizer);
	NewLocation.Z = Visualizer.GetDesiredZForLocation(NewLocation, `XWORLD.IsFloorTile(Unit.TileLocation));
	bWasCollideWorld = Pawn.bCollideWorld;
	Pawn.bCollideWorld = false;
	Pawn.EnableRMAInteractPhysics(false);
	Pawn.LockDownFootIK(false);
	Pawn.SetLocationNoCollisionCheck(NewLocation);
	Pawn.bCollideWorld = bWasCollideWorld;
	Visualizer.ProcessNewPosition();
	class'UR_Log'.static.Add("ClientRuleset: " $ Unit.GetFullName() $ " (" $ Unit.ObjectID $ ") shown at " $ OldTile.X $ "," $ OldTile.Y $ "," $ OldTile.Z
		$ ", put back on its tile " $ Unit.TileLocation.X $ "," $ Unit.TileLocation.Y $ "," $ Unit.TileLocation.Z);
}

/// The base rules keep each soldier's abilities and targets until the history moves. Our history moves all at once,
/// before the sight lines follow: read then, they stayed wrong until the next change (a shot greyed for lack of
/// targets, with three enemies in sight). Read again once the host's changes are shown.
function EnsureFreshTargets()
{
	local UITacticalHUD HUD;
	local int Frame;

	Frame = `XCOMHISTORY.GetCurrentHistoryIndex();
	if (Frame != FreshTargetsFrame)
	{
		FreshTargetsFrame = Frame;
		NumFreshTargets = 0;
	}
	HUD = `PRES.GetTacticalHUD();
	if (NumFreshTargets >= FRESH_TARGETS_CHECKS || class'XComGameStateVisualizationMgr'.static.VisualizerBusy() || HUD == none || HUD.m_isMenuRaised)
		return; // (not while the player aims)
	++NumFreshTargets;
	if (NumFreshTargets > 1 && NumFreshTargets < FRESH_TARGETS_CHECKS)
		return;
	UnitsCache.Length = 0;
	if (HUD.bIsVisible)
		HUD.ForceUpdate(-1);
}

/// The host's changes replaced our frames from this one on: they are searched again (they may hold the end, #145).
function OnHostFrames(int FromFrame)
{
	if (!bMissionEndSeen && FromFrame > 0)
		MissionEndCheckedIndex = Min(MissionEndCheckedIndex, FromFrame - 1);
	DropHostOnlyVisualizations(FromFrame);
}

/// The Community Highlander shows a civilian's yell with a function of the AI's own object, which only the host has: the
/// game looks for it in the change itself here, and closes ("Failed to find function"). Not shown here, as in the base game.
function DropHostOnlyVisualizations(int FromFrame)
{
	local XComGameStateHistory History;
	local XComGameStateContext_ChangeContainer Context;
	local int Index;

	History = `XCOMHISTORY;
	for (Index = Max(FromFrame - 1, 0); Index <= History.GetCurrentHistoryIndex(); ++Index)
	{
		Context = XComGameStateContext_ChangeContainer(History.GetGameStateFromHistory(Index).GetContext());
		if (Context == none || Context.ChangeInfo != NOISE_ALERT)
			continue;
		Context.BuildVisualizationFn = none;
		class'UR_Log'.static.Add("ClientRuleset: a civilian's yell not shown here (frame " $ Index $ ")");
	}
}

/// The host's game ended (rule frame TacticalGameEnd, its state EndTacticalGame shows the summary there): once the
/// end is visualized (cinematic played), show the same mission summary as the host (same conditions). The client's
/// replay never enters EndTacticalGame, so without this its screen stays black.
function CheckMissionEnd()
{
	local XComGameStateHistory History;
	local XComGameStateContext_TacticalGameRule RuleContext;
	local int Index, LastIndex;

	if (bMissionEndShown)
		return;
	History = `XCOMHISTORY;
	LastIndex = History.GetCurrentHistoryIndex();
	if (!bMissionEndSeen)
	{
		for (Index = Max(MissionEndCheckedIndex + 1, History.FindStartStateIndex()); Index <= LastIndex; ++Index)
		{
			RuleContext = XComGameStateContext_TacticalGameRule(History.GetGameStateFromHistory(Index).GetContext());
			if (RuleContext != none && RuleContext.GameRuleType == eGameRule_TacticalGameEnd)
			{
				bMissionEndSeen = true;
				break;
			}
		}
		MissionEndCheckedIndex = LastIndex;
		if (!bMissionEndSeen)
			return;
		MissionEndSeenTime = WorldInfo.RealTimeSeconds;
		class'UR_Log'.static.Add("ClientRuleset: the host's mission ended (frame " $ Index $ "), the summary shows once the visualization is done");
	}
	// Shown with the host's (its command comes once its end cinematic is over). The client's visualization is never "idle"
	// here (measured: black screen until the host left), and a fixed delay showed it a second before the cinematic: the
	// delay is only the fallback now (an older host, a lost command).
	if (!bHostSummaryShown && WorldInfo.RealTimeSeconds - MissionEndSeenTime < MISSION_END_MAX_WAIT)
		return;
	bMissionEndShown = true;
	class'UR_Log'.static.Add("ClientRuleset: showing the mission summary (host's shown=" $ bHostSummaryShown
		$ ", waited " $ int(WorldInfo.RealTimeSeconds - MissionEndSeenTime) $ " s)");
	if (`REPLAY.bInTutorial || MissionSourceIs('MissionSource_Final') || MissionSourceIs('MissionSource_LostAndAbandoned'))
		return;
	if (class'XComGameState_HeadquartersAlien'.static.WasChosenOnMission() && !MissionSourceIs('MissionSource_ChosenStronghold'))
		`PRES.UIChosenMissionSummaryScreen();
	else
		`PRES.UIMissionSummaryScreen();
	HideSummaryButtons();
	HideCombatUI();
	SetTimer(0.25, true, nameof(HideCombatUI)); // (its own timer: EnsurePlayerControl stops with the interactivity)
}

/// The game is over here once the summary shows: the unit flags and the combat HUD no longer show themselves again
/// (UIUnitFlagManager.Show, UITacticalHUD; the client's replay never reaches the end rule of the host's ruleset).
simulated function bool HasTacticalGameEnded()
{
	return bMissionEndShown || super.HasTacticalGameEnded();
}

/// Under the summary, the combat interface stays hidden (the game hides it when it shows the summary; here the unit
/// flags came back under it: playtest 3). Every 0.25 s until the map goes.
function HideCombatUI()
{
	local XComPresentationLayer TacticalPres;

	TacticalPres = `PRES;
	if (TacticalPres == none)
		return;
	if (TacticalPres.m_kTacticalHUD != none && TacticalPres.m_kTacticalHUD.bIsVisible)
	{
		TacticalPres.m_kTacticalHUD.Hide();
		class'UR_Log'.static.Add("ClientRuleset: the combat interface came back under the summary, hidden");
	}
	if (TacticalPres.m_kUnitFlagManager != none && TacticalPres.m_kUnitFlagManager.bIsVisible)
	{
		TacticalPres.m_kUnitFlagManager.Hide();
		class'UR_Log'.static.Add("ClientRuleset: the unit flags came back under the summary, hidden");
	}
	if (TacticalPres.m_kTurnOverlay != none && TacticalPres.m_kTurnOverlay.bIsVisible)
		TacticalPres.m_kTurnOverlay.Hide();
}

/// (automated test) What of the combat interface shows ("" when nothing).
static function string VisibleCombatUI()
{
	local XComPresentationLayer TacticalPres;
	local string Visible;

	TacticalPres = `PRES;
	if (TacticalPres == none)
		return "no presentation layer";
	if (TacticalPres.m_kTacticalHUD != none && TacticalPres.m_kTacticalHUD.bIsVisible)
		Visible $= "tactical HUD ";
	if (TacticalPres.m_kUnitFlagManager != none && TacticalPres.m_kUnitFlagManager.bIsVisible)
		Visible $= "unit flags ";
	if (TacticalPres.m_kTurnOverlay != none && TacticalPres.m_kTurnOverlay.bIsVisible)
		Visible $= "turn overlay";
	return Visible;
}

/// The summary's Continue and poster buttons: the host moves everyone on (here they only hid our own summary); the screen
/// goes with the map when the host leaves the mission. (Keys may still close it here: harmless.)
function HideSummaryButtons()
{
	local UIMissionSummary Summary;
	local UIChosenMissionSummary ChosenSummary;

	Summary = UIMissionSummary(`PRES.ScreenStack.GetFirstInstanceOf(class'UIMissionSummary'));
	if (Summary != none)
	{
		Summary.NavHelp.ClearButtonHelp();
		if (Summary.m_PosterButton != none)
			Summary.m_PosterButton.Hide();
	}
	ChosenSummary = UIChosenMissionSummary(`PRES.ScreenStack.GetFirstInstanceOf(class'UIChosenMissionSummary'));
	if (ChosenSummary != none)
		ChosenSummary.NavHelp.ClearButtonHelp();
}

/// The mission's source (the ruleset's IsLostAndAbandonedMission and IsChosenShowdownMission exist only in its
/// EndTacticalGame state).
function bool MissionSourceIs(name SourceName)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_MissionSite MissionState;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
		return false;
	MissionState = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.MissionRef.ObjectID));
	return MissionState != none && MissionState.GetMissionSource().DataName == SourceName;
}

/// The controller's "controlling player" is used to cycle units (Tab, buttons) and to end the turn.
/// When the client loads the host's history, the game picks the first non-AI player without a net id,
/// which is not necessarily XCOM: force the XCOM player.
function EnsureControllingPlayer(XComTacticalController LocalController)
{
	local XComGameState_Player PlayerState, XComPlayer;

	foreach CachedHistory.IterateByClassType(class'XComGameState_Player', PlayerState)
	{
		if (PlayerState.TeamFlag == eTeam_XCom)
		{
			XComPlayer = PlayerState;
			break;
		}
	}
	if (XComPlayer == none || LocalController.ControllingPlayer.ObjectID == XComPlayer.ObjectID)
		return;

	class'UR_Log'.static.Add("ClientRuleset: controlling player " $ LocalController.ControllingPlayer.ObjectID $ " -> XCOM player " $ XComPlayer.ObjectID);
	LocalController.SetControllingPlayer(XComPlayer);
	LocalController.SetTeamType(eTeam_XCom);
}

/// While a replay runs, XComTacticalController.SetInputState ignores every non-forced change, so the game
/// keeps (or puts back) the input in Multiplayer_Inactive / Cinematic, or leaves it in targeting after an
/// ability: force it back. (UR_TacticalController already forces the UI's changes; this is the safety net.)
function EnsureInputState(XComTacticalController LocalController)
{
	local name InputState;
	local UITacticalHUD TacticalHUD;
	local bool bStuckInTargeting;

	InputState = LocalController.GetInputState();
	if (InputState == 'UsingTargetingMethod')
	{
		TacticalHUD = XComPresentationLayer(LocalController.Pres).GetTacticalHUD();
		bStuckInTargeting = TacticalHUD != none && !TacticalHUD.m_isMenuRaised && TacticalHUD.GetTargetingMethod() == none;
	}
	if (InputState == 'Multiplayer_Inactive' || bStuckInTargeting
		|| (InputState == 'Cinematic' && !LocalController.m_bInCinematicMode))
	{
		LocalController.SetInputState('ActiveUnit_Moving', true);
		class'UR_Log'.static.Add("ClientRuleset: input " $ InputState $ " -> " $ LocalController.GetInputState());
	}
}

/// Like the solo game: when no unit is selected, or the selected one has just used its last action, select
/// the next XCOM soldier that can act (start of the mission, after the last action of a unit).
/// A unit without actions that the player selected on purpose (click) is left selected.
function EnsureSelectedUnit(XComTacticalController LocalController)
{
	local XComGameState_Unit CurrentUnit;
	local array<XComGameState_Unit> Units;
	local int Idx;
	local bool bCanAct, bJustExhausted;

	if (LocalController.m_bInCinematicMode || class'XComGameStateVisualizationMgr'.static.VisualizerBusy())
		return; // wait for the visualization to finish, like the solo game does

	CurrentUnit = XComGameState_Unit(CachedHistory.GetGameStateForObjectID(LocalController.ControllingUnit.ObjectID));
	if (CurrentUnit != none && !class'UR_Ownership'.static.IsLocallyControlled(CurrentUnit.ObjectID))
		CurrentUnit = none; // a soldier of the host (e.g. selected by the replay): pick one of ours
	if (CurrentUnit != none && CurrentUnit.IsAlive())
	{
		bCanAct = UnitHasActionsAvailable(CurrentUnit);
		bJustExhausted = !bCanAct && CurrentUnit.ObjectID == LastSelectedUnitID && bLastSelectedUnitCouldAct;
		LastSelectedUnitID = CurrentUnit.ObjectID;
		bLastSelectedUnitCouldAct = bCanAct;
		if (!bJustExhausted)
			return;
	}

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (Units[Idx].ObjectID != LocalController.ControllingUnit.ObjectID
			&& class'UR_Ownership'.static.IsLocallyControlled(Units[Idx].ObjectID)
			&& UnitHasActionsAvailable(Units[Idx]) && LocalController.Visualizer_SelectUnit(Units[Idx]))
		{
			// Re-enter the movement state so it attaches the movement preview to the new unit (it only does
			// that when entered with an active unit; UR_TacticalController does it too, this covers its absence).
			LocalController.SetInputState('ActiveUnit_Moving', true);
			class'UR_Log'.static.Add("ClientRuleset: selected " $ Units[Idx].GetFullName());
			return;
		}
	}
	// None of ours can act: still show one of ours rather than a soldier of the host (e.g. selected by the replay
	// after a reconnection, while our soldiers have already acted or died).
	if (CurrentUnit == none || !CurrentUnit.IsAlive())
	{
		for (Idx = 0; Idx < Units.Length; ++Idx)
		{
			if (class'UR_Ownership'.static.IsLocallyControlled(Units[Idx].ObjectID) && LocalController.Visualizer_SelectUnit(Units[Idx]))
			{
				class'UR_Log'.static.Add("ClientRuleset: selected " $ Units[Idx].GetFullName() $ " (none of ours can act)");
				return;
			}
		}
	}
}

//---------------------------------------------------------------------------------------
// Interception of every way the UI submits something
//---------------------------------------------------------------------------------------

/// On a co-op client whose mission loads, until its replay starts: our game must not add anything to the host's history. The
/// map's own events (Kismet) can run between the end of the load and the replay: their frames took the numbers of the host's
/// next ones (#145).
function bool IsBeforeReplay(string Summary)
{
	local UR_NetSpike Spike;

	if (bReplayStarted)
		return false;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || (!Spike.bIsSharedMissionClient && Spike.PreloadMapName == ""))
		return false;
	++NumLoadBlocked;
	class'UR_Log'.static.Add("ClientRuleset: change of our own game refused before the replay (state " $ GetStateName() $ ", frame " $ CachedHistory.GetNumGameStates() $ "): " $ Summary);
	return true;
}

simulated event bool SubmitGameStateContext(XComGameStateContext Context, bool bAISpawningCode = false)
{
	if (!bInteractive && IsBeforeReplay(Context != none ? Context.SummaryString() : "none"))
		return false;
	if (!bInteractive)
		return super.SubmitGameStateContext(Context, bAISpawningCode);
	return class'UR_Actions'.static.HandleClientContext(Context, "SubmitGameStateContext");
}

simulated event bool SubmitGameStateContexts(array<XComGameStateContext> Contexts, bool bAISpawningCode = false, bool bGroupVisualizations = false)
{
	local XComGameStateContext Context;
	local bool bAnySent;

	if (!bInteractive && IsBeforeReplay(Contexts.Length > 0 ? Contexts[0].SummaryString() : "none"))
		return false;
	if (!bInteractive)
		return super.SubmitGameStateContexts(Contexts, bAISpawningCode, bGroupVisualizations);
	foreach Contexts(Context)
	{
		bAnySent = class'UR_Actions'.static.HandleClientContext(Context, "SubmitGameStateContexts") || bAnySent;
	}
	return bAnySent;
}

function LatentSubmitGameStateContext(XComGameStateContext_Ability NewContext, optional delegate<LatentSubmitGameStateContextCallbackFn> CompletionCallback)
{
	if (!bInteractive)
	{
		super.LatentSubmitGameStateContext(NewContext, CompletionCallback);
		return;
	}
	class'UR_Actions'.static.HandleClientContext(NewContext, "LatentSubmitGameStateContext");
	// The UI waits for this callback to clean up its targeting state; there is no local game state.
	if (CompletionCallback != none)
		CompletionCallback(none);
}

simulated event bool SubmitGameState(XComGameState NewState)
{
	if (!bInteractive && IsBeforeReplay((NewState != none && NewState.GetContext() != none) ? NewState.GetContext().SummaryString() : "none"))
	{
		if (NewState != none)
			CachedHistory.CleanupPendingGameState(NewState);
		return false;
	}
	if (!bInteractive)
		return super.SubmitGameState(NewState);

	class'UR_Log'.static.Add("ClientRuleset: dropped a direct game state from the UI: " $ ((NewState != none && NewState.GetContext() != none) ? NewState.GetContext().SummaryString() : "none"));
	class'UR_ModCompat'.static.NoteBlockedState("tactical change dropped", NewState);
	if (NewState != none)
		CachedHistory.CleanupPendingGameState(NewState);
	return false;
}

/// Mission load: (automated test only) the test client cannot load the DLCs' body parts, see UR_DlcParts.
simulated state LoadTacticalGame
{
	function BuildVisualizationForStartState()
	{
		local int Count;

		if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest() != none)
		{
			Count = class'UR_DlcParts'.static.StripFromHistory(CachedHistory);
			class'UR_Log'.static.Add("ClientRuleset: test client, " $ Count $ " DLC body part(s) replaced before creating the units");
		}
		super.BuildVisualizationForStartState();
	}
}

/// Disconnection: on a co-op client, the base MP reaction (end of the ranked game, stats, "disconnected"
/// popup, MP menu) does not apply: UR_NetSpike.OnConnectionClosed goes back to the main menu and joins again.
function OnNotifyConnectionClosed(int ConnectionIdx)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none && (Spike.bIsSharedMissionClient || Spike.PreloadMapName != ""))
	{
		class'UR_Log'.static.Add("ClientRuleset: connection closed, base MP reaction skipped (co-op client)");
		return;
	}
	super.OnNotifyConnectionClosed(ConnectionIdx);
}

/// Timer set by UR_NetSpike (the end of a mission that came from the host's Avenger): open that Avenger now, instead of
/// the main menu (2.0 #8). The connection is closed here, its error silenced (see ReturnToMainMenu).
function PreloadAvenger()
{
	local UR_NetSpike Spike;

	class'UR_Log'.static.Add("ClientRuleset: to the host's Avenger");
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	GetALocalPlayerController().bIgnoreNetworkMessages = true;
	Spike.StartAvengerPreload();
}

/// Timer set by UR_NetSpike.OnConnectionClosed: leave the mission (UR_MPTacticalController lets the
/// "disconnect" command through), the main menu then joins the host again (UR_NetSpike.OnBackToMainMenu).
function ReturnToMainMenu()
{
	local UR_NetSpike Spike;

	class'UR_Log'.static.Add("ClientRuleset: back to the main menu");
	// The connection to the host is lost: close it here, its error silenced. Left open, it closes just after the main
	// menu loads, before UR_ShellListener silences that menu's errors, and the game sends us back to the title screen
	// ("the active gamer profile changed"; measured). The main menu joins again (UR_NetSpike.OnBackToMainMenu).
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none && Spike.bRejoinPending)
	{
		GetALocalPlayerController().bIgnoreNetworkMessages = true;
		Spike.bOwnLeave = true;
		`XCOMNETMANAGER.Disconnect();
		Spike.bOwnLeave = false;
	}
	ConsoleCommand("disconnect");
}
