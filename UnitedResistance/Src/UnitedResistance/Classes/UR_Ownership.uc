//---------------------------------------------------------------------------------------
//  FILE:    UR_Ownership.uc
//  PURPOSE: Work item 2: which player controls which XCOM unit.
//
//           The table lives in UR_NetSpike (survives map changes; unit ObjectIDs are the same on both
//           sides since the client's history is the host's). The host decides it and sends it to the
//           client before the client loads the mission (UR_Ownership command), so both sides know it
//           from the first screen.
//
//           At the first share of a mission every soldier is the host's (FinalizeAtShare: every XCOM unit listed,
//           so that AssignNewUnits only sees real new units); the host then gives them with the Co-op screen of
//           the pause menu (UR_UICoopScreen), the players learn it at once. Owners are player slots (UR_Players:
//           0 = host, 1 to 3 = clients). Units not in the table belong to the host. ComputeAutomaticSplit is only
//           used by the automated test (through the Co-op screen).
//---------------------------------------------------------------------------------------

class UR_Ownership extends Object;

const CMD_OWNERSHIP = "UR_Ownership"; // H -> C (all): int count, then (int ObjectID, int owner slot) pairs
const CMD_PLAN = "UR_Plan";           // H -> C (all): int count, then (int owner slot, string soldier name) pairs
const PLAYER_ID_VALUE = "UR_CoopPlayer"; // unit values UR_CoopPlayer0 to 3: the soldier's planned player (GetStoredPlayerId)
const PLAYER_ID_PARTS = 4;               // a player id is 16 hex digits, 4 per unit value

/// (automated test) The split the test makes with the soldiers panel: one soldier each in turn between the players
/// (UR_Players.GetPlayingSlots), in ObjectID order, the first one to the first client (the test save's grenadier),
/// and the soldiers that can hack right now to the first client too (hacking save).
static function ComputeAutomaticSplit(out array<int> UnitIDs, out array<int> Owners)
{
	local array<XComGameState_Unit> Units;
	local array<int> Slots;
	local int Idx, FirstOffset;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	class'UR_Players'.static.GetPlayingSlots(Slots);
	UnitIDs.Length = 0;
	Owners.Length = 0;
	FirstOffset = Slots.Length > 1 ? 1 : 0;
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		UnitIDs.AddItem(Units[Idx].ObjectID);
		Owners.AddItem(Slots[(Idx + FirstOffset) % Slots.Length]);
		if (FirstOffset > 0 && class'UR_AutoTest'.static.CanHackNow(Units[Idx]))
			Owners[Idx] = Slots[1];
	}
}

/// Host, at the first share of a mission: every XCOM unit is listed, the host's (the table is empty then:
/// UR_Players.ResetRoster / EndSharedMission; a unit already given to a player who is still there keeps it, e.g.
/// URShare typed again); entries of units that are not in this mission are dropped.
static function FinalizeAtShare()
{
	local UR_NetSpike Spike;
	local array<XComGameState_Unit> Units;
	local array<int> Owners;
	local int Idx, UnitOwner;

	Spike = GetSpike();
	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		// already given in this mission (URShare again), else planned (squad screen, previous missions), else the host
		UnitOwner = Spike.OwnedUnitIDs.Find(Units[Idx].ObjectID) != INDEX_NONE ? GetOwner(Units[Idx].ObjectID) : GetPlannedOwner(Units[Idx].ObjectID);
		if (!IsAssignableSlot(UnitOwner))
			UnitOwner = class'UR_Players'.const.HOST_SLOT;
		Owners.AddItem(UnitOwner);
	}
	Spike.OwnedUnitIDs.Length = 0;
	Spike.OwnedUnitOwners.Length = 0;
	for (Idx = 0; Idx < Units.Length; ++Idx)
		SetOwner(Units[Idx].ObjectID, Owners[Idx]);
	Spike.bOwnershipSet = true;
	LogTable("first share of the mission");
}

/// Host: the slots a soldier can be given to: the host, and the clients in the lobby, loading, synchronized or
/// coming back (not the absent ones: the host holds their soldiers anyway).
static function GetAssignableSlots(out array<int> Slots)
{
	local UR_NetSpike Spike;
	local int Slot;

	Spike = GetSpike();
	Slots.Length = 0;
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (IsAssignableSlot(Slot))
			Slots.AddItem(Slot);
	}
}

static function bool IsAssignableSlot(int Slot)
{
	local int SlotState;

	if (Slot == class'UR_Players'.const.HOST_SLOT)
		return true;
	SlotState = class'UR_Players'.static.GetState(Slot);
	return SlotState == class'UR_Players'.const.STATE_LOBBY || SlotState == class'UR_Players'.const.STATE_LOADING
		|| SlotState == class'UR_Players'.const.STATE_SYNCED || SlotState == class'UR_Players'.const.STATE_RETURNING
		|| SlotState == class'UR_Players'.const.STATE_AVENGER;
}

/// Host, Co-op screen: give the unit to the next player (host, player 2, player 3... and back to the host).
static function CycleOwner(int UnitID)
{
	local array<int> Slots;
	local int Idx;

	GetAssignableSlots(Slots);
	Idx = Slots.Find(GetOwner(UnitID));
	GiveTo(UnitID, Slots[(Idx + 1) % Slots.Length]); // not found (-1): the host, first of the list
}

/// Host: the unit now belongs to this player. During the mission, the players learn it at once.
static function GiveTo(int UnitID, int NewOwner)
{
	local XComGameState_Unit Unit;

	SetOwner(UnitID, NewOwner);
	SetPlannedOwner(UnitID, NewOwner); // the next missions too
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	class'UR_Log'.static.Add("Ownership: " $ (Unit != none ? Unit.GetFullName() : string(UnitID)) $ " given to " $ OwnerName(NewOwner));
	if (GetSpike().bOwnershipSet)
	{
		SendTable();
		class'UR_UIUnitFlag'.static.RefreshAll();
		class'UR_TacticalController'.static.SelectOwnUnitIfNeeded();
	}
}

/// Host, before each history send (UR_HostSync): XCOM units that are not in the table joined during the
/// mission (mind control, escorted VIP, spawned soldier...). They go to the player whose action brought
/// them: the latest ability that targeted the unit, if its source is an XCOM soldier; else to the host.
/// Returns true if the table changed (the caller sends it to the clients).
static function bool AssignNewUnits()
{
	local UR_NetSpike Spike;
	local array<XComGameState_Unit> Units;
	local int Idx, NewOwner;
	local bool bChanged;

	Spike = GetSpike();
	if (Spike == none || !Spike.bOwnershipSet)
		return false; // no split yet (the mission was not shared)
	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (Spike.OwnedUnitIDs.Find(Units[Idx].ObjectID) != INDEX_NONE)
			continue;
		NewOwner = FindObtainingOwner(Units[Idx].ObjectID);
		SetOwner(Units[Idx].ObjectID, NewOwner);
		class'UR_NetSpike'.static.Say("Ownership: " $ Units[Idx].GetFullName() $ " joined the squad, controlled by the " $ OwnerName(NewOwner));
		bChanged = true;
	}
	return bChanged;
}

/// Owner of the XCOM soldier whose ability last targeted the unit (primary or multi target), else the host.
static function int FindObtainingOwner(int UnitID)
{
	local XComGameStateHistory History;
	local XComGameStateContext_Ability AbilityContext;
	local XComGameState_Unit SourceUnit;
	local int SourceID;

	History = `XCOMHISTORY;
	// (the native iterator, the last 200 frames: #79)
	foreach History.IterateContextsByClassType(class'XComGameStateContext_Ability', AbilityContext, , true, Max(0, History.GetCurrentHistoryIndex() - 199))
	{
		if (AbilityContext.InputContext.PrimaryTarget.ObjectID != UnitID && AbilityContext.InputContext.MultiTargets.Find('ObjectID', UnitID) == INDEX_NONE)
			continue;
		SourceID = AbilityContext.InputContext.SourceObject.ObjectID;
		SourceUnit = XComGameState_Unit(History.GetGameStateForObjectID(SourceID));
		if (SourceID != UnitID && SourceUnit != none && SourceUnit.GetTeam() == eTeam_XCom)
			return GetOwner(SourceID);
	}
	return class'UR_Players'.const.HOST_SLOT;
}

static function SetOwner(int UnitID, int NewOwner)
{
	local UR_NetSpike Spike;
	local int Idx;

	Spike = GetSpike();
	Idx = Spike.OwnedUnitIDs.Find(UnitID);
	if (Idx == INDEX_NONE)
	{
		Spike.OwnedUnitIDs.AddItem(UnitID);
		Spike.OwnedUnitOwners.AddItem(NewOwner);
	}
	else
	{
		Spike.OwnedUnitOwners[Idx] = NewOwner;
	}
}

/// Owner slot of a unit (UR_Players: 0 = host); units not in the table belong to the host.
static function int GetOwner(int UnitID)
{
	local UR_NetSpike Spike;
	local int Idx;

	Spike = GetSpike();
	Idx = Spike != none ? Spike.OwnedUnitIDs.Find(UnitID) : INDEX_NONE;
	return Idx == INDEX_NONE ? class'UR_Players'.const.HOST_SLOT : Spike.OwnedUnitOwners[Idx];
}

/// The local player's slot: 0 on the host, the one the host gave on a client.
static function int GetLocalOwner()
{
	return GetSpike().LocalSlot;
}

/// True if the local player controls this unit (always true outside a co-op session). The host also
/// controls the soldiers of the players who are away.
static function bool IsLocallyControlled(int UnitID)
{
	if (!class'UR_Session'.static.IsCoopSessionActive())
		return true;
	return GetOwner(UnitID) == GetLocalOwner() || IsHeldForAbsentPlayer(UnitID);
}

/// Host: the unit's player left the mission (UR_Players.STATE_AWAY...): the host controls it until it comes back.
static function bool IsHeldForAbsentPlayer(int UnitID)
{
	return GetLocalOwner() == class'UR_Players'.const.HOST_SLOT && class'UR_Session'.static.IsCoopHostActive()
		&& !class'UR_Players'.static.IsPresent(GetOwner(UnitID));
}

static function string OwnerName(int Owner)
{
	return class'UR_Players'.static.SlotName(Owner);
}

//---------------------------------------------------------------------------------------
// Plan (campaign squad screen): the soldiers' players for the next missions
//---------------------------------------------------------------------------------------

/// Host: the player planned for this soldier (the host if none, or if that player is not in the session). A change
/// made during the mission (pending, see SetPlannedOwner) comes first, then the player stored on the soldier.
static function int GetPlannedOwner(int UnitID)
{
	local UR_NetSpike Spike;
	local XComGameState_Unit Unit;
	local string PlayerId;
	local int Idx, Slot;

	Spike = GetSpike();
	if (Spike == none)
		return class'UR_Players'.const.HOST_SLOT;
	Idx = Spike.PendingPlanUnitIDs.Find(UnitID);
	if (Idx != INDEX_NONE)
	{
		PlayerId = Spike.PendingPlanPlayerIds[Idx];
	}
	else
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
		PlayerId = Unit != none ? GetStoredPlayerId(Unit) : "";
	}
	Slot = PlayerIdToSlot(PlayerId);
	return IsAssignableSlot(Slot) ? Slot : class'UR_Players'.const.HOST_SLOT;
}

/// Host: this soldier goes to this player for the next missions. Kept in the campaign, on the soldier itself
/// (GetStoredPlayerId). In a mission, kept aside and written back on the Avenger (FlushPendingPlans): the strategy
/// state objects come back from the mission (XComGameStateContext_StrategyGameRule.CreateStrategyGameStartFromTactical).
static function SetPlannedOwner(int UnitID, int NewOwner)
{
	local UR_NetSpike Spike;
	local array<int> UnitIDs;
	local array<string> PlayerIds;
	local string PlayerId;
	local int Idx;

	Spike = GetSpike();
	PlayerId = SlotToPlayerId(NewOwner);
	if (`TACTICALRULES != none || `XCOMGAME == none || `XCOMGAME.GameRuleset == none)
	{
		if (Spike.PendingPlanCampaign != GetCampaignId())
		{
			// left aside in another game (the host quit that mission to the main menu): its ObjectIDs mean nothing here
			Spike.PendingPlanUnitIDs.Length = 0;
			Spike.PendingPlanPlayerIds.Length = 0;
			Spike.PendingPlanCampaign = GetCampaignId();
		}
		Idx = Spike.PendingPlanUnitIDs.Find(UnitID);
		if (Idx == INDEX_NONE)
		{
			Spike.PendingPlanUnitIDs.AddItem(UnitID);
			Spike.PendingPlanPlayerIds.AddItem(PlayerId);
		}
		else
		{
			Spike.PendingPlanPlayerIds[Idx] = PlayerId;
		}
		return;
	}
	UnitIDs.AddItem(UnitID);
	PlayerIds.AddItem(PlayerId);
	StorePlannedPlayers(UnitIDs, PlayerIds);
}

/// Host, back on the Avenger after a mission (X2DownloadableContentInfo.OnPostMission): the soldiers given during the
/// mission keep their player for the next ones.
static function FlushPendingPlans()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike == none || Spike.PendingPlanUnitIDs.Length == 0)
		return;
	if (Spike.PendingPlanCampaign != "" && Spike.PendingPlanCampaign == GetCampaignId())
		StorePlannedPlayers(Spike.PendingPlanUnitIDs, Spike.PendingPlanPlayerIds);
	Spike.PendingPlanUnitIDs.Length = 0;
	Spike.PendingPlanPlayerIds.Length = 0;
}

/// The campaign's unique id (XComGameState_CampaignSettings.StartTime), "" out of a campaign.
static function string GetCampaignId()
{
	local XComGameState_CampaignSettings Settings;

	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	return Settings != none ? Settings.StartTime : "";
}

/// Host, strategy: writes the soldiers' players in the campaign, in one game state (the players on the Avenger get it
/// with the next partial history). The soldiers that already have this player are left out.
static function StorePlannedPlayers(array<int> UnitIDs, array<string> PlayerIds)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local int Idx, Part, NumChanged;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("United Resistance: players of the soldiers");
	for (Idx = 0; Idx < UnitIDs.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitIDs[Idx]));
		if (Unit == none || GetStoredPlayerId(Unit) == PlayerIds[Idx])
			continue;
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', UnitIDs[Idx]));
		for (Part = 0; Part < PLAYER_ID_PARTS; ++Part)
		{
			if (PlayerIds[Idx] == "")
				Unit.ClearUnitValue(PlayerIdValueName(Part));
			else
				Unit.SetUnitFloatValue(PlayerIdValueName(Part), ParseHex(Mid(PlayerIds[Idx], Part * 4, 4)), eCleanup_Never);
		}
		++NumChanged;
	}
	if (NumChanged == 0)
	{
		`XCOMHISTORY.CleanupPendingGameState(NewGameState);
		return;
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'UR_Log'.static.Add("Ownership: players of " $ NumChanged $ " soldier(s) stored in the campaign");
}

/// The player id (UR_Settings.CoopPlayerId) stored on the soldier, "" if none (the host). Stored as unit values of the
/// base game, 16 bits each, so that a save stays readable by the game without the mod (a state object class of the
/// mod would not be).
static function string GetStoredPlayerId(XComGameState_Unit Unit)
{
	local UnitValue Value;
	local string PlayerId;
	local int Part;

	for (Part = 0; Part < PLAYER_ID_PARTS; ++Part)
	{
		if (!Unit.GetUnitValue(PlayerIdValueName(Part), Value))
			return "";
		PlayerId $= Right("0000" $ ToHex(int(Value.fValue)), 4);
	}
	return PlayerId;
}

static function name PlayerIdValueName(int Part)
{
	return name(PLAYER_ID_VALUE $ Part);
}

static function int ParseHex(string Hex)
{
	local int Idx, Value;

	for (Idx = 0; Idx < Len(Hex); ++Idx)
		Value = Value * 16 + Max(0, InStr("0123456789ABCDEF", Caps(Mid(Hex, Idx, 1))));
	return Value;
}

/// The player id of a slot of the session, "" for the host (a soldier of the host carries no player id).
static function string SlotToPlayerId(int Slot)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Slot == class'UR_Players'.const.HOST_SLOT || Slot < 0 || Slot >= Spike.PlayerIds.Length)
		return "";
	return Spike.PlayerIds[Slot];
}

/// The slot of this player in the session, the host's if "" or not in the session.
static function int PlayerIdToSlot(string PlayerId)
{
	local int Slot;

	Slot = PlayerId != "" ? GetSpike().PlayerIds.Find(PlayerId) : INDEX_NONE;
	return Slot == INDEX_NONE ? class'UR_Players'.const.HOST_SLOT : Slot;
}

/// The player (slot) a soldier belongs to on the Avenger: the player whose id is stored on it, the host if none (or not
/// in the session). Same answer on the host and the clients (the roster carries the ids).
static function int OwnerSlotOf(int UnitID)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	if (Unit == none)
		return class'UR_Players'.const.HOST_SLOT;
	return PlayerIdToSlot(GetStoredPlayerId(Unit));
}

/// The squad's slots are shared out between the players there, by their place on the squad screen from the left (the host
/// first, then each client in order, as evenly as possible: 4 slots, 2 players: host host P2 P2; 5 slots, 3 players: host
/// host P2 P2 P3): the player of a slot. (By the squad's index, the screen's centre-out order split a player's slots
/// around the others', playtest of 2026-12-20.) A squad another mod formed: its soldiers' players (UR_FormedSquad).
static function int SquadSlotOwner(int SlotIndex, int NumSlots)
{
	local array<int> Players;
	local int Idx, Start, Count, Place;

	if (SlotIndex >= 0 && SlotIndex < NumSlots && GetSpike().SquadOwners.Length == NumSlots)
		return GetSpike().SquadOwners[SlotIndex];
	GetAssignableSlots(Players);
	if (Players.Length == 0 || NumSlots <= 0)
		return class'UR_Players'.const.HOST_SLOT;
	Place = ScreenPlace(SlotIndex, NumSlots);
	for (Idx = 0; Idx < Players.Length; ++Idx)
	{
		Count = NumSlots / Players.Length + (Idx < NumSlots % Players.Length ? 1 : 0);
		if (Place < Start + Count)
			return Players[Idx];
		Start += Count;
	}
	return class'UR_Players'.const.HOST_SLOT;
}

/// Host (every 0.25 s): the slots' order on its squad screen, read once per screen (a mod's screen may move its entries
/// as it scrolls); the clients get it with the squad (UR_PostMission), the same owners everywhere.
static function UpdateSlotOrder(UISquadSelect Squad)
{
	local UR_NetSpike Spike;
	local array<int> Order;

	Spike = GetSpike();
	if (Spike == none || Spike.SquadOrderScreen == Squad.Name || !class'UR_ModCompat'.static.GetSlotOrder(Squad, Order))
		return;
	Spike.SquadOrderScreen = Squad.Name;
	Spike.SquadSlotOrder = Order;
	class'UR_Log'.static.Add("Ownership: the squad screen's slots from the left: " $ JoinSlots(Order));
}

/// Host: no squad screen any more.
static function ClearSlotOrder()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	Spike.SquadOrderScreen = '';
	Spike.SquadSlotOrder.Length = 0;
	Spike.GearCheckScreen = '';
	class'UR_FormedSquad'.static.Clear(Spike);
}

static function string JoinSlots(array<int> Slots)
{
	local string Text;
	local int Idx;

	for (Idx = 0; Idx < Slots.Length; ++Idx)
		Text $= (Idx > 0 ? "," : "") $ Slots[Idx];
	return Text;
}

/// A squad slot's place from the left among NumSlots, on the host's squad screen (the game's order until it is known).
static function int ScreenPlace(int SlotIndex, int NumSlots)
{
	local array<int> Order;
	local int Place;

	Order = GetSpike().SquadSlotOrder;
	if (Order.Length != NumSlots)
		class'UR_BiggerMissions'.static.GetSlotOrder(NumSlots, Order);
	Place = Order.Find(SlotIndex);
	return Place != INDEX_NONE ? Place : SlotIndex;
}

/// Host, Co-op screen out of a mission (squad screen): the soldier goes to the next player; the players learn it.
static function CyclePlannedOwner(int UnitID)
{
	local array<int> Slots;
	local XComGameState_Unit Unit;
	local int Idx;

	GetAssignableSlots(Slots);
	Idx = Slots.Find(GetPlannedOwner(UnitID));
	SetPlannedOwner(UnitID, Slots[(Idx + 1) % Slots.Length]);
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	class'UR_Log'.static.Add("Ownership: " $ (Unit != none ? Unit.GetFullName() : string(UnitID)) $ " planned for the " $ OwnerName(GetPlannedOwner(UnitID)));
	SendPlan();
}

/// The squad of the next mission (campaign: XComGameState_HeadquartersXCom.Squad), empty out of a campaign.
static function GetSquadUnits(out array<XComGameState_Unit> Units)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local int Idx;

	Units.Length = 0;
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
		return;
	for (Idx = 0; Idx < XComHQ.Squad.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Squad[Idx].ObjectID));
		if (Unit != none)
			Units.AddItem(Unit);
	}
}

/// Host: the planned soldiers of the next squad that go to a client (their names), to every client.
static function SendPlan()
{
	local array<XComGameState_Unit> Units;
	local array<byte> Params, Pairs;
	local int Idx, Count, PlannedOwner;

	if (GetSpike() == none || !GetSpike().bHostingServer || `TACTICALRULES != none)
		return; // in a mission, the table itself tells the players
	GetSquadUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		PlannedOwner = GetPlannedOwner(Units[Idx].ObjectID);
		if (PlannedOwner == class'UR_Players'.const.HOST_SLOT)
			continue;
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(PlannedOwner, Pairs);
		class'XComGameStateNetworkManager'.static.AddCommandParam_String(Units[Idx].GetFullName(), Pairs);
		++Count;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Count, Params);
	class'UR_Players'.static.Append(Params, Pairs);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_PLAN, Params);
}

/// Client: the soldiers planned for us, shown on the main menu.
static function ReceivePlan(array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Count, Idx, PlannedOwner;
	local string SoldierName, Names;

	Spike = GetSpike();
	Count = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	for (Idx = 0; Idx < Count; ++Idx)
	{
		PlannedOwner = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		SoldierName = class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
		if (PlannedOwner == Spike.LocalSlot)
			Names $= (Names == "" ? "" : ", ") $ SoldierName;
	}
	Spike.MyPlannedSoldiers = Names;
	class'UR_Log'.static.Add("Ownership: soldiers planned for us: " $ (Names == "" ? "none" : Names));
}

//---------------------------------------------------------------------------------------
// Network
//---------------------------------------------------------------------------------------

/// Host: send the whole table to every client.
static function SendTable()
{
	local UR_NetSpike Spike;
	local array<byte> Params;
	local int Idx;

	Spike = GetSpike();
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Spike.OwnedUnitIDs.Length, Params);
	for (Idx = 0; Idx < Spike.OwnedUnitIDs.Length; ++Idx)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Spike.OwnedUnitIDs[Idx], Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Spike.OwnedUnitOwners[Idx], Params);
	}
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_OWNERSHIP, Params);
	++Spike.NumTablesSent;
	class'UR_Log'.static.Add("Ownership: table sent (" $ Spike.OwnedUnitIDs.Length $ " units)");
}

/// Client: the host's table (replaces ours).
static function ReceiveTable(array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Count, Idx, UnitID, Owner;

	Spike = GetSpike();
	Spike.OwnedUnitIDs.Length = 0;
	Spike.OwnedUnitOwners.Length = 0;
	Count = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	for (Idx = 0; Idx < Count; ++Idx)
	{
		UnitID = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		Owner = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
		SetOwner(UnitID, Owner);
	}
	LogTable("received from the host");
	class'UR_UIUnitFlag'.static.RefreshAll(); // in mission (a unit joined the squad); nothing to do from the main menu
}

static function LogTable(string Why)
{
	local UR_NetSpike Spike;
	local XComGameState_Unit Unit;
	local int Idx;
	local string Text;

	Spike = GetSpike();
	for (Idx = 0; Idx < Spike.OwnedUnitIDs.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Spike.OwnedUnitIDs[Idx]));
		Text $= (Text == "" ? "" : ", ") $ (Unit != none ? Unit.GetFullName() : string(Spike.OwnedUnitIDs[Idx]))
			$ "=" $ OwnerName(Spike.OwnedUnitOwners[Idx]);
	}
	class'UR_NetSpike'.static.Say("Ownership (" $ Why $ "): " $ Text);
}

/// A co-op session with players on the Avenger: on a client on the host's Avenger, or the host with clients.
static function bool IsCoopSession()
{
	local UR_NetSpike Spike;
	local int Slot;

	Spike = GetSpike();
	if (Spike == none)
		return false;
	if (Spike.bIsStrategyClient)
		return true;
	if (!Spike.bHostingServer)
		return false;
	for (Slot = 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (IsAssignableSlot(Slot))
			return true;
	}
	return false;
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}
