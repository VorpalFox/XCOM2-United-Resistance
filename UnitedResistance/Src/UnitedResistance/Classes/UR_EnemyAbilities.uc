//---------------------------------------------------------------------------------------
//  FILE:    UR_EnemyAbilities.uc
//  PURPOSE: The abilities the mod gives the enemies (#96): UR_EnemyHPBonus, the HP bonus of a campaign's enemies
//           (sitrep UR_TougherEnemies). Passive, hidden, applied once as the unit joins the mission.
//---------------------------------------------------------------------------------------

class UR_EnemyAbilities extends X2Ability;

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;

	Templates.AddItem(EnemyHPBonus());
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
