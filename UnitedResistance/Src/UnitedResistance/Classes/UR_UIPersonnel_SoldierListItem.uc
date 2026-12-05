//---------------------------------------------------------------------------------------
//  FILE:    UR_UIPersonnel_SoldierListItem.uc
//  PURPOSE: Replaces UIPersonnel_SoldierListItem, an entry of the soldier lists (barracks, armory, squad choice, covert
//           actions...; ModClassOverrides in XComEngine.ini: a list entry, not a screen, so no lookup by exact class to
//           break). Exactly the original, except in a co-op session: the soldier's name in its player's colour
//           (UR_Ownership.OwnerSlotOf, the colours of UR_Players).
//---------------------------------------------------------------------------------------

class UR_UIPersonnel_SoldierListItem extends UIPersonnel_SoldierListItem;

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
	if (IsCoopSession())
		UnitName = class'UR_Players'.static.ColorForSlot(UnitName, class'UR_Ownership'.static.OwnerSlotOf(UnitRef.ObjectID));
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
