//---------------------------------------------------------------------------------------
//  FILE:    UR_UIPersonnel_SoldierListItem.uc
//  PURPOSE: Replaces UIPersonnel_SoldierListItem, an entry of the soldier lists (barracks, armory, squad choice, covert
//           actions...; ModClassOverrides in XComEngine.ini: a list entry, not a screen, so no lookup by exact class to
//           break). Exactly the original, except in a co-op session: the player's name in its colour in the right column
//           (UR_Ownership.OwnerSlotOf, the colours of UR_Players).
//---------------------------------------------------------------------------------------

class UR_UIPersonnel_SoldierListItem extends UIPersonnel_SoldierListItem;

var string OwnerText; // (automated test) the player's name shown on the entry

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
		// The player's name, in its colour, in the right column (the game writes coloured text there; the name's field
		// shows no colour: measured on a screenshot, playtest 4): in place of its "---", or before its value.
		Slot = class'UR_Ownership'.static.OwnerSlotOf(UnitRef.ObjectID);
		OwnerText = "<font size='18' color='#" $ class'UR_Players'.static.SlotHtmlColor(Slot) $ "'>" $ Caps(Slot == class'UR_Players'.const.HOST_SLOT
			? class'UR_Players'.default.m_strHost : Repl(class'UR_Players'.default.m_strPlayer, "%N", string(Slot + 1))) $ "</font>";
		if (InStr(UnitStatusValue, "---") == 0)
			UnitStatusValue = OwnerText $ Mid(UnitStatusValue, 3);
		else
			UnitStatusValue = OwnerText $ " " $ UnitStatusValue;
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
