//---------------------------------------------------------------------------------------
//  FILE:    UR_HostRuleset.uc
//  PURPOSE: Replaces X2TacticalGameRuleset, the solo tactical ruleset, i.e. the host's
//           (ModClassOverrides in XComEngine.ini). Behaves exactly like the original, except:
//           - InitializeUnitAbilities: units spawned during the mission (reinforcements, the Chosen,
//             hatchlings, the Lost...) skip the abilities not available in MP when
//             IsMultiPlayerGame() is true, which it is while hosting (see UR_Session). During a
//             co-op session, initialize them like the solo game.
//           The game calls it through the ruleset instance (`TACTICALRULES.InitializeUnitAbilities),
//           so this static override is used. Exact class only: the MP ruleset (UR_ClientRuleset) is
//           not affected.
//           (dev) Starts the automated test's runner on the map at once (UR_AutoTestListener.EnsureRunner).
//---------------------------------------------------------------------------------------

class UR_HostRuleset extends X2TacticalGameRuleset;

simulated event PostBeginPlay()
{
	super.PostBeginPlay();
	class'UR_AutoTestListener'.static.EnsureRunner("the host's ruleset"); // does nothing unless the automated test runs
}

static simulated function InitializeUnitAbilities(XComGameState NewGameState, XComGameState_Unit NewUnit)
{
	local XComGameState_Player PlayerState;
	local array<AbilitySetupData> AbilityData;
	local X2AbilityTemplate AbilityTemplate;
	local int Idx;

	if (!class'UR_Session'.static.IsCoopHostActive())
	{
		super.InitializeUnitAbilities(NewGameState, NewUnit);
		return;
	}

	// Solo version of the base class (without the "not available in multiplayer" filter).
	PlayerState = XComGameState_Player(`XCOMHISTORY.GetGameStateForObjectID(NewUnit.ControllingPlayer.ObjectID));
	AbilityData = NewUnit.GatherUnitAbilitiesForInit(NewGameState, PlayerState);
	for (Idx = 0; Idx < AbilityData.Length; ++Idx)
	{
		AbilityTemplate = AbilityData[Idx].Template;
		if (!AbilityTemplate.IsTemplateAvailableToAnyArea(AbilityTemplate.BITFIELD_GAMEAREA_Tactical))
		{
			`log("UR_HostRuleset: ability " $ AbilityTemplate.DataName $ " is not available in tactical",, 'UnitedResistance');
			continue;
		}
		InitAbilityForUnit(AbilityTemplate, NewUnit, NewGameState, AbilityData[Idx].SourceWeaponRef, AbilityData[Idx].SourceAmmoRef);
	}
}
