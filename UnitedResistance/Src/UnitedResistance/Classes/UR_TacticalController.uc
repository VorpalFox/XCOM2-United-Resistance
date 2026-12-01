//---------------------------------------------------------------------------------------
//  FILE:    UR_TacticalController.uc
//  PURPOSE: Replaces XComTacticalController, the player controller of the solo game, i.e. the host's
//           (ModClassOverrides). Behaves exactly like the original, except during a co-op session on
//           the host (UR_Session.IsCoopHostActive):
//           - Visualizer_SelectUnit: work item 2, the host only selects its own XCOM soldiers (click,
//             Tab, the game's automatic selection: they all go through this function, and the unit
//             cycling just tries the next unit when it returns false).
//           The client's controller is UR_MPTacticalController (the MP game creates that subclass).
//---------------------------------------------------------------------------------------

class UR_TacticalController extends XComTacticalController;

simulated function bool Visualizer_SelectUnit(XComGameState_Unit SelectedUnit)
{
	if (SelectedUnit != none && SelectedUnit.GetTeam() == eTeam_XCom && class'UR_Session'.static.IsCoopHostActive()
		&& !class'UR_Ownership'.static.IsLocallyControlled(SelectedUnit.ObjectID))
	{
		return false;
	}
	return super.Visualizer_SelectUnit(SelectedUnit);
}

/// Host: after the ownership table changed, do not keep a soldier of the client selected.
static function SelectOwnUnitIfNeeded()
{
	local XComTacticalController PC;
	local XComGameState_Unit CurrentUnit;

	PC = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none)
		return;
	CurrentUnit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PC.ControllingUnit.ObjectID));
	if (CurrentUnit != none && !class'UR_Ownership'.static.IsLocallyControlled(CurrentUnit.ObjectID))
	{
		if (!PC.Visualizer_SelectNextUnit())
			`log("TacticalController: no soldier of the host can act, the client's soldier stays highlighted",, 'UnitedResistance');
	}
}
