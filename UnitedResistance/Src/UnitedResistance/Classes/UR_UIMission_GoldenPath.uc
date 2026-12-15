//---------------------------------------------------------------------------------------
//  FILE:    UR_UIMission_GoldenPath.uc
//  PURPOSE: The story missions' window (ModClassOverride). The final mission's, closed without launching, leaves the
//           geoscape for the Avenger (UIMission_GoldenPath.CloseScreen: ClearUIToHUD). On a client the host's window
//           may come over another screen (a soldier's sheet, #106): there it only closes, the screens under it kept.
//           Elsewhere, the game's.
//---------------------------------------------------------------------------------------

class UR_UIMission_GoldenPath extends UIMission_GoldenPath;

simulated function CloseScreen()
{
	local XComGameState NewGameState;

	if (!class'UR_HQGame'.static.IsStrategyClient() || Movie.Stack.GetFirstInstanceOf(class'UIStrategyMap') != none)
	{
		super.CloseScreen();
		return;
	}
	// the game's steps without leaving to the Avenger's view (its event's state blocked here: the campaign is the host's)
	super(UIMission).CloseScreen();
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Event Trigger: Close GP Mission Blades");
	`XEVENTMGR.TriggerEvent('GPMissionBladesClosed', , , NewGameState);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'UR_Log'.static.Add("StrategyClient: the host's story mission window closed over " $ Movie.Stack.GetCurrentClass() $ ", kept");
}
