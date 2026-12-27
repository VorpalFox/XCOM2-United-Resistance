//---------------------------------------------------------------------------------------
//  FILE:    UR_FormedSquad.uc
//  PURPOSE: Host, its squad screen (#28): a squad another mod has formed (a lasting squad, for example) is kept as it is.
//           Each slot goes to the player of the soldier in it, however uneven, and only the free slots are shared out, to
//           the players with the fewest places first. A squad filled by the game itself keeps the even split of
//           UR_Ownership.SquadSlotOwner and UR_StrategyClientListener.FillSlotsWithOwners.
//  NOTE:    The two are told apart by who wrote the squad in the campaign's history while the screen is open: the game's own
//           changes have known names (IsGameSquadChange); any other change that brings a soldier in is a mod's. The same
//           squad formed again brings nobody new: a mod's part in the screen's opening changes tells it then.
//---------------------------------------------------------------------------------------

class UR_FormedSquad extends Object;

const OPENING_CHANGE = "Enter Squad Select Event Hook";                    // UISquadSelect.InitScreen, its first change
const RESIZE_CHANGE = "Squad size adjustment from mission parameters";     // the next one
const MAX_OPENING_STATES = 200; // how far back the opening is looked for

/// Host (every 0.25 s): the squad followed, its slots' players kept up to date (UR_NetSpike.SquadOwners).
static function HostTick(UISquadSelect Squad)
{
	local UR_NetSpike Spike;
	local array<UISquadSelect_ListItem> Items;
	local array<int> Players;
	local string PlayersKey;
	local bool bNew;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || Squad.bLaunched || Squad.XComHQ == none)
		return;
	class'UR_ModCompat'.static.GetSquadItems(Squad, Items);
	if (Items.Length == 0)
		return; // (the screen is still building its slots)
	if (Spike.FormedSquadScreen != Squad.Name)
	{
		Clear(Spike);
		Spike.FormedSquadScreen = Squad.Name;
		Spike.FormedCheckedFrame = FindOpening();
	}
	bNew = LookForFormedSquad(Spike);
	if (Spike.FormedUnits.Length == 0)
		return;
	class'UR_Ownership'.static.GetAssignableSlots(Players);
	PlayersKey = class'UR_Ownership'.static.JoinSlots(Players);
	if (bNew)
	{
		ShareFreeSlots(Spike, Squad, Players);
		ReplaceOthersInFreeSlots(Spike, Squad);
	}
	else if (PlayersKey != Spike.FormedPlayers || Spike.SquadOwners.Length != Squad.SoldierSlotCount)
	{
		// a player came or left: everyone in the squad by now stays
		Spike.FormedUnits.Length = 0;
		AddSoldiers(Squad.XComHQ, Spike.FormedUnits);
		ShareFreeSlots(Spike, Squad, Players);
	}
	else
	{
		FollowSoldiers(Spike, Squad);
	}
	Spike.FormedPlayers = PlayersKey;
}

/// The squad on the host's screen was formed by another mod.
static function bool IsFormed()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().FormedUnits.Length > 0;
}

static function Clear(UR_NetSpike Spike)
{
	Spike.FormedSquadScreen = '';
	Spike.FormedPlayers = "";
	Spike.FormedUnits.Length = 0;
	Spike.SquadOwners.Length = 0;
}

//---------------------------------------------------------------------------------------
// Who formed the squad
//---------------------------------------------------------------------------------------

/// The first change of the squad screen just opened, in the history.
static function int FindOpening()
{
	local int Frame, Last;

	Last = `XCOMHISTORY.GetNumGameStates();
	for (Frame = Last - 1; Frame >= Max(0, Last - MAX_OPENING_STATES); --Frame)
	{
		if (ChangeName(`XCOMHISTORY.GetGameStateFromHistory(Frame, eReturnType_Reference)) == OPENING_CHANGE)
			return Frame;
	}
	return Last;
}

/// The changes since the last look: true if a mod has formed a squad in them (UR_NetSpike.FormedUnits, its soldiers).
/// A mod that empties the squad gives it back to the game's rule.
static function bool LookForFormedSquad(UR_NetSpike Spike)
{
	local XComGameState NewState;
	local XComGameState_HeadquartersXCom XComHQ, Previous;
	local array<int> Units, PreviousUnits;
	local int Frame, Last, HQID, NumModClasses;
	local bool bNew;

	Last = `XCOMHISTORY.GetNumGameStates();
	HQID = class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID;
	for (Frame = Spike.FormedCheckedFrame; Frame < Last; ++Frame)
	{
		NewState = `XCOMHISTORY.GetGameStateFromHistory(Frame, eReturnType_Reference);
		XComHQ = NewState != none ? XComGameState_HeadquartersXCom(NewState.GetGameStateForObjectID(HQID)) : none;
		if (XComHQ == none || IsGameSquadChange(ChangeName(NewState)))
			continue;
		Units.Length = 0;
		PreviousUnits.Length = 0;
		AddSoldiers(XComHQ, Units);
		Previous = XComGameState_HeadquartersXCom(XComHQ.GetPreviousVersion());
		if (Previous != none)
			AddSoldiers(Previous, PreviousUnits);
		NumModClasses = 0;
		if (IsOpeningChange(ChangeName(NewState)))
			class'UR_ModCompat'.static.DescribeState(NewState, NumModClasses);
		if (Units.Length == 0 && PreviousUnits.Length > 0)
		{
			Spike.FormedUnits.Length = 0;
			Spike.SquadOwners.Length = 0;
			bNew = false;
		}
		else if (Units.Length > 0 && (NumModClasses > 0 || BringsSomeone(Units, PreviousUnits)))
		{
			Spike.FormedUnits = Units;
			bNew = true;
			class'UR_Log'.static.Add("FormedSquad: a mod formed the squad (" $ ChangeName(NewState) $ "): " $ class'UR_Ownership'.static.JoinSlots(Units));
		}
	}
	Spike.FormedCheckedFrame = Last;
	return bNew;
}

static function string ChangeName(XComGameState NewState)
{
	local XComGameStateContext_ChangeContainer Context;

	Context = XComGameStateContext_ChangeContainer(NewState != none ? NewState.GetContext() : none);
	return Context != none ? Context.ChangeInfo : "";
}

static function bool IsOpeningChange(string Change)
{
	return Change == OPENING_CHANGE || Change == RESIZE_CHANGE;
}

/// The names UISquadSelect gives its own changes of the squad (its filling, the clicks on the slots, the reserve squads).
static function bool IsGameSquadChange(string Change)
{
	return Change == "Fill Squad" || Change == "Squad Selection" || Change == "Add special soldier to squad"
		|| Change == "Add Extra Hidden Soldiers to Squad";
}

static function bool BringsSomeone(array<int> Units, array<int> PreviousUnits)
{
	local int Idx;

	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (PreviousUnits.Find(Units[Idx]) == INDEX_NONE)
			return true;
	}
	return false;
}

static function AddSoldiers(XComGameState_HeadquartersXCom XComHQ, out array<int> Units)
{
	local int Idx;

	for (Idx = 0; Idx < XComHQ.Squad.Length; ++Idx)
	{
		if (XComHQ.Squad[Idx].ObjectID > 0)
			Units.AddItem(XComHQ.Squad[Idx].ObjectID);
	}
}

//---------------------------------------------------------------------------------------
// The slots
//---------------------------------------------------------------------------------------

/// The formed squad's slots to its soldiers' players, then the other slots, from the left, each to the player with the
/// fewest places (the first in the players' order).
static function ShareFreeSlots(UR_NetSpike Spike, UISquadSelect Squad, array<int> Players)
{
	local array<int> Places, Order;
	local int Slot, Idx, Fewest;

	Places.Length = Players.Length;
	Spike.SquadOwners.Length = 0;
	Spike.SquadOwners.Length = Squad.SoldierSlotCount;
	for (Slot = 0; Slot < Squad.SoldierSlotCount; ++Slot)
	{
		Spike.SquadOwners[Slot] = INDEX_NONE;
		if (!IsKept(Spike, Squad, UnitInSlot(Squad, Slot)))
			continue;
		Spike.SquadOwners[Slot] = PlayerOf(UnitInSlot(Squad, Slot));
		++Places[Players.Find(Spike.SquadOwners[Slot])];
	}
	Order = Spike.SquadSlotOrder;
	if (Order.Length != Squad.SoldierSlotCount)
		class'UR_BiggerMissions'.static.GetSlotOrder(Squad.SoldierSlotCount, Order);
	foreach Order(Slot)
	{
		if (Slot >= Squad.SoldierSlotCount || Spike.SquadOwners[Slot] != INDEX_NONE)
			continue;
		Fewest = 0;
		for (Idx = 1; Idx < Players.Length; ++Idx)
		{
			if (Places[Idx] < Places[Fewest])
				Fewest = Idx;
		}
		Spike.SquadOwners[Slot] = Players[Fewest];
		++Places[Fewest];
	}
	class'UR_Log'.static.Add("FormedSquad: the slots' players: " $ class'UR_Ownership'.static.JoinSlots(Spike.SquadOwners));
}

/// The soldiers the game added in the free slots: in another player's slot, that player's best soldier instead, or none.
static function ReplaceOthersInFreeSlots(UR_NetSpike Spike, UISquadSelect Squad)
{
	local XComGameState_MissionSite MissionState;
	local XComGameState_Unit Best;
	local StateObjectReference EmptyRef;
	local int Slot, UnitID, MinRank, MaxRank;
	local bool bRankLimits, bChanged;

	MissionState = Squad.GetMissionState();
	bRankLimits = MissionState != none && MissionState.HasRankLimits(MinRank, MaxRank);
	for (Slot = 0; Slot < Squad.SoldierSlotCount; ++Slot)
	{
		UnitID = UnitInSlot(Squad, Slot);
		if (UnitID <= 0 || IsKept(Spike, Squad, UnitID) || PlayerOf(UnitID) == Spike.SquadOwners[Slot])
			continue;
		Best = class'UR_StrategyClientListener'.static.BestSoldierOf(Spike.SquadOwners[Slot], Squad.XComHQ, bRankLimits, MinRank, MaxRank);
		Squad.m_iSelectedSlot = Slot;
		Squad.ChangeSlot(Best != none ? Best.GetReference() : EmptyRef);
		bChanged = true;
	}
	if (bChanged)
		Squad.UpdateData();
}

/// A soldier put in a slot, or given to another player: the slot is its player's. An emptied slot stays its last player's.
static function FollowSoldiers(UR_NetSpike Spike, UISquadSelect Squad)
{
	local int Slot, UnitID;

	for (Slot = 0; Slot < Squad.SoldierSlotCount; ++Slot)
	{
		UnitID = UnitInSlot(Squad, Slot);
		if (UnitID > 0)
			Spike.SquadOwners[Slot] = PlayerOf(UnitID);
	}
}

static function int UnitInSlot(UISquadSelect Squad, int Slot)
{
	return Slot < Squad.XComHQ.Squad.Length ? Squad.XComHQ.Squad[Slot].ObjectID : 0;
}

/// A soldier of the formed squad, or one the mission requires.
static function bool IsKept(UR_NetSpike Spike, UISquadSelect Squad, int UnitID)
{
	local XComGameState_MissionSite MissionState;
	local XComGameState_Unit Unit;

	if (UnitID <= 0)
		return false;
	if (Spike.FormedUnits.Find(UnitID) != INDEX_NONE)
		return true;
	MissionState = Squad.GetMissionState();
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	return MissionState != none && Unit != none && MissionState.GeneratedMission.Mission.SpecialSoldiers.Find(Unit.GetMyTemplateName()) != INDEX_NONE;
}

/// The player of a soldier, the host for a player not there (as UR_Ownership.GetPlannedOwner).
static function int PlayerOf(int UnitID)
{
	local int Slot;

	Slot = class'UR_Ownership'.static.OwnerSlotOf(UnitID);
	return class'UR_Ownership'.static.IsAssignableSlot(Slot) ? Slot : class'UR_Players'.const.HOST_SLOT;
}
