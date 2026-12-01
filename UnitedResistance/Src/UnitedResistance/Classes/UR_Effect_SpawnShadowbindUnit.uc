//---------------------------------------------------------------------------------------
//  FILE:    UR_Effect_SpawnShadowbindUnit.uc
//  PURPOSE: Replaces X2Effect_SpawnShadowbindUnit (Spectre's Shadowbind) (ModClassOverrides).
//           In MP the shadow unit loses its action points on the turn it appears. Solo rule during
//           a co-op session (see UR_Session): keep them.
//---------------------------------------------------------------------------------------

class UR_Effect_SpawnShadowbindUnit extends X2Effect_SpawnShadowbindUnit;

function OnSpawnComplete(const out EffectAppliedData ApplyEffectParameters, StateObjectReference NewUnitRef, XComGameState NewGameState, XComGameState_Effect NewEffectState)
{
	local XComGameState_Unit ShadowUnit;
	local array<name> ActionPointsBefore;
	local bool bRestore;

	bRestore = class'UR_Session'.static.IsCoopSessionActive();
	if (bRestore)
	{
		ShadowUnit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', NewUnitRef.ObjectID));
		ActionPointsBefore = ShadowUnit.ActionPoints;
	}

	super.OnSpawnComplete(ApplyEffectParameters, NewUnitRef, NewGameState, NewEffectState);

	if (bRestore)
	{
		ShadowUnit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', NewUnitRef.ObjectID));
		ShadowUnit.ActionPoints = ActionPointsBefore; // solo: the base class only clears them in MP
	}
}
