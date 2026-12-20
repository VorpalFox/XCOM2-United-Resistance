//---------------------------------------------------------------------------------------
//  FILE:    UR_AcademyUnlocks.uc
//  PURPOSE: The mod's Guerrilla Tactics School unlocks. Created with the game's templates (an X2DataSet), put in
//           the GTS's list at startup (X2DownloadableContentInfo_UnitedResistance.AddAcademyUnlocks).
//           - Pair Programming (#111): the Specialists help the hacks of the soldiers next to them (UR_HackAssist).
//             A Specialist unlock, Corporal, 60 supplies: early in the campaign. Nothing given to the soldiers: the
//             rule checks the purchase (XComHQ.HasSoldierUnlockTemplate).
//           - Pincer (#123): XCOM's attacks deal more damage on an enemy caught between two players' soldiers
//             (UR_Pincer). Every class, Sergeant, 75 supplies: once the squads have their first moves. Checked by the
//             rule as Pair Programming.
//           - Squad Size 0 and III (#96): one more soldier each, Corporal (25 supplies) and Major (100), around the
//             game's I and II. Their cost doubled on Legend, as the game's I and II (difficulty variants, the Legend
//             one's cost in XComStrategyTuning.ini). The game only counts Squad Size I and II by name: these work
//             through a sitrep the host adds to the mission (UR_BiggerMissions).
//---------------------------------------------------------------------------------------

class UR_AcademyUnlocks extends X2StrategyElement;

const CORPORAL_RANK = 2;
const SERGEANT_RANK = 3;
const MAJOR_RANK = 6;
const PAIR_PROGRAMMING_COST = 60;
const PINCER_COST = 75;
const SQUAD_SIZE_0_COST = 25;
const SQUAD_SIZE_III_COST = 100;

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;

	Templates.AddItem(PairProgrammingUnlock());
	Templates.AddItem(PincerUnlock());
	Templates.AddItem(SquadSizeUnlock(class'UR_BiggerMissions'.const.SQUAD_SIZE_0_UNLOCK, CORPORAL_RANK, SQUAD_SIZE_0_COST, "GTS_SquadSize1"));
	Templates.AddItem(SquadSizeUnlock(class'UR_BiggerMissions'.const.SQUAD_SIZE_III_UNLOCK, MAJOR_RANK, SQUAD_SIZE_III_COST, "GTS_SquadSize2"));
	return Templates;
}

static function X2SoldierUnlockTemplate PairProgrammingUnlock()
{
	local X2SoldierUnlockTemplate Template;
	local ArtifactCost Resources;

	`CREATE_X2TEMPLATE(class'X2SoldierUnlockTemplate', Template, 'PairProgrammingUnlock');

	Template.AllowedClasses.AddItem('Specialist');
	Template.strImage = "img:///UILibrary_StrategyImages.GTS.GTS_Specialist";

	// Requirements (as the base game's class unlocks)
	Template.Requirements.RequiredHighestSoldierRank = CORPORAL_RANK;
	Template.Requirements.RequiredSoldierClass = 'Specialist';
	Template.Requirements.RequiredSoldierRankClassCombo = true;
	Template.Requirements.bVisibleIfSoldierRankGatesNotMet = true;

	// Cost
	Resources.ItemTemplateName = 'Supplies';
	Resources.Quantity = PAIR_PROGRAMMING_COST;
	Template.Cost.ResourceCosts.AddItem(Resources);

	return Template;
}

static function X2SoldierUnlockTemplate PincerUnlock()
{
	local X2SoldierUnlockTemplate Template;
	local ArtifactCost Resources;

	`CREATE_X2TEMPLATE(class'X2SoldierUnlockTemplate', Template, class'UR_Pincer'.const.PINCER_UNLOCK);

	Template.bAllClasses = true;
	Template.strImage = "img:///UILibrary_StrategyImages.GTS.GTS_Vengeance";

	Template.Requirements.RequiredHighestSoldierRank = SERGEANT_RANK;
	Template.Requirements.bVisibleIfSoldierRankGatesNotMet = true;

	Resources.ItemTemplateName = 'Supplies';
	Resources.Quantity = PINCER_COST;
	Template.Cost.ResourceCosts.AddItem(Resources);

	return Template;
}

/// As the game's Squad Size I and II (X2StrategyElement_AcademyUnlocks), with their pictures; one template per difficulty.
static function X2SoldierUnlockTemplate SquadSizeUnlock(name TemplateName, int Rank, int Cost, string Image)
{
	local X2SoldierUnlockTemplate Template;
	local ArtifactCost Resources;

	`CREATE_X2TEMPLATE(class'X2SoldierUnlockTemplate', Template, TemplateName);

	Template.bShouldCreateDifficultyVariants = true;
	Template.bAllClasses = true;
	Template.strImage = "img:///UILibrary_StrategyImages.GTS." $ Image;

	Template.Requirements.RequiredHighestSoldierRank = Rank;
	Template.Requirements.bVisibleIfSoldierRankGatesNotMet = true;

	Resources.ItemTemplateName = 'Supplies';
	Resources.Quantity = Cost;
	Template.Cost.ResourceCosts.AddItem(Resources);

	return Template;
}
