//---------------------------------------------------------------------------------------
//  FILE:    UR_AbilityToHitCalc_StandardAim.uc
//  PURPOSE: Replaces X2AbilityToHitCalc_StandardAim (ModClassOverrides in XComEngine.ini).
//           Solo rule during a co-op session (see UR_Session): the flanking crit bonus is the
//           shooter's eFlankingCritChance stat, not the fixed MP_FLANKING_CRIT_BONUS.
//           Only the flanking crit modifier is changed: GetHitChance remembers the shooter, and
//           AddModifier swaps the value of that one modifier.
//           #126 (FinalizeHitChance).
//---------------------------------------------------------------------------------------

class UR_AbilityToHitCalc_StandardAim extends X2AbilityToHitCalc_StandardAim;

const PING_AIM = 2; // #126

var private XComGameState_Unit CoopShooter; // set only during GetHitChance, in a co-op session
var private int PingAim;                     // the same, #126

/// Copy of a base game object (see X2DownloadableContentInfo_UnitedResistance.PatchStandardAimTemplates):
/// every per-instance field of X2AbilityToHitCalc and X2AbilityToHitCalc_StandardAim. The config
/// values are class defaults, inherited from the base class.
static function UR_AbilityToHitCalc_StandardAim CopyFrom(X2AbilityToHitCalc_StandardAim Original)
{
	local UR_AbilityToHitCalc_StandardAim Copy;

	Copy = new class'UR_AbilityToHitCalc_StandardAim';
	Copy.HitModifiers = Original.HitModifiers;
	Copy.bIndirectFire = Original.bIndirectFire;
	Copy.bMeleeAttack = Original.bMeleeAttack;
	Copy.bReactionFire = Original.bReactionFire;
	Copy.bAllowCrit = Original.bAllowCrit;
	Copy.bHitsAreCrits = Original.bHitsAreCrits;
	Copy.bMultiTargetOnly = Original.bMultiTargetOnly;
	Copy.bOnlyMultiHitWithSuccess = Original.bOnlyMultiHitWithSuccess;
	Copy.bGuaranteedHit = Original.bGuaranteedHit;
	Copy.bIgnoreCoverBonus = Original.bIgnoreCoverBonus;
	Copy.FinalMultiplier = Original.FinalMultiplier;
	Copy.BuiltInHitMod = Original.BuiltInHitMod;
	Copy.BuiltInCritMod = Original.BuiltInCritMod;
	return Copy;
}

protected function int GetHitChance(XComGameState_Ability kAbility, AvailableTarget kTarget, optional out ShotBreakdown m_ShotBreakdown, optional bool bDebugLog = false)
{
	local int Result;

	CoopShooter = none;
	PingAim = 0;
	if (class'UR_Session'.static.IsCoopSessionActive() && kAbility != none)
		CoopShooter = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(kAbility.OwnerStateObject.ObjectID));
	if (CoopShooter != none && class'UR_Pings'.static.IsPingedByOther(kTarget.PrimaryTarget.ObjectID, class'UR_Ownership'.static.GetOwner(CoopShooter.ObjectID)))
		PingAim = PING_AIM;
	Result = super.GetHitChance(kAbility, kTarget, m_ShotBreakdown, bDebugLog);
	CoopShooter = none;
	PingAim = 0;
	return Result;
}

/// #126: straight into the result, no line of its own.
protected function FinalizeHitChance(out ShotBreakdown m_ShotBreakdown, bool bDebugLog = false)
{
	if (PingAim != 0)
		m_ShotBreakdown.ResultTable[eHit_Success] += PingAim;
	super.FinalizeHitChance(m_ShotBreakdown, bDebugLog);
}

protected function AddModifier(const int ModValue, const string ModReason, out ShotBreakdown m_ShotBreakdown, EAbilityHitResult ModType = eHit_Success, bool bDebugLog = false)
{
	if (CoopShooter != none && ModType == eHit_Crit && ModReason == class'XLocalizedData'.default.FlankingCritBonus)
	{
		// solo rule: the shooter's flanking crit stat
		super.AddModifier(int(CoopShooter.GetCurrentStat(eStat_FlankingCritChance)), ModReason, m_ShotBreakdown, ModType, bDebugLog);
		return;
	}
	super.AddModifier(ModValue, ModReason, m_ShotBreakdown, ModType, bDebugLog);
}
