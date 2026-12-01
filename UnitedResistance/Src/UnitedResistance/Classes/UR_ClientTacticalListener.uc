//---------------------------------------------------------------------------------------
//  FILE:    UR_ClientTacticalListener.uc
//  PURPOSE: Spike step 2a. When a client has loaded a mission shared by the host, wait for the
//           tactical ruleset to finish loading, then put it in replay mode (UR_NetSpike.StartClientReplay).
//---------------------------------------------------------------------------------------

class UR_ClientTacticalListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;
const MAX_POLLS = 120; // 60 seconds

var UIScreen HUDScreen;
var int NumPolls;

event OnInit(UIScreen Screen)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || !Spike.bIsSharedMissionClient)
		return;

	`log("Tactical HUD ready on the client, waiting for the ruleset to finish loading",, 'UnitedResistance');
	HUDScreen = Screen;
	NumPolls = 0;
	HUDScreen.SetTimer(POLL_INTERVAL, true, nameof(PollStartReplay), self);
}

function PollStartReplay()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	++NumPolls;
	if (Spike == none || Spike.StartClientReplay() || NumPolls >= MAX_POLLS)
	{
		if (NumPolls >= MAX_POLLS)
			`log("Client replay: gave up waiting for the ruleset (state=" $ `TACTICALRULES.GetStateName() $ ")",, 'UnitedResistance');
		HUDScreen.ClearTimer(nameof(PollStartReplay), self);
		HUDScreen = none;
	}
}

event OnRemoved(UIScreen Screen)
{
	if (Screen == HUDScreen)
		HUDScreen = none;
}

defaultproperties
{
	ScreenClass = class'UITacticalHUD'
}
