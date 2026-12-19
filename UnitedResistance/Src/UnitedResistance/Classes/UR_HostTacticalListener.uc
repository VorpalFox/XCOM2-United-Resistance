//---------------------------------------------------------------------------------------
//  FILE:    UR_HostTacticalListener.uc
//  PURPOSE: Host, on the tactical HUD while a co-op session runs (UR_NetSpike.bHostingServer):
//           - a new mission: the previous shared mission is over (UR_Players.EndSharedMission: the players go back
//             to the main menu, then get this one);
//           - once the new mission is created: opens the server again (UR_NetSpike.ResumeServer, see UR_HostRuleset);
//           - every 0.5 s: shares the mission with the players not in it (UR_NetSpike.HostAutoShare);
//           - the wait screen (UR_UIWaitPlayers) at the first share, then a status line while a player loads.
//  NOTE:    no reference to the HUD or its panels is kept (listeners live for the whole game, see
//           UR_ShellListener): the HUD is looked up each time; LastText is a plain string.
//---------------------------------------------------------------------------------------

class UR_HostTacticalListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;

var localized string m_strLoading;   // "%PLAYERS"
var localized string m_strLoadFailed; // "%PLAYER": did not finish loading the mission in time (UR_Players.LOADING_TIMEOUT)

const NOTICE_DURATION = 15.0;
const HUD_HIDDEN_DELAY = 3.0; // seconds the combat interface may stay hidden on our turn with nothing shown

var string LastText; // status shown (a plain string: no screen reference)
var float HudHiddenSince; // RealTimeSeconds since the combat interface is hidden while it should show (0: shown)

event OnInit(UIScreen Screen)
{
	local UR_NetSpike Spike;
	local UIText StatusText;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || Spike.bIsSharedMissionClient)
		return;
	// A new tactical world: the mission shared before (if any) is over (the host loaded another save from it).
	if (Spike.bHostingServer)
		Spike.OnHostLeftMission(true);
	StatusText = Screen.Spawn(class'UIText', Screen).InitText('UR_HostStatusText');
	StatusText.AnchorTopCenter();
	StatusText.SetPosition(-350, 110);
	StatusText.SetWidth(700);
	StatusText.Hide();
	LastText = "";
	Screen.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the HUD
}

static function UITacticalHUD FindHUD()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UITacticalHUD(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UITacticalHUD')) : none;
}

function Poll()
{
	local UR_NetSpike Spike;
	local XComPlayerController PC;
	local string Text;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (!Spike.bHostingServer)
	{
		SetStatus("");
		return;
	}
	// The server was closed while the game created this mission (UR_HostRuleset): open it again once it is created
	// (the ruleset leaves CreateTacticalGame after the mission intro).
	if (Spike.bServerSuspended && `TACTICALRULES != none && `TACTICALRULES.GetStateName() != 'CreateTacticalGame')
		Spike.ResumeServer();
	class'UR_Players'.static.UpdatePresence(); // players who left (roll call), loading timeouts
	CheckHiddenHud();
	Spike.HostAutoShare(POLL_INTERVAL);

	if (Spike.bWaitForPlayers && class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING) == 0)
		Spike.StopWaitingForPlayers();
	if (Spike.bWaitForPlayers && class'UR_UIWaitPlayers'.static.FindScreen() == none)
	{
		PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
		PC.Pres.ScreenStack.Push(PC.Pres.Spawn(class'UR_UIWaitPlayers', PC.Pres));
		class'UR_Log'.static.Add("Host: wait screen opened (players loading the mission)");
	}

	// Once the host plays (no wait screen): a line while someone loads the mission (joined or came back).
	if (!Spike.bWaitForPlayers && class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING) > 0)
		Text = Repl(m_strLoading, "%PLAYERS", class'UR_UIWaitPlayers'.static.LoadingPlayersText());
	else if (Spike.HostNoticeLabel != "" && class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - Spike.HostNoticeTime < NOTICE_DURATION)
		Text = Repl(m_strLoadFailed, "%PLAYER", Spike.HostNoticeLabel);
	SetStatus(Text);
}

/// Playtest of 2026-12-19: after a save loaded from the mission (the players loading it, the host playing without
/// waiting), the host had no combat interface until the next turn. On an XCOM turn, nothing on top of it, nothing being
/// shown: hidden for HUD_HIDDEN_DELAY, it is shown again.
function CheckHiddenHud()
{
	local XComPresentationLayer Pres;
	local XComGameState_Player PlayerState;
	local float Now;

	Pres = `PRES;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (Pres == none || Pres.m_kTacticalHUD == none || Pres.m_kTacticalHUD.bIsVisible || Pres.ScreenStack.GetCurrentScreen() != Pres.m_kTacticalHUD
		|| `TACTICALRULES == none || `TACTICALRULES.HasTacticalGameEnded() || class'XComGameStateVisualizationMgr'.static.VisualizerBusy()
		|| Pres.GetALocalPlayerController().PlayerCamera.bEnableFading)
	{
		HudHiddenSince = 0;
		return;
	}
	PlayerState = XComGameState_Player(`XCOMHISTORY.GetGameStateForObjectID(`TACTICALRULES.GetCachedUnitActionPlayerRef().ObjectID));
	if (PlayerState == none || PlayerState.GetTeam() != eTeam_XCom)
	{
		HudHiddenSince = 0;
		return;
	}
	if (HudHiddenSince <= 0 || Now < HudHiddenSince)
	{
		HudHiddenSince = Now;
		return;
	}
	if (Now - HudHiddenSince < HUD_HIDDEN_DELAY)
		return;
	HudHiddenSince = 0;
	class'UR_Log'.static.Add("Host: the combat interface was hidden on our turn with nothing shown, shown again");
	Pres.HUDShow();
}

function SetStatus(string Text)
{
	local UIText StatusText;

	if (Text == LastText)
		return;
	LastText = Text;
	StatusText = GetStatusText();
	if (StatusText == none)
		return;
	if (Text == "")
	{
		StatusText.Hide();
		return;
	}
	StatusText.SetText(class'UIUtilities_Text'.static.GetColoredText(Text, eUIState_Warning, 24));
	StatusText.Show();
	class'UR_Log'.static.Add("Host: " $ Text);
}

static function UIText GetStatusText()
{
	local UITacticalHUD HUD;

	HUD = FindHUD();
	return HUD != none ? UIText(HUD.GetChildByName('UR_HostStatusText', false)) : none;
}

defaultproperties
{
	ScreenClass = class'UITacticalHUD'
}
