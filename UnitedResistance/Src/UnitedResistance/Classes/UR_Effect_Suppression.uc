//---------------------------------------------------------------------------------------
//  FILE:    UR_Effect_Suppression.uc
//  PURPOSE: Replaces X2Effect_Suppression (ModClassOverrides).
//           Solo rule during a co-op session (see UR_Session): the aim penalty depends on who
//           suppresses (SoldierTargetAimPenalty / AlienTargetAimPenalty), not the MP value.
//---------------------------------------------------------------------------------------

class UR_Effect_Suppression extends X2Effect_Suppression;

var config int SavedMultiplayerPenalty; // (config: only such defaults can change; never in an ini) (default) the game's MP penalty, kept while a session shows the solo one (SyncDescriptionValue)
var config bool bSavedMultiplayerPenalty;

/// The abilities' descriptions read the penalty through the game's text tag (X2AbilityTag, native: not replaceable),
/// which takes the MP value in a session (audit S3). Only that tag reads it there (GetToHitModifiers above uses the
/// solo values), so in a co-op session the MP value is set to the solo one; outside, it is the game's again.
static function SyncDescriptionValue()
{
	if (!default.bSavedMultiplayerPenalty)
	{
		default.SavedMultiplayerPenalty = class'X2Effect_Suppression'.default.MultiplayerTargetAimPenalty;
		default.bSavedMultiplayerPenalty = true;
	}
	class'X2Effect_Suppression'.default.MultiplayerTargetAimPenalty = class'UR_Session'.static.IsCoopSessionActive()
		? class'X2Effect_Suppression'.default.SoldierTargetAimPenalty : default.SavedMultiplayerPenalty;
}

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
