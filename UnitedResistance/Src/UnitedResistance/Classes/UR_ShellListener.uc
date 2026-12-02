//---------------------------------------------------------------------------------------
//  FILE:    UR_ShellListener.uc
//  PURPOSE: The co-op session on the main menu (UIShell / UIFinalShell): a box at the top right.
//           - Out of a session: "United Resistance <version>", HOST and JOIN buttons (JOIN asks for the host's
//             address: direct IP, the last one is remembered), and why the last session ended, if it did.
//           - In a session: host or connected (or connecting, loading), the players, a LEAVE button.
//           The session is not tied to a mission: once in it, the host starts a skirmish or loads a save the
//           normal way, and the mission is shared with the players by itself (UR_NetSpike.HostAutoShare).
//           The join itself (retries, timeout) is in UR_NetSpike (StartJoin / PollJoin).
//
//  NOTE:    screen listeners live for the whole game: this one must NOT keep a reference to the menu
//           screen or to its panels, otherwise the main menu's world cannot be freed when a mission
//           loads, and the game crashes ("World ... not cleaned up by garbage collection"). The screen
//           and our panels are looked up each time (FindShell, GetChildByName).
//---------------------------------------------------------------------------------------

class UR_ShellListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;
const BOX_WIDTH = 400;
const LINE_HEIGHT = 26;

var localized string m_strModName;       // "United Resistance %VERSION"
var localized string m_strHost;
var localized string m_strJoin;
var localized string m_strLeave;
var localized string m_strJoinTitle;
var localized string m_strHosting;       // "%PORT"
var localized string m_strHostHelp;
var localized string m_strConnecting;    // "%ADDRESS"
var localized string m_strConnected;     // "%ADDRESS", "%N": our player number
var localized string m_strClientHelp;
var localized string m_strYourSoldiers;  // "%NAMES": the soldiers the host planned for us (campaign squad screen)
var localized string m_strLoading;
var localized string m_strPlayers;
var localized string m_strRefused;       // "%REASON"
var localized string m_strFailed;        // "%ADDRESS"
var localized string m_strHostFailed;    // "%ERROR"
var localized string m_strClosed;
var localized string m_strLeft;
var localized string m_strSteamId;      // "%ID": the host's Steam id, to give to the players
var localized string m_strCopyId;
var localized string m_strCopied;
var localized string m_strModeIP;
var localized string m_strModeSteam;

var string LastSignature; // what the box shows (a plain string: no screen reference)
var string LastMessage;   // out of a session: why the last one ended ("" if none)

event OnInit(UIScreen Screen)
{
	local UIShell Shell;
	local UR_NetSpike Spike;

	Shell = UIShell(Screen);
	if (Shell == none)
		return;
	Spike = GetSpike();
	// Back from a shared mission: forget it (client: stay in the session, or join the host again if the connection
	// was lost; host: the players go back to the main menu too).
	Spike.OnBackToMainMenu();
	if (Spike.bHostingServer)
		Spike.OnHostLeftMission();
	CreateBox(Shell);
	LastSignature = "";
	Shell.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the screen
	Poll();
}

static function UIShell FindShell()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UIShell(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIShell')) : none;
}

static function UIPanel FindBox()
{
	local UIShell Shell;

	Shell = FindShell();
	return Shell != none ? Shell.GetChildByName('UR_CoopBox', false) : none;
}

function CreateBox(UIShell Shell)
{
	local UIPanel CoopBox;
	local UIBGBox Background;
	local UIText Text;

	if (Shell.GetChildByName('UR_CoopBox', false) != none)
		return;
	// Top right: a free area of the main menu (the logo and the menu are on the left, the 2K button bottom right).
	CoopBox = Shell.Spawn(class'UIPanel', Shell).InitPanel('UR_CoopBox');
	CoopBox.AnchorTopRight();
	CoopBox.SetPosition(-BOX_WIDTH - 30, 30);
	Background = Shell.Spawn(class'UIBGBox', CoopBox).InitBG('UR_CoopBG', 0, 0, BOX_WIDTH, 120);
	Background.SetAlpha(80);

	Text = Shell.Spawn(class'UIText', CoopBox).InitText('UR_ModName');
	Text.SetPosition(16, 10);
	Text.SetWidth(BOX_WIDTH - 32);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(
		Repl(m_strModName, "%VERSION", class'X2DownloadableContentInfo_UnitedResistance'.const.MOD_VERSION $ " - " $ class'UR_BuildInfo'.const.BUILD_ID), eUIState_Header, 22));

	Text = Shell.Spawn(class'UIText', CoopBox).InitText('UR_StatusText');
	Text.SetPosition(16, 42);
	Text.SetSize(BOX_WIDTH - 32, 120);

	Text = Shell.Spawn(class'UIText', CoopBox).InitText('UR_RosterText');
	Text.SetPosition(28, 100);
	Text.SetSize(BOX_WIDTH - 44, 4 * LINE_HEIGHT + 30);

	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_HostButton', m_strHost, OnHostClicked);
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_JoinButton', m_strJoin, OnJoinClicked);
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_LeaveButton', m_strLeave, OnLeaveClicked);
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_CopyIdButton', m_strCopyId, OnCopyIdClicked);
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_ModeButton', m_strModeIP, OnModeClicked);
}

//---------------------------------------------------------------------------------------
// State
//---------------------------------------------------------------------------------------

/// Timer: the join (UR_NetSpike.PollJoin does the retries and the timeout), then the box.
function Poll()
{
	local UR_NetSpike Spike;
	local string JoinState, Status, Roster, Signature;
	local EUIState StatusState;
	local bool bInSession;
	local int NumLines;

	Spike = GetSpike();
	// In a session on the main menu, a closed connection (the host left, or a player) must not make the game send
	// us back to the title screen with "your profile has changed": the box says what happened. The game's own flag
	// for that (it only silences the connection errors, XComGameViewportClient.SetProgressMessage).
	if ((Spike.bHostingServer || Spike.IsJoiningOrConnected()) && class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController() != none)
		class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().bIgnoreNetworkMessages = true;
	JoinState = Spike.PollJoin(POLL_INTERVAL);
	if (Spike.bHostingServer)
		class'UR_Players'.static.UpdatePresence(); // players who left the session (roll call)

	switch (JoinState)
	{
	case "refused":
		LastMessage = Repl(m_strRefused, "%REASON", Spike.JoinRefusal);
		Spike.JoinRefusal = ""; // shown once, the box goes back to Host / Join
		JoinState = "";
		break;
	case "failed":
		LastMessage = Repl(m_strFailed, "%ADDRESS", Spike.JoinAddress);
		break;
	case "closed":
		LastMessage = m_strClosed;
		break;
	}
	if (Spike.LastSessionMessage != "" && Spike.LastSessionMessage != "closed")
	{
		LastMessage = Repl(m_strHostFailed, "%ERROR", Spike.LastSessionMessage); // CreateServer failed
		Spike.LastSessionMessage = "";
	}

	StatusState = eUIState_Good;
	if (Spike.bHostingServer)
	{
		bInSession = true;
		Status = Repl(m_strHosting, "%PORT", string(class'UR_NetSpike'.const.DEFAULT_PORT)) $ "<br/>" $ m_strHostHelp;
		if (GetSteamIdToShow() != "")
			Status $= "<br/>" $ Repl(m_strSteamId, "%ID", GetSteamIdToShow());
	}
	else if (JoinState == "loading")
	{
		bInSession = true;
		Status = m_strLoading;
	}
	else if (JoinState == "connected")
	{
		bInSession = true;
		Status = Repl(Repl(m_strConnected, "%ADDRESS", Spike.JoinAddress), "%N", string(Spike.LocalSlot + 1)) $ "<br/>" $ m_strClientHelp;
		if (Spike.MyPlannedSoldiers != "")
			Status $= "<br/>" $ Repl(m_strYourSoldiers, "%NAMES", Spike.MyPlannedSoldiers);
	}
	else if (JoinState == "connecting")
	{
		bInSession = true;
		StatusState = eUIState_Warning;
		Status = Repl(m_strConnecting, "%ADDRESS", Spike.JoinAddress);
	}
	else
	{
		StatusState = eUIState_Normal;
		Status = LastMessage;
	}
	if (bInSession)
		LastMessage = "";
	if (bInSession && JoinState != "connecting")
		Roster = class'UR_Players'.static.RosterLines(Spike.LocalSlot);

	Signature = bInSession $ "|" $ StatusState $ "|" $ Status $ "|" $ Roster $ "|" $ class'UR_Settings'.default.bUseSteamSockets;
	if (Signature == LastSignature)
		return;
	LastSignature = Signature;
	NumLines = Roster == "" ? 0 : (Len(Roster) - Len(Repl(Roster, "<br/>", ""))) / 5 + 1;
	ShowBox(bInSession, Status, StatusState, Roster, NumLines);
	`log("Shell: co-op box: " $ (bInSession ? "in a session" : "no session") $ ", " $ Status $ (Roster != "" ? ", players: " $ Roster : ""),, 'UnitedResistance');
}

function ShowBox(bool bInSession, string Status, EUIState StatusState, string Roster, int NumLines)
{
	local UIPanel CoopBox;
	local UIText Text;
	local UIButton HostButton, JoinButton, LeaveButton, CopyButton, ModeButton;
	local int Y;

	CoopBox = FindBox();
	if (CoopBox == none)
		return;
	Y = 44;
	Text = UIText(CoopBox.GetChildByName('UR_StatusText', false));
	Text.SetText(Status == "" ? "" : class'UIUtilities_Text'.static.GetColoredText(Status, StatusState, 20));
	if (Status != "")
		Y += 58 + 26 * Max(0, (Len(Status) - Len(Repl(Status, "<br/>", ""))) / 5 - 1); // lines beyond two

	Text = UIText(CoopBox.GetChildByName('UR_RosterText', false));
	if (Roster == "")
	{
		Text.SetText("");
		Text.Hide();
	}
	else
	{
		Text.SetPosition(28, Y);
		Text.SetText(class'UIUtilities_Text'.static.GetColoredText(m_strPlayers $ "<br/>" $ Roster, eUIState_Normal, 20));
		Text.Show();
		Y += (NumLines + 1) * LINE_HEIGHT + 8;
	}

	HostButton = UIButton(CoopBox.GetChildByName('UR_HostButton', false));
	JoinButton = UIButton(CoopBox.GetChildByName('UR_JoinButton', false));
	LeaveButton = UIButton(CoopBox.GetChildByName('UR_LeaveButton', false));
	CopyButton = UIButton(CoopBox.GetChildByName('UR_CopyIdButton', false));
	ModeButton = UIButton(CoopBox.GetChildByName('UR_ModeButton', false));
	if (bInSession)
	{
		ModeButton.Hide();
		HostButton.Hide();
		JoinButton.Hide();
		LeaveButton.SetPosition(16, Y);
		LeaveButton.Show();
		if (GetSteamIdToShow() != "")
		{
			CopyButton.SetText(m_strCopyId);
			CopyButton.SetPosition(BOX_WIDTH / 2 - 40, Y);
			CopyButton.Show();
		}
		else
		{
			CopyButton.Hide();
		}
	}
	else
	{
		CopyButton.Hide();
		LeaveButton.Hide();
		HostButton.SetPosition(16, Y);
		HostButton.Show();
		JoinButton.SetPosition(BOX_WIDTH / 2, Y);
		JoinButton.Show();
		// How HOST listens: direct IP or Steam (only with Steam running). The players join either way.
		if (class'UR_NetSpike'.static.GetLocalSteamId() != "")
		{
			Y += 40;
			ModeButton.SetText(class'UR_Settings'.default.bUseSteamSockets ? m_strModeSteam : m_strModeIP);
			ModeButton.SetPosition(16, Y);
			ModeButton.Show();
		}
		else
		{
			ModeButton.Hide();
		}
	}
	Y += 46;
	UIBGBox(CoopBox.GetChildByName('UR_CoopBG', false)).SetSize(BOX_WIDTH, Y);
}

//---------------------------------------------------------------------------------------
// Buttons
//---------------------------------------------------------------------------------------

function OnHostClicked(UIButton Button)
{
	LastMessage = "";
	if (GetSpike().Host(0))
		`log("Shell: hosting a co-op session",, 'UnitedResistance');
	Poll();
}

function OnJoinClicked(UIButton Button)
{
	local TInputDialogData DialogData;
	local string Clipboard;

	DialogData.strTitle = m_strJoinTitle;
	DialogData.iMaxChars = 64;
	DialogData.strInputBoxText = class'UR_Settings'.static.GetLastJoinAddress();
	// A Steam id copied by the host and sent to us (chat): ready to join.
	Clipboard = Repl(Button.Movie.Pres.GetALocalPlayerController().PasteFromClipboard(), " ", "");
	if (class'UR_NetSpike'.static.IsSteamId(Clipboard))
		DialogData.strInputBoxText = Clipboard;
	DialogData.fnCallbackAccepted = OnAddressEntered;
	Button.Movie.Pres.UIInputDialog(DialogData);
}

function OnAddressEntered(string Text)
{
	LastMessage = "";
	GetSpike().StartJoin(Text);
	Poll();
}

/// Host: its Steam id, if the session also accepts players through Steam ("" otherwise).
static function string GetSteamIdToShow()
{
	return (class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bHostingServer && class'UR_Settings'.default.bUseSteamSockets)
		? class'UR_NetSpike'.static.GetLocalSteamId() : "";
}

/// Out of a session: HOST listens through the direct IP or through Steam (UR_Settings.bUseSteamSockets).
function OnModeClicked(UIButton Button)
{
	class'UR_Settings'.static.SetUseSteamSockets(!class'UR_Settings'.default.bUseSteamSockets);
	`log("Shell: host mode " $ (class'UR_Settings'.default.bUseSteamSockets ? "Steam" : "direct IP"),, 'UnitedResistance');
	Poll();
}

function OnCopyIdClicked(UIButton Button)
{
	Button.Movie.Pres.GetALocalPlayerController().CopyToClipboard(GetSteamIdToShow());
	Button.SetText(m_strCopied);
	`log("Shell: Steam id copied to the clipboard",, 'UnitedResistance');
}

function OnLeaveClicked(UIButton Button)
{
	GetSpike().LeaveSession();
	LastMessage = m_strLeft;
	Poll();
}

//---------------------------------------------------------------------------------------
// (automated test)
//---------------------------------------------------------------------------------------

/// The list of players shown in the box ("" if none).
static function string GetShownRoster()
{
	local UIText RosterText;

	RosterText = FindBox() != none ? UIText(FindBox().GetChildByName('UR_RosterText', false)) : none;
	return (RosterText != none && RosterText.bIsVisible) ? RosterText.Text : "";
}

static function string GetShownStatus()
{
	local UIText StatusText;

	StatusText = FindBox() != none ? UIText(FindBox().GetChildByName('UR_StatusText', false)) : none;
	return StatusText != none ? StatusText.Text : "";
}

/// A visible button of the box: 'UR_HostButton', 'UR_JoinButton' or 'UR_LeaveButton' (none if hidden).
static function UIButton FindBoxButton(name ButtonName)
{
	local UIButton Button;

	Button = FindBox() != none ? UIButton(FindBox().GetChildByName(ButtonName, false)) : none;
	return (Button != none && Button.bIsVisible) ? Button : none;
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}

defaultproperties
{
	ScreenClass = none // any screen: only the main menu (UIShell and subclasses) is used, see OnInit
}
