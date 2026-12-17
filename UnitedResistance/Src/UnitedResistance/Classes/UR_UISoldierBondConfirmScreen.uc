//---------------------------------------------------------------------------------------
//  FILE:    UR_UISoldierBondConfirmScreen.uc
//  PURPOSE: The "BOND SOLDIERS" confirmation (ModClassOverride). In a co-op session, a first bond is confirmed by
//           the players of the two soldiers (UR_SoldierBonds), the host and the clients alike. Elsewhere, and for
//           the next bond levels, trained in a slot of the training center: in a co-op session, as each player's own
//           soldiers in a slot (#104, UR_Intents.SoldierSlotAction: a client's intent; two players' soldiers, both ask).
//           Elsewhere, the game's confirmation.
//           #117: opened by itself for another player's bond (UR_SoldierBonds.OpenConfirmation): its cancel declines it.
//---------------------------------------------------------------------------------------

class UR_UISoldierBondConfirmScreen extends UISoldierBondConfirmScreen;

var bool bAskedBy; // #117: opened for another player's bond, not by our click

simulated function Cancel()
{
	if (bAskedBy && UnitSlotState == none)
	{
		class'UR_Log'.static.Add("SoldierBonds: we decline the bond " $ Soldier1State.ObjectID $ " - " $ Soldier2State.ObjectID);
		class'UR_SoldierBonds'.static.SayNo(Soldier1State.ObjectID, Soldier2State.ObjectID);
	}
	super.Cancel();
}

function ConfirmClicked(UIButton Button)
{
	local SoldierBond BondData;

	Soldier1State.GetBondData(Soldier2State.GetReference(), BondData);
	// #104: the host's own two soldiers stay the game's
	if (UnitSlotState != none && BondData.BondLevel != 0 && class'UR_UIPersonnel_SoldierListItem'.static.IsCoopSession()
		&& (class'UR_StrategyClientListener'.static.IsStrategyClient() || !class'UR_StrategyClientListener'.static.IsOwnSoldier(Soldier1State.ObjectID)
		|| !class'UR_StrategyClientListener'.static.IsOwnSoldier(Soldier2State.ObjectID)))
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("StrategyUI_Staff_Assign");
		class'UR_Intents'.static.SoldierSlotAction(class'UR_Intents'.const.VERB_ASSIGN, UnitSlotState.ObjectID, Soldier1State.ObjectID $ ":" $ Soldier2State.ObjectID);
		CloseScreen();
		return;
	}
	if (UnitSlotState != none || BondData.BondLevel != 0 || !class'UR_UIPersonnel_SoldierListItem'.static.IsCoopSession())
	{
		super.ConfirmClicked(Button);
		return;
	}
	// (closed first: the bond formed at once closes the pair's confirmation, UR_SoldierBonds.CloseConfirmation)
	CloseScreen();
	class'UR_SoldierBonds'.static.Confirm(Soldier1State.ObjectID, Soldier2State.ObjectID);
}
