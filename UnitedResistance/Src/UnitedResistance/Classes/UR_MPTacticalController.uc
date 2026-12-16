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
//             (e.g. the host's action moved the focus), cancel the targeting first. A move's start does not
//             select the moving unit (the replay does it, the solo game does not).
//           - Left_Mouse_Button_Press/Release: Alt + left click pings the place under the cursor (UR_Pings, #25).
//---------------------------------------------------------------------------------------

class UR_MPTacticalController extends XComMPTacticalController;

var bool bPingClick; // the left button's press was a ping: its release is ours too

exec function Left_Mouse_Button_Press()
{
	bPingClick = class'UR_Pings'.static.TryPingAtCursor(self);
	if (!bPingClick)
		super.Left_Mouse_Button_Press();
}

exec function Left_Mouse_Button_Release()
{
	if (bPingClick)
	{
		bPingClick = false;
		return;
	}
	super.Left_Mouse_Button_Release();
}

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
		// #24: pressed again while waiting for the others, the End turn is taken back
		if (class'UR_TurnSync'.static.IsReady(class'UR_TurnSync'.static.GetSpike().LocalSlot))
			return class'UR_TurnSync'.static.RequestTakeBack();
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
		// In a replay, every move's start selects the moving unit (X2Action_MoveBegin): the player who sent a soldier
		// and picked the next one would get the first one back, so no move while another runs (playtest 7). The
		// solo game keeps the player's selection: so do we (EnsureSelectedUnit still picks one when needed).
		if (InStr(GetScriptTrace(), "X2Action_MoveBegin") != INDEX_NONE)
		{
			class'UR_Log'.static.Add("MPTacticalController: selection by a move's start ignored (" $ SelectedUnit.GetFullName() $ "), the player's kept");
			return false;
		}
		TacticalHUD = XComPresentationLayer(Pres).GetTacticalHUD();
		if (TacticalHUD != none && TacticalHUD.m_isMenuRaised)
		{
			class'UR_Log'.static.Add("MPTacticalController: selection changed while aiming, targeting canceled");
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
		class'UR_Log'.static.Add("MPTacticalController: '" $ Command $ "' let through (co-op client)");
		return false;
	}
	return super.NotifyDisconnect(Command);
}
