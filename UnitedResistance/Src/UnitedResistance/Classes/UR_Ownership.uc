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
	if (!class'UR_Session'.static.IsCoopSessionActive())
		return true;
	return GetOwner(UnitID) == GetLocalOwner();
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
