//---------------------------------------------------------------------------------------
//  FILE:    UR_MPTacticalController.uc
//  PURPOSE: Replaces XComMPTacticalController, the player controller of the MP game class the
//           client loads the shared mission with (ModClassOverrides in XComEngine.ini).
//           Behaves exactly like the base class, except on a co-op client whose UR_ClientRuleset
//           is interactive (prototype level 1, work item 1):
//           - SetInputState: the base class ignores every non-forced change while a replay runs,
//             so the UI could never go back to unit movement after an ability, a cancel or a
//             selection change (no movement preview, clicks stuck in targeting). Force them, like
//             the solo game, except Multiplayer_Inactive and '' that would block the player.
//           - PerformEndTurn: the MP end turn goes through a dialog and a native "is it my turn"
//             check that fail on the client: ask the host directly.
//           - NotifyDisconnect: the base class blocks the "disconnect" command (to run the MP end of game);
//             a co-op client lets it through, to go back to the main menu (see UR_ClientRuleset).
//           - Visualizer_SelectUnit: if the selection changes while an ability is being aimed
//             (e.g. the host's action moved the focus), cancel the targeting first.
//---------------------------------------------------------------------------------------

class UR_MPTacticalController extends XComMPTacticalController;

simulated function SetInputState(name nStateName, optional bool bForce)
{
	if (!bForce && nStateName != 'Multiplayer_Inactive' && nStateName != ''
		&& class'UR_ClientRuleset'.static.IsCoopClientActive())
	{
		bForce = true;
	}
	super.SetInputState(nStateName, bForce);
}

simulated function bool PerformEndTurn(EPlayerEndTurnType eEndTurnType)
{
	if (eEndTurnType == ePlayerEndTurnType_PlayerInput && class'UR_ClientRuleset'.static.IsCoopClientActive())
	{
		XComPresentationLayer(Pres).PlayUISound(eSUISound_MenuSelect);
		return class'UR_Actions'.static.RequestEndTurn("end turn button");
	}
	return super.PerformEndTurn(eEndTurnType);
}

simulated function bool Visualizer_SelectUnit(XComGameState_Unit SelectedUnit)
{
	local UITacticalHUD TacticalHUD;

	// Work item 2: the client only selects its own XCOM soldiers (click, Tab, automatic selection).
	if (SelectedUnit != none && SelectedUnit.GetTeam() == eTeam_XCom && class'UR_ClientRuleset'.static.IsCoopClientActive()
		&& !class'UR_Ownership'.static.IsLocallyControlled(SelectedUnit.ObjectID))
	{
		return false;
	}

	if (SelectedUnit != none && SelectedUnit.ObjectID != ControllingUnit.ObjectID
		&& class'UR_ClientRuleset'.static.IsCoopClientActive())
	{
		TacticalHUD = XComPresentationLayer(Pres).GetTacticalHUD();
		if (TacticalHUD != none && TacticalHUD.m_isMenuRaised)
		{
			`log("MPTacticalController: selection changed while aiming, targeting canceled",, 'UnitedResistance');
			TacticalHUD.CancelTargetingAction();
		}
	}
	return super.Visualizer_SelectUnit(SelectedUnit);
}

event bool NotifyDisconnect(string Command)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none && Spike.bIsSharedMissionClient)
	{
		`log("MPTacticalController: '" $ Command $ "' let through (co-op client)",, 'UnitedResistance');
		return false;
	}
	return super.NotifyDisconnect(Command);
}
