//---------------------------------------------------------------------------------------
//  FILE:    UR_PawnLocation.uc
//  PURPOSE: A pawn location of the squad screen's scene added by code (#96, UR_BiggerMissions.AddPawnLocation): the
//           scene's own locations are PointInSpace actors placed in the map, static, never spawned.
//---------------------------------------------------------------------------------------

class UR_PawnLocation extends PointInSpace;

defaultproperties
{
	bStatic = false
	bNoDelete = false
}
