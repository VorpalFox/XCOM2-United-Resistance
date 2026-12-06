//---------------------------------------------------------------------------------------
//  FILE:    UR_UIPersonnel_SoldierListItem.uc
//  PURPOSE: Replaces UIPersonnel_SoldierListItem, an entry of the soldier lists (barracks, armory, squad choice, covert
//           actions...; ModClassOverrides in XComEngine.ini: a list entry, not a screen, so no lookup by exact class to
//           break). Exactly the original, except in a co-op session: the right column's "---" in the player's colour.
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
	local int Slot;

	if (IsCoopSession())
	{
		// The player's colour, in the right column (the only text of the entry that keeps colours, and the list is on a
		// 3D plane: a panel of ours added to it is not shown; measured on screenshots, playtest 4): its "---" in the
		// player's colour, or a bar of that colour before its value.
		Slot = class'UR_Ownership'.static.OwnerSlotOf(UnitRef.ObjectID);
		OwnerText = class'UR_Players'.static.SlotHtmlColor(Slot);
		if (InStr(UnitStatusValue, "---") == 0)
			UnitStatusValue = "<font color='#" $ OwnerText $ "'>---</font>" $ Mid(UnitStatusValue, 3);
		else
			UnitStatusValue = "<font color='#" $ OwnerText $ "'>||</font> " $ UnitStatusValue;
	}
	else
	{
		OwnerText = "";
	}
	super.AS_UpdateDataSoldier(UnitName, UnitNickname, UnitRank, UnitRankPath, UnitClass, UnitClassPath, UnitStatus, UnitStatusValue,
		UnitLocation, UnitCountryFlagPath, bIsDisabled, bPromote, bPsiPromote, UnitMentalState, BondLevel);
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
