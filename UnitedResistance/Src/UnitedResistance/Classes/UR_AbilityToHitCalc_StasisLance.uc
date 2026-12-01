//---------------------------------------------------------------------------------------
//  FILE:    UR_AbilityToHitCalc_StasisLance.uc
//  PURPOSE: Replaces X2AbilityToHitCalc_StasisLance (skulljack...) (ModClassOverrides).
//           In MP the base chance is never added, so the hit chance is 0 (skulljack always fails,
//           except on the forced targets). Solo rule during a co-op session (see UR_Session).
//---------------------------------------------------------------------------------------

class UR_AbilityToHitCalc_StasisLance extends X2AbilityToHitCalc_StasisLance;

protected function int GetHitChance(XComGameState_Ability kAbility, AvailableTarget kTarget, optional out ShotBreakdown m_ShotBreakdown, optional bool bDebugLog = false)
{
	local XComGameState_Unit TargetUnit;
	local ShotBreakdown EmptyShotBreakdown;

	if (!class'UR_Session'.static.IsCoopSessionActive())
		return super.GetHitChance(kAbility, kTarget, m_ShotBreakdown, bDebugLog);

	// Solo version of the base class (without the IsMultiplayerGame test).
	TargetUnit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(kTarget.PrimaryTarget.ObjectID));
	m_ShotBreakdown = EmptyShotBreakdown;
	if (TargetUnit != none)
	{
		AddModifier(default.BASE_CHANCE, class'XLocalizedData'.default.BaseChance, m_ShotBreakdown, eHit_Success, bDebugLog);
		FinalizeHitChance(m_ShotBreakdown, bDebugLog);
	}
	return m_ShotBreakdown.FinalHitChance;
}
