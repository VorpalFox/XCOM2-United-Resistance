//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategyMarker.uc
//  PURPOSE: Marks a strategy map as already handled by UR_StrategyListener (one per map, dies with it).
//---------------------------------------------------------------------------------------

class UR_StrategyMarker extends Actor;

/// Level 3: the host shares the Avenger with the players (UR_NetSpike.HostStrategyTick); a client follows the host's screens
/// of the return from a mission (UR_PostMission).
event Tick(float DeltaTime)
{
	super.Tick(DeltaTime);
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().HostStrategyTick(DeltaTime);
	class'UR_PostMission'.static.ClientTick();
	class'UR_Latency'.static.CheckHostSilenceOnAvenger(); // a dead connection the game did not report
	class'UR_Intents'.static.AgeNotices(DeltaTime);
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().GetMarketShortcut().Tick();
	class'UR_CrossPlayerBonds'.static.Tick(DeltaTime); // #112: host, two players' soldiers bond faster
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // the strategy layer pauses (menus, alerts)
}
