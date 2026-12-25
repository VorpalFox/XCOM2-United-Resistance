//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategyClientRuleset.uc
//  PURPOSE: Level 3, step 1: the strategy ruleset of a client on the host's Avenger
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
		// #67: a class's intro cinematic seen here, recorded by the host
		if (NewState != none && class'UR_StrategyChanges'.static.TryForwardClassMovie(NewState))
		{
			CachedHistory.CleanupPendingGameState(NewState);
			continue;
		}
		// #105: a recruit hired here is an intent
		if (NewState != none && class'UR_StrategyChanges'.static.TryForwardRecruit(NewState))
		{
			CachedHistory.CleanupPendingGameState(NewState);
			continue;
		}
		// Level 3, step 4: a change of our own soldiers goes to the host, which applies it (UR_StrategyChanges).
		if (NewState != none && class'UR_StrategyChanges'.static.TryForward(NewState))
		{
			CachedHistory.CleanupPendingGameState(NewState);
			continue;
		}
		if (Spike != none)
			++Spike.NumStrategyBlocked;
		class'UR_Log'.static.Add("StrategyClient: change blocked (the campaign is the host's): "
			$ ((NewState != none && NewState.GetContext() != none) ? NewState.GetContext().SummaryString() : "none"));
		class'UR_ModCompat'.static.NoteBlockedState("change blocked", NewState);
		WarnOnModScreen();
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
	class'UR_Log'.static.Add("StrategyClient: a place picked on the geoscape: the flight is the host's, our map back to normal");
	class'UR_StrategyClientListener'.static.ShowHostOnlyWarning(class'UIStrategyMap'.default.m_strMoveToSite);
}

simulated event bool SubmitGameStateContext(XComGameStateContext Context, bool bAISpawningCode = false)
{
	local UR_NetSpike Spike;

	// The dismissal of our own soldier: the host runs it (only its player may dismiss a soldier).
	if (class'UR_StrategyChanges'.static.TryForwardDismiss(Context))
		return false;
	// #104: the game's "stop the training?" answered by the game itself (its window not taken in time): our soldier taken
	// out of its slot by the host
	if (class'UR_StrategyClientListener'.static.TryForwardSlotStop(Context))
		return false;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none)
		++Spike.NumStrategyBlocked;
	class'UR_Log'.static.Add("StrategyClient: context blocked (the campaign is the host's): " $ (Context != none ? Context.SummaryString() : "none"));
	if (Context != none)
		class'UR_ModCompat'.static.NoteBlocked("order blocked: " $ Context.SummaryString(), class'UR_ModCompat'.static.IsModClass(Context.Class));
	WarnOnModScreen();
	return false;
}

/// A change blocked while another mod's screen is on top: a control its locking missed (a key, the gamepad). The player
/// is told, the screen may show the change as done.
function WarnOnModScreen()
{
	if (class'UR_ModCompat'.static.IsModScreenOnTop())
		class'UR_StrategyClientListener'.static.ShowHostOnlyWarning(class'UR_ModCompat'.default.m_strModScreen);
}

/// Timer set by UR_NetSpike.OnConnectionClosed: the host left the Avenger for the mission it launched: its map opens now,
/// instead of the main menu (2.0 #7). The dead connection is closed there, its error silenced.
function PreloadMission()
{
	GetALocalPlayerController().bIgnoreNetworkMessages = true;
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().StartPreload();
}

/// Timer set by UR_NetSpike.OnConnectionClosed: the host left the Avenger, back to the main menu (it joins again).
function ReturnToMainMenu()
{
	class'UR_Log'.static.Add("StrategyClient: back to the main menu");
	// Close the dead connection here, its error silenced (see UR_ClientRuleset.ReturnToMainMenu).
	GetALocalPlayerController().bIgnoreNetworkMessages = true;
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bOwnLeave = true;
	`XCOMNETMANAGER.Disconnect();
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bOwnLeave = false;
	ConsoleCommand("disconnect");
}
