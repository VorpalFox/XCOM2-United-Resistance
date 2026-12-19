//---------------------------------------------------------------------------------------
//  FILE:    UR_Chat.uc
//  PURPOSE: #99: text chat between the players, on the Avenger, in a mission and in the lobby (any map of a co-op
//           session), without Discord or the Steam overlay.
//           The key (T by default: UR_Settings.ChatKey, set in the Co-op screen next to the ping's) opens the game's
//           own text input (UIInputDialogue: a Flash text field, accents and capitals as typed; a screen on top, so the
//           game gets no key meanwhile). Enter sends, Escape cancels.
//           A client sends its message to the host (CMD_CHAT_SEND), the host to everybody (CMD_CHAT_SHOW) and shows it
//           itself. The text goes as character codes (AddText): any character arrives as typed.
//           Shown as in Age of Empires III: a block on the left, halfway up (clear of the objectives and of the soldier
//           info), "Player: message" with the name in its colour, the newest at the bottom; each message stays
//           MessageSeconds then fades out, MaxMessages at most. While typing, the last ones show again.
//           One per map (actors go with the map): UR_ChatListener spawns it on every screen. The messages are kept in
//           UR_NetSpike (strings only: it outlives the map), so they follow the players from one map to the next.
//---------------------------------------------------------------------------------------

class UR_Chat extends Actor config(Game);

const CMD_CHAT_SEND = "UR_ChatSend"; // C -> H: the message (AddText)
const CMD_CHAT_SHOW = "UR_ChatShow"; // H -> C (all): int sender's slot, the message (AddText)

const MAX_CHARS = 100;
const KEY_OFF = "Off";
const DEFAULT_KEY = "T";
const FADE_SECONDS = 1.0;
const LINE_HEIGHT = 30;
const BLOCK_WIDTH = 560;
const BLOCK_X = 20;
const BLOCK_Y = -60;          // from the middle of the screen's left edge: the bottom line's top
const MAX_LINES = 8;
const BACKGROUND_ALPHA = 35;
const CHIME = "TacticalUI_Tutorial_Popup";

var config float MessageSeconds; // 8: a message stays this long, then fades out
var config int MaxMessages;      // 4: at most on screen (the oldest goes)

var localized string m_strTitle;     // the input's title
var localized string m_strLine;      // a message: %NAME the player's (in its colour), %TEXT what they typed
var localized string m_strChatKey;   // the Co-op screen's button, %KEY: T, U...
var localized string m_strChatOff;   // the same, chat off
var localized string m_strChatPress; // the same, waiting for a key

var bool bKeyWasDown;

//---------------------------------------------------------------------------------------
// The map's actor
//---------------------------------------------------------------------------------------

static function Ensure()
{
	local WorldInfo World;
	local UR_Chat Existing;

	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.DynamicActors(class'UR_Chat', Existing)
	{
		return;
	}
	World.Spawn(class'UR_Chat');
}

event Tick(float DeltaTime)
{
	local UR_NetSpike Spike;
	local bool bDown;

	super.Tick(DeltaTime);
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return;
	AgeMessages(Spike, DeltaTime);
	// the input gone without Enter nor Escape (a map change): no longer typing
	if (Spike.bChatTyping && (GetPres() == none || GetPres().ScreenStack == none || GetPres().ScreenStack.GetFirstInstanceOf(class'UIInputDialogue') == none))
		Spike.bChatTyping = false;
	bDown = IsChatKeyDown();
	if (bDown && !bKeyWasDown)
		TryOpenInput(Spike);
	bKeyWasDown = bDown;
	Draw(Spike);
}

static function XComPresentationLayerBase GetPres()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return PC != none ? PC.Pres : none;
}

//---------------------------------------------------------------------------------------
// The key
//---------------------------------------------------------------------------------------

/// The saved key, T by default (nothing saved yet).
static function string GetChatKey()
{
	return class'UR_Settings'.default.ChatKey != "" ? class'UR_Settings'.default.ChatKey : DEFAULT_KEY;
}

static function bool IsChatKeyDown()
{
	local PlayerController PC;
	local string Key;

	Key = GetChatKey();
	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	if (PC == none || PC.PlayerInput == none || Key == KEY_OFF)
		return false;
	return PC.PlayerInput.PressedKeys.Find(name(Key)) != INDEX_NONE;
}

/// The Co-op screen's capture: the first key released after a click on its button becomes the chat's key (true);
/// Backspace or Delete turn the chat off. Refused (false): Escape, the mouse, a gamepad (UR_Pings.IsBindable); Alt,
/// Ctrl and Shift (they are held for something else, the ping's click).
static function bool TrySetChatKey(name EngineKey)
{
	local string Key;

	Key = string(EngineKey);
	if (!class'UR_Pings'.static.IsBindable(EngineKey) || InStr(Key, "Alt") != INDEX_NONE || InStr(Key, "Control") != INDEX_NONE
		|| InStr(Key, "Shift") != INDEX_NONE || Key == "Enter")
		return false;
	if (Key == "BackSpace" || Key == "Delete")
		Key = KEY_OFF;
	class'UR_Settings'.static.SetChatKey(Key);
	class'UR_Log'.static.Add("Chat: key now " $ Key);
	return true;
}

/// The Co-op screen's button: "Chat: T", "Chat: off".
static function string KeyLabel()
{
	return GetChatKey() == KEY_OFF ? default.m_strChatOff : Repl(default.m_strChatKey, "%KEY", GetChatKey());
}

//---------------------------------------------------------------------------------------
// Typing
//---------------------------------------------------------------------------------------

/// The key pressed: the input opens, in a co-op session, unless a text is already being typed (renaming a soldier, a
/// bug report, our own input) or the Co-op screen waits for a key.
function TryOpenInput(UR_NetSpike Spike)
{
	local XComPresentationLayerBase Pres;
	local TInputDialogData Data;

	Pres = GetPres();
	if (Pres == none || Pres.ScreenStack == none || !Spike.IsInSession() || Spike.bChatTyping
		|| Pres.ScreenStack.GetFirstInstanceOf(class'UIInputDialogue') != none || class'UR_UICoopScreen'.static.IsCapturingKey())
		return;
	Data.strTitle = m_strTitle;
	Data.iMaxChars = MAX_CHARS;
	Data.DialogType = eDialogType_SingleLine;
	Data.fnCallbackAccepted = OnTyped;
	Data.fnCallbackCancelled = OnCancelled;
	Pres.UIInputDialog(Data);
	Spike.bChatTyping = true;
}

/// Enter (the input already closed itself).
function OnTyped(string Text)
{
	local UR_NetSpike Spike;
	local array<byte> Params;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Spike.bChatTyping = false;
	Text = TrimSpaces(Text);
	if (Text == "")
		return;
	if (class'UR_NetSpike'.static.GetRole() == "host")
	{
		HostSay(class'UR_Players'.const.HOST_SLOT, Text);
		return;
	}
	AddText(Text, Params);
	class'UR_Players'.static.SendToHost(CMD_CHAT_SEND, Params);
}

function OnCancelled(string Text)
{
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bChatTyping = false;
}

static function string TrimSpaces(string Text)
{
	while (Left(Text, 1) == " ")
		Text = Mid(Text, 1);
	while (Right(Text, 1) == " ")
		Text = Left(Text, Len(Text) - 1);
	return Text;
}

//---------------------------------------------------------------------------------------
// Network
//---------------------------------------------------------------------------------------

/// The text as character codes: any character arrives as typed.
static function AddText(string Text, out array<byte> Params)
{
	local int Idx;

	Text = Left(Text, MAX_CHARS);
	class'UR_Players'.static.AddInt(Len(Text), Params);
	for (Idx = 0; Idx < Len(Text); ++Idx)
		class'UR_Players'.static.AddInt(Asc(Mid(Text, Idx, 1)), Params);
}

static function string GetText(out array<byte> Params)
{
	local string Text;
	local int Idx, Count;

	Count = Min(class'UR_Players'.static.GetInt(Params), MAX_CHARS);
	for (Idx = 0; Idx < Count; ++Idx)
		Text $= Chr(class'UR_Players'.static.GetInt(Params));
	return Text;
}

/// Host: a client's message (its slot already read).
static function OnSend(int Slot, array<byte> Params)
{
	HostSay(Slot, GetText(Params));
}

/// Host: a player's message (ours or a client's) to everybody, and shown here.
static function HostSay(int Slot, string Text)
{
	local array<byte> Params;

	if (TrimSpaces(Text) == "")
		return;
	class'UR_Players'.static.AddInt(Slot, Params);
	AddText(Text, Params);
	if (`XCOMNETMANAGER.HasConnections())
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_CHAT_SHOW, Params);
	Show(Slot, Text);
}

/// Client: a message from the host (its slot already read).
static function OnShow(array<byte> Params)
{
	local int Slot;

	Slot = class'UR_Players'.static.GetInt(Params);
	Show(Slot, GetText(Params));
}

//---------------------------------------------------------------------------------------
// Display
//---------------------------------------------------------------------------------------

/// A message in the block: "Player: message", the name in its colour, the text never read as HTML.
static function Show(int Slot, string Text)
{
	local UR_NetSpike Spike;
	local XComGameReplicationInfo GRI;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return;
	Spike.ChatLines.AddItem(Repl(Repl(default.m_strLine, "%NAME", class'UR_Players'.static.ColoredSlotLabel(Slot)), "%TEXT", Sanitize(Text)));
	Spike.ChatAges.AddItem(0);
	while (Spike.ChatLines.Length > Max(1, Min(default.MaxMessages, MAX_LINES)))
	{
		Spike.ChatLines.Remove(0, 1);
		Spike.ChatAges.Remove(0, 1);
	}
	GRI = XComGameReplicationInfo(class'WorldInfo'.static.GetWorldInfo().GRI);
	if (GRI != none && GRI.GetSoundManager() != none)
		GRI.GetSoundManager().PlaySoundEvent(CHIME);
	class'UR_Log'.static.Add("Chat: " $ class'UR_Players'.static.SlotName(Slot) $ ": " $ Text);
}

static function string Sanitize(string Text)
{
	return Repl(Repl(Repl(Text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;");
}

/// The messages' time on screen (real time: the game's pauses included).
static function AgeMessages(UR_NetSpike Spike, float DeltaTime)
{
	local int Idx;

	for (Idx = 0; Idx < Spike.ChatAges.Length; ++Idx)
		Spike.ChatAges[Idx] += DeltaTime;
}

/// A message's opacity: 1 for MessageSeconds, then down to 0 over FADE_SECONDS; 1 for all while typing.
static function float LineAlpha(UR_NetSpike Spike, int Idx)
{
	if (Spike.bChatTyping)
		return 1.0;
	return FClamp(1.0 - (Spike.ChatAges[Idx] - default.MessageSeconds) / FADE_SECONDS, 0.0, 1.0);
}

/// The block on the top screen (and hidden on the others), drawn again only when its lines change; the opacities set
/// every frame while fading.
static function Draw(UR_NetSpike Spike)
{
	local XComPresentationLayerBase Pres;
	local UIScreen Screen;
	local UIPanel Panel, Background;
	local UIText Line;
	local array<int> Shown;
	local string Key;
	local int Idx, Row;
	local float Alpha;

	Pres = GetPres();
	if (Pres == none || Pres.ScreenStack == none)
		return;
	Screen = Pres.ScreenStack.GetCurrentScreen();
	for (Idx = 0; Idx < Spike.ChatLines.Length; ++Idx)
	{
		if (LineAlpha(Spike, Idx) > 0)
			Shown.AddItem(Idx);
	}
	if (Shown.Length == 0 && Spike.ChatDrawKey == "")
		return; // (nothing shown, nothing left on a screen)
	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		if (Pres.ScreenStack.Screens[Idx] != Screen && Pres.ScreenStack.Screens[Idx] != none && Pres.ScreenStack.Screens[Idx].GetChildByName('UR_Chat', false) != none)
			Pres.ScreenStack.Screens[Idx].GetChildByName('UR_Chat', false).Hide();
	}
	if (Screen == none)
		return;
	Panel = Screen.GetChildByName('UR_Chat', false);
	if (Shown.Length == 0)
	{
		if (Panel != none)
			Panel.Hide();
		Spike.ChatDrawKey = "";
		return;
	}
	// (no screen kept in UR_NetSpike, which outlives the map: the key says what was drawn, and where)
	Key = string(Screen.Name);
	foreach Shown(Idx)
		Key $= "|" $ Spike.ChatLines[Idx];
	if (Panel == none || Key != Spike.ChatDrawKey)
	{
		Spike.ChatDrawKey = Key;
		if (Panel == none)
			Panel = NewBlock(Screen);
		Panel.Show();
		Background = Panel.GetChildByName('UR_ChatBG', false);
		Background.SetSize(BLOCK_WIDTH + 16, Shown.Length * LINE_HEIGHT + 8);
		Background.SetY(BLOCK_Y - (Shown.Length - 1) * LINE_HEIGHT - 4);
		for (Row = 0; Row < MAX_LINES; ++Row)
		{
			Line = UIText(Panel.GetChildByName(name("UR_ChatLine" $ Row), false));
			if (Row >= Shown.Length)
			{
				Line.Hide();
				continue;
			}
			// the newest at the bottom
			Line.SetY(BLOCK_Y - (Shown.Length - 1 - Row) * LINE_HEIGHT);
			Line.SetHtmlText(class'UIUtilities_Text'.static.GetColoredText(Spike.ChatLines[Shown[Row]], eUIState_Normal, 20));
			Line.Show();
		}
	}
	for (Row = 0; Row < Shown.Length; ++Row)
	{
		Alpha = LineAlpha(Spike, Shown[Row]);
		Line = UIText(Panel.GetChildByName(name("UR_ChatLine" $ Row), false));
		if (Abs(Line.Alpha - Alpha * 100) >= 5 || (Alpha == 1.0 && Line.Alpha != 100))
			Line.SetAlpha(Alpha * 100);
	}
}

static function UIPanel NewBlock(UIScreen Screen)
{
	local UIPanel Panel, Background;
	local UIText Line;
	local int Row;

	Panel = NewPart(Screen, Screen, class'UIPanel').InitPanel('UR_Chat');
	Panel.SetAnchor(class'UIUtilities'.const.ANCHOR_MIDDLE_LEFT);
	Panel.DisableMouseHit();
	Background = NewPart(Screen, Panel, class'UIPanel').InitPanel('UR_ChatBG', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Background.SetColor(class'UIUtilities_Colors'.const.BLACK_HTML_COLOR);
	Background.SetAlpha(BACKGROUND_ALPHA);
	Background.SetX(BLOCK_X - 8);
	Background.DisableMouseHit();
	for (Row = 0; Row < MAX_LINES; ++Row)
	{
		Line = UIText(NewPart(Screen, Panel, class'UIText')).InitText(name("UR_ChatLine" $ Row));
		Line.SetWidth(BLOCK_WIDTH);
		Line.SetX(BLOCK_X);
		Line.DisableMouseHit();
		Line.Hide();
	}
	return Panel;
}

static function UIPanel NewPart(UIScreen Screen, UIPanel Parent, class<UIPanel> PartClass)
{
	local UIPanel Part;

	Part = Screen.Spawn(PartClass, Parent);
	Part.bAnimateOnInit = false;
	return Part;
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // the strategy layer pauses (menus, alerts)
}
