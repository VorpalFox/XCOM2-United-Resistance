//---------------------------------------------------------------------------------------
//  FILE:    UR_SitRepEffects.uc
//  PURPOSE: The effects of the mod's sitreps (UR_SitReps, #96).
//---------------------------------------------------------------------------------------

class UR_SitRepEffects extends X2SitRepEffect;

const SQUAD_PLUS_1_EFFECT = 'UR_SquadSizePlus1Effect';
const SQUAD_PLUS_2_EFFECT = 'UR_SquadSizePlus2Effect';
const TOUGHER_ENEMIES_EFFECT = 'UR_TougherEnemiesEffect';

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;

	Templates.AddItem(SquadSizeEffect(SQUAD_PLUS_1_EFFECT, 1));
	Templates.AddItem(SquadSizeEffect(SQUAD_PLUS_2_EFFECT, 2));
	Templates.AddItem(TougherEnemiesEffect());
	return Templates;
}

/// Read by GetMaxSoldiersAllowedOnMission from the mission's sitreps.
static function X2SitRepEffectTemplate SquadSizeEffect(name TemplateName, int Adjustment)
{
	local X2SitRepEffect_SquadSize Template;

	`CREATE_X2TEMPLATE(class'X2SitRepEffect_SquadSize', Template, TemplateName);
	Template.SquadSizeAdjustment = Adjustment;
	return Template;
}

static function X2SitRepEffectTemplate TougherEnemiesEffect()
{
	local UR_SitRepEffect_GrantEnemyAbilities Template;

	`CREATE_X2TEMPLATE(class'UR_SitRepEffect_GrantEnemyAbilities', Template, TOUGHER_ENEMIES_EFFECT);
	Template.AbilityTemplateNames.AddItem(class'UR_BiggerMissions'.const.HP_BONUS_ABILITY);
	return Template;
}
