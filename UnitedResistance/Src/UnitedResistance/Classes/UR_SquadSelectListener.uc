//---------------------------------------------------------------------------------------
//  FILE:    UR_SquadSelectListener.uc
//  PURPOSE: Campaign, host of a co-op session: on the squad screen (UISquadSelect), a "CO-OP SOLDIERS" button opens
//           the Co-op screen in planning mode (UR_UICoopScreen): which player will play each soldier of the squad.
//           The players see their soldiers on the main menu (UR_Plan); the mission starts with that split
//           (UR_Ownership.FinalizeAtShare). Shown only while a player is in the session.
//  NOTE:    no reference to the screen or its panels is kept (listeners live for the whole game, see
//           UR_ShellListener): the screen is looked up each time.
//---------------------------------------------------------------------------------------

class UR_SquadSelectListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;

var localized string m_strButton;

var string LastSquad; // ObjectIDs of the squad when the plan was last sent (a plain string)

event OnInit(UIScreen Screen)
{
	local UIButton Button;

	if (UISquadSelect(Screen) == none || class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike() == none
		|| class'UR_HQGame'.static.IsStrategyClient()) // the host plans; a client sees the host's squad screen (UR_UISquadSelect)
		return;
	Button = Screen.Spawn(class'UIButton', Screen).InitButton('UR_SquadCoopButton', m_strButton, OnButtonClicked);
	Button.AnchorTopCenter();
	Button.SetPosition(-90, 100);
	Button.Hide();
	Screen.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the screen
	Poll();
}

static function UISquadSelect FindScreen()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UISquadSelect(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect')) : none;
}

/// The button, visible while the host has players in its session (none if hidden).
static function UIButton FindButton()
{
	local UIButton Button;

	Button = FindScreen() != none ? UIButton(FindScreen().GetChildByName('UR_SquadCoopButton', false)) : none;
	return (Button != none && Button.bIsVisible) ? Button : none;
}

function Poll()
{
	local UISquadSelect Screen;
	local UIButton Button;
	local array<XComGameState_Unit> Units;
	local string Squad;
	local int Idx;

	Screen = FindScreen();
	Button = Screen != none ? UIButton(Screen.GetChildByName('UR_SquadCoopButton', false)) : none;
	if (Button == none)
		return;
	if (!class'UR_AutosaveMgr'.static.IsHostingSession() || class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY)
		+ class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) == 0)
	{
		Button.Hide();
		LastSquad = "";
		return;
	}
	Button.Show();
	// The squad changed (or the button just appeared): the players see its current split.
	class'UR_Ownership'.static.GetSquadUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
		Squad $= Units[Idx].ObjectID $ " ";
	if (Squad != LastSquad)
	{
		LastSquad = Squad;
		class'UR_Ownership'.static.SendPlan();
	}
}

function OnButtonClicked(UIButton Button)
{
	class'UR_UICoopScreen'.static.Open();
}

defaultproperties
{
	ScreenClass = none // any screen, UISquadSelect checked in OnInit: the screen is our subclass (UR_UISquadSelect), ScreenClass wants the exact class
}
