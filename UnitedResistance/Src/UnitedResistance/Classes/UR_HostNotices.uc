//---------------------------------------------------------------------------------------
//  FILE:    UR_HostNotices.uc
//  PURPOSE: 3.0, host: what the host does itself on its Avenger, told to the players in the same banner as their own
//           intents (UR_Intents.SendHostNotice). The host's screens call the game directly: its changes are found in the
//           history, compared with what it held before (a research or Shadow Chamber project started, a proving ground
//           project, a construction or a room's clearing started or cancelled, a facility removed or upgraded, staff
//           assigned, moved or taken out, a soldier put in a soldier slot (#104), a recruit, a black market purchase or sale). The players' intents take their own
//           notice: the state is read again after each one (Refresh).
//  NOTE:    what the game does alone (a project finished, the black market's new goods) is not the host's: only the
//           changes above, in the direction a player's action takes them, are told.
//---------------------------------------------------------------------------------------

class UR_HostNotices extends Object;

const PAUSE_RESET = 2.0; // seconds without a tick (a mission, a map's load): the state read again, nothing told

const ROOM_FREE = 0;
const ROOM_FACILITY = 1;
const ROOM_BUILDING = 2;
const ROOM_CLEARING = 3;
const ROOM_BLOCKED = 4;

var bool bRead;
var int NumStates;
var float LastTick;
var int ResearchID, ShadowID;
var array<int> ProvingIDs;            // the proving ground's queue: the techs
var array<int> ProvingDoneIDs, ProvingDoneCounts; // the proving ground's techs done, how many times (an instant one: no queue)
var array<int> RoomIDs, RoomStates;    // ROOM_*
var array<name> RoomNames;             // its facility (built or being built) or its feature (to clear)
var array<int> FacilityIDs, UpgradeCounts;
var array<int> SlotIDs, SlotUnits;     // the staff slots (not the soldiers'), their unit
var array<int> SoldierSlotIDs, SoldierSlotUnits; // #104: the soldier slots, their soldier
var array<int> RecruitIDs;
var array<int> MarketIDs;              // the black market's rewards for sale
var array<string> MarketCosts;         // their price (UR_Intents.CostData)
var int Supplies;

/// Every frame on the host's Avenger: a new state in the history, compared with what was held.
function Tick()
{
	local float Now;

	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (Now - LastTick > PAUSE_RESET)
		bRead = false;
	LastTick = Now;
	Flush();
}

/// The host's changes not told yet, told now (before a player's intent changes the state too).
function Flush()
{
	if (bRead && `XCOMHISTORY.GetNumGameStates() == NumStates)
		return;
	if (bRead && HasPlayers() && class'UIUtilities_Strategy'.static.GetXComHQ() != none)
		TellChanges();
	Refresh();
}

/// The state read again, nothing told (after a player's intent: its notice is sent already).
function Refresh()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersResistance ResHQ;
	local XComGameState_BlackMarket Market;
	local array<Commodity> ForSale;
	local int Idx;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	if (XComHQ == none)
		return;
	NumStates = `XCOMHISTORY.GetNumGameStates();
	ResearchID = CurrentResearch(false);
	ShadowID = CurrentResearch(true);
	ProvingIDs = ProvingQueue();
	ReadProvingDone(ProvingDoneIDs, ProvingDoneCounts);
	ReadRooms(RoomIDs, RoomStates, RoomNames);
	ReadFacilities(FacilityIDs, UpgradeCounts);
	ReadSlots(SlotIDs, SlotUnits);
	ReadSlots(SoldierSlotIDs, SoldierSlotUnits, true);
	RecruitIDs.Length = 0;
	ResHQ = class'UIUtilities_Strategy'.static.GetResistanceHQ();
	for (Idx = 0; ResHQ != none && Idx < ResHQ.Recruits.Length; ++Idx)
		RecruitIDs.AddItem(ResHQ.Recruits[Idx].ObjectID);
	MarketIDs.Length = 0;
	MarketCosts.Length = 0;
	Market = class'UIUtilities_Strategy'.static.GetBlackMarket();
	if (Market != none && Market.bIsOpen)
	{
		ForSale = Market.GetForSaleList();
		for (Idx = 0; Idx < ForSale.Length; ++Idx)
		{
			MarketIDs.AddItem(ForSale[Idx].RewardRef.ObjectID);
			MarketCosts.AddItem(class'UR_Intents'.static.CostData(ForSale[Idx]));
		}
	}
	Supplies = XComHQ.GetSupplies();
	bRead = true;
}

/// The host's changes since the last state read, told to the players.
function TellChanges()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_BlackMarket Market;
	local array<Commodity> ForSale;
	local array<int> NewIDs, NewStates, NewCounts, NewUnits, Gone;
	local array<name> NewNames;
	local int Idx, Pos, ID, Old;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	// 1) research and the Shadow Chamber: a new current project (the one it paused, if any)
	ID = CurrentResearch(false);
	if (ID != 0 && ID != ResearchID)
		Tell(class'UR_Intents'.const.CAT_RESEARCH, class'UR_Intents'.const.VERB_START, ID, IsPaused(ResearchID) ? ResearchID : 0, "");
	ID = CurrentResearch(true);
	if (ID != 0 && ID != ShadowID)
		Tell(class'UR_Intents'.const.CAT_SHADOW, class'UR_Intents'.const.VERB_START, ID, IsPaused(ShadowID) ? ShadowID : 0, "");
	// 2) the proving ground: a project added to its queue
	NewIDs = ProvingQueue();
	for (Idx = 0; Idx < NewIDs.Length; ++Idx)
	{
		if (ProvingIDs.Find(NewIDs[Idx]) == INDEX_NONE)
			Tell(class'UR_Intents'.const.CAT_PROVING, class'UR_Intents'.const.VERB_START, NewIDs[Idx], 0, "");
	}
	// 2b) a project done at once (a resistance order or a continent's bonus: XComGameState_Tech.IsInstant), never queued
	// (playtest of 2026-12-14: nobody told)
	ReadProvingDone(NewIDs, NewCounts);
	for (Idx = 0; Idx < NewIDs.Length; ++Idx)
	{
		Pos = ProvingDoneIDs.Find(NewIDs[Idx]);
		if ((Pos == INDEX_NONE || NewCounts[Idx] > ProvingDoneCounts[Pos]) && ProvingIDs.Find(NewIDs[Idx]) == INDEX_NONE)
			Tell(class'UR_Intents'.const.CAT_PROVING, class'UR_Intents'.const.VERB_START, NewIDs[Idx], 0, "");
	}
	// 3) rooms: a construction or a clearing started or cancelled, a facility removed
	ReadRooms(NewIDs, NewStates, NewNames);
	for (Idx = 0; Idx < NewIDs.Length; ++Idx)
	{
		Pos = RoomIDs.Find(NewIDs[Idx]);
		if (Pos == INDEX_NONE)
			continue;
		Old = RoomStates[Pos];
		if (Old == ROOM_FREE && NewStates[Idx] == ROOM_BUILDING)
			Tell(class'UR_Intents'.const.CAT_FACILITY_BUILD, class'UR_Intents'.const.VERB_START, 0, 0, string(NewNames[Idx]));
		else if (Old == ROOM_BLOCKED && NewStates[Idx] == ROOM_CLEARING)
			Tell(class'UR_Intents'.const.CAT_FACILITY_BUILD, class'UR_Intents'.const.VERB_CLEAR, 0, 0, string(NewNames[Idx]));
		else if ((Old == ROOM_BUILDING && NewStates[Idx] == ROOM_FREE) || (Old == ROOM_CLEARING && NewStates[Idx] == ROOM_BLOCKED))
			Tell(class'UR_Intents'.const.CAT_FACILITY_CANCEL, class'UR_Intents'.const.VERB_CANCEL, 0, 0, string(RoomNames[Pos]));
		else if (Old == ROOM_FACILITY && NewStates[Idx] == ROOM_FREE)
			Tell(class'UR_Intents'.const.CAT_FACILITY_REMOVE, class'UR_Intents'.const.VERB_REMOVE, 0, 0, string(RoomNames[Pos]));
	}
	// 4) a facility's upgrade
	ReadFacilities(NewIDs, NewCounts);
	for (Idx = 0; Idx < NewIDs.Length; ++Idx)
	{
		Pos = FacilityIDs.Find(NewIDs[Idx]);
		if (Pos != INDEX_NONE && NewCounts[Idx] > UpgradeCounts[Pos])
			Tell(class'UR_Intents'.const.CAT_FACILITY_UPGRADE, class'UR_Intents'.const.VERB_START, 0, 0, LastUpgrade(NewIDs[Idx]));
	}
	// 5) staff: a unit put in a slot (from another one: moved), a unit taken out of every slot
	ReadSlots(NewIDs, NewUnits);
	for (Idx = 0; Idx < NewIDs.Length; ++Idx)
	{
		Pos = SlotIDs.Find(NewIDs[Idx]);
		if (Pos == INDEX_NONE || NewUnits[Idx] == 0 || NewUnits[Idx] == SlotUnits[Pos])
			continue;
		if (SlotUnits.Find(NewUnits[Idx]) != INDEX_NONE)
			Tell(class'UR_Intents'.const.CAT_STAFF_MOVE, class'UR_Intents'.const.VERB_ASSIGN, NewUnits[Idx], 0, "");
		else
			Tell(class'UR_Intents'.const.CAT_STAFF_ASSIGN, class'UR_Intents'.const.VERB_ASSIGN, NewUnits[Idx], 0, "");
	}
	for (Idx = 0; Idx < SlotIDs.Length; ++Idx)
	{
		// (its slot still there: a facility removed frees its staff, told as the removal)
		if (SlotUnits[Idx] != 0 && NewUnits.Find(SlotUnits[Idx]) == INDEX_NONE && NewIDs.Find(SlotIDs[Idx]) != INDEX_NONE
			&& Gone.Find(SlotUnits[Idx]) == INDEX_NONE)
		{
			Gone.AddItem(SlotUnits[Idx]);
			Tell(class'UR_Intents'.const.CAT_STAFF_MOVE, class'UR_Intents'.const.VERB_UNASSIGN, SlotUnits[Idx], 0, "");
		}
	}
	// 5b) #104: a soldier put in a soldier slot (its slot emptied: the training may be over, the game's)
	ReadSlots(NewIDs, NewUnits, true);
	for (Idx = 0; Idx < NewIDs.Length; ++Idx)
	{
		Pos = SoldierSlotIDs.Find(NewIDs[Idx]);
		if (Pos != INDEX_NONE && NewUnits[Idx] != 0 && NewUnits[Idx] != SoldierSlotUnits[Pos])
			Tell(class'UR_Intents'.const.CAT_SOLDIER_SLOT, class'UR_Intents'.const.VERB_ASSIGN, NewUnits[Idx], 0, "");
	}
	// 6) a recruit hired
	for (Idx = 0; Idx < RecruitIDs.Length; ++Idx)
	{
		if (XComHQ.Crew.Find('ObjectID', RecruitIDs[Idx]) != INDEX_NONE)
			Tell(class'UR_Intents'.const.CAT_RECRUIT, class'UR_Intents'.const.VERB_START, RecruitIDs[Idx], 0, "");
	}
	// 7) a black market purchase: rewards gone, none new (new goods: the game's)
	Market = class'UIUtilities_Strategy'.static.GetBlackMarket();
	if (Market != none && Market.bIsOpen && MarketIDs.Length > 0)
	{
		ForSale = Market.GetForSaleList();
		NewIDs.Length = 0;
		for (Idx = 0; Idx < ForSale.Length; ++Idx)
			NewIDs.AddItem(ForSale[Idx].RewardRef.ObjectID);
		for (Idx = 0; Idx < NewIDs.Length && MarketIDs.Find(NewIDs[Idx]) != INDEX_NONE; ++Idx);
		if (Idx >= NewIDs.Length)
		{
			for (Idx = 0; Idx < MarketIDs.Length; ++Idx)
			{
				if (NewIDs.Find(MarketIDs[Idx]) == INDEX_NONE)
					Tell(class'UR_Intents'.const.CAT_MARKET_BUY, class'UR_Intents'.const.VERB_START, MarketIDs[Idx], 0, MarketCosts[Idx]);
			}
		}
	}
	// 8) a sale to the black market (UIBlackMarket_Sell's "Trading Post Exchange"): the supplies received, all at once
	if (Market != none && Market.bIsOpen && XComHQ.GetSupplies() > Supplies && HasNewState("Trading Post Exchange"))
		Tell(class'UR_Intents'.const.CAT_MARKET_SELL, class'UR_Intents'.const.VERB_START, 0, 0, string(XComHQ.GetSupplies() - Supplies));
}

/// A state of that name in the history since the last read.
function bool HasNewState(string ChangeInfo)
{
	local int Idx;

	for (Idx = NumStates; Idx < `XCOMHISTORY.GetNumGameStates(); ++Idx)
	{
		if (XComGameStateContext_ChangeContainer(`XCOMHISTORY.GetGameStateFromHistory(Idx).GetContext()) != none
			&& XComGameStateContext_ChangeContainer(`XCOMHISTORY.GetGameStateFromHistory(Idx).GetContext()).ChangeInfo == ChangeInfo)
			return true;
	}
	return false;
}

function Tell(string Category, string Verb, int ObjectID, int ReplacedID, string Detail)
{
	class'UR_Intents'.static.SendHostNotice(Category, Verb, ObjectID, ReplacedID, Detail);
}

/// A player besides the host on its Avenger.
static function bool HasPlayers()
{
	return class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) > 0;
}

static function int CurrentResearch(bool bShadow)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Tech Tech;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Tech = bShadow ? XComHQ.GetCurrentShadowTech() : XComHQ.GetCurrentResearchTech();
	return Tech != none ? Tech.ObjectID : 0;
}

/// The research still to do (paused by the new one), not finished.
static function bool IsPaused(int TechID)
{
	local StateObjectReference Ref;

	if (TechID == 0)
		return false;
	Ref.ObjectID = TechID;
	return !class'UIUtilities_Strategy'.static.GetXComHQ().TechIsResearched(Ref);
}

/// The proving ground's techs done, and how many times (the repeatable ones: experimental ammo...).
static function ReadProvingDone(out array<int> IDs, out array<int> Counts)
{
	local XComGameState_Tech Tech;

	IDs.Length = 0;
	Counts.Length = 0;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Tech', Tech)
	{
		if (Tech.TimesResearched > 0 && Tech.GetMyTemplate() != none && Tech.GetMyTemplate().bProvingGround)
		{
			IDs.AddItem(Tech.ObjectID);
			Counts.AddItem(Tech.TimesResearched);
		}
	}
}

static function array<int> ProvingQueue()
{
	local XComGameState_FacilityXCom Facility;
	local XComGameState_HeadquartersProject Project;
	local array<int> IDs;
	local int Idx;

	Facility = class'UIUtilities_Strategy'.static.GetXComHQ().GetFacilityByName('ProvingGround');
	for (Idx = 0; Facility != none && Idx < Facility.BuildQueue.Length; ++Idx)
	{
		Project = XComGameState_HeadquartersProject(`XCOMHISTORY.GetGameStateForObjectID(Facility.BuildQueue[Idx].ObjectID));
		if (Project != none)
			IDs.AddItem(Project.ProjectFocus.ObjectID);
	}
	return IDs;
}

static function ReadRooms(out array<int> IDs, out array<int> States, out array<name> Names)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersRoom Room;
	local XComGameState_HeadquartersProjectBuildFacility Project;
	local XComGameState_FacilityXCom Facility;
	local StateObjectReference Ref;
	local name What;
	local int RoomState;

	IDs.Length = 0;
	States.Length = 0;
	Names.Length = 0;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach XComHQ.Rooms(Ref)
	{
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Room == none)
			continue;
		What = '';
		if (Room.UnderConstruction)
		{
			RoomState = ROOM_BUILDING;
			Project = XComHQ.GetFacilityProject(Room.GetReference());
			Facility = Project != none ? XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Project.ProjectFocus.ObjectID)) : none;
			What = Facility != none ? Facility.GetMyTemplateName() : '';
		}
		else if (Room.ClearingRoom)
			RoomState = ROOM_CLEARING;
		else if (Room.HasFacility())
		{
			RoomState = ROOM_FACILITY;
			What = Room.GetFacility().GetMyTemplateName();
		}
		else if (Room.ConstructionBlocked)
			RoomState = ROOM_BLOCKED;
		else
			RoomState = ROOM_FREE;
		if ((RoomState == ROOM_CLEARING || RoomState == ROOM_BLOCKED) && Room.HasSpecialFeature())
			What = Room.GetSpecialFeature().DataName;
		IDs.AddItem(Room.ObjectID);
		States.AddItem(RoomState);
		Names.AddItem(What);
	}
}

static function ReadFacilities(out array<int> IDs, out array<int> Counts)
{
	local XComGameState_FacilityXCom Facility;
	local StateObjectReference Ref;

	IDs.Length = 0;
	Counts.Length = 0;
	foreach class'UIUtilities_Strategy'.static.GetXComHQ().Facilities(Ref)
	{
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Facility == none)
			continue;
		IDs.AddItem(Facility.ObjectID);
		Counts.AddItem(Facility.Upgrades.Length);
	}
}

static function string LastUpgrade(int FacilityID)
{
	local XComGameState_FacilityXCom Facility;
	local XComGameState_FacilityUpgrade Upgrade;

	Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(FacilityID));
	if (Facility == none || Facility.Upgrades.Length == 0)
		return "";
	Upgrade = XComGameState_FacilityUpgrade(`XCOMHISTORY.GetGameStateForObjectID(Facility.Upgrades[Facility.Upgrades.Length - 1].ObjectID));
	return Upgrade != none ? string(Upgrade.GetMyTemplateName()) : "";
}

static function ReadSlots(out array<int> IDs, out array<int> Units, optional bool bSoldiers)
{
	local XComGameState_FacilityXCom Facility;
	local XComGameState_StaffSlot Slot;
	local StateObjectReference Ref;
	local int Idx;

	IDs.Length = 0;
	Units.Length = 0;
	foreach class'UIUtilities_Strategy'.static.GetXComHQ().Facilities(Ref)
	{
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		for (Idx = 0; Facility != none && Idx < Facility.StaffSlots.Length; ++Idx)
		{
			Slot = Facility.GetStaffSlot(Idx);
			if (Slot == none || Slot.IsSoldierSlot() != bSoldiers)
				continue;
			IDs.AddItem(Slot.ObjectID);
			// (a ghost, the Gremlin of a workshop, is not a unit the host put there)
			Units.AddItem((Slot.IsSlotFilled() && !Slot.IsSlotFilledWithGhost()) ? Slot.GetAssignedStaffRef().ObjectID : 0);
		}
	}
}
