//---------------------------------------------------------------------------------------
//  FILE:    UR_GeoscapeSync.uc
//  PURPOSE: Level 3: one time for everyone, and it waits for everyone. The geoscape's time is the host's (UR_PostMission:
//           a client's time never runs, it shows the host's clock). When the host goes to the geoscape, its time stays
//           paused until every player on its Avenger is on the geoscape too ("waiting for: ...", on the host's geoscape);
//           a client sees a "join the geoscape" button wherever it is on the Avenger (or uses the usual way), and goes when
//           it is done. The host may force it: the missing players are taken to the geoscape, the time runs. A player who
//           leaves the geoscape pauses the time again (until it comes back, or the host forces again).
//           G3: the game moves the airships (the Avenger, the Skyranger, UFOs) only while the geoscape's time runs
//           (XComStrategyMap.UpdateMovers): a client's never runs. The host sends the airships in flight, the client
//           puts them there (sliding to the last place received: smooth enough).
//---------------------------------------------------------------------------------------

class UR_GeoscapeSync extends Object;

const CMD_ON_GEOSCAPE = "UR_OnGeoscape"; // C -> H (slot): int 1 on the geoscape, 0 not
const CMD_MOVERS = "UR_Movers";         // H -> C (all): int count, then per airship in flight: int id, string x,y,z,pitch,yaw,roll (G3)
const MOVERS_INTERVAL = 0.25;

var localized string m_strWaitingFor; // "%NAMES"
var localized string m_strForce;
var localized string m_strJoin;

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host, every tick on the Avenger (UR_PostMission.HostTick): the time held while a player is missing; the panel.
static function HostTick(UR_NetSpike Spike, int Stage)
{
	local XComHQPresentationLayer Pres;
	local XGGeoscape Geoscape;
	local string Waiting;

	Pres = `HQPRES;
	if (Stage != class'UR_PostMission'.const.STAGE_GEOSCAPE || Pres == none || Pres.StrategyMap2D == none || `GAME == none)
	{
		Spike.bGeoscapeForced = false; // forcing lasts one visit of the geoscape
		Spike.bHostTimeHeld = false;
		return;
	}
	Geoscape = `GAME.GetGeoscape();
	Waiting = WaitingNames(Spike);
	if (Waiting != "" && !Spike.bGeoscapeForced)
	{
		if (!Spike.bHostTimeHeld)
			`log("GeoscapeSync: the time waits for: " $ Waiting,, 'UnitedResistance');
		Geoscape.m_fTimeScale = 0; // paused (Pause() would also stop a scan and save the time: not needed every tick)
		Spike.bHostTimeHeld = true;
	}
	else if (Spike.bHostTimeHeld)
	{
		`log("GeoscapeSync: every player is on the geoscape" $ (Spike.bGeoscapeForced ? " (forced)" : "") $ ", the time runs",, 'UnitedResistance');
		Spike.bHostTimeHeld = false;
		Geoscape.Resume();
	}
	UpdateHostPanel(Spike, Pres.StrategyMap2D, Spike.bGeoscapeForced ? "" : Waiting);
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

/// Host: the players on its Avenger who are not on the geoscape yet (coloured labels), "" if none.
static function string WaitingNames(UR_NetSpike Spike)
{
	local string Text;
	local int Slot;

	for (Slot = 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (class'UR_Players'.static.GetState(Slot) != class'UR_Players'.const.STATE_AVENGER || Spike.GeoscapeReadySlots.Find(Slot) != INDEX_NONE)
			continue;
		Text $= (Text == "" ? "" : ", ") $ class'UR_Players'.static.ColoredSlotLabel(Slot);
	}
	return Text;
}

/// Host: "waiting for: ..." and the Force button, at the top of its geoscape (hidden when nobody is missing).
static function UpdateHostPanel(UR_NetSpike Spike, UIStrategyMap Map, string Waiting)
{
	local UIText Line;
	local UIButton Button;

	Line = UIText(Map.GetChildByName('UR_GeoWait', false));
	Button = UIButton(Map.GetChildByName('UR_GeoForce', false));
	if (Line == none)
	{
		Line = Map.Spawn(class'UIText', Map).InitText('UR_GeoWait');
		Line.AnchorTopCenter();
		Line.SetPosition(-400, 70);
		Line.SetWidth(800);
		Button = Map.Spawn(class'UIButton', Map).InitButton('UR_GeoForce', default.m_strForce, Spike.OnGeoscapeForceClicked);
		Button.AnchorTopCenter();
		Button.SetPosition(-60, 105);
	}
	if (Waiting == "")
	{
		Line.Hide();
		Button.Hide();
		return;
	}
	Line.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(Repl(default.m_strWaitingFor, "%NAMES", Waiting), eUIState_Warning, 20));
	Line.Show();
	Button.Show();
}

/// Host: the Force button: the missing players go to the geoscape (UR_PostMission sends it with the stage), the time runs.
static function Force(UR_NetSpike Spike)
{
	`log("GeoscapeSync: the host forces the geoscape (waiting for: " $ WaitingNames(Spike) $ ")",, 'UnitedResistance');
	Spike.bGeoscapeForced = true;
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
	OnMap = Pres.StrategyMap2D != none ? 1 : 0;
	if (OnMap == Spike.ClientGeoscapeSent)
		return;
	Spike.ClientGeoscapeSent = OnMap;
	class'UR_Players'.static.AddInt(OnMap, Params);
	class'UR_Players'.static.SendToHost(CMD_ON_GEOSCAPE, Params);
}

/// Client: the join button is to be shown (the host on the geoscape, we not).
static function bool ShouldShowJoin()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return Spike != none && Spike.bIsStrategyClient && Spike.ClientPostMissionTarget == class'UR_PostMission'.const.STAGE_GEOSCAPE
		&& `HQPRES != none && `HQPRES.StrategyMap2D == none;
}

/// Client: to the geoscape, like the Avenger's own way (the rooms' screens closed first).
static function Join()
{
	`log("GeoscapeSync: we join the host on the geoscape",, 'UnitedResistance');
	`HQPRES.ClearUIToHUD();
	`HQPRES.UIEnterStrategyMap();
}
