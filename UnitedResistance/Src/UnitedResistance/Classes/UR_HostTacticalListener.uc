//---------------------------------------------------------------------------------------
//  FILE:    UR_HostTacticalListener.uc
//  PURPOSE: Work item 4, host in a mission started with "Host (co-op)" (UR_NetSpike.bHostCoopPending):
//           shows "waiting for players" on the tactical HUD, then the players who joined (each in its colour) and a
//           "Start co-op" button (the soldiers are given with the soldiers panel, UR_SoldiersListener): it shares the mission with them (UR_NetSpike.StartCoopMission, the same as
//           typing URShare) and locks the list of players (see UR_Players).
//  NOTE:    no reference to the HUD or its panels is kept (listeners live for the whole game, see
//           UR_ShellListener): the HUD is looked up each time; LastCount is a plain int.
//---------------------------------------------------------------------------------------

class UR_HostTacticalListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;

var localized string m_strWaiting;
var localized string m_strPlayers;   // "%PLAYERS"
var localized string m_strStart;
var localized string m_strSharing;

var bool bUIShown;     // status and button created on the HUD
var string LastRoster; // players shown in the status (a plain string: no screen reference)

event OnInit(UIScreen Screen)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || Spike.bIsSharedMissionClient)
		return;
	// The status appears once the mission waits for players: at once after "Host (co-op)", or later after URHost
	// typed in the mission (UR_NetSpike.HostCoop).
	bUIShown = false;
	LastRoster = "-";
	Screen.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the HUD
	Poll();
}

function CreateUI(UIScreen Screen)
{
	local UIText StatusText;
	local UIButton StartButton;

	StatusText = Screen.Spawn(class'UIText', Screen).InitText('UR_HostStatusText');
	StatusText.AnchorTopCenter();
	StatusText.SetPosition(-350, 110);
	StatusText.SetWidth(700);
	StartButton = Screen.Spawn(class'UIButton', Screen).InitButton('UR_StartCoopButton', m_strStart, OnStartClicked);
	StartButton.AnchorTopCenter();
	StartButton.SetPosition(-80, 150);
	StartButton.Hide();
	bUIShown = true;
}

static function UITacticalHUD FindHUD()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UITacticalHUD(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UITacticalHUD')) : none;
}

/// The "Start co-op" button, once at least one player joined (also used by the automated test).
static function UIButton FindStartButton()
{
	local UITacticalHUD HUD;

	HUD = FindHUD();
	return HUD != none ? UIButton(HUD.GetChildByName('UR_StartCoopButton', false)) : none;
}

function Poll()
{
	local UR_NetSpike Spike;
	local UITacticalHUD HUD;
	local UIButton StartButton;
	local int Count;
	local string Roster;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	HUD = FindHUD();
	if (!bUIShown)
	{
		if (!Spike.bHostCoopPending || HUD == none)
			return; // not waiting for players (yet)
		CreateUI(HUD);
	}
	StartButton = FindStartButton();
	if (!Spike.bHostCoopPending)
	{
		// shared (button, URShare or automated test)
		if (HUD != none)
		{
			HUD.ClearTimer(nameof(Poll), self);
			HUD.SetTimer(8.0, false, nameof(HideStatus), self);
		}
		if (StartButton != none)
			StartButton.Hide();
		SetStatus(m_strSharing, eUIState_Good);
		return;
	}
	class'UR_Players'.static.UpdatePresence(); // players who left before the start
	Count = class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY);
	Roster = class'UR_Players'.static.RosterText(class'UR_Players'.const.HOST_SLOT);
	if (Roster == LastRoster)
		return;
	LastRoster = Roster;
	if (Count == 0)
	{
		SetStatus(m_strWaiting, eUIState_Warning);
		if (StartButton != none)
			StartButton.Hide();
	}
	else
	{
		SetStatus(Repl(m_strPlayers, "%PLAYERS", Roster), eUIState_Good);
		if (StartButton != none)
			StartButton.Show();
	}
}

function OnStartClicked(UIButton Button)
{
	if (`TACTICALRULES == none || `TACTICALRULES.GetStateName() != 'TurnPhase_UnitActions')
	{
		class'UR_NetSpike'.static.Say("Co-op: wait for your turn to start the co-op mission");
		return;
	}
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().StartCoopMission();
	Poll();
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
