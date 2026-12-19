//---------------------------------------------------------------------------------------
//  FILE:    UR_MarketShortcut.uc
//  PURPOSE: 3.0: the black market in the Avenger's Command shortcuts (UIAvengerShortcuts), while the Avenger is at the
//           open black market: its screen without the Geoscape, for the host and the players (their purchases and sales
//           are intents, UR_StrategyClientListener). The game rebuilds the shortcuts often (UpdateCategories): the entry
//           is put back every frame (UR_StrategyMarker), last in its list, and the list shown again if it was open
//           without it (playtest: shown a second, then gone).
//           #95: the two leaderboards (UR_UILeaderboard: highlights, careers) there too, always.
//---------------------------------------------------------------------------------------

class UR_MarketShortcut extends Object;

var localized string m_strLabel;
var localized string m_strTooltip;
var localized string m_strBoardLabel;   // the highlights' leaderboard
var localized string m_strBoardTooltip;
var localized string m_strCareersLabel; // the careers' leaderboard
var localized string m_strCareersTooltip;

/// Every frame in strategy: the entry there while the market is open here, not otherwise.
function Tick()
{
	local UIAvengerShortcuts Shortcuts;
	local int Idx;
	local bool bWanted;

	Shortcuts = GetShortcuts();
	if (Shortcuts == none || Shortcuts.Categories.Length <= eUIAvengerShortcutCat_CommandersQuarters)
		return;
	if (m_strBoardLabel != "" && Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Messages.Find('Label', m_strBoardLabel) == INDEX_NONE)
	{
		AddBoardEntries(Shortcuts);
		if (!IsShown(Shortcuts, m_strBoardLabel))
			Shortcuts.DoShowList(eUIAvengerShortcutCat_CommandersQuarters);
	}
	bWanted = class'UR_Intents'.static.OpenMarketHere() != none;
	Idx = Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Messages.Find('Label', m_strLabel);
	if (bWanted && Idx == INDEX_NONE)
		AddEntry(Shortcuts);
	else if (!bWanted && Idx != INDEX_NONE)
		Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Messages.Remove(Idx, 1);
	if (bWanted && !IsShown(Shortcuts, m_strLabel))
	{
		class'UR_Log'.static.Add("MarketShortcut: the Command list shown again with the black market");
		Shortcuts.DoShowList(eUIAvengerShortcutCat_CommandersQuarters);
	}
}

/// The Command list open without our entry (the game showed it from its own messages): false. True otherwise.
function bool IsShown(UIAvengerShortcuts Shortcuts, string Label)
{
	local UIPanel Item;

	if (Shortcuts.CurrentCategory != eUIAvengerShortcutCat_CommandersQuarters || Shortcuts.List == none || !Shortcuts.List.bIsVisible
		|| !Shortcuts.bIsVisible || Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Button.IsDisabled)
		return true;
	foreach Shortcuts.List.ItemContainer.ChildPanels(Item)
	{
		if (UIListItemString(Item) != none && UIListItemString(Item).Text == Label)
			return true;
	}
	return false;
}


function AddEntry(UIAvengerShortcuts Shortcuts)
{
	local UIAvengerShortcutMessage Msg;

	Msg.Label = m_strLabel;
	Msg.Description = m_strTooltip;
	Msg.Urgency = eUIAvengerShortcutMsgUrgency_Low;
	Msg.OnItemClicked = OpenMarket;
	Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Messages.AddItem(Msg);
}

function AddBoardEntries(UIAvengerShortcuts Shortcuts)
{
	local UIAvengerShortcutMessage Msg;

	Msg.Label = m_strBoardLabel;
	Msg.Description = m_strBoardTooltip;
	Msg.Urgency = eUIAvengerShortcutMsgUrgency_Low;
	Msg.OnItemClicked = OpenFeatsBoard;
	Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Messages.AddItem(Msg);
	Msg.Label = m_strCareersLabel;
	Msg.Description = m_strCareersTooltip;
	Msg.OnItemClicked = OpenCareersBoard;
	Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Messages.AddItem(Msg);
}

/// #95: the leaderboards' entries, every player.
function OpenFeatsBoard(optional StateObjectReference Facility)
{
	OpenBoard(class'UR_UILeaderboard'.const.KIND_FEATS);
}

function OpenCareersBoard(optional StateObjectReference Facility)
{
	OpenBoard(class'UR_UILeaderboard'.const.KIND_CAREERS);
}

static function OpenBoard(int Kind)
{
	local UR_UILeaderboard Board;

	if (`HQPRES == none || `HQPRES.ScreenStack.HasInstanceOf(class'UR_UILeaderboard'))
		return;
	Board = `HQPRES.Spawn(class'UR_UILeaderboard', `HQPRES);
	Board.Kind = Kind;
	`HQPRES.ScreenStack.Push(Board, `HQPRES.Get2DMovie());
}

/// The entry's click: the black market's screen (buy, sell).
function OpenMarket(optional StateObjectReference Facility)
{
	if (`HQPRES == none || class'UR_Intents'.static.OpenMarketHere() == none)
		return;
	class'UR_Log'.static.Add("MarketShortcut: the black market opened from the Command shortcuts");
	`HQPRES.UIBlackMarket();
}

/// The entry in the Command list (automated test): its index, INDEX_NONE if absent.
function int EntryIndex()
{
	local UIAvengerShortcuts Shortcuts;

	Shortcuts = GetShortcuts();
	if (Shortcuts == none || Shortcuts.Categories.Length <= eUIAvengerShortcutCat_CommandersQuarters)
		return INDEX_NONE;
	return Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Messages.Find('Label', m_strLabel);
}

static function UIAvengerShortcuts GetShortcuts()
{
	return (`HQPRES != none && `HQPRES.m_kAvengerHUD != none) ? `HQPRES.m_kAvengerHUD.Shortcuts : none;
}
