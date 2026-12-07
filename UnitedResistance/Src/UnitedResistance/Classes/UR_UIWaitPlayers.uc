//---------------------------------------------------------------------------------------
//  FILE:    UR_UIWaitPlayers.uc
//  PURPOSE: Host, at the first share of a mission (UR_NetSpike.bWaitForPlayers): a screen over the mission that
//           says which players are loading it and blocks the host's input until they are all in (or until the
//           host presses "Play without waiting"). Opened and closed by UR_HostTacticalListener; it also closes
//           itself when nobody is loading any more.
//           The live sync holds the frames while a player loads anyway (UR_HostSync): waiting only spares the
//           players a mission that went on without them.
//---------------------------------------------------------------------------------------

class UR_UIWaitPlayers extends UIScreen;

const PANEL_WIDTH = 620;
const PANEL_HEIGHT = 170;
const POLL_INTERVAL = 0.5;

var localized string m_strTitle;
var localized string m_strLoading;   // "%PLAYERS"
var localized string m_strSkip;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Panel;
	local UIBGBox Background;
	local UIText Text;
	local UIButton Button;

	super.InitScreen(InitController, InitMovie, InitName);

	Panel = Spawn(class'UIPanel', self).InitPanel('UR_WaitPanel');
	Panel.AnchorCenter();
	Panel.SetPosition(-PANEL_WIDTH / 2, -PANEL_HEIGHT / 2 - 120);
	Panel.SetSize(PANEL_WIDTH, PANEL_HEIGHT);
	Background = Spawn(class'UIBGBox', Panel).InitBG('UR_WaitBG', 0, 0, PANEL_WIDTH, PANEL_HEIGHT);
	Background.SetAlpha(90);

	Text = Spawn(class'UIText', Panel).InitText('UR_WaitTitle');
	Text.SetPosition(20, 14);
	Text.SetWidth(PANEL_WIDTH - 40);
	Text.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(m_strTitle, eUIState_Header, 26));

	Text = Spawn(class'UIText', Panel).InitText('UR_WaitText');
	Text.SetPosition(20, 56);
	Text.SetWidth(PANEL_WIDTH - 40);

	Button = Spawn(class'UIButton', Panel).InitButton('UR_WaitSkip', m_strSkip, OnSkipClicked);
	Button.SetPosition(PANEL_WIDTH / 2 - 110, PANEL_HEIGHT - 50);

	Refresh();
	SetTimer(POLL_INTERVAL, true, nameof(Refresh));
	SetTimer(0.1, true, nameof(CenterButton));
}

/// The button centred once Flash has given its width.
function CenterButton()
{
	local UIPanel Button;

	Button = GetChildByName('UR_WaitPanel', false).GetChildByName('UR_WaitSkip', false);
	if (Button == none || Button.Width <= 0)
		return;
	Button.SetX((PANEL_WIDTH - Button.Width) / 2);
	ClearTimer(nameof(CenterButton));
}

/// Who is loading; closes the screen once nobody is.
function Refresh()
{
	local UR_NetSpike Spike;
	local UIText Text;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || !Spike.bWaitForPlayers || class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING) == 0)
	{
		if (Spike != none)
			Spike.StopWaitingForPlayers();
		class'UR_Log'.static.Add("Wait screen: every player is in the mission, closed");
		CloseScreen();
		return;
	}
	Text = UIText(GetChildByName('UR_WaitPanel', false).GetChildByName('UR_WaitText', false));
	if (Text != none)
		Text.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(Repl(m_strLoading, "%PLAYERS", LoadingPlayersText()), eUIState_Normal, 22));
}

/// "Player 2, Player 3" (each in its colour): the players loading the mission.
static function string LoadingPlayersText()
{
	local UR_NetSpike Spike;
	local string Text;
	local int Slot;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	for (Slot = 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] == class'UR_Players'.const.STATE_LOADING)
			Text $= (Text == "" ? "" : ", ") $ class'UR_Players'.static.ColoredSlotLabel(Slot);
	}
	return Text;
}

function OnSkipClicked(UIButton Button)
{
	class'UR_Log'.static.Add("Wait screen: the host plays without waiting");
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().StopWaitingForPlayers();
	CloseScreen();
}

/// Everything is consumed (the mission waits), except the console.
simulated function bool OnUnrealCommand(int cmd, int arg)
{
	return true;
}

//---------------------------------------------------------------------------------------
// (automated test)
//---------------------------------------------------------------------------------------

static function UR_UIWaitPlayers FindScreen()
{
	local XComPlayerController LocalPC;

	LocalPC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (LocalPC != none && LocalPC.Pres != none) ? UR_UIWaitPlayers(LocalPC.Pres.ScreenStack.GetFirstInstanceOf(class'UR_UIWaitPlayers')) : none;
}

defaultproperties
{
	InputState = eInputState_Consume
	bConsumeMouseEvents = true
}
