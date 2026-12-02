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
	SetTimer(PROBE_DELAY, false, nameof(Done));
}

function Done()
{
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().OnServerProbeDone();
	Destroy();
}

defaultproperties
{
	bHidden = true
}
