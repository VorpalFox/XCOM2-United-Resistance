//---------------------------------------------------------------------------------------
//  FILE:    UR_UISoldierBondConfirmScreen.uc
//  PURPOSE: The "BOND SOLDIERS" confirmation (ModClassOverride). In a co-op session, a first bond is confirmed by
//           the players of the two soldiers (UR_SoldierBonds), the host and the clients alike. Elsewhere, and for
//           the next bond levels (trained in a staff slot of the Avenger, the host's), the game's confirmation.
//---------------------------------------------------------------------------------------

class UR_UISoldierBondConfirmScreen extends UISoldierBondConfirmScreen;

function ConfirmClicked(UIButton Button)
{
	local SoldierBond BondData;

	Soldier1State.GetBondData(Soldier2State.GetReference(), BondData);
	if (UnitSlotState != none || BondData.BondLevel != 0 || !class'UR_UIPersonnel_SoldierListItem'.static.IsCoopSession())
	{
		super.ConfirmClicked(Button);
		return;
	}
	class'UR_SoldierBonds'.static.Confirm(Soldier1State.ObjectID, Soldier2State.ObjectID);
	CloseScreen();
}
