//---------------------------------------------------------------------------------------
//  FILE:    UR_ServerProbe.uc
//  PURPOSE: Host, back out of a shared mission with players in the session (UR_NetSpike.OnHostLeftMission): once
//           the roll call had time to be answered, tells UR_NetSpike whether anybody answered (the server survived the
//           map change) or not (it did not: restart it). One per map, dies with it.
//---------------------------------------------------------------------------------------

class UR_ServerProbe extends Actor;

const PROBE_DELAY = 4.0; // a bit more than UR_Players.ROLL_CALL_DELAY

event PostBeginPlay()
{
	super.PostBeginPlay();
	++class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().NumServerProbes; // (HostStrategyTick, #86)
	SetTimer(PROBE_DELAY, false, nameof(Done));
}

function Done()
{
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().NumServerProbes = Max(0, class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().NumServerProbes - 1);
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().OnServerProbeDone();
	Destroy();
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // its timer must run while the game is paused (the Avenger's after-action screen: measured,
	                   // the check never came and the dead server was not restarted)
}
