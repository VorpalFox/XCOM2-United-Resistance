//---------------------------------------------------------------------------------------
//  FILE:    UR_CovertActions.uc
//  PURPOSE: 3.0 (#17): the covert actions, prepared together on the host's Avenger.
//
//           The preparation is the host's game state (the action's staff slots, its cost slots), shared by every
//           player's screen (UR_UICovertActions). It lasts while someone looks at it: each player's screen tells the
//           host which action it shows (CMD_COVERT_VIEW, 0 when closed). A player who leaves an action takes its
//           soldiers back; once nobody looks at it any more, the action is emptied as the game's screen does on
//           leaving (its slots, its costs).
//
//           Intents (UR_Intents, the host runs them as the screen's slots do):
//           - CAT_COVERT_SLOT, no right: one's own soldier put in a free slot of the action one looks at, or taken
//             back; each player takes back only its own soldiers, the host too (#104's rule). Engineers and
//             scientists: the staff's rights (CAT_STAFF_ASSIGN, CAT_STAFF_MOVE).
//           - CAT_COVERT_COST, no right of its own: an optional cost chosen or dropped (data: its index), under the
//             spending rights of what it costs.
//           - CAT_COVERT_LAUNCH, a right (allowed or not: a covert action cannot be cancelled once launched): the
//             action launched (XComGameState_CovertAction.StartAction), under the spending rights of its costs.
//
//           Rewards are the campaign's (XCOM's), as the game gives them; what the soldiers sent gain stays theirs
//           (their players'). A new soldier (a faction's) goes to the player with the most soldiers on the action,
//           the one who launched it on a tie (HostTick, once the action is done). A rescued soldier is the same soldier
//           as before: it keeps its player.
//---------------------------------------------------------------------------------------

class UR_CovertActions extends Object;

const CMD_COVERT_VIEW = "UR_CovertView"; // C -> H (slot): int the covert action the player's screen shows (0: none)

//---------------------------------------------------------------------------------------
// Both
//---------------------------------------------------------------------------------------

/// A shared Avenger: a client on the host's, or the host with players on it.
static function bool IsShared()
{
	return class'UR_StrategyClientListener'.static.IsStrategyClient() || class'UR_StrategyClientListener'.static.IsCoopHost();
}

/// The covert action our screen shows now (0: closed): the host keeps it (HostSetViewing).
static function SetViewing(int ActionID)
{
	local array<byte> Params;
	local UR_NetSpike Spike;

	Spike = class'UR_Intents'.static.GetSpike();
	if (Spike == none)
		return;
	if (class'UR_StrategyClientListener'.static.IsStrategyClient())
	{
		if (Spike.CovertViewSent == ActionID)
			return;
		Spike.CovertViewSent = ActionID;
		class'UR_Log'.static.Add("CovertActions: our screen shows " $ ActionName(ActionID) $ ", told to the host");
		class'UR_Players'.static.AddInt(ActionID, Params);
		class'UR_Players'.static.SendToHost(CMD_COVERT_VIEW, Params);
		return;
	}
	if (class'UR_StrategyClientListener'.static.IsCoopHost())
		HostSetViewing(class'UR_Players'.const.HOST_SLOT, ActionID);
}

/// Our own move on a covert action: a client sends it (false if not sent: one already on its way); the host runs it
/// as its player, the players told.
static function bool Act(string Category, string Verb, int ObjectID, string Data)
{
	local string Reason, Detail;
	local int NoticeID;

	if (class'UR_StrategyClientListener'.static.IsStrategyClient())
		return class'UR_Intents'.static.Send(Category, Verb, ObjectID, Data);
	NoticeID = ObjectID;
	if (Category == class'UR_Intents'.const.CAT_COVERT_COST || Category == class'UR_Intents'.const.CAT_COVERT_LAUNCH)
		Reason = class'UR_Intents'.static.CheckSpending(Category, Verb, ObjectID, Data);
	if (Reason == "")
		Reason = Run(class'UR_Players'.const.HOST_SLOT, Category, Verb, NoticeID, Data, Detail);
	class'UR_Log'.static.Add("CovertActions: our own " $ Category $ " " $ Verb $ " " $ ObjectID $ " (" $ Data $ "): " $ (Reason == "" ? "done" : Reason));
	if (Reason != "")
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		class'UR_Intents'.static.Banner(class'UR_Intents'.default.m_strRefused, class'UR_Intents'.static.ReasonText(Reason, Detail), eUIState_Bad);
	}
	else
	{
		class'UR_Intents'.static.SendHostNotice(Category, Verb, NoticeID, 0, Detail);
	}
	class'UR_StrategyClientListener'.static.RefreshOpenScreens();
	return true;
}

static function string ActionName(int ActionID)
{
	local XComGameState_CovertAction Action;

	Action = XComGameState_CovertAction(`XCOMHISTORY.GetGameStateForObjectID(ActionID));
	return Action != none ? Action.GetMyTemplateName() $ " (" $ ActionID $ ")" : string(ActionID);
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host: a player's screen shows another covert action (CMD_COVERT_VIEW).
static function OnView(int Slot, array<byte> Params)
{
	HostSetViewing(Slot, class'UR_Players'.static.GetInt(Params));
}

/// Host: what this player looks at now; the action it leaves gives its soldiers back (Leave).
static function HostSetViewing(int Slot, int ActionID)
{
	local UR_NetSpike Spike;
	local int Old;

	Spike = class'UR_Intents'.static.GetSpike();
	if (Spike == none || Slot < 0)
		return;
	if (Spike.CovertViewing.Length <= Slot)
		Spike.CovertViewing.Length = Slot + 1;
	Old = Spike.CovertViewing[Slot];
	if (Old == ActionID)
		return;
	Spike.CovertViewing[Slot] = ActionID;
	class'UR_Log'.static.Add("CovertActions: the " $ class'UR_Players'.static.SlotName(Slot) $ " looks at " $ ActionName(ActionID)
		$ (Old != 0 ? ", left " $ ActionName(Old) : ""));
	if (Old != 0)
		Leave(Slot, Old);
}

static function bool IsViewed(UR_NetSpike Spike, int ActionID)
{
	return ActionID != 0 && Spike.CovertViewing.Find(ActionID) != INDEX_NONE;
}

static function bool IsViewedBy(int Slot, int ActionID)
{
	local UR_NetSpike Spike;

	Spike = class'UR_Intents'.static.GetSpike();
	return Spike != none && Slot >= 0 && Slot < Spike.CovertViewing.Length && Spike.CovertViewing[Slot] == ActionID;
}

/// Host: a player left a covert action not launched: its soldiers back; nobody on it any more: emptied, its costs
/// dropped (UICovertActions.ClearSlots).
static function Leave(int Slot, int ActionID)
{
	local UR_NetSpike Spike;
	local XComGameState NewGameState;
	local XComGameState_CovertAction Action;
	local XComGameState_StaffSlot StaffSlot;
	local XComGameState_Unit Unit;
	local int Idx, NumBack;
	local bool bNobody;

	Spike = class'UR_Intents'.static.GetSpike();
	Action = XComGameState_CovertAction(`XCOMHISTORY.GetGameStateForObjectID(ActionID));
	if (Action == none || Action.bStarted)
		return;
	bNobody = !IsViewed(Spike, ActionID);
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR: covert action left");
	for (Idx = 0; Idx < Action.StaffSlots.Length; ++Idx)
	{
		StaffSlot = Action.GetStaffSlot(Idx);
		if (StaffSlot == none || !StaffSlot.IsSlotFilled())
			continue;
		Unit = StaffSlot.GetAssignedStaff();
		if (!bNobody && (Unit == none || !Unit.IsSoldier() || class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID) != Slot))
			continue;
		StaffSlot.EmptySlot(NewGameState);
		++NumBack;
	}
	if (bNobody)
	{
		Action = XComGameState_CovertAction(NewGameState.ModifyStateObject(class'XComGameState_CovertAction', ActionID));
		Action.ResetAllCostSlots(NewGameState);
	}
	Spike.NumCovertLeft += NumBack;
	if (NewGameState.GetNumGameStateObjects() == 0)
	{
		`XCOMHISTORY.CleanupPendingGameState(NewGameState);
		return;
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'UR_Log'.static.Add("CovertActions: " $ ActionName(ActionID) $ " left by the " $ class'UR_Players'.static.SlotName(Slot) $ ", "
		$ NumBack $ " unit(s) taken off" $ (bNobody ? ", nobody on it: emptied" : ""));
	class'UR_StrategyClientListener'.static.RefreshOpenScreens();
}

/// Host: a covert action's intent (UR_Intents.OnIntent): "" if done, else the reason key. ObjectID: what the notice
/// names (a slot's: the unit).
static function string Run(int Player, string Category, string Verb, out int ObjectID, string Data, out string Detail)
{
	switch (Category)
	{
	case class'UR_Intents'.const.CAT_COVERT_SLOT:
		return StaffSlot(Player, Verb, ObjectID, Data, Detail);
	case class'UR_Intents'.const.CAT_COVERT_COST:
		return Cost(Player, Verb, ObjectID, int(Data), Detail);
	case class'UR_Intents'.const.CAT_COVERT_LAUNCH:
		return Launch(Player, ObjectID, Detail);
	}
	return class'UR_Intents'.const.REASON_UNKNOWN;
}

/// Host: a unit put in a covert action's slot (data: the unit) or taken out, as UICovertActionStaffSlot does it
/// (AssignStaffToSlot, EmptySlot). The action must be the one the player looks at.
static function string StaffSlot(int Player, string Verb, out int SlotID, string Data, out string Detail)
{
	local XComGameState_StaffSlot Slot;
	local XComGameState_CovertAction Action;
	local XComGameState_Unit Unit, Current;
	local StaffUnitInfo UnitInfo;
	local int Owner;

	Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(SlotID));
	Action = Slot != none ? XComGameState_CovertAction(`XCOMHISTORY.GetGameStateForObjectID(Slot.CovertAction.ObjectID)) : none;
	if (Action == none)
		return class'UR_Intents'.const.REASON_UNKNOWN;
	Detail = Action.GetDisplayName();
	if (Action.bStarted || !IsViewedBy(Player, Action.ObjectID))
		return class'UR_Intents'.const.REASON_NOT_AVAILABLE;
	Current = Slot.GetAssignedStaff();
	if (Verb == class'UR_Intents'.const.VERB_UNASSIGN)
	{
		if (Current == none)
			return class'UR_Intents'.const.REASON_NOT_AVAILABLE;
		if (!MayTakeOut(Player, Current, Detail))
			return Detail == "" ? class'UR_Intents'.const.REASON_DENIED : class'UR_Intents'.const.REASON_OTHER_PLAYER;
		Detail = Current.GetFullName();
		Slot.EmptySlot();
		SlotID = Current.ObjectID;
		return "";
	}
	if (Verb != class'UR_Intents'.const.VERB_ASSIGN)
		return class'UR_Intents'.const.REASON_UNKNOWN;
	UnitInfo.UnitRef.ObjectID = int(Data);
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitInfo.UnitRef.ObjectID));
	if (Unit == none)
		return class'UR_Intents'.const.REASON_UNKNOWN;
	Detail = Unit.GetFullName();
	if (Current != none && Current.ObjectID == Unit.ObjectID)
		return class'UR_Intents'.const.REASON_NOT_AVAILABLE;
	// the unit: one's own soldier; an engineer or a scientist, the staff's rights
	Owner = class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID);
	if (Unit.IsSoldier() && Owner != Player)
	{
		Detail = class'UR_Players'.static.SlotLabel(Owner);
		return class'UR_Intents'.const.REASON_OTHER_PLAYER;
	}
	if (!Unit.IsSoldier() && Player != class'UR_Players'.const.HOST_SLOT)
	{
		if (!class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_STAFF_ASSIGN))
			return class'UR_Intents'.const.REASON_DENIED;
		if ((Current != none || Unit.StaffingSlot.ObjectID != 0) && !class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_STAFF_MOVE))
			return class'UR_Intents'.const.REASON_CANNOT_MOVE;
	}
	// a slot taken: only by what this player may take out
	if (Current != none && !MayTakeOut(Player, Current, Detail))
		return Detail == "" ? class'UR_Intents'.const.REASON_DENIED : class'UR_Intents'.const.REASON_OTHER_PLAYER;
	if (!Slot.ValidUnitForSlot(UnitInfo))
		return class'UR_Intents'.const.REASON_NOT_AVAILABLE;
	if (Current != none)
		Slot.EmptySlot();
	Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(SlotID));
	if (!Slot.AssignStaffToSlot(UnitInfo))
		return class'UR_Intents'.const.REASON_NOT_AVAILABLE;
	SlotID = Unit.ObjectID;
	return "";
}

/// Host: this player may take this unit out of a covert action: its own soldier, or (staff's right) an engineer or a
/// scientist. Else Detail: the soldier's player ("" for a right missing).
static function bool MayTakeOut(int Player, XComGameState_Unit Unit, out string Detail)
{
	local int Owner;

	Detail = "";
	if (Unit.IsSoldier())
	{
		Owner = class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID);
		if (Owner == Player)
			return true;
		Detail = class'UR_Players'.static.SlotLabel(Owner);
		return false;
	}
	return Player == class'UR_Players'.const.HOST_SLOT || class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_STAFF_MOVE);
}

/// Host: an optional cost of a covert action chosen (VERB_START) or dropped (VERB_CANCEL), as UICovertActionCostSlot
/// does it. Paid at the launch.
static function string Cost(int Player, string Verb, out int ActionID, int Index, out string Detail)
{
	local XComGameState NewGameState;
	local XComGameState_CovertAction Action;
	local bool bPurchased;

	Action = XComGameState_CovertAction(`XCOMHISTORY.GetGameStateForObjectID(ActionID));
	if (Action == none || Index < 0 || Index >= Action.CostSlots.Length)
		return class'UR_Intents'.const.REASON_UNKNOWN;
	Detail = Action.GetDisplayName();
	if (Action.bStarted || !IsViewedBy(Player, ActionID))
		return class'UR_Intents'.const.REASON_NOT_AVAILABLE;
	bPurchased = Verb == class'UR_Intents'.const.VERB_START;
	if (Action.CostSlots[Index].bPurchased == bPurchased)
		return class'UR_Intents'.const.REASON_ALREADY_CURRENT;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState(bPurchased ? "Clear Cost in Covert Action" : "Remove Cost from Covert Action");
	Action = XComGameState_CovertAction(NewGameState.ModifyStateObject(class'XComGameState_CovertAction', ActionID));
	Action.CostSlots[Index].bPurchased = bPurchased;
	Action.UpdateNegatedRisks(NewGameState);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	return "";
}

/// Host: a covert action launched, as the game's confirmation does it (XComHQPresentationLayer.ConfirmCovertActionCB:
/// StartAction; the actions' screen closed).
static function string Launch(int Player, int ActionID, out string Detail)
{
	local XComGameState_CovertAction Action;
	local UR_NetSpike Spike;

	Action = XComGameState_CovertAction(`XCOMHISTORY.GetGameStateForObjectID(ActionID));
	if (Action == none)
		return class'UR_Intents'.const.REASON_UNKNOWN;
	Detail = Action.GetDisplayName();
	if (class'XComGameState_HeadquartersResistance'.static.IsCovertActionInProgress() || !Action.CanBeginAction())
		return class'UR_Intents'.const.REASON_NOT_AVAILABLE;
	Spike = class'UR_Intents'.static.GetSpike();
	Spike.CovertLaunchID = ActionID;
	Spike.CovertLaunchSlot = Player;
	Action.StartAction();
	`XSTRATEGYSOUNDMGR.PlayPersistentSoundEvent("UI_CovertOps_Confirm_Action");
	if (`HQPRES.ScreenStack.GetFirstInstanceOf(class'UICovertActions') != none)
		`HQPRES.ScreenStack.GetFirstInstanceOf(class'UICovertActions').CloseScreen();
	return "";
}

/// Host, launched by the host itself (its screen's launch, the game's confirmation): recorded for its new soldier.
static function NoteOwnLaunch(int ActionID)
{
	local UR_NetSpike Spike;

	Spike = class'UR_Intents'.static.GetSpike();
	if (Spike == none)
		return;
	Spike.CovertLaunchID = ActionID;
	Spike.CovertLaunchSlot = class'UR_Players'.const.HOST_SLOT;
}

/// Host, every frame on its Avenger (UR_PostMission.HostTick): the players gone from the Avenger leave their covert
/// action; the action done gives its new soldiers to their player.
static function HostTick(UR_NetSpike Spike)
{
	local XComGameState_CovertAction Action;
	local int Slot;

	for (Slot = class'UR_Players'.const.HOST_SLOT + 1; Slot < Spike.CovertViewing.Length; ++Slot)
	{
		if (Spike.CovertViewing[Slot] != 0 && class'UR_Players'.static.GetState(Slot) != class'UR_Players'.const.STATE_AVENGER)
			HostSetViewing(Slot, 0);
	}
	if (Spike.CovertCheckFrame == `XCOMHISTORY.GetNumGameStates())
		return;
	Spike.CovertCheckFrame = `XCOMHISTORY.GetNumGameStates();
	Action = class'XComGameState_HeadquartersResistance'.static.GetCurrentCovertAction();
	// the host's own launch (its screen, the game's confirmation): told to the players (theirs: their intent's notice)
	if (Action != none && Action.ObjectID != Spike.CovertStartedID)
	{
		if (Spike.bCovertRead && (Spike.CovertLaunchID != Action.ObjectID || Spike.CovertLaunchSlot == class'UR_Players'.const.HOST_SLOT))
			class'UR_Intents'.static.SendHostNotice(class'UR_Intents'.const.CAT_COVERT_LAUNCH, class'UR_Intents'.const.VERB_START, Action.ObjectID, 0, "");
		Spike.CovertStartedID = Action.ObjectID;
	}
	Spike.bCovertRead = true;
	if (Action == none || !Action.bCompleted || Action.bAmbushed || Action.ObjectID == Spike.CovertRewardedID)
		return;
	Spike.CovertRewardedID = Action.ObjectID;
	GiveNewSoldiers(Spike, Action);
}

/// Host: a covert action done: its new soldiers (a faction's) to the player with the most soldiers on it, the one who
/// launched it on a tie. A rescued soldier keeps its player; a soldier already given keeps it too.
static function GiveNewSoldiers(UR_NetSpike Spike, XComGameState_CovertAction Action)
{
	local XComGameState_Reward Reward;
	local XComGameState_Unit Unit;
	local int Idx, Winner;

	Winner = RewardPlayer(Spike, Action);
	for (Idx = 0; Idx < Action.RewardRefs.Length; ++Idx)
	{
		Reward = XComGameState_Reward(`XCOMHISTORY.GetGameStateForObjectID(Action.RewardRefs[Idx].ObjectID));
		Unit = Reward != none ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Reward.RewardObjectReference.ObjectID)) : none;
		if (Unit == none || !Unit.IsSoldier() || Reward.GetMyTemplateName() == 'Reward_RescueSoldier'
			|| class'UR_Ownership'.static.GetStoredPlayerId(Unit) != "")
			continue;
		class'UR_Log'.static.Add("CovertActions: " $ ActionName(Action.ObjectID) $ " done, its new soldier " $ Unit.GetFullName() $ " to the "
			$ class'UR_Players'.static.SlotName(Winner));
		if (Winner != class'UR_Players'.const.HOST_SLOT)
			class'UR_Ownership'.static.SetPlannedOwner(Unit.ObjectID, Winner);
	}
}

/// Host: the player with the most soldiers on this covert action; on a tie the one who launched it if it is one of
/// them, else the first of them (the host if nobody: none on it, the session gone).
static function int RewardPlayer(UR_NetSpike Spike, XComGameState_CovertAction Action)
{
	local XComGameState_StaffSlot Slot;
	local XComGameState_Unit Unit;
	local array<int> Counts;
	local int Idx, Owner, Best, Launcher;

	for (Idx = 0; Idx < Action.StaffSlots.Length; ++Idx)
	{
		Slot = Action.GetStaffSlot(Idx);
		Unit = (Slot != none && Slot.IsSlotFilled()) ? Slot.GetAssignedStaff() : none;
		if (Unit == none || !Unit.IsSoldier())
			continue;
		Owner = class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID);
		if (Counts.Length <= Owner)
			Counts.Length = Owner + 1;
		++Counts[Owner];
	}
	Launcher = Spike.CovertLaunchID == Action.ObjectID ? Spike.CovertLaunchSlot : class'UR_Players'.const.HOST_SLOT;
	Best = Launcher < Counts.Length ? Launcher : class'UR_Players'.const.HOST_SLOT;
	for (Idx = 0; Idx < Counts.Length; ++Idx)
	{
		if (Best >= Counts.Length || Counts[Idx] > Counts[Best])
			Best = Idx;
	}
	return (Best < Counts.Length && Counts[Best] > 0) ? Best : Launcher;
}
