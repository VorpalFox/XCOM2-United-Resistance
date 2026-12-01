//---------------------------------------------------------------------------------------
//  FILE:    UR_SkirmishListener.uc
//  PURPOSE: Work item 4, skirmish setup screen (UITLE_SkirmishModeMenu): a "Host (co-op)" button next
//           to the game's start button. It starts hosting (direct IP, port 7777), marks the coming
//           mission as a co-op one (UR_NetSpike.bHostCoopPending) and starts the battle exactly like
//           the game's button. In the mission, UR_HostTacticalListener shares it as soon as a player
//           has joined.
//  NOTE:    no reference to the screen or its panels is kept (listeners live for the whole game, see
//           UR_ShellListener): the screen is looked up each time.
//---------------------------------------------------------------------------------------

class UR_SkirmishListener extends UIScreenListener;

var localized string m_strHost;

event OnInit(UIScreen Screen)
{
	if (UITLE_SkirmishModeMenu(Screen) != none)
		TryAddHostButton();
}

static function UITLE_SkirmishModeMenu FindMenu()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UITLE_SkirmishModeMenu(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UITLE_SkirmishModeMenu')) : none;
}

/// The game creates its start button at the end of its own OnInit: retry shortly if it is not there yet.
function TryAddHostButton()
{
	local UITLE_SkirmishModeMenu Menu;
	local UILargeButton HostButton;

	Menu = FindMenu();
	if (Menu == none || Menu.GetChildByName('UR_HostButton', false) != none)
		return;
	if (Menu.ContinueButton == none)
	{
		Menu.SetTimer(0.2, false, nameof(TryAddHostButton), self);
		return;
	}
	HostButton = Menu.Spawn(class'UILargeButton', Menu.ContinueButton.ParentPanel);
	HostButton.InitLargeButton('UR_HostButton', m_strHost, , OnHostClicked);
	HostButton.SetPosition(Menu.ContinueButton.X, Menu.ContinueButton.Y - 80);
}

function OnHostClicked(UIButton Button)
{
	local UITLE_SkirmishModeMenu Menu;
	local UR_NetSpike Spike;

	Menu = FindMenu();
	if (Menu == none || Menu.ContinueButton == none)
		return;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Spike.Host(0);
	Spike.bHostCoopPending = true;
	`log("Skirmish: hosting a co-op mission, starting the battle",, 'UnitedResistance');
	Menu.ContinueButton.OnClickedDelegate(Menu.ContinueButton); // same as the game's start button
}

defaultproperties
{
	ScreenClass = class'UITLE_SkirmishModeMenu'
}
