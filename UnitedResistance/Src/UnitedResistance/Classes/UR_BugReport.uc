//---------------------------------------------------------------------------------------
//  FILE:    UR_BugReport.uc
//  PURPOSE: In-game bug reports (issue #63), in one step: the game's own report form (UIInputDialogue,
//           eDialogType_Report: a title, a text, a check box), its box renamed "I am still in the game where the problem
//           happened" (then the game's history goes too: a developer reopens it the way a client joins, UR_ReportHistory).
//           SEND, and the report goes to the report server (UR_ReportSender, UR_ReportLink): a Cloudflare Worker, where
//           the maintainer fetches it (tools/reports). The first time, the player is told what is sent and agrees.
//
//           Opened from the main menu's co-op box and from the Co-op screen (pause menu), and at launch when the last
//           co-op game stopped in the middle (crash, or the game closed: the engine does not tell a mod when it quits;
//           UR_Settings.SharedGameRunning is set during a co-op mission or Avenger and cleared on a normal way out).
//
//           Report ("URR1", what tools/reports/ur_reports.py reads): "URR1", then four sections, each a 4-byte
//           little-endian length and its bytes: the summary (JSON, UTF-8: description and the session's state), the
//           mod's last log lines (UR_Log), the game's history ("URH1", or empty), a picture of the game ("URI1", or
//           empty: UR_ScreenCapture, taken when REPORT A BUG is clicked, sent with the history only), and since 3.7 a
//           fifth: the other players' logs ("URC1", a player's report has the host's as slot 0, or empty: UR_ClientLogs).
//---------------------------------------------------------------------------------------

class UR_BugReport extends Object config(Game);

var config string ReportHost;   // the report server (Config/XComGame.ini)
var config int ReportPort;
var config string ReportPath;

var localized string m_strTitle;          // the form window's title (the hint: what happened?)
var localized string m_strInGameBox;      // the check box
var localized string m_strConsentTitle;
var localized string m_strConsentText;
var localized string m_strConsentAccept;
var localized string m_strCrashTitle;
var localized string m_strCrashText;
var localized string m_strSentTitle;
var localized string m_strSentText;       // "%ID"
var localized string m_strFailedText;     // "%REASON"
var localized string m_strButton;         // the menus' button

var bool bAfterCrash;                     // this report: about the last game, stopped in the middle
var UR_ScreenCapture Picture;             // the game as the player saw it when REPORT A BUG was clicked (in a game)
var string Title, Text;

//---------------------------------------------------------------------------------------
// The form
//---------------------------------------------------------------------------------------

/// The "REPORT A BUG" button: the form (after the consent, the first time).
static function Open(optional bool bCrash)
{
	local UR_BugReport Flow;
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike.ReportFlow != none)
		Spike.ReportFlow.DropPicture(); // (a report left without sending)
	Flow = new class'UR_BugReport';
	Flow.bAfterCrash = bCrash;
	// the picture first, before any window of the report (the capture sees the 3D scene only, anyway)
	if (!bCrash && IsInGame())
	{
		Flow.Picture = GetPres().Spawn(class'UR_ScreenCapture');
		Flow.Picture.Start();
	}
	Spike.ReportFlow = Flow; // (kept while its dialogs are open: they only hold delegates to it)
	if (class'UR_Settings'.default.bReportConsent)
		Flow.ShowForm();
	else
		Flow.ShowConsent();
}

function ShowConsent()
{
	local TDialogueBoxData DialogData;

	DialogData.eType = eDialog_Normal;
	DialogData.strTitle = m_strConsentTitle;
	DialogData.strText = m_strConsentText;
	DialogData.strAccept = m_strConsentAccept;
	DialogData.strCancel = class'UIUtilities_Text'.default.m_strGenericCancel;
	DialogData.fnCallback = OnConsent;
	GetPres().UIRaiseDialog(DialogData);
}

function OnConsent(Name Action)
{
	if (Action != 'eUIAction_Accept')
	{
		DropPicture();
		return;
	}
	class'UR_Settings'.static.SetReportConsent(true);
	ShowForm();
}

function ShowForm()
{
	local TInputDialogData DialogData;
	local UIInputDialogue Form;
	local bool bInGame;

	// (the hint in the window's title: a hint in the text field stayed around what the player typed, playtest 6)
	DialogData.strTitle = bAfterCrash ? m_strCrashTitle : m_strTitle;
	DialogData.strInputBoxText = "";
	DialogData.iMaxChars = 1000;
	DialogData.DialogType = eDialogType_Report;
	DialogData.fnCallbackAccepted_report = OnFormSent;
	GetPres().UIInputDialog(DialogData);
	// the check box: the game's "send a crash dump" becomes "I am still in the game..." (checked in a game; no game
	// on the main menu, nor after a crash)
	Form = UIInputDialogue(GetPres().ScreenStack.GetFirstInstanceOf(class'UIInputDialogue'));
	bInGame = !bAfterCrash && IsInGame();
	if (Form != none && Form.m_CrashDumpCheck != none)
	{
		Form.m_CrashDumpCheck.UpdateDataCheckbox(m_strInGameBox, "", bInGame);
		if (!bInGame)
			Form.m_CrashDumpCheck.Hide();
	}
}

function OnFormSent(string NewTitle, string NewText, bool bInGame)
{
	Title = (NewTitle == m_strTitle || NewTitle == m_strCrashTitle) ? "" : NewTitle;
	Text = NewText;
	class'UR_Log'.static.Add("BugReport: sending (title '" $ Title $ "', " $ Len(Text) $ " characters, with the game: " $ (bInGame && IsInGame()) $ ")");
	Send(Title, Text, bInGame && !bAfterCrash && IsInGame(), bAfterCrash, ReportHost, ReportPort);
}

/// Sends a report (the form, or the automated test with its own server).
function Send(string InTitle, string InText, bool bWithHistory, bool bCrash, string Host, int Port)
{
	local UR_ReportSender Sender;

	if (!bWithHistory)
		DropPicture(); // (the picture goes with the game's history only: the box)
	Sender = GetPres().Spawn(class'UR_ReportSender');
	Sender.Start(self, InTitle, InText, bWithHistory, bCrash, Host, Port, ReportPath);
}

/// The picture is not sent (the report is not, or without the game).
function DropPicture()
{
	if (Picture != none)
		Picture.Destroy();
	Picture = none;
}

/// UR_ReportSender: the server's answer ("OK <id>"), or why it failed.
function OnSendResult(bool bSent, string Result)
{
	local TDialogueBoxData DialogData;

	class'UR_Log'.static.Add("BugReport: " $ (bSent ? "sent, " : "not sent, ") $ Result);
	DialogData.eType = bSent ? eDialog_Normal : eDialog_Warning;
	DialogData.strTitle = m_strSentTitle;
	DialogData.strText = bSent ? Repl(m_strSentText, "%ID", Repl(Result, "OK ", "")) : Repl(m_strFailedText, "%REASON", Result);
	DialogData.strAccept = class'UIUtilities_Text'.default.m_strGenericOK;
	if (GetPres() != none)
		GetPres().UIRaiseDialog(DialogData);
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().LastReportResult = (bSent ? "sent " : "failed ") $ Result;
}

static function XComPresentationLayerBase GetPres()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return PC != none ? PC.Pres : none;
}

/// A mission or the Avenger (not the main menu).
static function bool IsInGame()
{
	return XComShell(class'WorldInfo'.static.GetWorldInfo().Game) == none && `XCOMHISTORY.GetNumGameStates() > 0;
}

//---------------------------------------------------------------------------------------
// After a crash
//---------------------------------------------------------------------------------------

/// A co-op game is going on (mission or Avenger), every half second (UR_TurnStatusListener, UR_StrategyClientListener).
static function MarkSharedGame(string Where)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike.QuitClickTime > 0 && class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - Spike.QuitClickTime < 30)
		return; // (the player is quitting the game from the pause menu: not marked again behind its confirmation)
	class'UR_Settings'.static.SetSharedGameRunning(Where);
}

/// The pause menu's quit (UR_PauseMenuListener).
static function QuitClicked()
{
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().QuitClickTime = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	ClearSharedGame();
}

/// A normal way out of it (main menu, the pause menu's quit).
static function ClearSharedGame()
{
	class'UR_Settings'.static.SetSharedGameRunning("");
}

/// The first main menu of the game (UR_ShellListener): the last co-op game stopped in the middle, offer a report.
static function CheckLastGame()
{
	local UR_NetSpike Spike;
	local TDialogueBoxData DialogData;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike.bLastGameChecked)
		return;
	Spike.bLastGameChecked = true;
	Spike.LastGameStopped = class'UR_Settings'.default.SharedGameRunning;
	if (Spike.LastGameStopped == "")
		return;
	ClearSharedGame();
	// (the automated tests end in the middle of co-op games: no question there, but in the bug reports' own test)
	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest() != none
		&& class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest().Role != ""
		&& class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest().Role != "reportspike")
		return;
	class'UR_Log'.static.Add("BugReport: the last co-op game stopped in the middle (" $ Spike.LastGameStopped $ "), report offered");
	Spike.ReportFlow = new class'UR_BugReport';
	Spike.ReportFlow.bAfterCrash = true;
	DialogData.eType = eDialog_Normal;
	DialogData.strTitle = default.m_strCrashTitle;
	DialogData.strText = default.m_strCrashText;
	DialogData.strAccept = default.m_strButton;
	DialogData.strCancel = class'UIUtilities_Text'.default.m_strGenericNO;
	DialogData.fnCallback = Spike.ReportFlow.OnCrashAnswer;
	GetPres().UIRaiseDialog(DialogData);
}

function OnCrashAnswer(Name Action)
{
	if (Action != 'eUIAction_Accept')
		return;
	Open(true);
}

//---------------------------------------------------------------------------------------
// What a report holds
//---------------------------------------------------------------------------------------

/// The session's state, as JSON.
static function string Summary(string InTitle, string InText, bool bWithHistory, bool bCrash, optional UR_ScreenCapture InPicture, optional string ClientLogsText = "none")
{
	local UR_NetSpike Spike;
	local UIScreen Screen;
	local string Players, Json;
	local int Slot;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
		Players $= (Slot == 0 ? "" : ", ") $ class'UR_Players'.static.SlotName(Slot) $ ": " $ Spike.PlayerStates[Slot];
	Screen = GetPres() != none ? GetPres().ScreenStack.GetCurrentScreen() : none;
	Json = "{" $ Pair("title", InTitle) $ "," $ Pair("description", InText)
		$ "," $ Pair("version", class'X2DownloadableContentInfo_UnitedResistance'.const.MOD_VERSION)
		$ "," $ Pair("build", class'UR_BuildInfo'.const.BUILD_ID)
		$ "," $ Pair("time", Clock(true))
		$ "," $ Pair("after_crash", bCrash ? "the last co-op game stopped in the middle (" $ Spike.LastGameStopped $ ")" : "no")
		$ "," $ Pair("role", class'UR_NetSpike'.static.GetRole())
		$ "," $ Pair("slot", string(Spike.LocalSlot))
		$ "," $ Pair("players", Players)
		$ "," $ Pair("ping", class'UR_Latency'.static.ReportText())
		$ "," $ Pair("client_logs", ClientLogsText)
		$ "," $ Pair("mode", class'UR_Settings'.default.bUseSteamSockets ? "Steam" : "direct IP")
		$ "," $ Pair("connection", Spike.GetConnectionDiag().ReportText())
		$ "," $ Pair("where", Where())
		$ "," $ Pair("screen", Screen != none ? string(Screen.Class.Name) : "none")
		$ "," $ Pair("frames", string(`XCOMHISTORY.GetNumGameStates()))
		$ "," $ Pair("with_history", bWithHistory ? "yes" : "no")
		$ "," $ Pair("picture", InPicture != none ? InPicture.Describe() : "no")
		$ "," $ Pair("gameplay_dlcs", class'UR_Players'.static.GameplayDlcs())
		$ "," $ Pair("dlcs", class'UR_ContentCheck'.static.LocalDlcs())
		$ "," $ Pair("mods", class'UR_ContentCheck'.static.LocalMods())
		$ "," $ Pair("compat", class'UR_ModCompat'.static.ReportText())
		$ "," $ Pair("language", GetLanguage())
		$ "," $ Pair("launch_log", class'UR_ConnectionDiag'.static.LaunchLogHint())
		$ "}";
	return Json;
}

static function string Where()
{
	if (!IsInGame())
		return "main menu";
	if (`TACTICALRULES != none)
		return "mission " $ class'UR_NetSpike'.static.GetPlotMapName();
	return "Avenger";
}

static function string Pair(string Key, string Value)
{
	return "\"" $ Key $ "\":\"" $ JsonEscape(Value) $ "\"";
}

static function string JsonEscape(string Value)
{
	local string Out, C;
	local int Idx;

	for (Idx = 0; Idx < Len(Value); ++Idx)
	{
		C = Mid(Value, Idx, 1);
		if (C == "\"" || C == "\\")
			Out $= "\\" $ C;
		else if (Asc(C) == 10)
			Out $= "\\n";
		else if (Asc(C) < 32)
			Out $= " ";
		else
			Out $= C;
	}
	return Out;
}

/// "hh:mm:ss", or with the date.
static function string Clock(optional bool bDate)
{
	local int Year, Month, DayOfWeek, Day, Hour, Minute, Second, Milli;

	class'WorldInfo'.static.GetWorldInfo().GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Minute, Second, Milli);
	return (bDate ? Year $ "-" $ Right("0" $ Month, 2) $ "-" $ Right("0" $ Day, 2) $ " " : "")
		$ Right("0" $ Hour, 2) $ ":" $ Right("0" $ Minute, 2) $ ":" $ Right("0" $ Second, 2);
}

/// Text as UTF-8 bytes.
static function AddUtf8(out array<byte> Bytes, string Value)
{
	local int Idx, Code;

	for (Idx = 0; Idx < Len(Value); ++Idx)
	{
		Code = Asc(Mid(Value, Idx, 1));
		if (Code < 0x80)
			Bytes.AddItem(Code);
		else if (Code < 0x800)
		{
			Bytes.AddItem(0xC0 | (Code >>> 6));
			Bytes.AddItem(0x80 | (Code & 0x3F));
		}
		else
		{
			Bytes.AddItem(0xE0 | (Code >>> 12));
			Bytes.AddItem(0x80 | ((Code >>> 6) & 0x3F));
			Bytes.AddItem(0x80 | (Code & 0x3F));
		}
	}
}
