//---------------------------------------------------------------------------------------
//  FILE:    UR_AcademyUnlocks.uc
//  PURPOSE: The mod's Guerrilla Tactics School unlocks. Created with the game's templates (an X2DataSet), put in
//           the GTS's list at startup (X2DownloadableContentInfo_UnitedResistance.AddAcademyUnlocks).
//           - Pair Programming (#111): the Specialists help the hacks of the soldiers next to them (UR_HackAssist).
//             A Specialist unlock, Corporal, 60 supplies: early in the campaign. Nothing given to the soldiers: the
//             rule checks the purchase (XComHQ.HasSoldierUnlockTemplate).
//---------------------------------------------------------------------------------------

class UR_AcademyUnlocks extends X2StrategyElement;

const CORPORAL_RANK = 2;
const PAIR_PROGRAMMING_COST = 60;

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;

	Templates.AddItem(PairProgrammingUnlock());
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
