//---------------------------------------------------------------------------------------
//  FILE:    UR_Effect_Suppression.uc
//  PURPOSE: Replaces X2Effect_Suppression (ModClassOverrides).
//           Solo rule during a co-op session (see UR_Session): the aim penalty depends on who
//           suppresses (SoldierTargetAimPenalty / AlienTargetAimPenalty), not the MP value.
//---------------------------------------------------------------------------------------

class UR_Effect_Suppression extends X2Effect_Suppression;

function GetToHitModifiers(XComGameState_Effect EffectState, XComGameState_Unit Attacker, XComGameState_Unit Target, XComGameState_Ability AbilityState, class<X2AbilityToHitCalc> ToHitType, bool bMelee, bool bFlanking, bool bIndirectFire, out array<ShotModifierInfo> ShotModifiers)
{
	local ShotModifierInfo ShotMod;

	if (!class'UR_Session'.static.IsCoopSessionActive())
	{
		super.GetToHitModifiers(EffectState, Attacker, Target, AbilityState, ToHitType, bMelee, bFlanking, bIndirectFire, ShotModifiers);
		return;
	}

	// Solo version of the base class (without the IsMultiplayerGame test).
	if (!bIndirectFire)
	{
		ShotMod.ModType = eHit_Success;
		if (Attacker.GetTeam() != eTeam_XCom)
			ShotMod.Value = default.SoldierTargetAimPenalty;
		else
			ShotMod.Value = default.AlienTargetAimPenalty;
		ShotMod.Reason = FriendlyName;
		ShotModifiers.AddItem(ShotMod);
	}
}
