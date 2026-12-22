//---------------------------------------------------------------------------------------
//  FILE:    UR_UISquadSelect_ListItem.uc
//  PURPOSE: Replaces UISquadSelect_ListItem, a soldier's slot on the squad screen (ModClassOverrides in XComEngine.ini:
//           a list entry, not a screen; the game finds it by IsA). Exactly the original, except in a co-op session:
//           the soldier's name in its player's colour (playtest of 2026-12-05, C6), like the soldier lists. And always:
//           the focus of a slot whose buttons are all disabled (#96), and a faction emblem left on a slot (#130). On a
//           client's squad screen, the slot's soldier read in the history's HQ (#135).
//---------------------------------------------------------------------------------------

class UR_UISquadSelect_ListItem extends UISquadSelect_ListItem;

var bool bShowsSoldier; // the box drawn with a soldier (AS_SetFilled), not empty (the automated test compares it with the squad)

simulated function AS_SetEmpty(string label)
{
	bShowsSoldier = false;
	super.AS_SetEmpty(label);
}

simulated function AS_SetBlank(string label)
{
	bShowsSoldier = false;
	super.AS_SetBlank(label);
}

simulated function AS_SetFilled( string firstName, string lastName, string nickName,
								 string classIcon, string rankIcon, string editLabel, string dismissLabel,
								 string primaryWeaponLabel, string primaryWeaponDescription,
								 string heavyWeaponLabel, string heavyWeaponDescription,
								 string promoteLabel, bool isPsiPromote, string className )
{
	if (class'UR_UIPersonnel_SoldierListItem'.static.IsCoopSession() && GetUnitRef().ObjectID > 0)
		lastName = Recolor(lastName, class'UR_Players'.static.SlotHtmlColor(class'UR_Ownership'.static.OwnerSlotOf(GetUnitRef().ObjectID)));
	bShowsSoldier = true;
	super.AS_SetFilled(firstName, lastName, nickName, classIcon, rankIcon, editLabel, dismissLabel, primaryWeaponLabel,
		primaryWeaponDescription, heavyWeaponLabel, heavyWeaponDescription, promoteLabel, isPsiPromote, className);
}

/// #130: a faction hero's emblem stayed on a slot that showed another soldier. The game never clears it on an empty
/// slot, and the emblem's images load late (img:///), so one asked for just before the slot changed could land after the
/// clear. Cleared again on an empty slot, and once more shortly after, for any slot without a faction hero.
simulated function UpdateData(optional int Index = -1, optional bool bDisableEdit, optional bool bDisableDismiss, optional bool bDisableLoadout, optional array<EInventorySlot> CannotEditSlotsList)
{
	super.UpdateData(Index, bDisableEdit, bDisableDismiss, bDisableLoadout, CannotEditSlotsList);
	if (bDisabled || HasFactionHero())
		return;
	MC.FunctionVoid("clearUnitFactionIcon");
	SetTimer(0.5, false, nameof(ClearLateFactionIcon));
}

function ClearLateFactionIcon()
{
	if (!HasFactionHero())
		MC.FunctionVoid("clearUnitFactionIcon");
}

function bool HasFactionHero()
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(GetUnitRef().ObjectID));
	return Unit != none && Unit.GetResistanceFaction() != none;
}

/// #135: a co-op client's squad screen loses its HQ (XComHQ none: the game's pending copy, dropped as our changes are
/// the host's) in the middle of a redraw of its boxes, measured after the game's soldier list: every box after the first
/// was drawn empty. The client's squad is the history's HQ (UR_UISquadSelect.ApplyHostSquad): read there.
function StateObjectReference GetUnitRef()
{
	local XComGameState_HeadquartersXCom HQ;
	local StateObjectReference NoUnit;

	if (UR_UISquadSelect(Screen) == none || !class'UR_HQGame'.static.IsStrategyClient())
		return super.GetUnitRef();
	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	if (HQ == none || SlotIndex >= HQ.Squad.Length)
		return NoUnit;
	return HQ.Squad[SlotIndex];
}

/// The game's loop, bounded: it looked for an enabled button forever, and a co-op client's locked slot has none (edit,
/// dismiss and loadout disabled, no soldier to promote or bond). The focus refresh of the selected slot (DelayedRefreshFocus,
/// a timer) then hung the game at READY or at the departure (#96, 8 slots: found in a dump of a frozen client).
simulated function ShiftButtonFocus(bool bDownward)
{
	local int Tries;

	HandleButtonFocus(m_eActiveButton, false);
	do
	{
		m_eActiveButton = ESquadSelectButton(LoopButtonIndex(int(m_eActiveButton), bDownward, ESquadSelectButton.EnumCount));
		++Tries;
	}
	until (!IsActiveButtonDisabled() || Tries > ESquadSelectButton.EnumCount);
	if (Tries > ESquadSelectButton.EnumCount)
		return; // every button disabled: no button focused
	HandleButtonFocus(m_eActiveButton, true);
}

/// The game's coloured text (UIUtilities_Text.GetColoredText: <font ... color='#RRGGBB'>) in another colour; plain text
/// gets a colour.
static function string Recolor(string Text, string HtmlColor)
{
	local int Pos;

	Pos = InStr(Text, "color='#");
	if (Pos == INDEX_NONE)
		return "<font color='#" $ HtmlColor $ "'>" $ Text $ "</font>";
	return Left(Text, Pos + 8) $ HtmlColor $ Mid(Text, Pos + 14);
}
