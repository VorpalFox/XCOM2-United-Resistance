//---------------------------------------------------------------------------------------
//  FILE:    UR_UIInventory_LootRecovered.uc
//  PURPOSE: Replaces UIInventory_LootRecovered (ModClassOverrides in XComEngine.ini). Exactly the original, except on a
//           client on the host's Avenger (level 3, UR_PostMission): Continue is the host's (its CloseScreen goes on to the
//           next screens of the return and changes the campaign); the screen closes when the host's does (CloseLikeHost).
//---------------------------------------------------------------------------------------

class UR_UIInventory_LootRecovered extends UIInventory_LootRecovered;

simulated function CloseScreen()
{
	if (class'UR_HQGame'.static.IsStrategyClient())
	{
		class'UR_StrategyClientListener'.static.ShowHostOnlyWarning();
		return;
	}
	super.CloseScreen();
}

/// Client: the Continue button of the navigation help greyed ("reserved to the host").
simulated function UpdateNavHelp()
{
	super.UpdateNavHelp();
	if (class'UR_HQGame'.static.IsStrategyClient())
		class'UR_PostMission'.static.GreyContinue();
}

/// Client: the host went on: the screen goes, with what the original shows then (the armory staff, the Skyranger).
simulated function CloseLikeHost()
{
	local SkeletalMeshActor IterateActor;

	super(UIInventory).CloseScreen();
	if (VIPPanel != none)
		VIPPanel.Cleanup();
	`XCOMGRI.DoRemoteEvent('CIN_UnhideArmoryStaff');
	foreach AllActors(class'SkeletalMeshActor', IterateActor)
	{
		if (IterateActor.Tag == 'AvengerSideView_Dropship')
			IterateActor.SetHidden(false);
	}
}
