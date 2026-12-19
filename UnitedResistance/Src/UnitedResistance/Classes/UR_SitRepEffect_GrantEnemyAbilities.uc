//---------------------------------------------------------------------------------------
//  FILE:    UR_SitRepEffect_GrantEnemyAbilities.uc
//  PURPOSE: A sitrep effect giving its abilities to the enemies only (the aliens' and the Lost's teams), each unit as
//           it joins the mission (XComGameState_Unit.GatherUnitAbilitiesForInit), reinforcements included.
//---------------------------------------------------------------------------------------

class UR_SitRepEffect_GrantEnemyAbilities extends X2SitRepEffect_GrantAbilities;

function GetAbilitiesToGrant(XComGameState_Unit UnitState, out array<name> AbilityTemplates)
{
	AbilityTemplates.Length = 0;
	if (UnitState.GetTeam() == eTeam_Alien || UnitState.GetTeam() == eTeam_TheLost)
		AbilityTemplates = AbilityTemplateNames;
}
