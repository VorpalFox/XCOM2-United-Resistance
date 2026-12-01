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
	// Diagnosis (a manual test saw the host select every soldier): the host selected a soldier of another player.
	if (SelectedUnit != none && SelectedUnit.ObjectID != ControllingUnit.ObjectID && class'UR_Session'.static.IsCoopSessionActive()
		&& class'UR_Ownership'.static.GetOwner(SelectedUnit.ObjectID) != class'UR_Players'.const.HOST_SLOT)
	{
		`log("TacticalController: the host selects " $ SelectedUnit.GetFullName() $ " of "
			$ class'UR_Ownership'.static.OwnerName(class'UR_Ownership'.static.GetOwner(SelectedUnit.ObjectID))
			$ " (team " $ SelectedUnit.GetTeam() $ ", held for an absent player: " $ class'UR_Ownership'.static.IsHeldForAbsentPlayer(SelectedUnit.ObjectID) $ ")",, 'UnitedResistance');
	}
	return super.Visualizer_SelectUnit(SelectedUnit);
}

/// Work item 3: during a co-op session, the host's End turn only ends the turn once the client is ready too.
simulated function bool PerformEndTurn(EPlayerEndTurnType eEndTurnType)
{
	if (eEndTurnType == ePlayerEndTurnType_PlayerInput && class'UR_Session'.static.IsCoopHostActive()
		&& class'UR_TurnSync'.static.CheckXComTurn() == "" && !class'UR_TurnSync'.static.OnHostEndTurn())
	{
		PlaySound(SoundCue'SoundUI.PositiveUISelctionCue', true, true);
		return true; // waiting for the client
	}
	return super.PerformEndTurn(eEndTurnType);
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
