//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategyClientRuleset.uc
//  PURPOSE: Level 3, step 1 (docs/level3_plan.md): the strategy ruleset of a client on the host's Avenger
//           (UR_ClientHQGame). The campaign is the host's: every change the client's game tries to make is blocked
//           here, the single entry point of the strategy layer (the screens submit "change container" states through
//           `GAMERULES.SubmitGameState, which ends in SubmitGameStates; the geoscape and the HQ updates too). The
//           host's changes arrive as partial histories, added by the network layer (not through here).
//           Step 4: the changes of the client's own soldiers go to the host instead (UR_StrategyChanges).
//---------------------------------------------------------------------------------------

class UR_StrategyClientRuleset extends X2StrategyGameRuleset;

simulated function bool SubmitGameStates(array<XComGameState> NewStates)
{
	local XComGameState NewState;
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	foreach NewStates(NewState)
	{
		CancelTravel(NewState);
		// Level 3, step 4: a change of our own soldiers goes to the host, which applies it (UR_StrategyChanges).
		if (NewState != none && class'UR_StrategyChanges'.static.TryForward(NewState))
		{
			CachedHistory.CleanupPendingGameState(NewState);
			continue;
		}
		if (Spike != none)
			++Spike.NumStrategyBlocked;
		`log("StrategyClient: change blocked (the campaign is the host's): "
			$ ((NewState != none && NewState.GetContext() != none) ? NewState.GetContext().SummaryString() : "none"),, 'UnitedResistance');
		if (NewState != none)
			CachedHistory.CleanupPendingGameState(NewState);
	}
	return false;
}

/// A place picked on the geoscape (XComGameState_HeadquartersXCom.SetPendingPointOfTravel): the flight's states are
/// blocked, but the game puts its map in flight mode (XComGameState_HeadquartersXCom.OnTakeOff: its places hidden, the
/// camera on the Avenger) and only a landing that never comes takes it out (measured, playtest 5: the client stuck).
/// UR_GeoscapeSync.ClientTick puts the map back right after.
function CancelTravel(XComGameState NewState)
{
	local XComGameStateContext_ChangeContainer Context;

	Context = XComGameStateContext_ChangeContainer(NewState != none ? NewState.GetContext() : none);
	if (Context == none || Context.ChangeInfo != "Set Pending Point Of Travel")
		return;
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bClientTravelCancelled = true;
	`log("StrategyClient: a place picked on the geoscape: the flight is the host's, our map back to normal",, 'UnitedResistance');
	class'UR_StrategyClientListener'.static.ShowHostOnlyWarning();
}

simulated event bool SubmitGameStateContext(XComGameStateContext Context, bool bAISpawningCode = false)
{
	local UR_NetSpike Spike;

	// The dismissal of our own soldier: the host runs it (only its player may dismiss a soldier).
	if (class'UR_StrategyChanges'.static.TryForwardDismiss(Context))
		return false;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none)
		++Spike.NumStrategyBlocked;
	`log("StrategyClient: context blocked (the campaign is the host's): " $ (Context != none ? Context.SummaryString() : "none"),, 'UnitedResistance');
	return false;
}

/// Timer set by UR_NetSpike.OnConnectionClosed: the host left the Avenger, back to the main menu (it joins again).
function ReturnToMainMenu()
{
	`log("StrategyClient: back to the main menu",, 'UnitedResistance');
	// Close the dead connection here, its error silenced (see UR_ClientRuleset.ReturnToMainMenu).
	GetALocalPlayerController().bIgnoreNetworkMessages = true;
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bOwnLeave = true;
	`XCOMNETMANAGER.Disconnect();
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bOwnLeave = false;
	ConsoleCommand("disconnect");
}
