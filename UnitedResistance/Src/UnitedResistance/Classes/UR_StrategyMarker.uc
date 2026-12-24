//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategyMarker.uc
//  PURPOSE: Marks a strategy map as already handled by UR_StrategyListener (one per map, dies with it).
//---------------------------------------------------------------------------------------

class UR_StrategyMarker extends Actor;

const CALM_FRAME = 0.3;    // seconds: a longer frame means the Avenger is still opening (its first screens, alerts)
const CALM_SECONDS = 5.0;  // seconds of short frames before a client tells the host its Avenger is open

var float CalmTime, LastFrameTime;  // (the real clock: a frozen frame's DeltaTime may be clamped)
var bool bToldOpen;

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
	TellHostOnceOpen(DeltaTime);
}

/// Client on the host's Avenger: once its frames stay short for CALM_SECONDS, the host may send a later player's
/// campaign (UR_NetSpike.WaitForAvengersOpening). Not at the first screen: the Avenger then still froze 9 s and showed its
/// alerts (automated test, 2026-12-22), the broadcast history overflowed the connection.
function TellHostOnceOpen(float DeltaTime)
{
	local array<byte> Params;
	local float Frame;

	if (bToldOpen || !class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bIsStrategyClient)
		return;
	Frame = LastFrameTime > 0 ? WorldInfo.RealTimeSeconds - LastFrameTime : CALM_FRAME + 1;
	LastFrameTime = WorldInfo.RealTimeSeconds;
	CalmTime = Frame > CALM_FRAME ? 0.0 : CalmTime + Frame;
	if (CalmTime < CALM_SECONDS)
		return;
	bToldOpen = true;
	class'UR_Players'.static.AddInt(1, Params);
	class'UR_Players'.static.SendToHost(class'UR_NetSpike'.const.CMD_AVENGER_OPEN, Params);
	class'UR_Log'.static.Add("Strategy: the host told our Avenger is open");
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // the strategy layer pauses (menus, alerts)
}
