//---------------------------------------------------------------------------------------
//  FILE:    UR_TurnSync.uc
//  PURPOSE: Work item 3: simultaneous XCOM turn. All players play the XCOM turn at the same time;
//           the turn ends only when ALL of them (host and synchronized clients) have pressed End turn.
//           The others are told who is ready. When no XCOM soldier can act any more, the game ends the turn by
//           itself like in solo (unchanged).
//
//           State on the host (UR_NetSpike.EndTurnReadySlots, copied to the clients), reset when
//           a new XCOM turn begins (ReadyTurnIndex: history index of the turn the flags belong to).
//           Host's button: UR_TacticalController.PerformEndTurn -> OnHostEndTurn.
//           Client's button: UR_MPTacticalController.PerformEndTurn -> UR_EndTurn -> OnClientEndTurn.
//           The host tells the clients who is ready (UR_TurnStatus), UR_TurnStatusListener shows it on screen.
//           A player who pressed End turn is done for this turn: the host removes the action points of the
//           soldiers it controls (ConsumeActionPoints; overwatch, a reserve point, stays).
//           #24: End turn pressed again while waiting takes it back (TakeBack): the points removed are given back.
//           A player none of whose soldiers can act any more is made ready by itself (AutoReady), for good this turn
//           (playtest of 2026-12-15: one player out of actions and the other pressing End turn did not end it).
//---------------------------------------------------------------------------------------

class UR_TurnSync extends Object;

const CMD_TURN_STATUS = "UR_TurnStatus"; // H -> C (all): int count, then the slots of the players ready
const CMD_TAKE_BACK = "UR_TakeBackEndTurn"; // C -> H: no parameters; answered with UR_ActionResult

/// Host: the host pressed End turn. Returns true if the turn ends now (everybody ready).
static function bool OnHostEndTurn()
{
	ResetIfNewTurn();
	SetReady(class'UR_Players'.const.HOST_SLOT);
	if (AllReady())
	{
		class'UR_NetSpike'.static.Say("End of the XCOM turn: every player is ready");
		Reset();
		SendStatus();
		return true;
	}
	ConsumeActionPoints(class'UR_Players'.const.HOST_SLOT);
	class'UR_NetSpike'.static.Say("You are ready to end the turn: waiting for the other players");
	SendStatus();
	return false;
}

/// Host: a client pressed End turn (UR_EndTurn). Returns the answer for the client.
static function string OnClientEndTurn(int Slot)
{
	local string Refusal;

	Refusal = CheckXComTurn();
	if (Refusal != "")
		return Refusal;
	ResetIfNewTurn();
	SetReady(Slot);
	if (AllReady())
	{
		Reset();
		SendStatus();
		return class'UR_Actions'.static.EndTurnOnHost();
	}
	ConsumeActionPoints(Slot);
	SendStatus();
	if (!IsReady(class'UR_Players'.const.HOST_SLOT))
	{
		class'UR_NetSpike'.static.Say("The " $ class'UR_Players'.static.SlotName(Slot) $ " is ready to end the turn: press End turn when you are done");
		return "OK: ready, waiting for the host to end its turn";
	}
	return "OK: ready, waiting for the other players to end their turn";
}

/// Client: End turn pressed again while ready: the host gives our soldiers their points back (TakeBack).
static function bool RequestTakeBack()
{
	local array<byte> Params;

	class'UR_Log'.static.Add("Client action: end turn taken back");
	Params.Length = 0;
	class'UR_Players'.static.SendToHost(CMD_TAKE_BACK, Params);
	return true;
}

/// Host: the player is ready in this XCOM turn (the flags of an older turn forgotten first).
static function bool IsReadyThisTurn(int Slot)
{
	ResetIfNewTurn();
	return IsReady(Slot);
}

/// Host: the player takes its End turn back (#24): no longer ready, the action points removed given back to its
/// soldiers that can still act (one killed or stunned meanwhile stays as it is).
static function string TakeBack(int Slot)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local UR_NetSpike Spike;
	local array<string> Points;
	local string Refusal, Names, PointName;
	local int Idx;

	Refusal = CheckXComTurn();
	if (Refusal != "")
		return Refusal;
	if (!IsReadyThisTurn(Slot))
		return "refused: not ready this turn";
	Spike = GetSpike();
	if (Spike.EndTurnLockedSlots.Find(Slot) != INDEX_NONE)
	{
		if (Slot == class'UR_Players'.const.HOST_SLOT)
			class'UR_NetSpike'.static.Say("Your soldiers cannot act any more: your End turn stays");
		return "refused: none of your soldiers can act any more";
	}
	Spike.EndTurnReadySlots.RemoveItem(Slot);
	for (Idx = Spike.TakenPointsUnits.Length - 1; Idx >= 0; --Idx)
	{
		if (Spike.TakenPointsSlots[Idx] != Slot)
			continue;
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Spike.TakenPointsUnits[Idx]));
		if (Unit != none && Unit.IsAlive() && Unit.IsAbleToAct() && Unit.ActionPoints.Length == 0)
		{
			if (NewGameState == none)
				NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR: " $ class'UR_Players'.static.SlotName(Slot) $ " took its End turn back");
			Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
			ParseStringIntoArray(Spike.TakenPointsNames[Idx], Points, ",", true);
			foreach Points(PointName)
				Unit.ActionPoints.AddItem(name(PointName));
			Names $= (Names == "" ? "" : ", ") $ Unit.GetFullName();
		}
		Spike.TakenPointsUnits.Remove(Idx, 1);
		Spike.TakenPointsSlots.Remove(Idx, 1);
		Spike.TakenPointsNames.Remove(Idx, 1);
	}
	if (NewGameState != none)
		`TACTICALRULES.SubmitGameState(NewGameState);
	class'UR_Log'.static.Add("TurnSync: " $ class'UR_Players'.static.SlotName(Slot) $ " took its End turn back, action points given back: " $ Names);
	if (Slot == class'UR_Players'.const.HOST_SLOT)
		class'UR_NetSpike'.static.Say("End turn taken back: your soldiers can act again");
	SendStatus();
	return "OK: end turn taken back";
}

/// Host: a player left (UR_Players.OnPlayerLost): if everybody still there is ready, end the turn.
static function OnPlayerLeft()
{
	if (GetSpike().EndTurnReadySlots.Length > 0 && CheckXComTurn() == "" && AllReady())
	{
		class'UR_NetSpike'.static.Say("End of the XCOM turn: every player still there is ready");
		Reset();
		SendStatus();
		class'UR_Actions'.static.EndTurnOnHost();
	}
}

/// Every player who plays now (host, synchronized clients) pressed End turn. A player loading the mission
/// or away does not count.
static function bool AllReady()
{
	local UR_NetSpike Spike;
	local int Slot;

	Spike = GetSpike();
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if ((Slot == class'UR_Players'.const.HOST_SLOT || Spike.PlayerStates[Slot] == class'UR_Players'.const.STATE_SYNCED) && !IsReady(Slot))
			return false;
	}
	return IsReady(class'UR_Players'.const.HOST_SLOT);
}

static function bool IsReady(int Slot)
{
	return GetSpike().EndTurnReadySlots.Find(Slot) != INDEX_NONE;
}

static function SetReady(int Slot)
{
	if (!IsReady(Slot))
		GetSpike().EndTurnReadySlots.AddItem(Slot);
}

/// Client: who is ready.
static function OnStatusReceived(array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Count, Idx;

	Spike = GetSpike();
	Spike.EndTurnReadySlots.Length = 0;
	Count = class'UR_Players'.static.GetInt(Params);
	for (Idx = 0; Idx < Count; ++Idx)
		Spike.EndTurnReadySlots.AddItem(class'UR_Players'.static.GetInt(Params));
	if (Count > 0 && !IsReady(Spike.LocalSlot))
		class'UR_NetSpike'.static.Say(Count $ " player(s) ready to end the turn: press End turn when you are done");
}

static function SendStatus()
{
	local UR_NetSpike Spike;
	local array<byte> Params;
	local int Slot;

	Spike = GetSpike();
	class'UR_Players'.static.AddInt(Spike.EndTurnReadySlots.Length, Params);
	foreach Spike.EndTurnReadySlots(Slot)
		class'UR_Players'.static.AddInt(Slot, Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_TURN_STATUS, Params);
}

/// Host: the player pressed End turn before the others: the soldiers it controls (the host: its own and
/// those of absent players) lose their action points for this turn, so that it cannot play on.
static function ConsumeActionPoints(int Slot)
{
	local array<XComGameState_Unit> Units;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local int Idx, UnitOwner, Point;
	local string Names, Removed;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		UnitOwner = class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID);
		if (Units[Idx].ActionPoints.Length == 0
			|| (UnitOwner != Slot && !(Slot == class'UR_Players'.const.HOST_SLOT && !class'UR_Players'.static.IsPresent(UnitOwner))))
			continue;
		if (NewGameState == none)
			NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR: " $ class'UR_Players'.static.SlotName(Slot) $ " ended its turn");
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Units[Idx].ObjectID));
		// kept to be given back (#24)
		Removed = "";
		for (Point = 0; Point < Unit.ActionPoints.Length; ++Point)
			Removed $= (Point > 0 ? "," : "") $ Unit.ActionPoints[Point];
		GetSpike().TakenPointsUnits.AddItem(Unit.ObjectID);
		GetSpike().TakenPointsSlots.AddItem(Slot);
		GetSpike().TakenPointsNames.AddItem(Removed);
		Unit.ActionPoints.Length = 0;
		Names $= (Names == "" ? "" : ", ") $ Unit.GetFullName();
	}
	if (NewGameState == none)
		return;
	`TACTICALRULES.SubmitGameState(NewGameState);
	class'UR_Log'.static.Add("TurnSync: " $ class'UR_Players'.static.SlotName(Slot) $ " ready, action points removed: " $ Names);
}

/// Host, polled by UR_TurnStatusListener: the turn ended without the button (no soldier could act any more,
/// or the enemy turn began): forget who was ready, and tell the clients.
static function HostPoll()
{
	if (GetSpike().EndTurnReadySlots.Length > 0 && CheckXComTurn() != "")
	{
		Reset();
		SendStatus();
	}
}

/// "" during the XCOM unit actions phase, else the refusal.
static function string CheckXComTurn()
{
	local X2TacticalGameRuleset Rules;
	local XComGameState_Player PlayerState;

	Rules = `TACTICALRULES;
	if (Rules == none)
		return "refused: the host is not in a tactical mission";
	PlayerState = XComGameState_Player(`XCOMHISTORY.GetGameStateForObjectID(Rules.GetCachedUnitActionPlayerRef().ObjectID));
	if (PlayerState == none || PlayerState.TeamFlag != eTeam_XCom || Rules.GetStateName() != 'TurnPhase_UnitActions')
		return "refused: it is not the XCOM turn (" $ Rules.GetStateName() $ ")";
	return "";
}

/// The ready flags belong to one XCOM turn: forget them when a newer one began.
static function ResetIfNewTurn()
{
	local UR_NetSpike Spike;
	local int TurnIndex;

	Spike = GetSpike();
	TurnIndex = FindTurnBegin(-1, true);
	if (TurnIndex != Spike.ReadyTurnIndex)
	{
		Reset();
		Spike.ReadyTurnIndex = TurnIndex;
	}
	if (CheckXComTurn() == "" && class'XComGameStateVisualizationMgr'.static.VisualizerIdleAndUpToDateWithHistory())
		AutoReady();
}

/// Host: the players none of whose soldiers can act any more are ready (and stay so: TakeBack refused); the turn
/// ends if every player is.
static function AutoReady()
{
	local UR_NetSpike Spike;
	local bool bChanged;
	local int Slot;

	Spike = GetSpike();
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if ((Slot != class'UR_Players'.const.HOST_SLOT && Spike.PlayerStates[Slot] != class'UR_Players'.const.STATE_SYNCED)
			|| IsReady(Slot) || CanAct(Slot))
			continue;
		SetReady(Slot);
		Spike.EndTurnLockedSlots.AddItem(Slot);
		bChanged = true;
		class'UR_Log'.static.Add("TurnSync: " $ class'UR_Players'.static.SlotName(Slot) $ " ready by itself: none of its soldiers can act");
		if (Slot == class'UR_Players'.const.HOST_SLOT)
			class'UR_NetSpike'.static.Say("Your soldiers cannot act any more: you are ready to end the turn");
	}
	if (!bChanged)
		return;
	if (AllReady())
	{
		class'UR_NetSpike'.static.Say("End of the XCOM turn: every player is ready");
		Reset();
		SendStatus();
		class'UR_Actions'.static.EndTurnOnHost();
		return;
	}
	SendStatus();
}

/// Host: one of the soldiers the player controls (the host: its own and those of absent players) has action points.
static function bool CanAct(int Slot)
{
	local array<XComGameState_Unit> Units;
	local int Idx, UnitOwner;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		UnitOwner = class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID);
		if (Units[Idx].ActionPoints.Length > 0 && Units[Idx].IsAbleToAct()
			&& (UnitOwner == Slot || (Slot == class'UR_Players'.const.HOST_SLOT && !class'UR_Players'.static.IsPresent(UnitOwner))))
			return true;
	}
	return false;
}

/// History index of the latest turn begin (XCOM or not) after AfterIndex, or -1.
static function int FindTurnBegin(int AfterIndex, bool bXCom)
{
	local XComGameStateHistory History;
	local XComGameStateContext_TacticalGameRule RuleContext;
	local XComGameState_Player PlayerState;

	History = `XCOMHISTORY;
	// (the native iterator, from the last frame back to AfterIndex + 1: #79)
	foreach History.IterateContextsByClassType(class'XComGameStateContext_TacticalGameRule', RuleContext, , true, Max(0, AfterIndex + 1))
	{
		if (RuleContext.GameRuleType != eGameRule_PlayerTurnBegin || RuleContext.AssociatedState == none)
			continue;
		PlayerState = XComGameState_Player(History.GetGameStateForObjectID(RuleContext.PlayerRef.ObjectID));
		if (PlayerState != none && (PlayerState.TeamFlag == eTeam_XCom) == bXCom)
			return RuleContext.AssociatedState.HistoryIndex;
	}
	return -1;
}

static function Reset()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	Spike.EndTurnReadySlots.Length = 0;
	Spike.EndTurnLockedSlots.Length = 0;
	Spike.TakenPointsUnits.Length = 0;
	Spike.TakenPointsSlots.Length = 0;
	Spike.TakenPointsNames.Length = 0;
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}
