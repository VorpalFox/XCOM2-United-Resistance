//---------------------------------------------------------------------------------------
//  FILE:    UR_UIAfterAction.uc
//  PURPOSE: The after-action screen of a client on the host's Avenger (level 3): opened by UR_PostMission instead of the
//           game's (not a class override: the game looks for UIAfterAction by its exact class, e.g. the promotion
//           screen; the host keeps the original). Continue (button, keys) is the host's; the screen closes when the
//           host's does (CloseLikeHost).
//---------------------------------------------------------------------------------------

class UR_UIAfterAction extends UIAfterAction;

simulated function OnContinue()
{
	if (class'UR_HQGame'.static.IsStrategyClient())
	{
		class'UR_StrategyClientListener'.static.ShowHostOnlyWarning(class'UIUtilities_Text'.default.m_strGenericContinue);
		return;
	}
	super.OnContinue();
}

/// Client: the Continue button of the navigation help greyed ("reserved to the host").
simulated function UpdateNavHelp()
{
	super.UpdateNavHelp();
	if (class'UR_HQGame'.static.IsStrategyClient())
		class'UR_PostMission'.static.GreyContinue();
}

/// Client: the host went on: what OnContinue shows (the squad leaves the line-up), without its game state.
simulated function CloseLikeHost()
{
	`XCOMGRI.DoRemoteEvent('CIN_ExitRooftopLineup');
	`GAME.GetGeoscape().m_kBase.SetAvengerCapVisibility(false);
	CloseScreen();
}
