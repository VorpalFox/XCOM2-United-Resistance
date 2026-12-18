//---------------------------------------------------------------------------------------
//  FILE:    UR_UICoopScreen.uc
//  PURPOSE: The "Co-op" screen, opened from the pause menu during a co-op mission (UR_PauseMenuListener): who is
//           in the session, and which player controls which soldier. On the host, a click on a soldier gives it to
//           the next player (host, player 2, player 3... back to the host, UR_Ownership.CycleOwner): the players
//           learn it at once. On a client, the same lists, read only.
//           In a mission, under the soldiers: the key held with a left click to ping (UR_Pings, every player its own);
//           next to it, everywhere, the chat's key (#99, UR_Chat).
//           Its other page (#95): the campaign records of the players in the session (UR_CampaignRecords), a column
//           each, read in the campaign (the players' copy of the host's history).
//           Every soldier is the host's when a mission is shared (UR_Ownership.FinalizeAtShare).
//           Rebuilt when what it shows changes (players arriving, leaving, soldiers given).
//---------------------------------------------------------------------------------------

class UR_UICoopScreen extends UIScreen;

const PANEL_WIDTH = 640;
const ROW_HEIGHT = 34;
const NAME_WIDTH = 320;
const POLL_INTERVAL = 0.5;
const PING_ROW_HEIGHT = 44; // the keys' buttons (the ping's in a mission, the chat's)
const KEYS_TITLE_HEIGHT = 30; // their section's title
const CHAT_KEY_X = 330;
const RECORD_ROW_HEIGHT = 26;
const RECORD_HEAD_HEIGHT = 52; // the players' names: room for two lines
const RECORD_LABEL_WIDTH = 250;
const RECORD_COLUMN_WIDTH = 85;
const RECORD_FONT_SIZE = 18;
const RECORD_OTHER_COLOR = "BFBFBF";

var localized string m_strTitle;
var localized string m_strPlayers;
var localized string m_strSoldiers;
var localized string m_strSquad;
var localized string m_strHostHelp;
var localized string m_strClientHelp;
var localized string m_strBack;
var localized string m_strRecordsButton;
var localized string m_strSoldiersButton;
var localized string m_strRecordsTitle;
var localized string m_strKeysTitle;

var string LastSignature;
var bool bAwaitingPingKey; // the ping key's button clicked: the next key is the ping's (OnRawPingKey)
var bool bAwaitingChatKey; // the same for the chat's key
var bool bShowRecords;     // the records' page instead of the soldiers

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	super.InitScreen(InitController, InitMovie, InitName);
	Rebuild();
	SetTimer(POLL_INTERVAL, true, nameof(Poll));
}

/// Out of a mission (the campaign's squad screen): the soldiers of the next squad and their planned players
/// (UR_Ownership.GetPlannedOwner), host only. In a mission: the soldiers of the map and their players.
static function bool IsPlanning()
{
	return `TACTICALRULES == none;
}

static function bool IsHost()
{
	return IsPlanning() ? class'UR_AutosaveMgr'.static.IsHostingSession() : class'UR_Session'.static.IsCoopHostActive();
}

static function GetUnits(out array<XComGameState_Unit> Units)
{
	if (IsPlanning())
		class'UR_Ownership'.static.GetSquadUnits(Units);
	else
		class'UR_NetSpike'.static.GetXComUnits(Units);
}

static function int GetShownOwner(int UnitID)
{
	return IsPlanning() ? class'UR_Ownership'.static.GetPlannedOwner(UnitID) : class'UR_Ownership'.static.GetOwner(UnitID);
}

function Poll()
{
	if (IsPlanning() ? !class'UR_AutosaveMgr'.static.IsHostingSession() : !class'UR_Session'.static.IsCoopSessionActive())
	{
		CloseScreen(); // the session ended meanwhile
		return;
	}
	if (ComputeSignature() != LastSignature)
		Rebuild();
	else
		UpdatePlayers(); // (the latencies only)
}

/// The players' lines, set again if their text changed (UR_Latency's values: no rebuild, which would lose the focus).
function UpdatePlayers()
{
	local UIText Text;
	local string Players;

	Text = UIText(GetChildByName('UR_CoopPlayers', false));
	if (Text == none)
		return;
	Players = class'UIUtilities_Text'.static.GetColoredText(class'UR_Players'.static.RosterLines(class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().LocalSlot), eUIState_Normal, 22);
	if (Players != Text.Text)
		Text.SetText(Players);
}

/// The soldiers, their owners and the players.
static function string ComputeSignature()
{
	local UR_NetSpike Spike;
	local array<XComGameState_Unit> Units;
	local string Text;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	GetUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
		Text $= Units[Idx].ObjectID $ ":" $ GetShownOwner(Units[Idx].ObjectID) $ " ";
	Text $= "/";
	for (Idx = 0; Idx < Spike.PlayerStates.Length; ++Idx)
		Text $= " " $ Spike.PlayerStates[Idx];
	return Text;
}

function Rebuild()
{
	local UR_NetSpike Spike;
	local UIPanel Panel;
	local UIBGBox Background;
	local UIText Text;
	local UIButton Button;
	local array<XComGameState_Unit> Units;
	local int Idx, NumPlayers, RowY, PanelHeight;
	local bool bHost;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	bHost = IsHost();
	Panel = GetChildByName('UR_CoopPanel', false);
	if (Panel != none)
		Panel.Remove();
	LastSignature = ComputeSignature();
	GetUnits(Units);
	for (Idx = 0; Idx < Spike.PlayerStates.Length; ++Idx)
	{
		if (Spike.PlayerStates[Idx] != class'UR_Players'.const.STATE_EMPTY)
			++NumPlayers;
	}
	if (bShowRecords)
		PanelHeight = 150 + NumPlayers * 28 + 40 + RECORD_HEAD_HEIGHT + class'UR_CampaignRecords'.const.NUM_RECORDS * RECORD_ROW_HEIGHT + 40;
	else
		PanelHeight = 150 + NumPlayers * 28 + 40 + Units.Length * ROW_HEIGHT + 60 + KEYS_TITLE_HEIGHT + PING_ROW_HEIGHT;

	Panel = Spawn(class'UIPanel', self).InitPanel('UR_CoopPanel');
	Panel.AnchorCenter();
	Panel.SetPosition(-PANEL_WIDTH / 2, -PanelHeight / 2);
	Panel.SetSize(PANEL_WIDTH, PanelHeight);
	Background = Spawn(class'UIBGBox', Panel).InitBG('UR_CoopBG', 0, 0, PANEL_WIDTH, PanelHeight);
	Background.SetAlpha(92);

	Text = Spawn(class'UIText', Panel).InitText('UR_CoopTitle');
	Text.SetPosition(20, 12);
	Text.SetWidth(PANEL_WIDTH - 40);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(m_strTitle, eUIState_Header, 28));

	// Players
	RowY = 56;
	Text = Spawn(class'UIText', Panel).InitText('UR_CoopPlayersTitle');
	Text.SetPosition(20, RowY);
	Text.SetWidth(PANEL_WIDTH - 40);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(m_strPlayers, eUIState_Normal, 20));
	RowY += 30;
	Text = Spawn(class'UIText', Panel).InitText('UR_CoopPlayers');
	Text.SetPosition(36, RowY);
	Text.SetSize(PANEL_WIDTH - 56, NumPlayers * 28 + 8);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(class'UR_Players'.static.RosterLines(Spike.LocalSlot), eUIState_Normal, 22));
	RowY += NumPlayers * 28 + 20;

	if (bShowRecords)
	{
		DrawRecords(Panel, RowY);
		DrawBottomButtons(Panel, PanelHeight);
		return;
	}

	// Soldiers
	Text = Spawn(class'UIText', Panel).InitText('UR_CoopSoldiersTitle');
	Text.SetPosition(20, RowY);
	Text.SetWidth(PANEL_WIDTH - 40);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText((IsPlanning() ? m_strSquad : m_strSoldiers) @ "-" @ (bHost ? m_strHostHelp : m_strClientHelp), eUIState_Normal, 20));
	RowY += 36;
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (bHost)
		{
			Button = Spawn(class'UIButton', Panel).InitButton(name("UR_Soldier_" $ Units[Idx].ObjectID), Units[Idx].GetFullName(), OnSoldierClicked);
			Button.SetPosition(20, RowY + Idx * ROW_HEIGHT);
			Button.SetWidth(NAME_WIDTH);
		}
		else
		{
			Text = Spawn(class'UIText', Panel).InitText(name("UR_SoldierName_" $ Units[Idx].ObjectID));
			Text.SetPosition(36, RowY + 2 + Idx * ROW_HEIGHT);
			Text.SetWidth(NAME_WIDTH);
			Text.SetText(class'UIUtilities_Text'.static.GetColoredText(Units[Idx].GetFullName(), eUIState_Normal, 22));
		}
		Text = Spawn(class'UIText', Panel).InitText(name("UR_SoldierOwner_" $ Units[Idx].ObjectID));
		Text.SetPosition(NAME_WIDTH + 50, RowY + 2 + Idx * ROW_HEIGHT);
		Text.SetWidth(PANEL_WIDTH - NAME_WIDTH - 70);
		Text.SetText(OwnerText(Units[Idx].ObjectID));
	}

	// The keys, under their title
	RowY += Units.Length * ROW_HEIGHT + 12;
	Text = Spawn(class'UIText', Panel).InitText('UR_CoopKeysTitle');
	Text.SetPosition(20, RowY);
	Text.SetWidth(PANEL_WIDTH - 40);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(m_strKeysTitle, eUIState_Normal, 20));
	RowY += KEYS_TITLE_HEIGHT;
	// The ping's key (#25), in a mission: a click, then the key (OnPingKeyClicked), kept in the player's config
	if (!IsPlanning())
	{
		Button = Spawn(class'UIButton', Panel).InitButton('UR_CoopPingKey', bAwaitingPingKey ? class'UR_Pings'.default.m_strPingPress : class'UR_Pings'.static.KeyLabel(), OnPingKeyClicked);
		Button.SetPosition(20, RowY);
	}
	Button = Spawn(class'UIButton', Panel).InitButton('UR_CoopChatKey', bAwaitingChatKey ? class'UR_Chat'.default.m_strChatPress : class'UR_Chat'.static.KeyLabel(), OnChatKeyClicked);
	Button.SetPosition(IsPlanning() ? 20 : CHAT_KEY_X, RowY);
	DrawBottomButtons(Panel, PanelHeight);
}

/// Back and the bug report at the bottom, the other page's button in the top right corner (AlignButtons).
function DrawBottomButtons(UIPanel Panel, int PanelHeight)
{
	local UIButton Button;

	Button = Spawn(class'UIButton', Panel).InitButton('UR_CoopBack', m_strBack, OnBackClicked);
	Button.SetPosition(20, PanelHeight - 48);
	Button = Spawn(class'UIButton', Panel).InitButton('UR_CoopPage', bShowRecords ? m_strSoldiersButton : m_strRecordsButton, OnPageClicked);
	Button.SetPosition(PANEL_WIDTH - 200, 16);
	// Same style as on the main menu (UR_ShellListener.CreateBox): smaller, warning colour, against the right edge.
	Button = Spawn(class'UIButton', Panel).InitButton('UR_CoopReport', class'UR_BugReport'.default.m_strButton, OnReportClicked);
	Button.SetFontSize(16).SetWarning(true);
	Button.SetPosition(PANEL_WIDTH - 240, PanelHeight - 44);
	SetTimer(0.1, true, nameof(AlignButtons));
}

/// The bug report's and the page's buttons right-aligned once Flash has given their width.
function AlignButtons()
{
	local UIPanel Panel, Report, Page;

	Panel = GetChildByName('UR_CoopPanel', false);
	Report = Panel != none ? Panel.GetChildByName('UR_CoopReport', false) : none;
	Page = Panel != none ? Panel.GetChildByName('UR_CoopPage', false) : none;
	if ((Report == none || Report.Width > 0) && (Page == none || Page.Width > 0))
		ClearTimer(nameof(AlignButtons));
	if (Report != none && Report.Width > 0)
		Report.SetX(PANEL_WIDTH - 20 - Report.Width);
	if (Page != none && Page.Width > 0)
		Page.SetX(PANEL_WIDTH - 20 - Page.Width);
}

//---------------------------------------------------------------------------------------
// The records' page (#95)
//---------------------------------------------------------------------------------------

/// A row per record, a column per player of the session (its records in the campaign), the best of each row in its
/// player's colour.
function DrawRecords(UIPanel Panel, int RowY)
{
	local UR_NetSpike Spike;
	local UIText Text;
	local array<int> Slots;
	local array<int> Values;
	local int Slot, Record, Col, Best, ColumnX;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] != class'UR_Players'.const.STATE_EMPTY && class'UR_CampaignRecords'.static.SlotPlayerId(Spike, Slot) != "")
			Slots.AddItem(Slot);
	}
	Text = Spawn(class'UIText', Panel).InitText('UR_CoopRecordsTitle');
	Text.SetPosition(20, RowY);
	Text.SetWidth(PANEL_WIDTH - 40);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(m_strRecordsTitle, eUIState_Normal, 20));
	RowY += 32;
	for (Col = 0; Col < Slots.Length; ++Col)
	{
		ColumnX = 20 + RECORD_LABEL_WIDTH + Col * RECORD_COLUMN_WIDTH;
		Text = Spawn(class'UIText', Panel).InitText(name("UR_CoopRecordHead" $ Col));
		Text.SetPosition(ColumnX, RowY);
		Text.SetSize(RECORD_COLUMN_WIDTH, RECORD_HEAD_HEIGHT);
		Text.SetHtmlText(RecordSized(class'UR_Players'.static.ColoredSlotLabel(Slots[Col])));
	}
	// (a long name wraps onto a second line: the records start under it)
	RowY += RECORD_HEAD_HEIGHT - RECORD_ROW_HEIGHT;
	for (Record = 0; Record < class'UR_CampaignRecords'.const.NUM_RECORDS; ++Record)
	{
		RowY += RECORD_ROW_HEIGHT;
		Text = Spawn(class'UIText', Panel).InitText(name("UR_CoopRecordRow" $ Record));
		Text.SetPosition(20, RowY);
		Text.SetWidth(RECORD_LABEL_WIDTH);
		Text.SetHtmlText(RecordSized(class'UR_CampaignRecords'.static.RecordLabel(Record)));
		Values.Length = 0;
		Best = INDEX_NONE;
		for (Col = 0; Col < Slots.Length; ++Col)
		{
			Values.AddItem(class'UR_CampaignRecords'.static.GetRecord(class'UR_CampaignRecords'.static.SlotPlayerId(Spike, Slots[Col]), Record));
			if (Values[Col] > 0 && (Best == INDEX_NONE || Values[Col] > Values[Best]))
				Best = Col;
		}
		for (Col = 0; Col < Slots.Length; ++Col)
		{
			Text = Spawn(class'UIText', Panel).InitText(name("UR_CoopRecordCell" $ Record $ "_" $ Col));
			Text.SetPosition(20 + RECORD_LABEL_WIDTH + Col * RECORD_COLUMN_WIDTH, RowY);
			Text.SetWidth(RECORD_COLUMN_WIDTH);
			if (Values[Col] <= 0)
				Text.SetHtmlText(RecordSized("<font color='#" $ RECORD_OTHER_COLOR $ "'>-</font>"));
			else if (Col == Best)
				Text.SetHtmlText(RecordSized(class'UR_Players'.static.ColorForSlot(class'UR_CampaignRecords'.static.RecordValueText(Record, Values[Col]), Slots[Col])));
			else
				Text.SetHtmlText(RecordSized("<font color='#" $ RECORD_OTHER_COLOR $ "'>" $ class'UR_CampaignRecords'.static.RecordValueText(Record, Values[Col]) $ "</font>"));
		}
	}
}

static function string RecordSized(string Html)
{
	return "<font size='" $ RECORD_FONT_SIZE $ "'>" $ Html $ "</font>";
}

/// The other page; rebuilt a moment later (removing the clicked button from its own click would be unsafe).
function OnPageClicked(UIButton Button)
{
	StopPingKeyCapture();
	bShowRecords = !bShowRecords;
	SetTimer(0.01, false, nameof(Rebuild));
}

static function string OwnerText(int UnitID)
{
	return class'UIUtilities_Text'.static.GetColoredText(class'UR_Players'.static.ColoredSlotLabel(GetShownOwner(UnitID)), eUIState_Normal, 22);
}

function OnSoldierClicked(UIButton Button)
{
	local int UnitID;
	local UIText Text;

	if (!IsHost())
		return;
	UnitID = int(Mid(string(Button.MCName), Len("UR_Soldier_")));
	if (UnitID <= 0)
		return;
	if (IsPlanning())
		class'UR_Ownership'.static.CyclePlannedOwner(UnitID);
	else
		class'UR_Ownership'.static.CycleOwner(UnitID);
	// Update the owner in place (removing the clicked button from its own click would be unsafe).
	Text = FindOwnerText(UnitID);
	if (Text != none)
		Text.SetText(OwnerText(UnitID));
	LastSignature = ComputeSignature();
}

//---------------------------------------------------------------------------------------
// The ping's key (#25): a click on the button, then the first key released (as the game's key bindings screen)
//---------------------------------------------------------------------------------------

function OnPingKeyClicked(UIButton Button)
{
	local XComInputBase Input;

	Input = XComInputBase(PC.PlayerInput);
	if (bAwaitingPingKey || bAwaitingChatKey || Input == none)
		return;
	bAwaitingPingKey = true;
	Input.SetRawInputHandler(OnRawPingKey);
	Button.SetText(class'UR_Pings'.default.m_strPingPress);
}

/// #99: the chat's key, the same way (the same handler).
function OnChatKeyClicked(UIButton Button)
{
	local XComInputBase Input;

	Input = XComInputBase(PC.PlayerInput);
	if (bAwaitingPingKey || bAwaitingChatKey || Input == none)
		return;
	bAwaitingChatKey = true;
	Input.SetRawInputHandler(OnRawPingKey);
	Button.SetText(class'UR_Chat'.default.m_strChatPress);
}

/// The input's first look at every key: the release of the first accepted one is the ping's (or the chat's) key,
/// Escape cancels. true: the key is ours (the screen's Escape and the game's binds don't see it).
function bool OnRawPingKey(name Key, int ActionMask, bool bCtrl, bool bAlt, bool bShift)
{
	if (!bAwaitingPingKey && !bAwaitingChatKey)
		return false;
	if (!class'UR_Pings'.static.IsCancelKey(Key) && !class'UR_Pings'.static.IsBindable(Key))
		return false; // (the mouse, a gamepad: still waiting)
	if (ActionMask != class'UIUtilities_Input'.const.FXS_ACTION_RELEASE)
		return true;
	// (both refuse Escape: the key stays)
	if (bAwaitingChatKey)
		class'UR_Chat'.static.TrySetChatKey(Key);
	else
		class'UR_Pings'.static.TrySetPingKey(Key);
	StopPingKeyCapture();
	return true;
}

/// A key being chosen here (UR_Chat: that key must not open the chat).
static function bool IsCapturingKey()
{
	local XComPlayerController LocalPC;
	local UR_UICoopScreen CoopScreen;

	LocalPC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (LocalPC == none || LocalPC.Pres == none || LocalPC.Pres.ScreenStack == none)
		return false;
	CoopScreen = UR_UICoopScreen(LocalPC.Pres.ScreenStack.GetFirstInstanceOf(class'UR_UICoopScreen'));
	return CoopScreen != none && (CoopScreen.bAwaitingPingKey || CoopScreen.bAwaitingChatKey);
}

/// Back to the button's label, the handler taken off the input (also when the screen closes while waiting).
function StopPingKeyCapture()
{
	local XComInputBase Input;
	local UIPanel Panel;
	local UIButton Button;

	if (!bAwaitingPingKey && !bAwaitingChatKey)
		return;
	bAwaitingPingKey = false;
	bAwaitingChatKey = false;
	Input = XComInputBase(PC.PlayerInput);
	if (Input != none)
	{
		// (RemoveRawInputHandler pops an error dialog when ours isn't on top: another one came meanwhile, the chat...)
		if (Input.ListenersArray.Length > 0 && Input.ListenersArray[Input.ListenersArray.Length - 1] == OnRawPingKey)
			Input.RemoveRawInputHandler(OnRawPingKey);
		else
			Input.ListenersArray.RemoveItem(OnRawPingKey);
	}
	Panel = GetChildByName('UR_CoopPanel', false);
	Button = Panel != none ? UIButton(Panel.GetChildByName('UR_CoopPingKey', false)) : none;
	if (Button != none)
		Button.SetText(class'UR_Pings'.static.KeyLabel());
	Button = Panel != none ? UIButton(Panel.GetChildByName('UR_CoopChatKey', false)) : none;
	if (Button != none)
		Button.SetText(class'UR_Chat'.static.KeyLabel());
}

simulated function OnRemoved()
{
	StopPingKeyCapture();
	super.OnRemoved();
}

function OnReportClicked(UIButton Button)
{
	class'UR_BugReport'.static.Open();
}

function OnBackClicked(UIButton Button)
{
	CloseScreen();
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (!CheckInputIsReleaseOrDirectionRepeat(cmd, arg))
		return true;
	if (bAwaitingPingKey || bAwaitingChatKey)
		return true; // (the key goes to OnRawPingKey: Escape cancels the wait, doesn't close the screen)
	switch (cmd)
	{
	case class'UIUtilities_Input'.const.FXS_BUTTON_B:
	case class'UIUtilities_Input'.const.FXS_KEY_ESCAPE:
	case class'UIUtilities_Input'.const.FXS_R_MOUSE_DOWN:
		CloseScreen();
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

//---------------------------------------------------------------------------------------
// Opening, and (automated test) lookups
//---------------------------------------------------------------------------------------

static function UR_UICoopScreen Open()
{
	local XComPlayerController LocalPC;
	local UR_UICoopScreen CoopScreen;

	LocalPC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (LocalPC == none || LocalPC.Pres == none)
		return none;
	CoopScreen = FindScreen();
	if (CoopScreen != none)
		return CoopScreen;
	CoopScreen = LocalPC.Pres.Spawn(class'UR_UICoopScreen', LocalPC.Pres);
	LocalPC.Pres.ScreenStack.Push(CoopScreen);
	class'UR_Log'.static.Add("Co-op screen opened");
	return CoopScreen;
}

static function UR_UICoopScreen FindScreen()
{
	local XComPlayerController LocalPC;

	LocalPC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (LocalPC != none && LocalPC.Pres != none) ? UR_UICoopScreen(LocalPC.Pres.ScreenStack.GetFirstInstanceOf(class'UR_UICoopScreen')) : none;
}

function UIPanel FindPanel()
{
	return GetChildByName('UR_CoopPanel', false);
}

function UIButton FindSoldierButton(int UnitID)
{
	return FindPanel() != none ? UIButton(FindPanel().GetChildByName(name("UR_Soldier_" $ UnitID), false)) : none;
}

function UIText FindOwnerText(int UnitID)
{
	return FindPanel() != none ? UIText(FindPanel().GetChildByName(name("UR_SoldierOwner_" $ UnitID), false)) : none;
}

function string GetOwnerShown(int UnitID)
{
	return FindOwnerText(UnitID) != none ? FindOwnerText(UnitID).Text : "";
}

function string GetPlayersShown()
{
	local UIText Text;

	Text = FindPanel() != none ? UIText(FindPanel().GetChildByName('UR_CoopPlayers', false)) : none;
	return Text != none ? Text.Text : "";
}

defaultproperties
{
	InputState = eInputState_Consume
	bConsumeMouseEvents = true
}
