//---------------------------------------------------------------------------------------
//  FILE:    UR_SitReps.uc
//  PURPOSE: The mod's sitreps (#96, UR_BiggerMissions), all hidden (bExcludeFromStrategy: never drawn at random, not
//           listed on the mission screens nor in the mission) and added by code:
//           - UR_SquadSizePlus1 / UR_SquadSizePlus2: Squad Size 0 or III / 0 and III bought, one or two more soldiers;
//           - UR_TougherEnemies: the enemies' HP bonus, every mission of a campaign;
//           - UR_PincerRule (#123): the Pincer rule on the enemies, every mission of a campaign (UR_Pincer).
//---------------------------------------------------------------------------------------

class UR_SitReps extends X2SitRep;

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;

	Templates.AddItem(HiddenSitRep(class'UR_BiggerMissions'.const.SQUAD_PLUS_1_SITREP, class'UR_SitRepEffects'.const.SQUAD_PLUS_1_EFFECT));
	Templates.AddItem(HiddenSitRep(class'UR_BiggerMissions'.const.SQUAD_PLUS_2_SITREP, class'UR_SitRepEffects'.const.SQUAD_PLUS_2_EFFECT));
	Templates.AddItem(HiddenSitRep(class'UR_BiggerMissions'.const.TOUGHER_ENEMIES_SITREP, class'UR_SitRepEffects'.const.TOUGHER_ENEMIES_EFFECT));
	Templates.AddItem(HiddenSitRep(class'UR_Pincer'.const.PINCER_SITREP, class'UR_SitRepEffects'.const.PINCER_EFFECT));
	return Templates;
}

static function X2SitRepTemplate HiddenSitRep(name TemplateName, name EffectName)
{
	local X2SitRepTemplate Template;

	`CREATE_X2TEMPLATE(class'X2SitRepTemplate', Template, TemplateName);
	Template.PositiveEffects.AddItem(EffectName);
	Template.bExcludeFromStrategy = true;
	Template.bExcludeFromChallengeMode = true;
	return Template;
}
