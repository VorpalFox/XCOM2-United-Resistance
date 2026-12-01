//---------------------------------------------------------------------------------------
//  FILE:    UR_AutoTest.uc
//  PURPOSE: (dev) Automated in-game test of a co-op session, run by tools/autotest.ps1.
//
//           Off unless a test config file exists (XComUnitedResistanceTest.ini, never shipped:
//           the script writes it before launching the games and deletes it afterwards) AND its
//           ValidUntil time is not past. The host and the client get different files thanks to
//           the Sandboxie file overlay (the client runs in a sandbox).
//
//           Host:   main menu -> load SaveFile -> URHost -> wait for the client -> URShare
//                   -> quit when the client disconnects.
//           Client: main menu -> URJoin (retried) -> shared mission -> scenario: every step goes
//                   through the same functions as the UI (cursor + PerformPath, unit selection,
//                   ability buttons, end turn button) and checks the result -> quit.
//           Results are logged as "AUTOTEST PASS/FAIL/INFO ..." and a final "AUTOTEST RESULT" line.
//
//  NOTE:    lives across map changes (held by the DLCInfo): no Actor reference here.
//           Driven every frame by UR_AutoTestRunner (one per map, spawned by UR_AutoTestListener).
//---------------------------------------------------------------------------------------

class UR_AutoTest extends Object config(UnitedResistanceTest);

// Written by tools/autotest.ps1
var config string Role;        // "host" or "client"; empty = test mode off
var config string SaveFile;    // host: save to load, e.g. "save_UR_Test"
var config string ValidUntil;  // local time "YYYYMMDDhhmm": the test mode is ignored after it
var config string HostAddress; // client: address to join
var config int MaxSeconds;     // watchdog: quit after this many seconds whatever happens

const SELF_TARGET_PRIORITY = "Overwatch,PistolOverwatch,SniperRifleOverwatch,LongWatch,HunkerDown";

var bool bChecked;
var bool bActive;
var float Elapsed;      // seconds since the test started (across maps)
var float WaitTime;     // seconds in the current phase / step
var bool bQuitting;
var float QuitDelay;

// Host
var bool bLoadRequested, bHosting, bShared, bClientGone;

// Client
var bool bJoined;
var int JoinAttempts;
var int Step;
var int NumPassed, NumFailed;
var int TestUnitID, OtherUnitID, AbilityIndex, ActionPointsBefore, ResultsAtStart, TurnStartIndex;
var TTile StartTile, CursorTile;
var bool bSawEnemyTurn;
var int EnemyCameraFollows; // UR_Action_CameraFollowUnit: enemy moves followed by the camera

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
			bActive = (Role == "host" || Role == "client") && ValidUntil != "" && Now <= ValidUntil;
			`log("AUTOTEST config: role=" $ Role @ "save=" $ SaveFile @ "validUntil=" $ ValidUntil @ "now=" $ Now
				@ "-> " $ (bActive ? "ACTIVE" : "ignored"),, 'UnitedResistance');
			if (MaxSeconds <= 0)
				MaxSeconds = 900;
			if (HostAddress == "")
				HostAddress = "127.0.0.1";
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

	if (bQuitting)
	{
		QuitDelay -= DeltaTime;
		if (QuitDelay <= 0)
		{
			`log("AUTOTEST quitting the game",, 'UnitedResistance');
			bQuitting = false;
			bActive = false;
			Runner.ConsoleCommand("exit");
		}
		return;
	}
	if (Elapsed > MaxSeconds)
	{
		Fail("watchdog: test not finished after " $ MaxSeconds $ " s (role " $ Role $ ", step " $ Step $ ")");
		Finish();
		return;
	}

	if (Role == "host")
		HostTick();
	else
		ClientTick();
}

function Quit(float Delay)
{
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
	local int SaveID;

	if (`TACTICALRULES == none)
	{
		// Main menu: load the test save.
		if (!bLoadRequested && WaitTime > 5 && `ONLINEEVENTMGR.bHasProfileSettings)
		{
			bLoadRequested = true;
			SaveID = `ONLINEEVENTMGR.SaveNameToID(SaveFile);
			`log("AUTOTEST host: loading '" $ SaveFile $ "' (id " $ SaveID $ ")",, 'UnitedResistance');
			if (SaveID < 0)
			{
				Fail("host: save '" $ SaveFile $ "' not found");
				Quit(2);
				return;
			}
			`ONLINEEVENTMGR.LoadGame(SaveID, OnHostSaveLoaded);
			NextPhase();
		}
		return;
	}

	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	if (!bHosting)
	{
		if (`TACTICALRULES.GetStateName() == 'TurnPhase_UnitActions'
			&& !class'XComGameStateVisualizationMgr'.static.VisualizerBusy() && WaitTime > 3)
		{
			bHosting = true;
			`log("AUTOTEST host: mission ready, hosting",, 'UnitedResistance');
			GetSpike().Host(0);
			NextPhase();
		}
	}
	else if (!bShared)
	{
		// The connection's bValidated flag never becomes true with our direct-IP setup: wait a few
		// seconds after the client connected instead (like a player typing URShare).
		if (NetMgr.Connections.Length > 0)
		{
			if (WaitTime > 4)
			{
				bShared = true;
				`log("AUTOTEST host: client connected, sharing the mission",, 'UnitedResistance');
				GetSpike().ShareMission();
				NextPhase();
			}
		}
		else
		{
			WaitTime = 0;
		}
	}
	else if (bClientGone)
	{
		`log("AUTOTEST host: client gone, end of the test",, 'UnitedResistance');
		Finish();
	}
}

function OnHostSaveLoaded(bool bWasSuccessful)
{
	`log("AUTOTEST host: save read " $ (bWasSuccessful ? "OK" : "FAILED"),, 'UnitedResistance');
	if (!bWasSuccessful)
	{
		Fail("host: could not read the save");
		Quit(2);
	}
}

/// From UR_NetSpike.OnConnectionClosed.
function OnConnectionClosed()
{
	if (bActive && Role == "host" && bShared)
		bClientGone = true;
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

function ClientTick()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (`TACTICALRULES == none)
	{
		// Main menu: join the host (retry until the host is up), then wait for the shared mission.
		if (Spike.bIsSharedMissionClient)
			return; // the mission is loading
		if (!bJoined)
		{
			if (WaitTime > 8 && `ONLINEEVENTMGR.bHasProfileSettings)
			{
				bJoined = true;
				++JoinAttempts;
				`log("AUTOTEST client: joining " $ HostAddress $ " (attempt " $ JoinAttempts $ ")",, 'UnitedResistance');
				Spike.Join(HostAddress, 0);
				NextPhase();
			}
		}
		else if (WaitTime > 15 && !class'UR_NetSpike'.static.GetNetMgr().HasClientConnection())
		{
			`log("AUTOTEST client: no connection yet, retrying",, 'UnitedResistance');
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
	local bool bBusy;

	PC = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	History = `XCOMHISTORY;
	Spike = GetSpike();
	TacticalHUD = XComPresentationLayer(PC.Pres).GetTacticalHUD();
	bBusy = class'XComGameStateVisualizationMgr'.static.VisualizerBusy() || PC.m_bInCinematicMode;

	switch (Step)
	{
	case 0: // let the mission settle
		if (!bBusy && WaitTime > 4)
		{
			Info("scenario starts (" $ History.GetNumGameStates() $ " frames)");
			GotoStep(1);
		}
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
		TestUnitID = Unit.ObjectID;
		StartTile = Unit.TileLocation;
		if (!PointCursorNear(PC, Unit))
		{
			Abort("no reachable tile found near " $ Unit.GetFullName());
			break;
		}
		GotoStep(2);
		break;

	case 2: // the movement preview follows the cursor from the selected soldier (what the player sees)
		if (WaitTime < 1.0)
			break;
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		Check(PreviewStartsOn(PC, Unit.TileLocation), "movement preview attached to the selected soldier at mission start (" $ PreviewDesc(PC) $ ")");
		Info("preview ends on the cursor tile: " $ PreviewEndsOn(PC, CursorTile));
		// Click on the tile: same call as XComTacticalInput.
		if (!Check(PC.PerformPath(XGUnit(Unit.GetVisualizer()), true), "PerformPath accepted the move (click)"))
		{
			GotoStep(4);
			break;
		}
		ResultsAtStart = Spike.NumActionResults;
		GotoStep(3);
		break;

	case 3: // the host executes the move, the client sees it
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(TestUnitID));
		if (!SameTile(Unit.TileLocation, StartTile) && !bBusy)
		{
			Pass("move executed by the host and replayed (" $ Unit.GetFullName() $ ", host said: " $ Spike.LastActionResult $ ")");
			GotoStep(4);
		}
		else if (WaitTime > 30)
		{
			Fail("move not replayed after 30 s (host said: " $ Spike.LastActionResult $ ")");
			GotoStep(4);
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
		GotoStep(6);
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
			GotoStep(9);
		}
		else if (WaitTime > 20)
		{
			Fail("ability not replayed after 20 s (host answers=" $ (Spike.NumActionResults - ResultsAtStart) $ ", last: " $ Spike.LastActionResult $ ")");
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
		Check(PC.PerformEndTurn(ePlayerEndTurnType_PlayerInput), "end turn button accepted");
		GotoStep(10);
		break;

	case 10: // the host ends the turn
		if (Spike.NumActionResults > ResultsAtStart)
		{
			if (Check(Left(Spike.LastActionResult, 2) == "OK", "end turn executed by the host (" $ Spike.LastActionResult $ ")"))
				GotoStep(11);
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
		if (!bSawEnemyTurn && FindTurnBegin(TurnStartIndex, false) >= 0)
		{
			bSawEnemyTurn = true;
			Pass("enemy turn started");
		}
		if (bSawEnemyTurn && FindTurnBegin(TurnStartIndex, true) >= 0)
		{
			Pass("new XCOM turn started");
			Info("enemy moves followed by the camera during the enemy turn: " $ EnemyCameraFollows);
			GotoStep(12);
		}
		else if (WaitTime > 300)
		{
			Fail("turn did not come back to XCOM after 300 s (enemy turn seen: " $ bSawEnemyTurn $ ")");
			GotoStep(13);
		}
		break;

	case 12: // new turn: controls and selection like in solo
		if (bBusy || WaitTime < 3)
			break;
		Check(PC.GetInputState() == 'ActiveUnit_Moving', "new turn: input state ActiveUnit_Moving (" $ PC.GetInputState() $ ")");
		Unit = GetSelectedUnit(PC);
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
		Check(PreviewStartsOn(PC, Unit.TileLocation), "new turn: movement preview attached to the selected soldier (" $ PreviewDesc(PC) $ ")");
		GotoStep(13);
		break;

	case 13: // done
		Finish();
		break;
	}
}

function Abort(string Reason)
{
	Fail("scenario aborted: " $ Reason);
	GotoStep(13);
}

function Finish()
{
	`log("AUTOTEST RESULT (" $ Role $ "): " $ NumPassed $ " passed, " $ NumFailed $ " failed, " $ int(Elapsed) $ " s",, 'UnitedResistance');
	if (Role == "client")
		GetSpike().Leave();
	Quit(3);
}

//---------------------------------------------------------------------------------------
// Checks and helpers
//---------------------------------------------------------------------------------------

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
	`log("AUTOTEST PASS: " $ What,, 'UnitedResistance');
}

function Fail(string What)
{
	++NumFailed;
	`log("AUTOTEST FAIL: " $ What,, 'UnitedResistance');
}

function Info(string What)
{
	`log("AUTOTEST INFO: " $ What,, 'UnitedResistance');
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
		if (Units[Idx].ObjectID != ExcludedID && `TACTICALRULES.UnitHasActionsAvailable(Units[Idx]))
			return Units[Idx];
	}
	return none;
}

/// Put the 3D cursor on a reachable tile a few tiles away from the unit, like the mouse would.
function bool PointCursorNear(XComTacticalController PC, XComGameState_Unit Unit)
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
		if (Visualizer.m_kReachableTilesCache.BuildPathToTile(FloorTile, Path) && Path.Length > 1)
		{
			CursorTile = FloorTile;
			XCom3DCursor(PC.Pawn).CursorSetLocation(World.GetPositionFromTileCoordinates(FloorTile));
			Info("cursor put on (" $ FloorTile.X $ "," $ FloorTile.Y $ "," $ FloorTile.Z $ ") near " $ Unit.GetFullName());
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
	local TTile First;

	if (PC.m_kPathingPawn.PathTiles.Length == 0)
		return "no path";
	First = PC.m_kPathingPawn.PathTiles[0];
	return PC.m_kPathingPawn.PathTiles.Length $ " tiles from (" $ First.X $ "," $ First.Y $ "," $ First.Z $ ")";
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

/// History index of the latest turn begin (XCOM or not) after AfterIndex, or -1.
static function int FindTurnBegin(int AfterIndex, bool bXCom)
{
	local XComGameStateHistory History;
	local XComGameState GameState;
	local XComGameStateContext_TacticalGameRule RuleContext;
	local XComGameState_Player PlayerState;
	local int Idx;

	History = `XCOMHISTORY;
	for (Idx = History.GetCurrentHistoryIndex(); Idx > AfterIndex; --Idx)
	{
		GameState = History.GetGameStateFromHistory(Idx);
		RuleContext = GameState != none ? XComGameStateContext_TacticalGameRule(GameState.GetContext()) : none;
		if (RuleContext == none || RuleContext.GameRuleType != eGameRule_PlayerTurnBegin)
			continue;
		PlayerState = XComGameState_Player(History.GetGameStateForObjectID(RuleContext.PlayerRef.ObjectID));
		if (PlayerState != none && (PlayerState.TeamFlag == eTeam_XCom) == bXCom)
			return Idx;
	}
	return -1;
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}
