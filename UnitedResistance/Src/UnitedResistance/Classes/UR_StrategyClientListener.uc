//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategyClientListener.uc
//  PURPOSE: Level 3, step 2 (docs/level3_plan.md): on the host's Avenger, the client sees what it cannot do. Every
//           change is blocked anyway (UR_StrategyClientRuleset, the safety net); here, screen by screen:
//           - a line at the top of every screen: the Avenger is the host's, read only (a warning for a few seconds
//             when the player tries an action: "reserved to the host");
//           - the purchase screens (UISimpleCommodityScreen: research, Proving Ground projects, Black Market,
//             class and Psi training, Guerrilla Tactics School, resistance goods and operations): every entry
//             greyed, its confirmation (the list's double click, also used by the entry's button and the keyboard)
//             only shows the warning;
//           - the armory menu (UIArmory_MainMenu): every action greyed (the game ignores a greyed entry).
//           Screens rebuild their lists (another soldier, refresh): re-applied every POLL_INTERVAL.
//           Not covered yet (blocked silently): facilities, personnel, covert actions, resistance orders, geoscape.
//  NOTE:    no reference to a screen or a panel is kept (listeners live for the whole game, see UR_ShellListener).
//---------------------------------------------------------------------------------------

class UR_StrategyClientListener extends UIScreenListener;

const POLL_INTERVAL = 0.25;
const WARNING_DURATION = 3.0;

var localized string m_strReadOnly;   // the line on every screen
var localized string m_strHostOnly;   // the warning after an action, and the greyed entries' tooltip


static function bool IsStrategyClient()
{
	return class'UR_HQGame'.static.IsStrategyClient() && `TACTICALRULES == none;
}

event OnInit(UIScreen Screen)
{
	if (!IsStrategyClient())
		return;
	ApplyTo(Screen);
	Screen.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the screen
}

event OnReceiveFocus(UIScreen Screen)
{
	if (IsStrategyClient())
		ApplyTo(Screen);
}

/// Timer of every strategy screen: re-apply on the screens still there (no reference kept: looked up).
function Poll()
{
	local XComPlayerController PC;
	local UIScreen Screen;
	local int Idx;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none || PC.Pres == none || !IsStrategyClient())
		return;
	for (Idx = 0; Idx < PC.Pres.ScreenStack.Screens.Length; ++Idx)
	{
		Screen = PC.Pres.ScreenStack.Screens[Idx];
		if (UISimpleCommodityScreen(Screen) != none || UIArmory_MainMenu(Screen) != none || Screen == PC.Pres.ScreenStack.GetCurrentScreen())
			ApplyTo(Screen);
	}
}

function ApplyTo(UIScreen Screen)
{
	local UISimpleCommodityScreen Commodity;
	local UIArmory_MainMenu Armory;
	local int Idx;

	ShowLine(Screen);
	Commodity = UISimpleCommodityScreen(Screen);
	if (Commodity != none && Commodity.List != none)
	{
		Commodity.List.OnItemDoubleClicked = OnBlockedClick;
		for (Idx = 0; Idx < Commodity.List.ItemCount; ++Idx)
		{
			if (UIListItemString(Commodity.List.GetItem(Idx)) != none && !UIListItemString(Commodity.List.GetItem(Idx)).bDisabled)
				UIListItemString(Commodity.List.GetItem(Idx)).SetDisabled(true, m_strHostOnly);
		}
	}
	Armory = UIArmory_MainMenu(Screen);
	if (Armory != none && Armory.List != none)
	{
		for (Idx = 0; Idx < Armory.List.ItemCount; ++Idx)
		{
			if (UIListItemString(Armory.List.GetItem(Idx)) != none && !UIListItemString(Armory.List.GetItem(Idx)).bDisabled)
				UIListItemString(Armory.List.GetItem(Idx)).SetDisabled(true, m_strHostOnly);
		}
	}
}

function OnBlockedClick(UIList ContainerList, int ItemIndex)
{
	ShowHostOnlyWarning();
}

/// The player tried an action reserved to the host: the line shows the warning for a while. (Only explicit clicks
/// warn: the game also submits changes by itself, e.g. while loading, blocked silently by UR_StrategyClientRuleset.)
static function ShowHostOnlyWarning()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().StrategyWarningUntil
		= class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds + WARNING_DURATION;
	if (PC != none && PC.Pres != none && PC.Pres.ScreenStack.GetCurrentScreen() != none)
		ShowLine(PC.Pres.ScreenStack.GetCurrentScreen());
	`log("StrategyClient: action reserved to the host (warning shown)",, 'UnitedResistance');
}

/// The line at the top of the screen (created once per screen, its text updated).
static function ShowLine(UIScreen Screen)
{
	local UIText Line;
	local string NewText;
	local bool bWarning;

	Line = UIText(Screen.GetChildByName('UR_ReadOnlyLine', false));
	if (Line == none)
	{
		Line = Screen.Spawn(class'UIText', Screen).InitText('UR_ReadOnlyLine');
		Line.AnchorTopCenter();
		Line.SetPosition(-400, 4);
		Line.SetWidth(800);
	}
	bWarning = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds < class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().StrategyWarningUntil;
	NewText = class'UIUtilities_Text'.static.GetColoredText(bWarning ? default.m_strHostOnly : default.m_strReadOnly,
		bWarning ? eUIState_Bad : eUIState_Warning, 20);
	Line.SetCenteredText(NewText); // only sent to the movie when it changed (UIText.SetHtmlText)
	Line.Show();
}

/// (automated test) How the line of the current screen looks.
static function string LineDesc()
{
	local XComPlayerController PC;
	local UIText Line;
	local UIScreen Screen;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Screen = (PC != none && PC.Pres != none) ? PC.Pres.ScreenStack.GetCurrentScreen() : none;
	if (Screen == none)
		return "no screen";
	Line = UIText(Screen.GetChildByName('UR_ReadOnlyLine', false));
	return Screen.Class.Name $ ": " $ (Line == none ? "no line" : "visible=" $ Line.bIsVisible $ " text=" $ Line.HtmlText);
}

/// (automated test) The line of the current screen shows this text.
static function bool LineShows(string Text)
{
	local XComPlayerController PC;
	local UIText Line;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none || PC.Pres == none || PC.Pres.ScreenStack.GetCurrentScreen() == none)
		return false;
	Line = UIText(PC.Pres.ScreenStack.GetCurrentScreen().GetChildByName('UR_ReadOnlyLine', false));
	return Line != none && Line.bIsVisible && InStr(Line.HtmlText, Text) != INDEX_NONE;
}

defaultproperties
{
	ScreenClass = none // any screen: only the client's strategy screens are used, see OnInit
}
