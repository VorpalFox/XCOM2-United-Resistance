//---------------------------------------------------------------------------------------
//  FILE:    UR_Ownership.uc
//  PURPOSE: Work item 2: which player controls which XCOM unit.
//
//           The table lives in UR_NetSpike (survives map changes; unit ObjectIDs are the same on both
//           sides since the client's history is the host's). The host decides it and sends it to the
//           client before the client loads the mission (UR_Ownership command), so both sides know it
//           from the first screen. Later, a pre-mission screen will fill the same table.
//
//           Now: automatic split when the host shares the mission, one soldier out of two in ObjectID
//           order (same order on both sides: UR_NetSpike.GetXComUnits). Units not in the table belong
//           to the host.
//---------------------------------------------------------------------------------------

class UR_Ownership extends Object;

const CMD_OWNERSHIP = "UR_Ownership"; // int count, then (int ObjectID, int owner) pairs; owner: 0 host, 1 client

enum EUROwner
{
	eUROwner_Host,
	eUROwner_Client,
};

/// Host, at URShare: automatic split, then sent to the client.
static function AssignAutomatically()
{
	local UR_NetSpike Spike;
	local array<XComGameState_Unit> Units;
	local int Idx, FirstToClient;

	Spike = GetSpike();
	class'UR_NetSpike'.static.GetXComUnits(Units);
	Spike.OwnedUnitIDs.Length = 0;
	Spike.OwnedUnitOwners.Length = 0;
	// (dev) the automated test gives the first soldier to the client, so that the test save's grenadier is the client's
	FirstToClient = class'UR_AutoTest'.static.TraceEnabled() ? 1 : 0;
	for (Idx = 0; Idx < Units.Length; ++Idx)
		SetOwner(Units[Idx].ObjectID, ((Idx + FirstToClient) % 2 == 0) ? eUROwner_Host : eUROwner_Client);
	LogTable("automatic split");
}

/// Host, before each history send (UR_HostSync): XCOM units that are not in the table joined during the
/// mission (mind control, escorted VIP, spawned soldier...). They go to the player whose action brought
/// them: the latest ability that targeted the unit, if its source is an XCOM soldier; else to the host.
/// Returns true if the table changed (the caller sends it to the client).
static function bool AssignNewUnits()
{
	local UR_NetSpike Spike;
	local array<XComGameState_Unit> Units;
	local EUROwner NewOwner;
	local int Idx;
	local bool bChanged;

	Spike = GetSpike();
	if (Spike == none || Spike.OwnedUnitIDs.Length == 0)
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
static function EUROwner FindObtainingOwner(int UnitID)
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
	return eUROwner_Host;
}

static function SetOwner(int UnitID, EUROwner NewOwner)
{
	local UR_NetSpike Spike;
	local int Idx;

	Spike = GetSpike();
	Idx = Spike.OwnedUnitIDs.Find(UnitID);
	if (Idx == INDEX_NONE)
	{
		Spike.OwnedUnitIDs.AddItem(UnitID);
		Spike.OwnedUnitOwners.AddItem(int(NewOwner));
	}
	else
	{
		Spike.OwnedUnitOwners[Idx] = int(NewOwner);
	}
}

/// Owner of a unit; units not in the table belong to the host.
static function EUROwner GetOwner(int UnitID)
{
	local UR_NetSpike Spike;
	local int Idx;

	Spike = GetSpike();
	Idx = Spike != none ? Spike.OwnedUnitIDs.Find(UnitID) : INDEX_NONE;
	return Idx == INDEX_NONE ? eUROwner_Host : EUROwner(Spike.OwnedUnitOwners[Idx]);
}

/// The local player is the host when this game hosts the session, else the client.
static function EUROwner GetLocalOwner()
{
	if (class'UR_Session'.static.IsCoopClientActive() || class'UR_NetSpike'.static.GetRole() == "client")
		return eUROwner_Client;
	return eUROwner_Host;
}

/// True if the local player controls this unit (always true outside a co-op session).
static function bool IsLocallyControlled(int UnitID)
{
	if (!class'UR_Session'.static.IsCoopSessionActive() || IsPartnerAway())
		return true;
	return GetOwner(UnitID) == GetLocalOwner();
}

/// Host: the client of the shared mission left (UR_NetSpike.OnPartnerLost): the host controls every unit
/// until it is back. The table is kept, the client gets its soldiers back when it reconnects.
static function bool IsPartnerAway()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	return Spike != none && Spike.bPartnerAway && class'UR_Session'.static.IsCoopHostActive();
}

static function string OwnerName(EUROwner Owner)
{
	return Owner == eUROwner_Client ? "client" : "host";
}

//---------------------------------------------------------------------------------------
// Network
//---------------------------------------------------------------------------------------

/// Host: send the whole table to the client.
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
	class'UR_NetSpike'.static.GetNetMgr().SendRemoteCommand(CMD_OWNERSHIP, Params);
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
		SetOwner(UnitID, EUROwner(Owner));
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
			$ "=" $ OwnerName(EUROwner(Spike.OwnedUnitOwners[Idx]));
	}
	class'UR_NetSpike'.static.Say("Ownership (" $ Why $ "): " $ Text);
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}
