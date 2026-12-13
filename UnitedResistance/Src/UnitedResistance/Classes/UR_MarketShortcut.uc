//---------------------------------------------------------------------------------------
//  FILE:    UR_MarketShortcut.uc
//  PURPOSE: 3.0: the black market in the Avenger's Command shortcuts (UIAvengerShortcuts), while the Avenger is at the
//           open black market: its screen without the Geoscape, for the host and the players (their purchases and sales
//           are intents, UR_StrategyClientListener). The game rebuilds the shortcuts often (UpdateCategories): the entry
//           is put back every frame (UR_StrategyMarker), last in its list.
//---------------------------------------------------------------------------------------

class UR_MarketShortcut extends Object;

var localized string m_strLabel;
var localized string m_strTooltip;

/// Every frame in strategy: the entry there while the market is open here, not otherwise.
function Tick()
{
	local UIAvengerShortcuts Shortcuts;
	local int Idx;
	local bool bWanted;

	Shortcuts = GetShortcuts();
	if (Shortcuts == none || Shortcuts.Categories.Length <= eUIAvengerShortcutCat_CommandersQuarters)
		return;
	bWanted = class'UR_Intents'.static.OpenMarketHere() != none;
	Idx = Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Messages.Find('Label', m_strLabel);
	if (bWanted && Idx == INDEX_NONE)
		AddEntry(Shortcuts);
	else if (!bWanted && Idx != INDEX_NONE)
		Shortcuts.Categories[eUIAvengerShortcutCat_CommandersQuarters].Messages.Remove(Idx, 1);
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
