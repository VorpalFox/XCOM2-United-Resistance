//---------------------------------------------------------------------------------------
//  FILE:    UR_PreloadWaiter.uc
//  PURPOSE: Client, on a mission map opened in advance (2.0, issue #7, UR_MPTacticalGRI): joins the host's session
//           again from there, the way the main menu does (UR_NetSpike.PollJoin), while the host creates the mission. The
//           host then shares it as with a player back on its main menu: history and load request, and the battle starts
//           (UR_NetSpike.TryLoadSharedMission). If joining fails, back to the main menu, as before 2.0.
//           One per map, dies with it.
//---------------------------------------------------------------------------------------

class UR_PreloadWaiter extends Actor;

var bool bJoinStarted;
var string LastState;

event Tick(float DeltaTime)
{
	local UR_NetSpike Spike;
	local string JoinState;

	super.Tick(DeltaTime);
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || (Spike.PreloadMapName == "" && !Spike.bAvengerPreload))
	{
		Destroy();
		return;
	}
	if (!bJoinStarted)
	{
		bJoinStarted = true;
		Spike.StartJoin(Spike.JoinAddress != "" ? Spike.JoinAddress $ (Spike.JoinPort > 0 ? ":" $ Spike.JoinPort : "") : class'UR_Settings'.static.GetLastJoinAddress());
		Spike.bReconnecting = true; // the host is creating the mission (its server closed): the long delay
		return;
	}
	// A connection that closes here (the host's server down while it loads a save) must not make the game send us to the
	// title screen ("the active gamer profile changed", playtest): StartJoin cleared the game's flag that silences it.
	if (GetALocalPlayerController() != none)
		GetALocalPlayerController().bIgnoreNetworkMessages = true;
	Spike.CheckHistoryDelta(); // (2.0 #9: the host's changes that do not come)
	JoinState = Spike.PollJoin(DeltaTime);
	if (JoinState != LastState)
	{
		class'UR_Log'.static.Add("Preload: joining the host again: " $ (JoinState == "" ? "idle" : JoinState));
		LastState = JoinState;
	}
	if (JoinState == "failed" || JoinState == "refused" || JoinState == "closed")
	{
		class'UR_Log'.static.Add("Preload: could not join the host again (" $ JoinState $ "), back to the main menu");
		Spike.CancelPreload();
		GetALocalPlayerController().ConsoleCommand("disconnect");
		Destroy();
	}
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // the loading screen pauses the game: keep joining
}
