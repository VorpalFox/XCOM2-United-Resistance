//---------------------------------------------------------------------------------------
//  FILE:    UR_Photobooth_CoopAutoGen.uc
//  PURPOSE: #125, the co-op poster's photo: the game's automatic mission poster (X2Photobooth_TacticalAutoGen), with
//           the soldiers and the formation the host chose (UR_CoopPoster) instead of the squad's first 6 and a random
//           formation.
//---------------------------------------------------------------------------------------

class UR_Photobooth_CoopAutoGen extends X2Photobooth_TacticalAutoGen;

var array<int> ChosenIDs;
var name FormationName;

/// The studio is there: our soldiers, our formation.
function OnStudioLoaded()
{
	local StateObjectReference UnitRef;
	local int Idx;

	for (Idx = 0; Idx < ChosenIDs.Length; ++Idx)
	{
		UnitRef.ObjectID = ChosenIDs[Idx];
		AutoGenSettings.PossibleSoldiers.AddItem(UnitRef);
	}
	AutoGenSettings.FormationLocation = m_kTacticalLocation.GetFormationPlacementActor();
	InitializeFormation();
	m_bStudioLoaded = true;
}

function InitializeFormation()
{
	local array<X2PropagandaPhotoTemplate> Formations;
	local int Idx;

	class'X2Photobooth'.static.GetPhotobooth().GetFormations(Formations);
	for (Idx = 0; Idx < Formations.Length; ++Idx)
	{
		if (Formations[Idx].DataName == FormationName)
		{
			AutoGenSettings.FormationTemplate = Formations[Idx];
			return;
		}
	}
	super.InitializeFormation(); // (not found: the game's choice)
}
