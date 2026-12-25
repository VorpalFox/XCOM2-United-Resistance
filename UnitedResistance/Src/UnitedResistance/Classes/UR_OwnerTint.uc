//---------------------------------------------------------------------------------------
//  FILE:    UR_OwnerTint.uc
//  PURPOSE: The player's colour on an entry of the soldier lists (barracks, armory, squad choice, covert actions...) in a
//           co-op session: an invisible panel added to the entry, which tints its background. From outside the entry's
//           class, so that another mod can replace it (#28; it was a class override of ours, which hid the mod's).
//---------------------------------------------------------------------------------------

class UR_OwnerTint extends UIPanel;

var string OwnerText; // the player's colour on the entry (RRGGBB; "" not tinted)

/// Host and clients, every 0.25 s and as a screen opens: every soldier entry of a list in its player's colour.
static function UpdateList(UIPersonnel Personnel)
{
	local UIPersonnel_SoldierListItem Item;
	local int Idx;

	if (Personnel.m_kList == none)
		return;
	for (Idx = 0; Idx < Personnel.m_kList.ItemCount; ++Idx)
	{
		Item = UIPersonnel_SoldierListItem(Personnel.m_kList.GetItem(Idx));
		if (Item != none)
			UpdateItem(Item);
	}
}

static function UpdateItem(UIPersonnel_SoldierListItem Item)
{
	local UR_OwnerTint Tint;
	local string Colour;

	Colour = class'UR_Players'.static.SlotHtmlColor(class'UR_Ownership'.static.OwnerSlotOf(Item.UnitRef.ObjectID));
	Tint = FindTint(Item);
	if (Tint == none)
	{
		if (class'UR_ModCompat'.static.IsModClass(Item.Class))
			class'UR_ModCompat'.static.Note("mod soldier list entry, kept: " $ PathName(Item.Class));
		Tint = Item.Spawn(class'UR_OwnerTint', Item);
		Tint.InitPanel();
	}
	if (Tint.OwnerText == Colour)
		return;
	Tint.OwnerText = Colour;
	Tint.Apply();
}

static function UR_OwnerTint FindTint(UIPanel Item)
{
	local UIPanel Child;

	foreach Item.ChildPanels(Child)
	{
		if (UR_OwnerTint(Child) != none)
			return UR_OwnerTint(Child);
	}
	return none;
}

/// The entry's background ("bg" in its Flash symbol: found by trying on screenshots, playtest 4) tinted with the player's
/// colour, mixed with the dark background of the game (30 %): the texts stay readable. Again when the entry gets or
/// loses the focus (the game may draw its background again then; the entry passes it to its panels). The selected entry,
/// whose texts the game turns black, mixes it with the game's light selection colour instead (#21: it was as dark as the
/// others).
simulated function Apply()
{
	if (OwnerText == "")
		return;
	if (ParentPanel.bIsFocused)
		ParentPanel.MC.ChildFunctionString("bg", "setColor", MixColour(OwnerText, class'UIUtilities_Colors'.const.HILITE_HTML_COLOR, 0.35));
	else
		ParentPanel.MC.ChildFunctionString("bg", "setColor", MixColour(OwnerText, "0E1719", 0.30));
}

simulated function OnReceiveFocus()
{
	super.OnReceiveFocus();
	Apply();
}

simulated function OnLoseFocus()
{
	super.OnLoseFocus();
	Apply();
}

/// RRGGBB: BaseColour mixed with Part of Colour.
static function string MixColour(string Colour, string BaseColour, float Part)
{
	local string Mixed, Digits;
	local int Channel, Value;

	Digits = "0123456789ABCDEF";
	for (Channel = 0; Channel < 3; ++Channel)
	{
		Value = int(float(class'UR_Ownership'.static.ParseHex(Mid(Colour, Channel * 2, 2))) * Part
			+ float(class'UR_Ownership'.static.ParseHex(Mid(BaseColour, Channel * 2, 2))) * (1.0 - Part));
		Value = Clamp(Value, 0, 255);
		Mixed $= Mid(Digits, Value / 16, 1) $ Mid(Digits, Value % 16, 1);
	}
	return Mixed;
}

defaultproperties
{
	bIsNavigable = false
	bAnimateOnInit = false
}
