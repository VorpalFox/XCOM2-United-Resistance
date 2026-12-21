//---------------------------------------------------------------------------------------
//  FILE:    UR_EnemyAbilities.uc
//  PURPOSE: The abilities the mod gives the enemies, passive, applied once as the unit joins the mission:
//           - UR_EnemyHPBonus (#96): the HP bonus of a campaign's enemies (sitrep UR_TougherEnemies), hidden;
//           - UR_Pincer (#123): the Pincer rule (sitrep UR_PincerRule, UR_Pincer), a debuff shown while it holds.
//---------------------------------------------------------------------------------------

class UR_EnemyAbilities extends X2Ability;

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;

	Templates.AddItem(EnemyHPBonus());
	Templates.AddItem(PincerRule());
	return Templates;
}

static function X2AbilityTemplate EnemyHPBonus()
{
	local X2AbilityTemplate Template;
	local UR_Effect_HPBonus Effect;

	`CREATE_X2ABILITY_TEMPLATE(Template, class'UR_BiggerMissions'.const.HP_BONUS_ABILITY);
	Template.IconImage = "img:///UILibrary_PerkIcons.UIPerk_standard";
	Template.AbilitySourceName = 'eAbilitySource_Standard';
	Template.eAbilityIconBehaviorHUD = eAbilityIconBehavior_NeverShow;
	Template.Hostility = eHostility_Neutral;
	Template.bIsPassive = true;
	Template.AbilityToHitCalc = default.DeadEye;
	Template.AbilityTargetStyle = default.SelfTarget;
	Template.AbilityTriggers.AddItem(default.UnitPostBeginPlayTrigger);

	Effect = new class'UR_Effect_HPBonus';
	Effect.EffectName = class'UR_BiggerMissions'.const.HP_BONUS_ABILITY;
	Effect.BuildPersistentEffect(1, true, false, false);
	Template.AddTargetEffect(Effect);

	Template.BuildNewGameStateFn = TypicalAbility_BuildGameState;
	// no visualization: nothing to see
	return Template;
}

static function X2AbilityTemplate PincerRule()
{
	local X2AbilityTemplate Template;
	local UR_Effect_Pincer Effect;

	`CREATE_X2ABILITY_TEMPLATE(Template, class'UR_Pincer'.const.PINCER_ABILITY);
	Template.IconImage = class'UR_Pincer'.const.PINCER_ICON;
	Template.AbilitySourceName = 'eAbilitySource_Standard';
	Template.eAbilityIconBehaviorHUD = eAbilityIconBehavior_NeverShow;
	Template.Hostility = eHostility_Neutral;
	Template.bIsPassive = true;
	Template.AbilityToHitCalc = default.DeadEye;
	Template.AbilityTargetStyle = default.SelfTarget;
	Template.AbilityTriggers.AddItem(default.UnitPostBeginPlayTrigger);

	Effect = new class'UR_Effect_Pincer';
	Effect.BuildPersistentEffect(1, true, false, false);
	// a debuff while the rule holds (UR_Effect_Pincer.IsEffectCurrentlyRelevant)
	Effect.SetDisplayInfo(ePerkBuff_Penalty, class'UR_Pincer'.default.m_strPincered, class'UR_Pincer'.default.m_strPincerHelp, class'UR_Pincer'.const.PINCER_ICON, true,, 'eAbilitySource_Debuff');
	Template.AddTargetEffect(Effect);

	Template.BuildNewGameStateFn = TypicalAbility_BuildGameState;
	return Template;
}
