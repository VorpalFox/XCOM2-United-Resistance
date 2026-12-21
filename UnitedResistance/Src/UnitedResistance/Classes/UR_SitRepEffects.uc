//---------------------------------------------------------------------------------------
//  FILE:    UR_SitRepEffects.uc
//  PURPOSE: The effects of the mod's sitreps (UR_SitReps, #96, #123).
//---------------------------------------------------------------------------------------

class UR_SitRepEffects extends X2SitRepEffect;

const SQUAD_PLUS_1_EFFECT = 'UR_SquadSizePlus1Effect';
const SQUAD_PLUS_2_EFFECT = 'UR_SquadSizePlus2Effect';
const TOUGHER_ENEMIES_EFFECT = 'UR_TougherEnemiesEffect';
const PINCER_EFFECT = 'UR_PincerRuleEffect';

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;

	Templates.AddItem(SquadSizeEffect(SQUAD_PLUS_1_EFFECT, 1));
	Templates.AddItem(SquadSizeEffect(SQUAD_PLUS_2_EFFECT, 2));
	Templates.AddItem(EnemyAbilitiesEffect(TOUGHER_ENEMIES_EFFECT, class'UR_BiggerMissions'.const.HP_BONUS_ABILITY));
	Templates.AddItem(EnemyAbilitiesEffect(PINCER_EFFECT, class'UR_Pincer'.const.PINCER_ABILITY));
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

static function X2SitRepEffectTemplate EnemyAbilitiesEffect(name TemplateName, name AbilityName)
{
	local UR_SitRepEffect_GrantEnemyAbilities Template;

	`CREATE_X2TEMPLATE(class'UR_SitRepEffect_GrantEnemyAbilities', Template, TemplateName);
	Template.AbilityTemplateNames.AddItem(AbilityName);
	return Template;
}
