//---------------------------------------------------------------------------------------
//  FILE:    UR_MPTacticalGRI.uc
//  PURPOSE: The client's tactical GRI (2.0, issue #7: the mission's map loaded in advance). When the host leaves its
//           Avenger for a mission, the client opens the mission's map at once (UR_NetSpike.StartPreload) instead of the
//           main menu: the plot is known from the mission site (GeneratedMission.Plot), long before the host has created
//           the mission. Its battle is built from the host's history, which comes later: InitBattle waits here, the
//           loading screen still up, while UR_PreloadWaiter joins the host again. Once the history and the load request are
//           in (UR_NetSpike.TryLoadSharedMission), the battle starts as on a map opened after them (the "load a save" path).
//
//           Everywhere else (the game's multiplayer, a mission opened after the history) it is the game's GRI.
//---------------------------------------------------------------------------------------

class UR_MPTacticalGRI extends XComMPTacticalGRI;

var bool bBattleDeferred;

simulated function InitBattle()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none && Spike.PreloadMapName != "")
	{
		bBattleDeferred = true;
		class'UR_Log'.static.Add("Preload: map '" $ WorldInfo.GetMapName(true) $ "' loaded, the battle waits for the host's history");
		if (Spike.PreloadLoadedTime == 0)
			Spike.PreloadLoadedTime = WorldInfo.RealTimeSeconds;
		Spawn(class'UR_PreloadWaiter');
		return;
	}
	super.InitBattle();
}

/// UR_NetSpike.TryLoadSharedMission: the host's history is in, build the battle from it.
simulated function ReleaseBattle()
{
	if (!bBattleDeferred)
		return;
	bBattleDeferred = false;
	class'UR_Log'.static.Add("Preload: the host's history is in (" $ `XCOMHISTORY.GetNumGameStates() $ " frames), the battle starts");
	// UR_ClientTacticalListener starts the replay when the tactical HUD opens; if it opened already, before the
	// mission was ours, poll here instead.
	if (`PRES != none && `PRES.ScreenStack != none && `PRES.ScreenStack.GetFirstInstanceOf(class'UITacticalHUD') != none)
	{
		class'UR_Log'.static.Add("Preload: the tactical HUD was already there, waiting for the ruleset here");
		SetTimer(0.5, true, nameof(PollStartReplay));
	}
	super.InitBattle();
}

function PollStartReplay()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || Spike.StartClientReplay())
		ClearTimer(nameof(PollStartReplay));
}

static function UR_MPTacticalGRI Find()
{
	return UR_MPTacticalGRI(class'WorldInfo'.static.GetWorldInfo().GRI);
}
