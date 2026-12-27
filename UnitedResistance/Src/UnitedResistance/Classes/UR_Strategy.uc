//---------------------------------------------------------------------------------------
//  FILE:    UR_Strategy.uc
//  PURPOSE: The host's strategy layer (spawned by UR_HQGame instead of XGStrategy): every mission starts here, whatever
//           window launched it. One that did not go through the squad screen waits for the players' READY (UR_MissionReady).
//---------------------------------------------------------------------------------------

class UR_Strategy extends XGStrategy;

function LaunchTacticalBattle(optional int MissionID = -1)
{
	if (class'UR_MissionReady'.static.HoldLaunch(MissionID))
		return;
	super.LaunchTacticalBattle(MissionID);
}
