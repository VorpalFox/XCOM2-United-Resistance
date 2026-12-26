//---------------------------------------------------------------------------------------
//  FILE:    UR_MissionReady.uc
//  PURPOSE: A mission launched from the geoscape without the squad screen before it (#28: another mod's squad already on
//           the spot for days, for example): it leaves when everyone is ready, as from the squad screen (UR_SquadReady,
//           whose READY state it shares). The host's launch is held (UR_Strategy.LaunchTacticalBattle) and a window
//           opens for everyone (UR_UIMissionReady): each player's READY, the host may give up the launch.
//  NOTE:    not held: the missions the base game starts without a squad screen (a Chosen's ambush, the Avenger attacked), and
//           the one everyone was ready for on the squad screen (some leave without the Skyranger's flight).
//---------------------------------------------------------------------------------------

class UR_MissionReady extends Object;

const LAUNCH_DELAY = 1.0; // seconds between the last READY and the launch: the players learn it before the connection goes

var localized string m_strTitle;  // "%MISSION"
var localized string m_strCancel;

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host, a mission about to start: true if it waits for the players.
static function bool HoldLaunch(int MissionID)
{
	local UR_NetSpike Spike;
	local XComHQPresentationLayer Pres;
	local UR_UIMissionReady Window;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Pres = `HQPRES;
	if (Spike == none || Pres == none || !Spike.bHostingServer || Spike.bSquadLaunched || class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) == 0
		|| Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect') != none || Pres.ScreenStack.GetFirstInstanceOf(class'UISkyrangerArrives') != none
		|| MissionID == Spike.SquadMissionID || StartsAtOnce(MissionID))
		return false;
	if (FindWindow(Pres) != none)
		return true; // (launched twice)
	Window = Pres.Spawn(class'UR_UIMissionReady', Pres);
	Window.MissionID = MissionID;
	Window.bCanCancel = Pres.ScreenStack.GetFirstInstanceOf(class'UIMission') != none; // (else no window to go back to)
	Pres.ScreenStack.Push(Window);
	Spike.SquadReadyScreen = Window.Name;
	Spike.SquadReadySent = "";
	Spike.SquadReadySlots.Length = 0;
	class'UR_Log'.static.Add("MissionReady: the launch of " $ MissionName(MissionID) $ " waits for the players");
	class'UR_SquadReady'.static.ToggleHostReady(); // (the launch was our click)
	return true;
}

/// The missions the base game starts directly.
static function bool StartsAtOnce(int MissionID)
{
	local XComGameState_MissionSite Mission;

	Mission = MissionID > 0 ? XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(MissionID)) : none;
	return Mission == none || XComGameState_MissionSiteChosenAmbush(Mission) != none || XComGameState_MissionSiteAvengerAttack(Mission) != none;
}

/// Host (UR_PostMission.HostTick): the window up to date, the launch once everyone is ready.
static function HostTick(UR_NetSpike Spike)
{
	local UR_UIMissionReady Window;
	local array<int> Ready, Waiting;
	local float Now;

	Window = FindWindow(`HQPRES);
	if (Window == none || !Window.bIsInited)
		return;
	class'UR_SquadReady'.static.HostShareState(Spike, Ready, Waiting);
	Window.Update(Spike.SquadReadySlots.Find(class'UR_Players'.const.HOST_SLOT) != INDEX_NONE, class'UR_SquadReady'.static.LineText(Ready, Waiting));
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (Window.LaunchTime == 0 && Waiting.Length == 0)
	{
		class'UR_Log'.static.Add("MissionReady: everyone is ready, the mission leaves");
		Spike.bSquadLaunched = true;
		Window.LaunchTime = Now + LAUNCH_DELAY;
		Window.Lock();
	}
	else if (Window.LaunchTime > 0 && !Window.bLaunched && Now >= Window.LaunchTime)
	{
		Window.bLaunched = true;
		`GAME.LaunchTacticalBattle(Window.MissionID);
	}
}

/// Host: the launch given up, back to the mission's window.
static function HostCancel(UR_UIMissionReady Window)
{
	if (!Window.bCanCancel || Window.LaunchTime > 0)
		return;
	class'UR_Log'.static.Add("MissionReady: the host gave up the launch");
	Window.CloseScreen();
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client (UR_PostMission.ClientTick): the window opened and closed with the host's.
static function ClientTick(UR_NetSpike Spike, XComHQPresentationLayer Pres)
{
	local UR_UIMissionReady Window;

	Window = FindWindow(Pres);
	if (Spike.ClientPostMissionTarget != class'UR_PostMission'.const.STAGE_MISSION_READY)
	{
		// (stage none after the launch: the host is loading the mission, the window stays until its map opens)
		if (Window != none && !Spike.bClientMissionComing)
		{
			class'UR_Log'.static.Add("MissionReady: the host gave up the launch, closed here");
			Window.CloseScreen();
		}
		return;
	}
	if (Window == none)
	{
		class'UR_Log'.static.Add("MissionReady: the host launches a mission, our READY asked");
		Spike.bClientReady = false;
		Window = Pres.Spawn(class'UR_UIMissionReady', Pres);
		Window.MissionID = class'UIUtilities_Strategy'.static.GetXComHQ().MissionRef.ObjectID;
		Pres.ScreenStack.Push(Window);
	}
	if (!Window.bIsInited)
		return;
	Window.Update(Spike.bClientReady, Spike.ClientReadyLine);
	if (Spike.ClientSquadLaunched)
		Window.Lock();
}

//---------------------------------------------------------------------------------------
// Both
//---------------------------------------------------------------------------------------

static function UR_UIMissionReady FindWindow(XComHQPresentationLayer Pres)
{
	if (Pres == none || Pres.ScreenStack == none)
		return none;
	return UR_UIMissionReady(Pres.ScreenStack.GetFirstInstanceOf(class'UR_UIMissionReady'));
}

static function string MissionName(int MissionID)
{
	local XComGameState_MissionSite Mission;

	Mission = MissionID > 0 ? XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(MissionID)) : none;
	return Mission != none ? Mission.GeneratedMission.BattleOpName : "";
}
