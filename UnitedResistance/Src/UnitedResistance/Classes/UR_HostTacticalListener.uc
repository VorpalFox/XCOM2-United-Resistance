//---------------------------------------------------------------------------------------
//  FILE:    UR_HostTacticalListener.uc
//  PURPOSE: Work item 4, host in a mission started with "Host (co-op)" (UR_NetSpike.bHostCoopPending):
//           shows "waiting for a player" on the tactical HUD, and shares the mission by itself once a
//           player is connected and the mission is ready (the same as typing URShare).
//  NOTE:    no reference to the HUD or its panels is kept (listeners live for the whole game, see
//           UR_ShellListener): the HUD is looked up each time; ConnectedTime is a plain float.
//---------------------------------------------------------------------------------------

class UR_HostTacticalListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;
const SHARE_DELAY = 3.0; // seconds after the connection, like a player typing URShare

var localized string m_strWaiting;
var localized string m_strSharing;

var float ConnectedTime;

event OnInit(UIScreen Screen)
{
	local UR_NetSpike Spike;
	local UIText StatusText;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || !Spike.bHostCoopPending || Spike.bIsSharedMissionClient)
		return;
	StatusText = Screen.Spawn(class'UIText', Screen).InitText('UR_HostStatusText');
	StatusText.AnchorTopCenter();
	StatusText.SetPosition(-300, 110);
	StatusText.SetWidth(600);
	SetStatus(m_strWaiting, eUIState_Warning);
	ConnectedTime = 0;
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
	local UITacticalHUD HUD;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	HUD = FindHUD();
	if (!Spike.bHostCoopPending)
	{
		if (HUD != none)
			HUD.ClearTimer(nameof(Poll), self);
		return;
	}
	if (`TACTICALRULES == none || `TACTICALRULES.GetStateName() != 'TurnPhase_UnitActions')
		return;
	if (class'UR_NetSpike'.static.GetNetMgr().Connections.Length == 0)
	{
		ConnectedTime = 0;
		return;
	}
	ConnectedTime += POLL_INTERVAL;
	if (ConnectedTime < SHARE_DELAY)
		return;

	Spike.bHostCoopPending = false;
	if (HUD != none)
	{
		HUD.ClearTimer(nameof(Poll), self);
		HUD.SetTimer(8.0, false, nameof(HideStatus), self);
	}
	SetStatus(m_strSharing, eUIState_Good);
	Spike.ShareMission();
}

function HideStatus()
{
	local UIText StatusText;

	StatusText = GetStatusText();
	if (StatusText != none)
		StatusText.Hide();
}

function UIText GetStatusText()
{
	local UITacticalHUD HUD;

	HUD = FindHUD();
	return HUD != none ? UIText(HUD.GetChildByName('UR_HostStatusText', false)) : none;
}

function SetStatus(string Text, EUIState TextState)
{
	local UIText StatusText;

	StatusText = GetStatusText();
	if (StatusText != none)
		StatusText.SetText(class'UIUtilities_Text'.static.GetColoredText(Text, TextState, 24));
	`log("Host: " $ Text,, 'UnitedResistance');
}

defaultproperties
{
	ScreenClass = class'UITacticalHUD'
}
