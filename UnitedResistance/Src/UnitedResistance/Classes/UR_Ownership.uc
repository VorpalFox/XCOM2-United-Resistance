//---------------------------------------------------------------------------------------
//  FILE:    UR_Ownership.uc
//  PURPOSE: Work item 2: which player controls which XCOM unit.
//
//           The table lives in UR_NetSpike (survives map changes; unit ObjectIDs are the same on both
//           sides since the client's history is the host's). The host decides it and sends it to the
//           client before the client loads the mission (UR_Ownership command), so both sides know it
//           from the first screen.
//
//           The host gives the soldiers with the soldiers panel (UR_SoldiersListener), before the launch and
//           during the mission. A soldier given to nobody stays the host's. At the first share the table is
//           completed (FinalizeAtShare: every XCOM unit listed, so that AssignNewUnits only sees real new
//           units). Owners are player slots (UR_Players: 0 = host, 1 to 3 = clients). Units not in the table
//           belong to the host. ComputeAutomaticSplit is only used by the automated test (through the panel).
//---------------------------------------------------------------------------------------

class UR_Ownership extends Object;

const CMD_OWNERSHIP = "UR_Ownership"; // H -> C (all): int count, then (int ObjectID, int owner slot) pairs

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

/// Host, at the first share: the table chosen with the soldiers panel, completed. Every XCOM unit is listed;
/// a unit given to a player who is not in the game (left before the launch) or to nobody goes to the host;
/// entries of units that are not in this mission (previous mission) are dropped.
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
		UnitOwner = GetOwner(Units[Idx].ObjectID);
		if (!IsAssignableSlot(UnitOwner))
			UnitOwner = class'UR_Players'.const.HOST_SLOT;
		Owners.AddItem(UnitOwner);
	}
	Spike.OwnedUnitIDs.Length = 0;
	Spike.OwnedUnitOwners.Length = 0;
	for (Idx = 0; Idx < Units.Length; ++Idx)
		SetOwner(Units[Idx].ObjectID, Owners[Idx]);
	Spike.bOwnershipSet = true;
	LogTable("chosen by the host (soldiers panel), at the launch");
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
		|| SlotState == class'UR_Players'.const.STATE_SYNCED || SlotState == class'UR_Players'.const.STATE_RETURNING;
}

/// Host, soldiers panel: give the unit to the next player (host, player 2, player 3... and back to the host).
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
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	`log("Ownership: " $ (Unit != none ? Unit.GetFullName() : string(UnitID)) $ " given to " $ OwnerName(NewOwner),, 'UnitedResistance');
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
	local XComGameState GameState;
	local XComGameStateContext_Ability AbilityContext;
	local XComGameState_Unit SourceUnit;
	local int Idx, LastIdx, SourceID;

	History = `XCOMHISTORY;
	LastIdx = History.GetCurrentHistoryIndex();
	for (Idx = LastIdx; Idx >= 0 && Idx > LastIdx - 200; --Idx)
	{
		GameState = History.GetGameStateFromHistory(Idx);
		AbilityContext = GameState != none ? XComGameStateContext_Ability(GameState.GetContext()) : none;
		if (AbilityContext == none)
			continue;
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
	`log("Ownership: table sent (" $ Spike.OwnedUnitIDs.Length $ " units)",, 'UnitedResistance');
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

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}
