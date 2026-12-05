//---------------------------------------------------------------------------------------
//  FILE:    UR_GeoscapeSync.uc
//  PURPOSE: Level 3: one time for everyone, and it waits for everyone. The geoscape's time is the host's (UR_PostMission:
//           a client's time never runs, it shows the host's clock). When the host goes to the geoscape, its time stays
//           paused until every player on its Avenger is on the geoscape too ("waiting for: ...", on the host's geoscape);
//           a client sees a "join the geoscape" button wherever it is on the Avenger (or uses the usual way), and goes when
//           it is done. The host may force it: the missing players are taken to the geoscape, the time runs. A player who
//           leaves the geoscape pauses the time again (until it comes back, or the host forces again).
//---------------------------------------------------------------------------------------

class UR_GeoscapeSync extends Object;

const CMD_ON_GEOSCAPE = "UR_OnGeoscape"; // C -> H (slot): int 1 on the geoscape, 0 not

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

/// Client, every tick on the host's Avenger (UR_PostMission.ClientTick): tells the host when we are on the geoscape.
static function ClientTick(UR_NetSpike Spike, XComHQPresentationLayer Pres)
{
	local array<byte> Params;
	local int OnMap;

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
