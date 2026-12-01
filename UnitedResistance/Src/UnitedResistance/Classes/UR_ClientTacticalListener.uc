//---------------------------------------------------------------------------------------
//  FILE:    UR_ClientTacticalListener.uc
//  PURPOSE: Spike step 2a. When a client has loaded a mission shared by the host, wait for the
//           tactical ruleset to finish loading, then put it in replay mode (UR_NetSpike.StartClientReplay).
//  NOTE:    no reference to the HUD is kept (listeners live for the whole game, see UR_ShellListener):
//           the polling timer is on the HUD and dies with it.
//---------------------------------------------------------------------------------------

class UR_ClientTacticalListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;
const MAX_POLLS = 120; // 60 seconds

var int NumPolls;

event OnInit(UIScreen Screen)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || !Spike.bIsSharedMissionClient)
		return;

	`log("Tactical HUD ready on the client, waiting for the ruleset to finish loading",, 'UnitedResistance');
	NumPolls = 0;
	Screen.SetTimer(POLL_INTERVAL, true, nameof(PollStartReplay), self);
}

function PollStartReplay()
{
	local UR_NetSpike Spike;
	local XComPlayerController PC;
	local UIScreen HUD;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	++NumPolls;
	if (Spike == none || Spike.StartClientReplay() || NumPolls >= MAX_POLLS)
	{
		if (NumPolls >= MAX_POLLS)
			`log("Client replay: gave up waiting for the ruleset (state=" $ `TACTICALRULES.GetStateName() $ ")",, 'UnitedResistance');
		PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
		HUD = (PC != none && PC.Pres != none) ? PC.Pres.ScreenStack.GetFirstInstanceOf(class'UITacticalHUD') : none;
		if (HUD != none)
			HUD.ClearTimer(nameof(PollStartReplay), self);
	}
}

defaultproperties
{
	ScreenClass = class'UITacticalHUD'
}
