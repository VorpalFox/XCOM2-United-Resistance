//---------------------------------------------------------------------------------------
//  FILE:    UR_TestRandom.uc
//  PURPOSE: (dev) Automated test, -RandomPlay: a mission for two played at random, to find what no written scenario does.
//
//           The host draws every action (its own and the client's) from a seed written in the log: moves, abilities on any
//           target, a soldier given, the end of the turn; often both players at the same moment. Each one is logged before
//           it is played: after a crash, the last "random: " lines say what led to it.
//           After each round, both games describe every unit at rest (UR_TestAbilities.Describe): the same, or it fails.
//           Our soldiers are healed and reloaded, and killed enemies replaced, at each turn: the mission goes on.
//           Ends after RandomPlay actions, before the time limit, or with the mission. The same seed draws the same way, but the
//           game's own dice and the network's delays differ: a seed helps to find a failure again, it does not promise it.
//---------------------------------------------------------------------------------------

class UR_TestRandom extends UR_TestAbilities;

const CHANCE_END_TURN = 8;      // percent, per round
const CHANCE_GIVE = 6;
const CHANCE_TOGETHER = 60;     // both players at the same moment
const CHANCE_MOVE = 45;
const MOVE_TILES = 9;           // the farthest tile drawn for a move, each way
const TIME_KEPT = 200.0;        // no new round this long before the time limit
const LOST_TIMEOUT = 90.0;

var int Seed, NumActions, NumRounds, NumRaced;
var bool bClientActs, bHostActs, bTogether, bHostStarted;
var float HostDelay, LostSince;
var TestOrder HostOrder;
var string RoundText;               // what this round plays, for the verdict

//---------------------------------------------------------------------------------------
// Draws
//---------------------------------------------------------------------------------------

/// From 0 to Count - 1.
function int Draw(int Count)
{
	Seed = Seed * 1103515245 + 12345;
	return Count > 0 ? ((Seed >>> 16) & 32767) % Count : 0;
}

function bool DrawChance(int Percent)
{
	return Draw(100) < Percent;
}

//---------------------------------------------------------------------------------------
// Preparation (host, alone in the mission)
//---------------------------------------------------------------------------------------

function bool PrepareTick()
{
	local array<XComGameState_Unit> Units;
	local XComGameState_Unit Unit;

	if (PrepareStep > 0)
		return class'XComGameStateVisualizationMgr'.static.VisualizerIdleAndUpToDateWithHistory() && Test.Elapsed - StepTime > 3;
	PrepareStep = 1;
	StepTime = Test.Elapsed;
	Seed = Test.RandomSeed;
	FirstFrame = `XCOMHISTORY.GetCurrentHistoryIndex();
	class'UR_NetSpike'.static.GetXComUnits(Units);
	foreach Units(Unit)
	{
		if (Unit.IsSoldier() && Unit.GetVisualizer() != none)
			SoldierIDs.AddItem(Unit.ObjectID);
	}
	EnemyNames.AddItem('Sectoid');
	EnemyNames.AddItem('AdvTrooperM2');
	EnemyNames.AddItem('Viper');
	EnemyNames.AddItem('AdvStunLancerM1');
	EnemyNames.AddItem('Muton');
	EnemyNames.AddItem('AdvPriestM1');
	EnemyNames.AddItem('AdvShieldBearerM2');
	EnemyNames.AddItem('Archon');
	Test.Info("random: seed " $ Seed $ ", " $ Test.RandomPlay $ " actions, " $ SoldierIDs.Length $ " soldiers");
	return false;
}

//---------------------------------------------------------------------------------------
// Host, in the mission
//---------------------------------------------------------------------------------------

function HostTick(XComTacticalController PC)
{
	local float Waited;

	Test.CloseHelpWindow(PC.Pres);
	Waited = Test.Elapsed - StepTime;
	if (HostStep > 0 && HostStep < 9 && CheckLost())
		return;
	switch (HostStep)
	{
	case 0:
		if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) < Test.NumClients || !AtRest() || Waited < 8)
		{
			WaitedTooLong();
			return;
		}
		Current = -1;
		RoundText = "the mission shared";
		ShareSoldiers();
		Restock();
		GotoHostStep(1);
		return;
	case 1:
		if (!AtRest() && Waited < 30)
			return;
		StartSync(false);
		return;
	case 2: // the next round
		if (`TACTICALRULES.HasTacticalGameEnded())
		{
			Test.Info("random: the mission ended");
			GotoHostStep(9);
			return;
		}
		if (class'UR_TurnSync'.static.CheckXComTurn() != "" && Waited < TURN_TIMEOUT)
			return; // (everyone's points spent: the turn ended by itself)
		if (NumActions >= Test.RandomPlay || Test.Elapsed > Test.MaxSeconds - TIME_KEPT)
		{
			GotoHostStep(9);
			return;
		}
		StartRound();
		return;
	case 4: // this round's actions
		if (bHostActs && !bHostStarted && Waited >= HostDelay)
		{
			bHostStarted = true;
			Order = HostOrder;
			StartUse();
		}
		if (bHostStarted && UseStep > 0)
			UseTick(PC);
		if ((bHostActs && (!bHostStarted || UseStep > 0)) || (bClientActs && !bClientHow))
		{
			if (Waited < REST_TIMEOUT)
				return;
			++NumStuck;
			Test.Fail("random: " $ RoundText $ ": STUCK, no answer after " $ int(Waited) $ " s (host step " $ UseStep $ ", client answered " $ bClientHow $ ")");
			GotoHostStep(9);
			return;
		}
		CheckUses();
		GotoHostStep(5);
		return;
	case 5: // its visualization, and the enemy's turn when it was the last action
		if (`TACTICALRULES.HasTacticalGameEnded())
		{
			GotoHostStep(2);
			return;
		}
		if (!AtRest() || class'UR_TurnSync'.static.CheckXComTurn() != "")
		{
			if (Waited < (class'UR_TurnSync'.static.CheckXComTurn() != "" ? TURN_TIMEOUT : REST_TIMEOUT))
				return;
			++NumStuck;
			Test.Fail("random: " $ RoundText $ ": STUCK, still playing after " $ int(Waited) $ " s (" $ class'UR_TurnSync'.static.CheckXComTurn() $ ")");
			GotoHostStep(9);
			return;
		}
		StartSync(false);
		return;
	case 6:
		SyncTick(Waited);
		return;
	case 7: // the end of the turn, then everyone back on their feet
		if (`TACTICALRULES.HasTacticalGameEnded())
			GotoHostStep(2);
		else
			TurnTick(PC, Waited);
		return;
	case 9:
		ReportRandom();
		Order.Verb = "end";
		SendOrder();
		GotoHostStep(10);
		return;
	case 10:
		if (Waited > 6)
			Test.Finish();
		return;
	}
}

/// Half of the soldiers for the client, whoever had them in the save.
function ShareSoldiers()
{
	local int Idx;

	for (Idx = 0; Idx < SoldierIDs.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.GetOwner(SoldierIDs[Idx]) != Idx % 2)
			class'UR_Ownership'.static.GiveTo(SoldierIDs[Idx], Idx % 2);
	}
}

/// The client's game gone (crash, connection lost) for too long.
function bool CheckLost()
{
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) >= Test.NumClients)
	{
		LostSince = 0;
		return false;
	}
	if (LostSince == 0)
	{
		LostSince = Test.Elapsed;
		Test.Info("random: the client is not synchronized any more (" $ class'UR_Players'.static.DescribeStates() $ "), during: " $ RoundText);
	}
	if (Test.Elapsed - LostSince < LOST_TIMEOUT)
		return false;
	++NumStuck;
	Test.Fail("random: " $ RoundText $ ": the client's game is gone (" $ class'UR_Players'.static.DescribeStates() $ ")");
	GotoHostStep(9);
	return true;
}

function StartRound()
{
	local TestOrder ClientOrder;
	local int UnitID, NewOwner;

	++NumRounds;
	bClientHow = false;
	ClientHow = "";
	How = "";
	bHostStarted = false;
	if (DrawChance(CHANCE_GIVE) && SoldierIDs.Length > 1)
	{
		UnitID = SoldierIDs[Draw(SoldierIDs.Length)];
		NewOwner = class'UR_Ownership'.static.GetOwner(UnitID) == 1 ? 0 : 1;
		if (CountSoldiers(1 - NewOwner) > 1)
		{
			StartLog("soldier " $ UnitID $ " given to " $ (NewOwner == 1 ? "the client" : "the host"));
			class'UR_Ownership'.static.GiveTo(UnitID, NewOwner);
		}
	}
	bTogether = DrawChance(CHANCE_TOGETHER);
	bClientActs = (bTogether || DrawChance(60)) && DrawOrder(1, ClientOrder);
	bHostActs = (bTogether || !bClientActs) && DrawOrder(0, HostOrder);
	if (!bClientActs && !bHostActs)
		bClientActs = DrawOrder(1, ClientOrder);
	bTogether = bClientActs && bHostActs;
	if ((!bClientActs && !bHostActs) || DrawChance(CHANCE_END_TURN))
	{
		StartLog("the end of the turn");
		TurnStep = 0;
		GotoHostStep(7);
		return;
	}
	StartLog((bClientActs ? "client " $ DescribeOrder(ClientOrder) : "") $ (bTogether ? " WITH " : "") $ (bHostActs ? "host " $ DescribeOrder(HostOrder) : ""));
	HostDelay = bTogether ? Draw(30) / 10.0 : 0.0;
	if (bClientActs)
	{
		++NumActions;
		Order = ClientOrder;
		Order.NumFrames = `XCOMHISTORY.GetNumGameStates();
		SendOrder();
	}
	if (bHostActs)
		++NumActions;
	GotoHostStep(4);
}

function StartLog(string Text)
{
	RoundText = "round " $ NumRounds $ " (" $ Text $ ")";
	Test.Info("random: " $ RoundText);
}

function int CountSoldiers(int Slot)
{
	local XComGameState_Unit Unit;
	local int Idx, Count;

	for (Idx = 0; Idx < SoldierIDs.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierIDs[Idx]));
		if (Unit.IsAlive() && !Unit.IsIncapacitated() && !Unit.bRemovedFromPlay && class'UR_Ownership'.static.GetOwner(SoldierIDs[Idx]) == Slot)
			++Count;
	}
	return Count;
}

static function string DescribeOrder(TestOrder What)
{
	local XComGameState_Ability AbilityState;

	AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(What.AbilityID));
	return AbilityState.GetMyTemplateName() $ " by " $ What.UnitID $ (What.TargetID > 0 ? " on " $ What.TargetID : "")
		$ (What.Location.X != 0 ? " at (" $ int(What.Location.X) $ "," $ int(What.Location.Y) $ "," $ int(What.Location.Z) $ ")" : "");
}

/// A refusal is normal when the other player acted meanwhile, or for a place drawn at random; else the two games disagree.
function CheckUses()
{
	if (bClientActs && (InStr(ClientHow, "refused") != INDEX_NONE || InStr(ClientHow, "nothing happened") != INDEX_NONE))
	{
		if (bTogether || InStr(RoundText, " at (") != INDEX_NONE)
		{
			++NumRaced;
			Test.Info("random: " $ RoundText $ ": not played by the client (" $ ClientHow $ ")");
		}
		else
		{
			++NumRefused;
			Test.Fail("random: " $ RoundText $ ": REFUSED (" $ ClientHow $ ")");
		}
	}
	if (bHostActs && How != "" && (InStr(How, "refused") != INDEX_NONE || InStr(How, "nothing happened") != INDEX_NONE))
	{
		++NumRaced;
		Test.Info("random: " $ RoundText $ ": not played by the host (" $ How $ ")");
	}
}

//---------------------------------------------------------------------------------------
// Host: an action drawn
//---------------------------------------------------------------------------------------

function bool DrawOrder(int Slot, out TestOrder NewOrder)
{
	local array<int> UnitIDs;
	local int Idx;

	for (Idx = 0; Idx < SoldierIDs.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.GetOwner(SoldierIDs[Idx]) == Slot)
			UnitIDs.AddItem(SoldierIDs[Idx]);
	}
	while (UnitIDs.Length > 0)
	{
		Idx = Draw(UnitIDs.Length);
		if (DrawUnitOrder(UnitIDs[Idx], NewOrder))
			return true;
		UnitIDs.Remove(Idx, 1);
	}
	return false;
}

function bool DrawUnitOrder(int UnitID, out TestOrder NewOrder)
{
	local GameRulesCache_Unit UnitCache;
	local array<AvailableAction> Actions;
	local AvailableAction Action, MoveAction;
	local XComGameState_Unit Unit;
	local XComGameState_Ability AbilityState;
	local TestOrder Empty;
	local StateObjectReference Ref;

	NewOrder = Empty;
	NewOrder.UnitID = UnitID;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	if (!Unit.IsAlive() || Unit.IsIncapacitated() || Unit.bRemovedFromPlay || Unit.GetTeam() != eTeam_XCom)
		return false;
	Ref.ObjectID = UnitID;
	`TACTICALRULES.GetGameRulesCache_Unit(Ref, UnitCache);
	foreach UnitCache.AvailableActions(Action)
	{
		AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
		if (AbilityState == none || Action.AvailableCode != 'AA_Success' || !AbilityState.IsAbilityInputTriggered())
			continue;
		if (AbilityState.GetMyTemplateName() == 'StandardMove')
			MoveAction = Action;
		else if (IsPlayable(AbilityState))
			Actions.AddItem(Action);
	}
	if (MoveAction.AbilityObjectRef.ObjectID > 0 && (Actions.Length == 0 || DrawChance(CHANCE_MOVE)) && DrawMove(Unit, NewOrder))
	{
		NewOrder.AbilityID = MoveAction.AbilityObjectRef.ObjectID;
		return true;
	}
	if (Actions.Length == 0)
		return false;
	Action = Actions[Draw(Actions.Length)];
	AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
	NewOrder.Verb = bTogether ? "usenow" : "use";
	NewOrder.AbilityID = AbilityState.ObjectID;
	if (NeedsLocation(AbilityState))
		NewOrder.Location = DrawPlace(Unit, AbilityState);
	else if (Action.AvailableTargets.Length > 0)
		NewOrder.TargetID = Action.AvailableTargets[Draw(Action.AvailableTargets.Length)].PrimaryTarget.ObjectID;
	return true;
}

/// Not the ones that take a soldier out of the mission, open a screen of their own or follow another one.
static function bool IsPlayable(XComGameState_Ability AbilityState)
{
	local X2AbilityTemplate Template;

	Template = AbilityState.GetMyTemplate();
	if (Template.bIsPassive || Template.eAbilityIconBehaviorHUD == eAbilityIconBehavior_NeverShow)
		return false;
	return !class'UR_Actions'.static.IsHackAbility(Template.DataName) && !class'UR_Actions'.static.IsSecondStepAbility(Template.DataName)
		&& InStr(string(Template.DataName), "Evac",, true) == INDEX_NONE;
}

/// A reachable tile around the soldier.
function bool DrawMove(XComGameState_Unit Unit, out TestOrder NewOrder)
{
	local XGUnit Visualizer;
	local array<TTile> Path;
	local TTile Tile, FloorTile;
	local vector Place;
	local int Try;

	Visualizer = XGUnit(Unit.GetVisualizer());
	if (Visualizer == none || Visualizer.m_kReachableTilesCache == none)
		return false;
	for (Try = 0; Try < 20; ++Try)
	{
		Tile = Unit.TileLocation;
		Tile.X += Draw(MOVE_TILES * 2 + 1) - MOVE_TILES;
		Tile.Y += Draw(MOVE_TILES * 2 + 1) - MOVE_TILES;
		Place = `XWORLD.GetPositionFromTileCoordinates(Tile);
		if (!`XWORLD.GetFloorTileForPosition(Place, FloorTile) || FloorTile == Unit.TileLocation)
			continue;
		if (!Visualizer.m_kReachableTilesCache.BuildPathToTile(FloorTile, Path) || Path.Length < 2)
			continue;
		NewOrder.Verb = bTogether ? "movenow" : "move";
		NewOrder.Location = `XWORLD.GetPositionFromTileCoordinates(FloorTile);
		return true;
	}
	return false;
}

/// On an enemy it can reach, else a tile around the soldier.
function vector DrawPlace(XComGameState_Unit Unit, XComGameState_Ability AbilityState)
{
	local XComGameState_Unit Enemy;
	local array<vector> Places;
	local vector Here, Place;
	local TTile Tile;
	local float Range;

	Here = `XWORLD.GetPositionFromTileCoordinates(Unit.TileLocation);
	Range = `METERSTOUNITS(X2AbilityTarget_Cursor(AbilityState.GetMyTemplate().AbilityTargetStyle).GetCursorRangeMeters(AbilityState));
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Enemy)
	{
		if (!Enemy.IsAlive() || Enemy.bRemovedFromPlay || Enemy.GetTeam() != eTeam_Alien)
			continue;
		Place = `XWORLD.GetPositionFromTileCoordinates(Enemy.TileLocation);
		if (VSize(Place - Here) < Range)
			Places.AddItem(Place);
	}
	if (Places.Length > 0 && DrawChance(70))
		return Places[Draw(Places.Length)];
	Tile = Unit.TileLocation;
	Tile.X += Draw(9) - 4;
	Tile.Y += 2 + Draw(3);
	Test.FreeFloorTile(Tile);
	return `XWORLD.GetPositionFromTileCoordinates(Tile);
}

//---------------------------------------------------------------------------------------
// Host: the mission kept going
//---------------------------------------------------------------------------------------

/// Our soldiers healed and reloaded, three enemies at least.
function Restock()
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local XComGameState_Item Item;
	local array<XComGameState_Item> Items;
	local int Idx;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: random play, soldiers healed");
	XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = BuildSceneVisualization;
	for (Idx = 0; Idx < SoldierIDs.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierIDs[Idx]));
		if (!Unit.IsAlive() || Unit.IsIncapacitated() || Unit.bRemovedFromPlay)
			continue;
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', SoldierIDs[Idx]));
		if (Unit.GetBaseStat(eStat_HP) < TEST_HP)
			Unit.SetBaseMaxStat(eStat_HP, TEST_HP);
		Unit.SetCurrentStat(eStat_HP, Unit.GetMaxStat(eStat_HP));
		Items = Unit.GetAllInventoryItems(NewGameState, true);
		foreach Items(Item)
		{
			if (Item.GetClipSize() <= 0 || Item.Ammo >= Item.GetClipSize())
				continue;
			Item = XComGameState_Item(NewGameState.ModifyStateObject(class'XComGameState_Item', Item.ObjectID));
			Item.Ammo = Item.GetClipSize();
		}
	}
	`TACTICALRULES.SubmitGameState(NewGameState);
	for (Idx = 0; Idx < 3; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(EnemyIDs[Idx]));
		if (Unit != none && Unit.IsAlive() && !Unit.bRemovedFromPlay)
			continue;
		Spots.Length = 0; // (around the squad where it is now)
		if (FindHome())
			SpawnEnemies();
		return;
	}
}

/// After a turn's comparison, the next turn starts on a restocked scene.
function SetVerdict(string Problem)
{
	if (Problem != "")
	{
		++NumDifferent;
		Test.Fail("random: " $ RoundText $ ": " $ Problem);
	}
	else
	{
		++NumWorked;
		Test.Pass("random: " $ RoundText $ ", the same on both games" $ ((bClientActs && ClientHow != "") ? " (client: " $ ClientHow $ ")" : ""));
	}
	if (bForTurn)
	{
		bForTurn = false;
		Restock();
	}
}

function ReportRandom()
{
	Test.Check(NumDifferent == 0 && NumStuck == 0 && NumRefused == 0 && NumActions > 0, "random: seed " $ Test.RandomSeed $ ": " $ NumActions $ " actions in " $ NumRounds $ " rounds, "
		$ NumTurns $ " enemy turn(s), " $ NumWorked $ " comparisons the same, " $ NumDifferent $ " different, " $ NumRefused $ " refused, " $ NumStuck $ " stuck ("
		$ NumRaced $ " not played, the other player first or no such place)");
}

//---------------------------------------------------------------------------------------
// Either game: the order carried out
//---------------------------------------------------------------------------------------

/// Client: an order for the same moment as the host's does not wait for this game to be at rest.
function ClientTick(XComTacticalController PC)
{
	if (bOrder && Answers.Length == 0 && UseStep == 0 && (Order.Verb == "usenow" || Order.Verb == "movenow" || Order.Verb == "move"))
	{
		if (Order.Verb == "move" && (`XCOMHISTORY.GetNumGameStates() < Order.NumFrames || !AtRest()))
			return;
		bOrder = false;
		Test.Info("random: " $ DescribeOrder(Order));
		StartUse();
		return;
	}
	super.ClientTick(PC);
}

function UseTick(XComTacticalController PC)
{
	if (Left(Order.Verb, 4) == "move")
		MoveTick(PC);
	else
		super.UseTick(PC);
}

/// A move as a player's click does it: soldier selected, cursor on the tile, click.
function MoveTick(XComTacticalController PC)
{
	local XComGameState_Unit Unit;
	local XGUnit Visualizer;
	local AvailableAction Action;
	local array<TTile> Path;
	local TTile Tile;
	local float Waited;

	Waited = Test.Elapsed - UseTime;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Order.UnitID));
	Visualizer = XGUnit(Unit.GetVisualizer());
	switch (UseStep)
	{
	case 1:
		if (PC.ControllingUnit.ObjectID != Order.UnitID)
			PC.Visualizer_SelectUnit(Unit);
		GotoUseStep(2);
		return;
	case 2:
		if (Waited < 0.8)
			return;
		Tile = `XWORLD.GetTileCoordinatesFromPosition(Order.Location);
		XCom3DCursor(PC.Pawn).CursorSetLocation(Order.Location);
		PC.m_kPathingPawn.Tick(0);
		if (PC.ControllingUnit.ObjectID == Order.UnitID && class'UR_AutoTest'.static.PreviewStartsOn(PC, Unit.TileLocation)
			&& class'UR_AutoTest'.static.PreviewEndsOn(PC, Tile) && PC.PerformPath(Visualizer, true))
			How = "with a click";
		else if (!FindAction(Order.UnitID, Order.AbilityID, Action) || Action.AvailableCode != 'AA_Success' || Visualizer.m_kReachableTilesCache == none
			|| !Visualizer.m_kReachableTilesCache.BuildPathToTile(Tile, Path) || Path.Length < 2)
		{
			How = "refused here: no such move now (" $ Action.AvailableCode $ ")";
			UseStep = 0;
			return;
		}
		else
		{
			How = "sent without a click";
			class'XComGameStateContext_Ability'.static.ActivateAbility(Action,,,, Path);
		}
		GotoUseStep(3);
		return;
	case 3:
		if (IsUseSeen())
		{
			if (!GetSpike().bHostingServer && Left(GetSpike().LastActionResult, 2) != "OK")
				How = GetSpike().LastActionResult $ ", " $ How;
			UseStep = 0;
			return;
		}
		if (Waited < 12)
			return;
		How = "nothing happened, " $ How;
		UseStep = 0;
		return;
	}
}

defaultproperties
{
}
