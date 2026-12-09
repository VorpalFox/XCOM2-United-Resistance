//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategyListener.uc
//  PURPOSE: Host of a co-op session, in a campaign: back on the Avenger after a mission, the shared mission is over
//           (UR_NetSpike.OnHostLeftMission: the players go back to the main menu, the server restarted if the return
//           shut it down). The main menu does the same (UR_ShellListener).
//           Any screen of the strategy layer (XComHQPresentationLayer) can be the first one of the map: the map is
//           handled once, marked by a UR_StrategyMarker actor (it dies with the map).
//  NOTE:    no reference to a screen or an actor is kept (listeners live for the whole game, see UR_ShellListener).
//---------------------------------------------------------------------------------------

class UR_StrategyListener extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	local XComPlayerController PC;
	local UR_NetSpike Spike;
	local UR_StrategyMarker Marker;
	local WorldInfo World;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || (!Spike.bHostingServer && !Spike.bIsStrategyClient))
		return; // the marker's tick: the host shares, a client on the host's Avenger follows (UR_PostMission)
	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none || XComHQPresentationLayer(PC.Pres) == none)
		return;
	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.DynamicActors(class'UR_StrategyMarker', Marker)
		return; // this map was handled already
	World.Spawn(class'UR_StrategyMarker');
	if (!Spike.bHostingServer)
		return;
	class'UR_Log'.static.Add("Strategy: the host is on the Avenger (screen " $ Screen.Class.Name $ ")");
	Spike.OnHostLeftMission();
	class'UR_IntroSync'.static.HostOnAvenger(Spike); // a new campaign: the intro, after the pre-intro
}

defaultproperties
{
	ScreenClass = none // any screen: only the strategy layer is used, see OnInit
}
