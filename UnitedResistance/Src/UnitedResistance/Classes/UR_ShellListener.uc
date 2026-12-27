//---------------------------------------------------------------------------------------
//  FILE:    UR_ShellListener.uc
//  PURPOSE: The co-op session on the main menu (UIShell / UIFinalShell): a box at the top right.
//           - Out of a session: "United Resistance <version>", HOST and JOIN buttons (JOIN asks for the host's
//             address: direct IP, the last one is remembered), and why the last session ended, if it did.
//           - In a session: host or connected (or connecting, loading), the players, a LEAVE button.
//           - Hosting: a RIGHTS button, what the players may do on the Avenger (UR_UIIntentRights), and beside it a
//             TWEAKS button, the mod's optional tweaks switched on or off (UR_UITweaks).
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
const RECEIVING_STEP = 5; // percent: the campaign's reception shown by steps (each one a new box, logged)
const BOX_WIDTH = 400;
const REPORT_Y = 8;            // the report button, on the top line, right
const TITLE_Y = 32;            // the mod's name and version, under it (a gap of about a fifth of the title's size)
const TOP_Y = 72;              // the rest, under the title
const HOST_BUTTON_HEIGHT = 32; // (UIButton's)
const MODE_ROW_HEIGHT = 30;   // the frame around HOST's mode (LayoutModeButton)
const MODE_FRAME_INSET = 8;   // HOST's mode: this much narrower than HOST on each side
const SPINNER_SIZE = 26;
const LINE_HEIGHT = 30; // measured on screen: a line of size 20 takes about 29 units

var localized string m_strModName;       // "United Resistance %VERSION"
var localized string m_strHost;
var localized string m_strJoin;
var localized string m_strLeave;
var localized string m_strJoinTitle;
var localized string m_strHosting;       // "%PORT"
var localized string m_strConnecting;    // "%ADDRESS"
var localized string m_strReconnecting;  // the connection to the host's session was lost: joining it again
var localized string m_strConnected;     // "%ADDRESS", "%N": our player number
var localized string m_strReceiving;     // the host's campaign on its way ("%P": percent), then its Avenger opening
var localized string m_strOpeningAvenger;
var localized string m_strYourSoldiers;  // header of the soldiers the host planned for us (campaign squad screen)
var localized string m_strClientBlocked; // tooltip of the main menu's game buttons while a client is in a session
var localized string m_strLoading;
var localized string m_strPlayers;
var localized string m_strRefused;       // "%REASON"
var localized string m_strFailed;        // "%ADDRESS"
var localized string m_strWaitCode;     // joining a Steam account: its session's code not known yet (UR_SteamSession.IsServerUnknown)
var localized string m_strNoCode;       // ... and it never came
var localized string m_strHostFailed;    // "%ERROR"
var localized string m_strClosed;
var localized string m_strLeft;
var localized string m_strSteamId;      // "%ID": the host's Steam id, to give to the players
var localized string m_strCopyId;      // #108: copies the path of SteamServerId.bat (UR_SteamSession.GetScriptPath)
var localized string m_strInvite;      // #108: the Steam overlay to invite a friend (UR_SteamSession.Invite)
var localized string m_strScriptHelp;  // #108: what to do with that path, when the session's code did not come by itself
var localized string m_strCreating;    // #108: hosting through Steam, until the session's code is there
var localized string m_strCopied;
var localized string m_strModeIP;
var localized string m_strModeSteam;
var localized string m_strNameButton; // the small button that changes our name for the other players
var localized string m_strNameTitle;
var localized string m_strNoName;     // our name's line, when we have none (no Steam, none chosen)
var localized string m_strNameLine;   // "%NAME": our name for the other players, under MODE
var localized string m_strRights;     // hosting: the button of the players' rights (UR_UIIntentRights)
var localized string m_strTweaks;     // hosting: the button of the optional tweaks (UR_UITweaks)

var string LastSignature; // what the box shows (a plain string: no screen reference)
var string LastMessage;   // out of a session: why the last one ended ("" if none)
var array<name> BlockedButtons; // main menu buttons we disabled (plain names)

event OnInit(UIScreen Screen)
{
	local UIShell Shell;
	local UR_NetSpike Spike;
	local bool bOwnQuit;

	Shell = UIShell(Screen);
	if (Shell == none)
		return;
	Spike = GetSpike();
	// A client back from the host's Avenger or mission with no reason from the host (mission ended, connection lost,
	// following it: TransferKind) came by itself (the pause menu's quit): it leaves the session below, else the host
	// would take it back at once (playtest 7).
	bOwnQuit = (Spike.bIsStrategyClient || Spike.bIsSharedMissionClient) && !Spike.bHostingServer && !Spike.bRejoinPending
		&& !Spike.bMissionEnded && Spike.TransferKind == 0;
	// Back from a shared mission: forget it (client: stay in the session, or join the host again if the connection
	// was lost; host: the players go back to the main menu too).
	Spike.OnBackToMainMenu();
	if (Spike.LastSessionMessage == "closed")
	{
		LastMessage = m_strClosed; // the host ended the session while we were on its Avenger or in its mission
		Spike.LastSessionMessage = "";
	}
	if (bOwnQuit && Spike.IsJoiningOrConnected())
	{
		class'UR_Log'.static.Add("Shell: we quit to the main menu ourselves: we leave the session");
		Spike.LeaveSession();
		LastMessage = m_strLeft;
	}
	if (Spike.bHostingServer)
		Spike.OnHostLeftMission();
	CreateBox(Shell);
	Spike.GetSteamSession().ListenInvites(); // #108: a friend's Steam invite accepted, joined here
	// On the way with the host (its mission, or back to its Avenger): our main menu stays hidden.
	if (Spike.TransferKind != 0 && Shell.Movie.Pres.ScreenStack.GetFirstInstanceOf(class'UR_UITransfer') == none)
	{
		Shell.Movie.Pres.ScreenStack.Push(Shell.Spawn(class'UR_UITransfer', Shell.Movie.Pres));
		++Spike.NumTransferScreens;
		class'UR_Log'.static.Add("Transfer: on the way with the host (" $ (Spike.TransferKind == 1 ? "its mission" : "back") $ "), our main menu hidden");
	}
	LastSignature = "";
	Shell.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the screen
	Poll();
}

/// The transfer screen (UR_UITransfer) goes when the join fails, or once we are with a host that is on its main menu
/// (a skirmish ended): then the main menu is the place.
function UpdateTransferScreen(UR_NetSpike Spike, string JoinState)
{
	local UIScreen Transfer;

	Transfer = FindShell() != none ? FindShell().Movie.Pres.ScreenStack.GetFirstInstanceOf(class'UR_UITransfer') : none;
	if (Transfer == none)
		return;
	if (JoinState == "refused" || JoinState == "failed" || JoinState == "closed" || JoinState == ""
		|| (JoinState == "connected" && Spike.HostPlace == 0)
		|| ++Spike.TransferPolls > 480) // (4 minutes at most: never stuck behind it)
	{
		class'UR_Log'.static.Add("Transfer: the main menu shown again (join " $ JoinState $ ", host place " $ Spike.HostPlace $ ")");
		Spike.TransferKind = 0;
		Spike.TransferPolls = 0;
		Transfer.CloseScreen();
	}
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
	Text.SetPosition(16, TITLE_Y);
	Text.SetWidth(BOX_WIDTH - 32);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(
		Repl(m_strModName, "%VERSION", class'X2DownloadableContentInfo_UnitedResistance'.const.MOD_VERSION), eUIState_Header, 26));

	Text = Shell.Spawn(class'UIText', CoopBox).InitText('UR_StatusText');
	Text.SetPosition(16, TOP_Y - 2);
	Text.SetSize(BOX_WIDTH - 32, 120);

	Text = Shell.Spawn(class'UIText', CoopBox).InitText('UR_RosterText');
	Text.SetPosition(28, 100);
	Text.SetSize(BOX_WIDTH - 44, 12 * LINE_HEIGHT);

	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_HostButton', m_strHost, OnHostClicked);
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_JoinButton', m_strJoin, OnJoinClicked);
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_LeaveButton', m_strLeave, OnLeaveClicked);
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_CopyIdButton', m_strCopyId, OnCopyIdClicked);
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_InviteButton', m_strInvite, OnInviteClicked);
	Text = Shell.Spawn(class'UIText', CoopBox).InitText('UR_ScriptText');
	Text.SetWidth(BOX_WIDTH - 32);
	Shell.Spawn(class'UR_UISpinner', CoopBox).InitSpinner('UR_Spinner', SPINNER_SIZE);
	Text = Shell.Spawn(class'UIText', CoopBox).InitText('UR_CreatingText');
	Text.SetWidth(BOX_WIDTH - 44 - SPINNER_SIZE);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(m_strCreating, eUIState_Normal, 20));
	Shell.Spawn(class'UR_UICodeBox', CoopBox).InitCodeBox('UR_CodeBox', BOX_WIDTH - 32);
	// HOST's mode, tied to it (playtest of 2026-12-14: read as a setting of JOIN too): a line from HOST down to a frame
	// around a small dark button, under it (LayoutModeButton)
	Shell.Spawn(class'UIBGBox', CoopBox).InitBG('UR_ModeLink').SetOutline(false, class'UIUtilities_Colors'.const.NORMAL_HTML_COLOR);
	Shell.Spawn(class'UIPanel', CoopBox).InitPanel('UR_ModeFill', class'UIUtilities_Controls'.const.MC_X2BackgroundSimple).SetColor(class'UIUtilities_Colors'.const.BLACK_HTML_COLOR);
	Shell.Spawn(class'UIBGBox', CoopBox).InitBG('UR_ModeFrame').SetOutline(true, class'UIUtilities_Colors'.const.NORMAL_HTML_COLOR);
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_ModeButton', m_strModeIP, OnModeClicked).SetFontSize(14);
	// our name for the other players: a line, and a small button (like the report's) to change it
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_NameButton', m_strNameButton, OnNameClicked).SetFontSize(14);
	Text = Shell.Spawn(class'UIText', CoopBox).InitText('UR_NameText');
	Text.SetWidth(BOX_WIDTH - 32);
	// Hosting: what the players may do on the Avenger (3.0, UR_Intents)
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_RightsButton', m_strRights, OnRightsClicked);
	// and the optional tweaks, on the same line against the right edge (AlignReportButton)
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_TweaksButton', m_strTweaks, OnTweaksClicked);
	// Bug reports: not one of the session's buttons, so smaller, in the warning colour, on the right (AlignReportButton).
	Shell.Spawn(class'UIButton', CoopBox).InitButton('UR_ReportButton', class'UR_BugReport'.default.m_strButton, OnReportClicked)
		.SetFontSize(11).SetWarning(true);
}

/// The report and TWEAKS buttons against the box's right edge, once Flash has given their width (UIButton.OnCommand
/// "RealizeSize").
function AlignReportButton()
{
	local UIPanel Button;

	Button = FindBox() != none ? FindBox().GetChildByName('UR_ReportButton', false) : none;
	if (Button != none && Button.Width > 0)
		Button.SetX(BOX_WIDTH - 16 - Button.Width);
	Button = FindBox() != none ? FindBox().GetChildByName('UR_TweaksButton', false) : none;
	if (Button != none && Button.Width > 0)
		Button.SetX(BOX_WIDTH - 16 - Button.Width);
	LayoutModeButton();
}

/// HOST's mode under it: the line from HOST's left part down to the frame around the mode button, once Flash has given
/// both widths (else a guess).
function LayoutModeButton()
{
	local UIPanel CoopBox, HostButton, ModeButton;
	local float HostWidth, BlockX, BlockWidth, BlockHeight;

	CoopBox = FindBox();
	if (CoopBox == none)
		return;
	HostButton = CoopBox.GetChildByName('UR_HostButton', false);
	ModeButton = CoopBox.GetChildByName('UR_ModeButton', false);
	if (HostButton == none || ModeButton == none || !ModeButton.bIsVisible || !HostButton.bIsVisible)
	{
		CoopBox.GetChildByName('UR_ModeLink', false).Hide();
		CoopBox.GetChildByName('UR_ModeFill', false).Hide();
		CoopBox.GetChildByName('UR_ModeFrame', false).Hide();
		return;
	}
	// the whole block (the button, its fill and its frame): MODE_FRAME_INSET px in from HOST's edges (playtest of
	// 2026-12-14); the button made that wide (the game's way, UIMission's ConfirmButton), its frame on its edges; the
	// line: from under HOST (its left part) down to the block's top
	HostWidth = HostButton.Width > 0 ? HostButton.Width : 140.0;
	BlockWidth = HostWidth - 2 * MODE_FRAME_INSET;
	BlockX = HostButton.X + MODE_FRAME_INSET;
	BlockHeight = ModeButton.Height > 0 ? ModeButton.Height : float(MODE_ROW_HEIGHT);
	if (ModeButton.X != BlockX)
		ModeButton.SetX(BlockX);
	if (ModeButton.Width != BlockWidth)
		UIButton(ModeButton).SetWidth(BlockWidth);
	CoopBox.GetChildByName('UR_ModeFrame', false).SetPosition(BlockX, ModeButton.Y).SetSize(BlockWidth, BlockHeight).Show();
	CoopBox.GetChildByName('UR_ModeFill', false).SetPosition(BlockX + 1, ModeButton.Y + 1).SetSize(BlockWidth - 2, BlockHeight - 2).Show();
	CoopBox.GetChildByName('UR_ModeLink', false).SetPosition(BlockX + 12, HostButton.Y + HOST_BUTTON_HEIGHT)
		.SetSize(2, ModeButton.Y - HostButton.Y - HOST_BUTTON_HEIGHT).Show();
}

function OnReportClicked(UIButton Button)
{
	class'UR_BugReport'.static.Open();
}

//---------------------------------------------------------------------------------------
// State
//---------------------------------------------------------------------------------------

/// Timer: the join (UR_NetSpike.PollJoin does the retries and the timeout), then the box.
function Poll()
{
	local UR_NetSpike Spike;
	local string JoinState, Status, Roster, RosterKey, SteamHost, Signature;
	local EUIState StatusState;
	local bool bInSession;
	local int NumLines;

	Spike = GetSpike();
	// Bug reports: the last co-op game stopped in the middle (first main menu: a report offered); here, none is going on.
	if (FindBox() != none)
	{
		class'UR_BugReport'.static.CheckLastGame();
		class'UR_BugReport'.static.ClearSharedGame();
	}
	// In a session on the main menu, a closed connection (the host left, or a player) must not make the game send
	// us back to the title screen with "your profile has changed": the box says what happened. The game's own flag
	// for that (it only silences the connection errors, XComGameViewportClient.SetProgressMessage).
	if ((Spike.bHostingServer || Spike.IsJoiningOrConnected()) && class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController() != none)
		class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().bIgnoreNetworkMessages = true;
	JoinState = Spike.PollJoin(POLL_INTERVAL);
	UpdateTransferScreen(Spike, JoinState);
	if (Spike.bHostingServer)
	{
		class'UR_Players'.static.UpdatePresence(); // players who left the session (roll call)
		class'UR_IntroSync'.static.HostPoll(FindShell(), Spike); // a new campaign's movies, on the players' screens too
	}

	switch (JoinState)
	{
	case "refused":
		LastMessage = Repl(m_strRefused, "%REASON", Spike.JoinRefusal);
		Spike.JoinRefusal = ""; // shown once, the box goes back to Host / Join
		JoinState = "";
		break;
	case "failed":
		LastMessage = Spike.GetSteamSession().IsServerUnknown(Spike.JoinAddress) ? m_strNoCode : Repl(m_strFailed, "%ADDRESS", Spike.JoinAddress);
		break;
	case "closed":
		LastMessage = m_strClosed;
		Spike.LastSessionMessage = "";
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
		SteamHost = SteamHostState();
		if (SteamHost != "creating") // (the spinner's line says it)
			Status = Repl(m_strHosting, "%PORT", string(class'UR_NetSpike'.const.DEFAULT_PORT));
	}
	else if (JoinState == "loading")
	{
		bInSession = true;
		Status = m_strLoading;
	}
	else if (JoinState == "connected")
	{
		bInSession = true;
		Status = Repl(Repl(m_strConnected, "%ADDRESS", Spike.JoinAddress), "%N", string(Spike.LocalSlot + 1));
		Status $= ReceivingLine();
	}
	else if (JoinState == "reconnecting")
	{
		bInSession = true;
		StatusState = eUIState_Warning;
		Status = m_strReconnecting;
	}
	else if (JoinState == "connecting")
	{
		bInSession = true;
		StatusState = eUIState_Warning;
		Status = Spike.GetSteamSession().IsServerUnknown(Spike.JoinAddress) ? m_strWaitCode : Repl(m_strConnecting, "%ADDRESS", Spike.JoinAddress);
	}
	else
	{
		StatusState = eUIState_Normal;
		Status = LastMessage;
	}
	if (bInSession)
		LastMessage = "";
	// Short lines only (a long one wraps over the next ones): the players, then our planned soldiers, one per line.
	if (bInSession && JoinState != "connecting" && JoinState != "reconnecting")
	{
		Roster = m_strPlayers $ "<br/>" $ class'UR_Players'.static.RosterLines(Spike.LocalSlot);
		RosterKey = class'UR_Players'.static.RosterLines(Spike.LocalSlot, true); // (the latencies change all the time)
		if (!Spike.bHostingServer && Spike.MyPlannedSoldiers != "")
		{
			Roster $= "<br/>" $ m_strYourSoldiers $ "<br/>" $ Repl(Spike.MyPlannedSoldiers, ", ", "<br/>");
			RosterKey $= "|" $ Spike.MyPlannedSoldiers;
		}
	}
	UpdateMenuButtons(!Spike.bHostingServer && bInSession);
	AlignReportButton(); // its width comes from Flash after the box is drawn

	Signature = bInSession $ "|" $ StatusState $ "|" $ Status $ "|" $ SteamHost $ "|" $ RosterKey $ "|" $ class'UR_Settings'.default.bUseSteamSockets $ "|" $ class'UR_Settings'.default.DisplayName;
	if (Signature == LastSignature)
	{
		UpdateRoster(Roster); // the latencies only
		return;
	}
	LastSignature = Signature;
	NumLines = CountLines(Roster);
	ShowBox(bInSession, Status, StatusState, SteamHost, Roster, NumLines);
	class'UR_Log'.static.Add("Shell: co-op box: " $ (bInSession ? "in a session" : "no session") $ ", " $ Status $ (SteamHost != "" ? " (Steam: " $ SteamHost $ ")" : "") $ (Roster != "" ? ", players: " $ Roster : ""));
}

/// Client: the host's campaign on its way after JOIN (some 20 s for a long campaign): "<br/>Receiving the campaign: 45%"
/// by RECEIVING_STEP, then the Avenger opening; "" otherwise.
function string ReceivingLine()
{
	local UR_HistoryReceiver Receiver;
	local int Percent;

	if (GetSpike().bIsStrategyClient && `XCOMHISTORY.GetNumGameStates() > 1)
		return "<br/>" $ m_strOpeningAvenger;
	Receiver = class'UR_HistoryReceiver'.static.Find();
	if (Receiver == none || !Receiver.bTracking || Receiver.XferKind != 0 || Receiver.XferTotal <= 0)
		return "";
	Percent = Min(99, Receiver.Count * 100 / Receiver.XferTotal / RECEIVING_STEP * RECEIVING_STEP);
	GetSpike().bShowedReceiving = true;
	return "<br/>" $ Repl(m_strReceiving, "%P", string(Percent));
}

/// The players' text set again if it changed (UR_Latency's values: same lines, no new layout nor log line).
function UpdateRoster(string Roster)
{
	local UIText Text;

	if (Roster == "" || FindBox() == none)
		return;
	Text = UIText(FindBox().GetChildByName('UR_RosterText', false));
	Roster = class'UIUtilities_Text'.static.GetColoredText(Roster, eUIState_Normal, 20);
	if (Text != none && Text.Text != Roster)
		Text.SetText(Roster);
}

function ShowBox(bool bInSession, string Status, EUIState StatusState, string SteamHost, string Roster, int NumLines)
{
	local UIPanel CoopBox;
	local UIText Text;
	local UIButton HostButton, JoinButton, LeaveButton, ModeButton, NameButton;
	local int Y;

	CoopBox = FindBox();
	if (CoopBox == none)
		return;
	Y = TOP_Y;
	Text = UIText(CoopBox.GetChildByName('UR_StatusText', false));
	Text.SetText(Status == "" ? "" : class'UIUtilities_Text'.static.GetColoredText(Status, StatusState, 20));
	// In a session the status lines are short; out of one, a message (refusal...) may take up to three lines.
	if (Status != "")
		Y += (bInSession ? CountLines(Status) : Max(3, CountLines(Status))) * LINE_HEIGHT + 8;

	Y = ShowSteamHost(CoopBox, SteamHost, Y);

	Text = UIText(CoopBox.GetChildByName('UR_RosterText', false));
	if (Roster == "")
	{
		Text.SetText("");
		Text.Hide();
	}
	else
	{
		Text.SetPosition(16, Y);
		Text.SetText(class'UIUtilities_Text'.static.GetColoredText(Roster, eUIState_Normal, 20));
		Text.Show();
		Y += NumLines * LINE_HEIGHT + 8;
	}

	HostButton = UIButton(CoopBox.GetChildByName('UR_HostButton', false));
	JoinButton = UIButton(CoopBox.GetChildByName('UR_JoinButton', false));
	LeaveButton = UIButton(CoopBox.GetChildByName('UR_LeaveButton', false));
	ModeButton = UIButton(CoopBox.GetChildByName('UR_ModeButton', false));
	NameButton = UIButton(CoopBox.GetChildByName('UR_NameButton', false));
	if (bInSession)
	{
		ModeButton.Hide();
		NameButton.Hide();
		CoopBox.GetChildByName('UR_NameText', false).Hide();
		HostButton.Hide();
		JoinButton.Hide();
		// LEAVE last, under the host's rights
		Y = ShowRights(CoopBox, GetSpike().bHostingServer, Y);
		LeaveButton.SetPosition(16, Y);
		LeaveButton.Show();
		Y += 48;
	}
	else
	{
		LeaveButton.Hide();
		HostButton.SetPosition(16, Y);
		HostButton.Show();
		JoinButton.SetPosition(BOX_WIDTH / 2, Y);
		JoinButton.Show();
		// How HOST listens: direct IP or Steam (only with Steam running). The players join either way.
		Y += 40;
		if (class'UR_NetSpike'.static.GetLocalSteamId() != "")
		{
			ModeButton.SetText(class'UR_Settings'.default.bUseSteamSockets ? m_strModeSteam : m_strModeIP);
			ModeButton.SetY(Y - 4); // (its X: LayoutModeButton)
			ModeButton.Show();
		}
		else
		{
			ModeButton.Hide();
		}
		// our name for the other players (chosen here; else Steam's), under MODE; its button on the report's line
		if (ModeButton.bIsVisible)
			Y += 44;
		Text = UIText(CoopBox.GetChildByName('UR_NameText', false));
		Text.SetPosition(16, Y);
		Text.SetText(class'UIUtilities_Text'.static.GetColoredText(Repl(m_strNameLine, "%NAME", class'UR_NetSpike'.static.GetLocalPlayerName() != ""
			? class'UR_NetSpike'.static.GetLocalPlayerName() : m_strNoName), eUIState_Normal, 16)); // (the report button's size)
		Text.Show();
	}
	if (!bInSession)
		Y = ShowRights(CoopBox, false, Y + 48);
	// bug reports, always there, apart from the others: top right, above the mod's name and version
	CoopBox.GetChildByName('UR_ReportButton', false).SetY(REPORT_Y);
	if (!bInSession)
	{
		Y -= 20; // right under our name's line
		NameButton.SetPosition(16, Y);
		NameButton.Show();
		Y += 40;
	}
	else
	{
		Y += 8;
	}
	AlignReportButton();
	UIBGBox(CoopBox.GetChildByName('UR_CoopBG', false)).SetSize(BOX_WIDTH, Y);
}

/// #108, hosting through Steam, above the players at Y (SteamHost: SteamHostState): the spinner while the session's code
/// is awaited, then INVITE and the code to copy, or how to get it with the script. Returns the Y after it.
function int ShowSteamHost(UIPanel CoopBox, string SteamHost, int Y)
{
	local UIPanel Spinner, CreatingText, InviteButton, CodeBox, ScriptText, CopyButton;

	Spinner = CoopBox.GetChildByName('UR_Spinner', false);
	CreatingText = CoopBox.GetChildByName('UR_CreatingText', false);
	InviteButton = CoopBox.GetChildByName('UR_InviteButton', false);
	CodeBox = CoopBox.GetChildByName('UR_CodeBox', false);
	ScriptText = CoopBox.GetChildByName('UR_ScriptText', false);
	CopyButton = CoopBox.GetChildByName('UR_CopyIdButton', false);
	Spinner.Hide();
	CreatingText.Hide();
	InviteButton.Hide();
	CodeBox.Hide();
	ScriptText.Hide();
	CopyButton.Hide();
	switch (SteamHost)
	{
	case "":
		return Y;
	case "creating":
		Spinner.SetPosition(16, Y + 2);
		Spinner.Show();
		CreatingText.SetPosition(28 + SPINNER_SIZE, Y);
		CreatingText.Show();
		return Y + 44;
	case "script":
		ScriptText.SetPosition(16, Y);
		UIText(ScriptText).SetText(class'UIUtilities_Text'.static.GetColoredText(m_strScriptHelp, eUIState_Warning, 16));
		ScriptText.Show();
		Y += 3 * LINE_HEIGHT;
		UIButton(CopyButton).SetText(m_strCopyId);
		CopyButton.SetPosition(16, Y);
		CopyButton.Show();
		return Y + 44;
	default:
		InviteButton.SetPosition(16, Y);
		InviteButton.Show();
		Y += 42;
		CodeBox.SetPosition(16, Y);
		UR_UICodeBox(CodeBox).SetCode(SteamHost);
		CodeBox.Show();
		return Y + class'UR_UICodeBox'.const.BOX_HEIGHT + 10;
	}
}

/// Hosting: the RIGHTS and TWEAKS buttons under LEAVE, at Y; returns the Y after them (Y itself when hidden).
function int ShowRights(UIPanel CoopBox, bool bShow, int Y)
{
	local UIPanel Button, TweaksButton;

	Button = CoopBox.GetChildByName('UR_RightsButton', false);
	TweaksButton = CoopBox.GetChildByName('UR_TweaksButton', false);
	if (!bShow)
	{
		Button.Hide();
		TweaksButton.Hide();
		return Y;
	}
	Button.SetPosition(16, Y);
	Button.Show();
	TweaksButton.SetPosition(TweaksButton.Width > 0 ? BOX_WIDTH - 16 - TweaksButton.Width : float(BOX_WIDTH / 2 + 60), Y);
	TweaksButton.Show();
	return Y + 44;
}

/// Hosting: what the players may do on the Avenger, a window over the main menu.
function OnRightsClicked(UIButton Button)
{
	Button.Movie.Pres.ScreenStack.Push(Button.Movie.Pres.Spawn(class'UR_UIIntentRights', Button.Movie.Pres), Button.Movie.Pres.Get2DMovie());
}

/// Hosting: the optional tweaks, a window over the main menu.
function OnTweaksClicked(UIButton Button)
{
	Button.Movie.Pres.ScreenStack.Push(Button.Movie.Pres.Spawn(class'UR_UITweaks', Button.Movie.Pres), Button.Movie.Pres.Get2DMovie());
}

static function int CountLines(string Text)
{
	return Text == "" ? 0 : (Len(Text) - Len(Repl(Text, "<br/>", ""))) / 5 + 1;
}

/// A client in a session must not start a game of its own (it made its game crash): the main menu's buttons that
/// start or load a game are disabled meanwhile (UIX2MenuButton.SetDisabled; a disabled button ignores clicks), then
/// enabled again. The menu can rebuild its buttons: checked at every poll.
function UpdateMenuButtons(bool bBlock)
{
	local UIShell Shell;
	local int Idx;

	Shell = FindShell();
	if (Shell == none)
		return;
	for (Idx = 0; Idx < Shell.MainMenu.Length; ++Idx)
	{
		if (Shell.MainMenu[Idx].MCName == 'Exit')
			Shell.MainMenu[Idx].OnClickedDelegate = OnExitClicked; // (the host tells its players first)
		if (!IsGameButton(Shell.MainMenu[Idx].MCName))
			continue;
		if (bBlock && !Shell.MainMenu[Idx].IsDisabled)
		{
			Shell.MainMenu[Idx].SetDisabled(true, m_strClientBlocked);
			if (BlockedButtons.Find(Shell.MainMenu[Idx].MCName) == INDEX_NONE)
				BlockedButtons.AddItem(Shell.MainMenu[Idx].MCName);
		}
		else if (!bBlock && Shell.MainMenu[Idx].IsDisabled && BlockedButtons.Find(Shell.MainMenu[Idx].MCName) != INDEX_NONE)
		{
			Shell.MainMenu[Idx].SetDisabled(false); // only ours: a button the game disabled (no DLC...) stays so
		}
	}
	if (!bBlock)
		BlockedButtons.Length = 0;
}

/// "Exit to desktop": a host tells its players the session ends first (UR_NetSpike.TellSessionEnds).
function OnExitClicked(UIButton Button)
{
	if (GetSpike().bHostingServer)
		class'UR_NetSpike'.static.QuitGameTellingPlayers(FindShell());
	else if (FindShell() != none)
		FindShell().OnMenuButtonClicked(Button);
}

/// Main menu buttons that start or load a game (UIFinalShell, and UIShell's developer menu).
static function bool IsGameButton(name ButtonName)
{
	switch (ButtonName)
	{
	case 'SP': case 'Load': case 'MP': case 'Challenge': case 'TLE':
	case 'Tactical': case 'Strategy': case 'Special': case 'Tutorial':
		return true;
	}
	return false;
}

/// (automated test) True if the main menu's game buttons are disabled.
static function bool AreGameButtonsBlocked()
{
	local UIShell Shell;
	local int Idx;

	Shell = FindShell();
	for (Idx = 0; Shell != none && Idx < Shell.MainMenu.Length; ++Idx)
	{
		if (Shell.MainMenu[Idx].MCName == 'SP')
			return Shell.MainMenu[Idx].IsDisabled;
	}
	return false;
}

//---------------------------------------------------------------------------------------
// Buttons
//---------------------------------------------------------------------------------------

function OnHostClicked(UIButton Button)
{
	LastMessage = "";
	if (GetSpike().Host(0))
		class'UR_Log'.static.Add("Shell: hosting a co-op session");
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

function OnNameClicked(UIButton Button)
{
	local TInputDialogData DialogData;

	DialogData.strTitle = m_strNameTitle;
	DialogData.iMaxChars = class'UR_Players'.const.MAX_NAME_LENGTH;
	DialogData.strInputBoxText = class'UR_NetSpike'.static.GetLocalPlayerName();
	DialogData.fnCallbackAccepted = OnNameEntered;
	Button.Movie.Pres.UIInputDialog(DialogData);
}

/// Our name (empty: back to Steam's). Sent with the next hello, or set on the host's slot when it hosts.
function OnNameEntered(string Text)
{
	class'UR_Settings'.static.SetDisplayName(class'UR_Players'.static.CleanName(Text));
	class'UR_Log'.static.Add("Shell: name for the other players: '" $ class'UR_NetSpike'.static.GetLocalPlayerName() $ "'");
	LastSignature = "";
	Poll();
}

function OnAddressEntered(string Text)
{
	LastMessage = "";
	GetSpike().StartJoin(Text);
	Poll();
}

/// Hosting through Steam (#108, UR_SteamSession): "creating" until the session's code is there, "script" if the player
/// has to run the script to get it, else the code itself. "" when not hosting through Steam.
static function string SteamHostState()
{
	local UR_SteamSession Session;

	if (!GetSpike().bHostingServer || !class'UR_Settings'.default.bUseSteamSockets || class'UR_NetSpike'.static.GetLocalSteamId() == "")
		return "";
	Session = GetSpike().GetSteamSession();
	if (Session.IsHostReady())
		return Session.HostServer;
	return Session.NeedsScript() ? "script" : "creating";
}

/// Out of a session: HOST listens through the direct IP or through Steam (UR_Settings.bUseSteamSockets).
function OnModeClicked(UIButton Button)
{
	class'UR_Settings'.static.SetUseSteamSockets(!class'UR_Settings'.default.bUseSteamSockets);
	class'UR_Log'.static.Add("Shell: host mode " $ (class'UR_Settings'.default.bUseSteamSockets ? "Steam" : "direct IP"));
	Poll();
}

function OnInviteClicked(UIButton Button)
{
	GetSpike().GetSteamSession().Invite();
}

function OnCopyIdClicked(UIButton Button)
{
	Button.Movie.Pres.GetALocalPlayerController().CopyToClipboard(class'UR_SteamSession'.static.GetScriptPath());
	Button.SetText(m_strCopied);
	class'UR_Log'.static.Add("Shell: script path copied to the clipboard: " $ class'UR_SteamSession'.static.GetScriptPath());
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

/// The session code's zone (none if hidden).
static function UR_UICodeBox FindCodeBox()
{
	local UR_UICodeBox CodeBox;

	CodeBox = FindBox() != none ? UR_UICodeBox(FindBox().GetChildByName('UR_CodeBox', false)) : none;
	return (CodeBox != none && CodeBox.bIsVisible) ? CodeBox : none;
}

static function bool IsSpinnerShown()
{
	return FindBox() != none && FindBox().GetChildByName('UR_Spinner', false).bIsVisible;
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}

defaultproperties
{
	ScreenClass = none // any screen: only the main menu (UIShell and subclasses) is used, see OnInit
}
