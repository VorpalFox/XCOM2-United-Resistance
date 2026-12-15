//---------------------------------------------------------------------------------------
//  FILE:    UR_UIPersonnel_DropDown.uc
//  PURPOSE: #104, a staff slot's drop-down list (ModClassOverride). In a co-op session on the Avenger (the host and the
//           clients), a soldier slot lists only our own soldiers (a pair of the bond training: one of the two ours):
//           each player puts its own soldiers (UR_Intents.SoldierSlot). Elsewhere, and in the engineers' and
//           scientists' slots, the game's list.
//---------------------------------------------------------------------------------------

class UR_UIPersonnel_DropDown extends UIPersonnel_DropDown;

simulated function UpdateData()
{
	local XComGameState_StaffSlot Slot;

	super.UpdateData();
	Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(SlotRef.ObjectID));
	if (Slot == none || !Slot.IsSoldierSlot() || !class'UR_UIPersonnel_SoldierListItem'.static.IsCoopSession())
		return;
	KeepOwnSoldiers(m_staff);
}

/// The entries of our own soldiers (the slot's "empty" entry, no unit, kept: its click is the slot's).
static function KeepOwnSoldiers(out array<StaffUnitInfo> Staff)
{
	local int Idx;

	for (Idx = Staff.Length - 1; Idx >= 0; --Idx)
	{
		if (Staff[Idx].UnitRef.ObjectID == 0 || class'UR_StrategyClientListener'.static.IsOwnSoldier(Staff[Idx].UnitRef.ObjectID)
			|| (Staff[Idx].PairUnitRef.ObjectID > 0 && class'UR_StrategyClientListener'.static.IsOwnSoldier(Staff[Idx].PairUnitRef.ObjectID)))
			continue;
		Staff.Remove(Idx, 1);
	}
}
