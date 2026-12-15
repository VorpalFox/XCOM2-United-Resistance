//---------------------------------------------------------------------------------------
//  FILE:    UR_UIPersonnel_SoldierListItem.uc
//  PURPOSE: Replaces UIPersonnel_SoldierListItem, an entry of the soldier lists (barracks, armory, squad choice, covert
//           actions...; ModClassOverrides in XComEngine.ini: a list entry, not a screen, so no lookup by exact class to
//           break). Exactly the original, except in a co-op session: its background tinted with the player's colour.
//---------------------------------------------------------------------------------------

class UR_UIPersonnel_SoldierListItem extends UIPersonnel_SoldierListItem;

var string OwnerText; // the player's colour on the entry (RRGGBB; "" outside a session)

simulated function AS_UpdateDataSoldier(string UnitName,
								 string UnitNickname,
								 string UnitRank,
								 string UnitRankPath,
								 string UnitClass,
								 string UnitClassPath,
								 string UnitStatus,
								 string UnitStatusValue,
								 string UnitLocation,
								 string UnitCountryFlagPath,
								 bool bIsDisabled,
								 bool bPromote,
								 bool bPsiPromote,
								 string UnitMentalState,
								 int BondLevel)
{
	super.AS_UpdateDataSoldier(UnitName, UnitNickname, UnitRank, UnitRankPath, UnitClass, UnitClassPath, UnitStatus, UnitStatusValue,
		UnitLocation, UnitCountryFlagPath, bIsDisabled, bPromote, bPsiPromote, UnitMentalState, BondLevel);
	OwnerText = IsCoopSession() ? class'UR_Players'.static.SlotHtmlColor(class'UR_Ownership'.static.OwnerSlotOf(UnitRef.ObjectID)) : "";
	ApplyOwnerTint();
}

/// The entry's background ("bg" in its Flash symbol: found by trying on screenshots, playtest 4) tinted with the player's
/// colour, mixed with the dark background of the game (30 %): the texts stay readable. Again when the entry gets or
/// loses the focus (the game may draw its background again then). The selected entry, whose texts the game turns
/// black, mixes it with the game's light selection colour instead (#21: it was as dark as the others).
simulated function ApplyOwnerTint()
{
	if (OwnerText == "")
		return;
	if (bIsFocused)
		MC.ChildFunctionString("bg", "setColor", MixColour(OwnerText, class'UIUtilities_Colors'.const.HILITE_HTML_COLOR, 0.35));
	else
		MC.ChildFunctionString("bg", "setColor", MixColour(OwnerText, "0E1719", 0.30));
}

simulated function OnReceiveFocus()
{
	super.OnReceiveFocus();
	ApplyOwnerTint();
}

simulated function OnLoseFocus()
{
	super.OnLoseFocus();
	ApplyOwnerTint();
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

/// A co-op session with players on the Avenger: on a client on the host's Avenger, or the host with clients.
static function bool IsCoopSession()
{
	local UR_NetSpike Spike;
	local int Slot;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return false;
	if (Spike.bIsStrategyClient)
		return true;
	if (!Spike.bHostingServer)
		return false;
	for (Slot = 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (class'UR_Ownership'.static.IsAssignableSlot(Slot))
			return true;
	}
	return false;
}
