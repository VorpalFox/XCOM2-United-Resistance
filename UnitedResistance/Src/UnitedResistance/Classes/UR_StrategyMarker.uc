//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategyMarker.uc
//  PURPOSE: Marks a strategy map as already handled by UR_StrategyListener (one per map, dies with it).
//---------------------------------------------------------------------------------------

class UR_StrategyMarker extends Actor;

/// Level 3: the host shares the Avenger with the players (UR_NetSpike.HostStrategyTick).
event Tick(float DeltaTime)
{
	super.Tick(DeltaTime);
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().HostStrategyTick(DeltaTime);
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // the strategy layer pauses (menus, alerts)
}
