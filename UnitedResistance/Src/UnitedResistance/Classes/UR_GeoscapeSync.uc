//---------------------------------------------------------------------------------------
//  FILE:    UR_GeoscapeSync.uc
//  PURPOSE: Level 3: one time, the host's. The geoscape's time is the host's (UR_PostMission: a client's time never runs,
//           it shows the host's clock). Rule of 2026-12-05 (the Avenger and the geoscape go back and forth too often to
//           make everyone go together): the host acts freely on its geoscape, its time runs as in solo; a client may go
//           to the geoscape whenever it wants, to look only (its time paused, the map and scans deaf); while the host is
//           on the geoscape and the client is not, a line tells it ("<host> is on the geoscape"). The host's windows
//           reach the clients wherever they are (UR_AlertSync). The clients still say when they are on the geoscape
//           (CMD_ON_GEOSCAPE: for the log and the tests).
//           G3: the game moves the airships (the Avenger, the Skyranger, UFOs) only while the geoscape's time runs
//           (XComStrategyMap.UpdateMovers): a client's never runs. The host sends the airships in flight, the client
//           puts them there (sliding to the last place received: smooth enough).
//---------------------------------------------------------------------------------------

class UR_GeoscapeSync extends Object;

const CMD_ON_GEOSCAPE = "UR_OnGeoscape"; // C -> H (slot): int 1 on the geoscape, 0 not
const CMD_MOVERS = "UR_Movers";         // H -> C (all): int count, then per airship in flight: int id, string x,y,z,pitch,yaw,roll (G3)
const MOVERS_INTERVAL = 0.25;

var localized string m_strWaitingLaunch; // client on the geoscape, the mission launched: the host confirms it
var localized string m_strHostOnGeoscape; // "%PLAYER" (the host): client, while the host is on the geoscape and we are not

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host, every tick on the Avenger (UR_PostMission.HostTick): its airships to the clients.
static function HostTick(UR_NetSpike Spike, int Stage)
{
	if (Stage != class'UR_PostMission'.const.STAGE_GEOSCAPE || `HQPRES == none || `HQPRES.StrategyMap2D == none)
		return;
	HostMoversTick(Spike);
}

/// Host: its airships in flight (their place and heading) to the clients, every MOVERS_INTERVAL, and once more when
/// none flies any more.
static function HostMoversTick(UR_NetSpike Spike)
{
	local XComGameState_Airship Airship;
	local array<byte> Params, Movers;
	local float Now;
	local int Count;

	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (Now - Spike.HostMoversSentAt < MOVERS_INTERVAL)
		return;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Airship', Airship)
	{
		if (!Airship.IsCurrentlyInFlight())
			continue;
		++Count;
		class'UR_Players'.static.AddInt(Airship.ObjectID, Movers);
		class'UR_Players'.static.AddString(Airship.Location.X $ "," $ Airship.Location.Y $ "," $ Airship.Location.Z $ "," $ Airship.Rotation.Pitch $ "," $ Airship.Rotation.Yaw $ "," $ Airship.Rotation.Roll, Movers);
	}
	if (Count == 0 && Spike.HostMoversSentCount == 0)
		return;
	Spike.HostMoversSentAt = Now;
	Spike.HostMoversSentCount = Count;
	class'UR_Players'.static.AddInt(Count, Params);
	class'UR_Players'.static.Append(Params, Movers);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_MOVERS, Params);
}

/// Host: a client is on the geoscape, or left it.
static function OnClientGeoscape(int Slot, array<byte> Params)
{
	local UR_NetSpike Spike;
	local bool bOn;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	bOn = class'UR_Players'.static.GetInt(Params) != 0;
	Spike.GeoscapeReadySlots.RemoveItem(Slot);
	if (bOn)
		Spike.GeoscapeReadySlots.AddItem(Slot);
	`log("GeoscapeSync: player " $ (Slot + 1) $ (bOn ? " is on the geoscape" : " left the geoscape"),, 'UnitedResistance');
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client: the host's airships in flight.
static function OnReceiveMovers(array<byte> Params)
{
	local UR_NetSpike Spike;
	local array<string> Parts;
	local Vector Place;
	local Rotator Heading;
	local int Count, Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Count = class'UR_Players'.static.GetInt(Params);
	Spike.ClientMoverIds.Length = 0;
	Spike.ClientMoverPlaces.Length = 0;
	Spike.ClientMoverHeadings.Length = 0;
	for (Idx = 0; Idx < Count; ++Idx)
	{
		Spike.ClientMoverIds.AddItem(class'UR_Players'.static.GetInt(Params));
		ParseStringIntoArray(class'UR_Players'.static.GetString(Params), Parts, ",", false);
		Place.X = float(Parts[0]);
		Place.Y = float(Parts[1]);
		Place.Z = float(Parts[2]);
		Heading.Pitch = int(Parts[3]);
		Heading.Yaw = int(Parts[4]);
		Heading.Roll = int(Parts[5]);
		Spike.ClientMoverPlaces.AddItem(Place);
		Spike.ClientMoverHeadings.AddItem(Heading);
	}
	++Spike.NumMoverUpdates;
}

/// Client, every tick: our airships slide to the host's places (our geoscape's time never runs: the game does not move them).
static function ClientMoversTick(UR_NetSpike Spike)
{
	local XComGameState_GeoscapeEntity Entity;
	local int Idx;

	for (Idx = 0; Idx < Spike.ClientMoverIds.Length; ++Idx)
	{
		Entity = XComGameState_GeoscapeEntity(`XCOMHISTORY.GetGameStateForObjectID(Spike.ClientMoverIds[Idx]));
		if (Entity == none)
			continue;
		Entity.Location += (Spike.ClientMoverPlaces[Idx] - Entity.Location) * 0.25;
		Entity.Rotation = Spike.ClientMoverHeadings[Idx];
	}
}

/// Client, every tick on the host's Avenger (UR_PostMission.ClientTick): tells the host when we are on the geoscape.
static function ClientTick(UR_NetSpike Spike, XComHQPresentationLayer Pres)
{
	local array<byte> Params;
	local int OnMap;

	ClientMoversTick(Spike);
	// a place picked here: the flight was blocked, its flight mode undone (UR_StrategyClientRuleset.CancelTravel)
	if (Spike.bClientTravelCancelled && Pres.StrategyMap2D != none)
	{
		Spike.bClientTravelCancelled = false;
		Pres.StrategyMap2D.SetUIState(eSMS_Default);
	}
	OnMap = Pres.StrategyMap2D != none ? 1 : 0;
	if (OnMap == Spike.ClientGeoscapeSent)
		return;
	Spike.ClientGeoscapeSent = OnMap;
	class'UR_Players'.static.AddInt(OnMap, Params);
	class'UR_Players'.static.SendToHost(CMD_ON_GEOSCAPE, Params);
}

/// Client: the host is on the geoscape and we are not (the line "<host> is on the geoscape").
static function bool ShouldShowHostOnGeoscape()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return Spike != none && Spike.bIsStrategyClient && Spike.ClientPostMissionTarget == class'UR_PostMission'.const.STAGE_GEOSCAPE
		&& `HQPRES != none && `HQPRES.StrategyMap2D == none;
}

/// (automated test) Client: to the geoscape, like the Avenger's own way (the rooms' screens closed first).
static function Join()
{
	`log("GeoscapeSync: we go to the geoscape",, 'UnitedResistance');
	`HQPRES.ClearUIToHUD();
	`HQPRES.UIEnterStrategyMap();
}
