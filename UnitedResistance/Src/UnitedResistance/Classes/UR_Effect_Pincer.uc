//---------------------------------------------------------------------------------------
//  FILE:    UR_Effect_Pincer.uc
//  PURPOSE: #123, the Pincer rule on an enemy (UR_Pincer): XCOM's attacks on it deal more base damage while it is
//           Pincered (shown in the damage's message), and a debuff on its flag and in its effects while the rule holds.
//---------------------------------------------------------------------------------------

class UR_Effect_Pincer extends X2Effect_Persistent;

function int GetBaseDefendingDamageModifier(XComGameState_Effect EffectState, XComGameState_Unit Attacker, Damageable TargetDamageable, XComGameState_Ability AbilityState, const out EffectAppliedData AppliedData, const int BaseDamage, X2Effect_ApplyWeaponDamage WeaponDamageEffect, optional XComGameState NewGameState)
{
	local XComGameState_Unit Enemy;
	local int Bonus;

	if (Attacker == none || Attacker.GetTeam() != eTeam_XCom || WeaponDamageEffect == none || BaseDamage <= 0)
		return 0;
	// (the history's state: the positions before this attack)
	Enemy = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(EffectState.ApplyEffectParameters.TargetStateObjectRef.ObjectID));
	if (!class'UR_Pincer'.static.IsPincered(Enemy))
		return 0;
	Bonus = class'UR_Pincer'.static.DamageBonus(BaseDamage, NewGameState == none);
	if (NewGameState != none)
		class'UR_Log'.static.Add("Pincer: unit " $ Enemy.ObjectID $ " hit by " $ Attacker.ObjectID $ ", base damage " $ BaseDamage $ " +" $ Bonus);
	return Bonus;
}

function bool IsEffectCurrentlyRelevant(XComGameState_Effect EffectGameState, XComGameState_Unit TargetUnit)
{
	return class'UR_Pincer'.static.IsPincered(TargetUnit);
}

defaultproperties
{
	EffectName = "UR_Pincer"
	DuplicateResponse = eDupe_Ignore
	bDisplayInSpecialDamageMessageUI = true
}
