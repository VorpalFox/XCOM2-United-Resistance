//---------------------------------------------------------------------------------------
//  FILE:    UR_DlcParts.uc
//  PURPOSE: Automated test only: the test clients run in Sandboxie, without Steam, and cannot load the content of
//           the DLCs (measured: the Resistance Warrior Pack hood DLC_0_Hood_A_Simple_M crashes the game as soon as
//           it is loaded, even on the main menu, with no crash report). Their game still knows these parts (the
//           DLC's config is read), so the game's own handling of unknown parts does not apply. Before a test client
//           creates the soldiers of a mission (UR_ClientRuleset, state LoadTacticalGame), every body part coming
//           from a DLC package ("DLC_..." archetypes) is replaced in its copy of the history: base game parts of
//           the same type and gender, or nothing for the optional ones. Real players are not affected.
//---------------------------------------------------------------------------------------

class UR_DlcParts extends Object;

/// Replaces the DLC parts of every unit of the history (latest states) and of its start state. Returns the number of
/// parts replaced.
static function int StripFromHistory(XComGameStateHistory History)
{
	local XComGameState StartState;
	local XComGameState_Unit Unit;
	local int Count;

	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
		Count += StripAppearance(Unit.kAppearance);
	StartState = History.GetGameStateFromHistory(History.FindStartStateIndex());
	if (StartState != none)
	{
		foreach StartState.IterateByClassType(class'XComGameState_Unit', Unit)
			Count += StripAppearance(Unit.kAppearance);
	}
	return Count;
}

static function int StripAppearance(out TAppearance App)
{
	local int Count;

	// Parts every human pawn needs: a base game part of the same type and gender.
	Count += ReplaceRequired("Torso", App.nmTorso, App.iGender, 'KevlarArmor');
	Count += ReplaceRequired("Arms", App.nmArms, App.iGender, 'KevlarArmor');
	Count += ReplaceRequired("Legs", App.nmLegs, App.iGender, 'KevlarArmor');
	Count += ReplaceRequired("Torso", App.nmTorso_Underlay, App.iGender, '');
	Count += ReplaceRequired("Arms", App.nmArms_Underlay, App.iGender, '');
	Count += ReplaceRequired("Legs", App.nmLegs_Underlay, App.iGender, '');
	Count += ReplaceRequired("Head", App.nmHead, App.iGender, '');
	Count += ReplaceRequired("Hair", App.nmHaircut, App.iGender, '');
	Count += ReplaceRequired("Eyes", App.nmEye, App.iGender, '');
	Count += ReplaceRequired("Teeth", App.nmTeeth, App.iGender, '');
	Count += ReplaceRequired("Voice", App.nmVoice, App.iGender, '');
	Count += ReplaceNamed("Helmets", App.nmHelmet, 'Helmet_0_NoHelmet_M');
	Count += ReplaceNamed("Patterns", App.nmPatterns, 'Pat_Nothing');
	Count += ReplaceNamed("Patterns", App.nmWeaponPattern, 'Pat_Nothing');
	// Optional parts: none (the pawn skips an empty one).
	Count += ReplaceOptional("Beards", App.nmBeard);
	Count += ReplaceOptional("FacePropsUpper", App.nmFacePropUpper);
	Count += ReplaceOptional("FacePropsLower", App.nmFacePropLower);
	Count += ReplaceOptional("Tattoos", App.nmTattoo_LeftArm);
	Count += ReplaceOptional("Tattoos", App.nmTattoo_RightArm);
	Count += ReplaceOptional("Scars", App.nmScars);
	Count += ReplaceOptional("Facepaint", App.nmFacePaint);
	Count += ReplaceOptional("LeftArm", App.nmLeftArm);
	Count += ReplaceOptional("RightArm", App.nmRightArm);
	Count += ReplaceOptional("LeftArmDeco", App.nmLeftArmDeco);
	Count += ReplaceOptional("RightArmDeco", App.nmRightArmDeco);
	Count += ReplaceOptional("LeftForearm", App.nmLeftForearm);
	Count += ReplaceOptional("RightForearm", App.nmRightForearm);
	Count += ReplaceOptional("Thighs", App.nmThighs);
	Count += ReplaceOptional("Shins", App.nmShins);
	Count += ReplaceOptional("TorsoDeco", App.nmTorsoDeco);
	return Count;
}

static function bool IsDlcPart(string PartType, name PartName)
{
	local X2BodyPartTemplate Template;

	if (PartName == '')
		return false;
	Template = class'X2BodyPartTemplateManager'.static.GetBodyPartTemplateManager().FindUberTemplate(PartType, PartName);
	return Template != none && Left(Template.ArchetypeName, 4) ~= "DLC_";
}

static function int ReplaceRequired(string PartType, out name PartName, int Gender, name PreferredArmor)
{
	local array<X2BodyPartTemplate> Templates;
	local X2BodyPartTemplate Template, Found;

	if (!IsDlcPart(PartType, PartName))
		return 0;
	class'X2BodyPartTemplateManager'.static.GetBodyPartTemplateManager().GetUberTemplates(PartType, Templates);
	foreach Templates(Template)
	{
		if (Left(Template.ArchetypeName, 4) ~= "DLC_" || Template.SpecializedType
			|| (Template.Gender != eGender_None && int(Template.Gender) != Gender))
			continue;
		if (Found == none || (PreferredArmor != '' && Template.ArmorTemplate == PreferredArmor && Found.ArmorTemplate != PreferredArmor))
			Found = Template;
	}
	`log("DlcParts: " $ PartType $ " " $ PartName $ " -> " $ (Found != none ? string(Found.DataName) : "none"),, 'UnitedResistance');
	PartName = Found != none ? Found.DataName : '';
	return 1;
}

static function int ReplaceNamed(string PartType, out name PartName, name Replacement)
{
	if (!IsDlcPart(PartType, PartName))
		return 0;
	`log("DlcParts: " $ PartType $ " " $ PartName $ " -> " $ Replacement,, 'UnitedResistance');
	PartName = Replacement;
	return 1;
}

static function int ReplaceOptional(string PartType, out name PartName)
{
	if (!IsDlcPart(PartType, PartName))
		return 0;
	`log("DlcParts: " $ PartType $ " " $ PartName $ " -> none",, 'UnitedResistance');
	PartName = '';
	return 1;
}
