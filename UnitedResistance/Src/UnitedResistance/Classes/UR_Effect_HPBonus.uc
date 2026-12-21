//---------------------------------------------------------------------------------------
//  FILE:    UR_Effect_HPBonus.uc
//  PURPOSE: The enemies' HP bonus (#96, UR_BiggerMissions.HPBonusPercent) with random rounding: the fraction is the
//           chance of one more HP (4 HP x 1.1 = 4.4: 40% chance of 5), so +10% on average even for 3-4 HP enemies.
//           Rolled with the game's synced random, on the host (or solo); the players get the HP with the history.
//---------------------------------------------------------------------------------------

class UR_Effect_HPBonus extends X2Effect_ModifyStats;

simulated protected function OnEffectAdded(const out EffectAppliedData ApplyEffectParameters, XComGameState_BaseObject kNewTargetState, XComGameState NewGameState, XComGameState_Effect NewEffectState)
{
	local XComGameState_Unit Unit;
	local StatChange Change;
	local float Exact;
	local int Bonus;

	Unit = XComGameState_Unit(kNewTargetState);
	if (Unit != none)
	{
		Exact = Unit.GetMaxStat(eStat_HP) * class'UR_BiggerMissions'.default.HPBonusPercent / 100.0;
		Bonus = FFloor(Exact);
		if (`SYNC_FRAND_STATIC() < Exact - Bonus)
			++Bonus;
	}
	Change.StatType = eStat_HP;
	Change.StatAmount = Bonus;
	Change.ModOp = MODOP_Addition;
	NewEffectState.StatChanges.AddItem(Change);
	super.OnEffectAdded(ApplyEffectParameters, kNewTargetState, NewGameState, NewEffectState);
}
