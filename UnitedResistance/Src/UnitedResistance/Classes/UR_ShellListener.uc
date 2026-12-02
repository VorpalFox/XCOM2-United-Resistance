//---------------------------------------------------------------------------------------
//  FILE:    UR_ShellListener.uc
//  PURPOSE: Work item 4 (launch without the console), main menu (UIShell / UIFinalShell):
//           - a "United Resistance <version> loaded" line, to see at once if the mod is missing;
//           - a "Join (co-op)" button (before Options): asks for the host's address (direct IP, the
//             last one is remembered) and shows the connection state; while joining or connected,
//             the button becomes "Leave the co-op game".
//           The join itself (retries, timeout) is in UR_NetSpike (StartJoin / PollJoin).
//
//  NOTE:    screen listeners live for the whole game: this one must NOT keep a reference to the menu
//           screen or to its panels, otherwise the main menu's world cannot be freed when a mission
//           loads, and the game crashes ("World ... not cleaned up by garbage collection"). The screen
//           and our panels are looked up each time (FindShell, GetChildByName).
//           The host starts the shared mission by itself once connected (UR_HostTacticalListener).
//---------------------------------------------------------------------------------------

class UR_ShellListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;

var localized string m_strModLoaded;     // "United Resistance %VERSION loaded"
var localized string m_strJoin;
var localized string m_strLeave;
var localized string m_strJoinTitle;
var localized string m_strConnecting;    // "%ADDRESS"
var localized string m_strConnected;    // "%N": our player number
var localized string m_strRefused;      // "%REASON"
var localized string m_strLoading;
var localized string m_strFailed;        // "%ADDRESS"
var localized string m_strLeft;

var localized string m_strRoster;    // "%PLAYERS"

var string LastState; // last join state displayed (a plain string: no screen reference)
var string LastRoster; // last list of players displayed

event OnInit(UIScreen Screen)
{
	local UIShell Shell;
	local UIText Text;

	Shell = UIShell(Screen);
	if (Shell == none)
		return;
	LastState = "";
	// Back from a shared mission: forget it, and join the host again if the connection was lost.
	GetSpike().OnBackToMainMenu();

	// Bottom left: a free area of the main menu (the logo is top left, the 2K button bottom right).
	Text = Shell.Spawn(class'UIText', Shell).InitText('UR_VersionText');
	Text.AnchorBottomLeft();
	Text.SetPosition(20, -60);
	Text.SetWidth(900);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(
		Repl(m_strModLoaded, "%VERSION", class'X2DownloadableContentInfo_UnitedResistance'.const.MOD_VERSION), eUIState_Good, 20));

	Text = Shell.Spawn(class'UIText', Shell).InitText('UR_StatusText');
	Text.AnchorBottomLeft();
	Text.SetPosition(20, -95);
	Text.SetWidth(900);

	// Lobby: the players in the host's game, once connected (UR_Roster from the host).
	Text = Shell.Spawn(class'UIText', Shell).InitText('UR_RosterText');
	Text.AnchorBottomLeft();
	Text.SetPosition(20, -130);
	Text.SetWidth(900);
	LastRoster = "";

	EnsureJoinButton();
	Shell.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the screen
}

event OnReceiveFocus(UIScreen Screen)
{
	if (UIShell(Screen) != none)
		EnsureJoinButton(); // the main menu can rebuild its buttons
}

static function UIShell FindShell()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UIShell(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIShell')) : none;
}

/// Adds our button (before Options) if the menu does not have it.
function EnsureJoinButton()
{
	local UIShell Shell;
	local UIButton Button;
	local int Idx, OptionsIdx;

	Shell = FindShell();
	if (Shell == none)
		return;
	for (Idx = 0; Idx < Shell.MainMenu.Length; ++Idx)
	{
		if (Shell.MainMenu[Idx].MCName == 'UR_Join')
		{
			UpdateButtonLabel(Shell.MainMenu[Idx]);
			return;
		}
	}
	Shell.CreateItem('UR_Join', GetSpike().IsJoiningOrConnected() ? m_strLeave : m_strJoin);
	Button = Shell.MainMenu[Shell.MainMenu.Length - 1];
	Button.OnClickedDelegate = OnJoinClicked;

	OptionsIdx = INDEX_NONE;
	for (Idx = 0; Idx < Shell.MainMenu.Length; ++Idx)
	{
		if (Shell.MainMenu[Idx].MCName == 'Options')
			OptionsIdx = Idx;
	}
	if (OptionsIdx != INDEX_NONE)
	{
		Shell.MainMenu.Remove(Shell.MainMenu.Length - 1, 1);
		Shell.MainMenu.InsertItem(OptionsIdx, Button);
	}
	Shell.OnButtonSizeRealized();
}

function UpdateButtonLabel(UIButton Button)
{
	Button.SetText(GetSpike().IsJoiningOrConnected() ? m_strLeave : m_strJoin);
}

function OnJoinClicked(UIButton Button)
{
	local TInputDialogData DialogData;
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike.IsJoiningOrConnected())
	{
		Spike.bJoining = false;
		Spike.Leave();
		SetStatus(m_strLeft, eUIState_Normal);
		UpdateButtonLabel(Button);
		return;
	}
	DialogData.strTitle = m_strJoinTitle;
	DialogData.iMaxChars = 64;
	DialogData.strInputBoxText = class'UR_Settings'.static.GetLastJoinAddress();
	DialogData.fnCallbackAccepted = OnAddressEntered;
	Button.Movie.Pres.UIInputDialog(DialogData);
}

function OnAddressEntered(string Text)
{
	LastState = "";
	GetSpike().StartJoin(Text);
	EnsureJoinButton();
	Poll();
}

/// Timer: display the join state (UR_NetSpike.PollJoin does the retries and the timeout).
function Poll()
{
	local UR_NetSpike Spike;
	local string JoinState;

	// The main menu rebuilds its buttons (ClearMenu + UpdateMenu) after we added ours, e.g. once the
	// profile or the online state is known: put it back if it is gone.
	EnsureJoinButton();

	Spike = GetSpike();
	JoinState = Spike.PollJoin(POLL_INTERVAL);
	UpdateRoster(Spike);
	if (JoinState == LastState || JoinState == "")
		return;
	LastState = JoinState;
	switch (JoinState)
	{
	case "connecting":
		SetStatus(Repl(m_strConnecting, "%ADDRESS", Spike.JoinAddress), eUIState_Warning);
		break;
	case "connected":
		SetStatus(Repl(m_strConnected, "%N", string(Spike.LocalSlot + 1)), eUIState_Good);
		break;
	case "refused":
		SetStatus(Repl(m_strRefused, "%REASON", Spike.JoinRefusal), eUIState_Bad);
		EnsureJoinButton();
		break;
	case "loading":
		SetStatus(m_strLoading, eUIState_Good);
		break;
	case "failed":
		SetStatus(Repl(m_strFailed, "%ADDRESS", Spike.JoinAddress), eUIState_Bad);
		EnsureJoinButton();
		break;
	}
}

/// The players in the host's game, each in its colour, "(you)" after ours; hidden when not connected.
function UpdateRoster(UR_NetSpike Spike)
{
	local UIShell Shell;
	local UIText RosterText;
	local string Roster;

	Roster = (Spike.LocalSlot >= 0 && class'UR_NetSpike'.static.GetNetMgr().HasClientConnection())
		? Repl(m_strRoster, "%PLAYERS", class'UR_Players'.static.RosterText(Spike.LocalSlot)) : "";
	if (Roster == LastRoster)
		return;
	LastRoster = Roster;
	Shell = FindShell();
	RosterText = Shell != none ? UIText(Shell.GetChildByName('UR_RosterText', false)) : none;
	if (RosterText != none)
		RosterText.SetText(Roster == "" ? "" : class'UIUtilities_Text'.static.GetColoredText(Roster, eUIState_Normal, 20));
	`log("Shell: " $ (Roster == "" ? "(no list of players)" : Roster),, 'UnitedResistance');
}

/// (automated test) The list of players shown on the main menu ("" if none).
static function string GetShownRoster()
{
	local UIShell Shell;
	local UIText RosterText;

	Shell = FindShell();
	RosterText = Shell != none ? UIText(Shell.GetChildByName('UR_RosterText', false)) : none;
	return RosterText != none ? RosterText.Text : "";
}

function SetStatus(string Text, EUIState TextState)
{
	local UIShell Shell;
	local UIText StatusText;

	Shell = FindShell();
	StatusText = Shell != none ? UIText(Shell.GetChildByName('UR_StatusText', false)) : none;
	if (StatusText != none)
		StatusText.SetText(class'UIUtilities_Text'.static.GetColoredText(Text, TextState, 20));
	`log("Shell: " $ Text,, 'UnitedResistance');
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}

defaultproperties
{
	ScreenClass = none // any screen: only the main menu (UIShell and subclasses) is used, see OnInit
}
