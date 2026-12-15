//---------------------------------------------------------------------------------------
//  FILE:    UR_IntroSync.uc
//  PURPOSE: A new campaign's cinematics on the players' screens too. The host's game plays the War of the Chosen
//           pre-intro (blocking: UIShellDifficulty.StartIntroMovie, WaitForMovie), then the intro as the loading
//           movie of the Avenger and of Gatecrasher. The host tells the players when each starts (CMD_INTRO: it
//           sees the 0.6 s StartIntroMovie timer from the main menu's poll, then that timer gone: the pre-intro over); a player on
//           its main menu plays the same movie, over the transfer screen (UR_UITransfer, "joining the host's
//           mission"), which stays there while the host's server is down during the mission's creation. A host who
//           skips the pre-intro reaches the Avenger sooner: the players skip to the intro with it.
//---------------------------------------------------------------------------------------

class UR_IntroSync extends Object;

const CMD_INTRO = "UR_Intro"; // H -> C (all): int 1 the pre-intro started, 2 the intro

/// Host, main menu poll: the difficulty screen about to play the intro (new campaign).
static function HostPoll(UIShell Shell, UR_NetSpike Spike)
{
	local UIScreen Difficulty;

	Difficulty = Shell.Movie.Pres.ScreenStack.GetFirstInstanceOf(class'UIShellDifficulty');
	if (Difficulty != none && Difficulty.IsTimerActive('StartIntroMovie'))
	{
		if (Spike.IntroSent == 0)
			Send(Spike, 1);
	}
	else if (Difficulty != none && Spike.IntroSent == 1)
	{
		// The pre-intro is over (it blocked the game, this is the first poll after it): the intro starts now, as the
		// loading movie of the Avenger, and the Avenger's own screens may not come before Gatecrasher (playtest 7).
		Send(Spike, 2);
	}
	else if (Difficulty == none)
	{
		Spike.IntroSent = 0;
	}
}

/// Host, on the Avenger: after the pre-intro, the intro plays as the loading movie.
static function HostOnAvenger(UR_NetSpike Spike)
{
	if (Spike.IntroSent == 1)
		Send(Spike, 2);
}

static function Send(UR_NetSpike Spike, int Movie)
{
	local array<byte> Params;

	Spike.IntroSent = Movie;
	class'UR_Players'.static.AddInt(Movie, Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_INTRO, Params);
	class'UR_Log'.static.Add("Intro: movie " $ Movie $ " sent to the players");
}

/// Client: the host's movie started. Only on our main menu (not in a mission or on the Avenger).
static function OnReceive(array<byte> RawParams)
{
	local int Movie;
	local UIShell Shell;
	local UR_NetSpike Spike;

	Movie = class'UR_Players'.static.GetInt(RawParams);
	Shell = class'UR_ShellListener'.static.FindShell();
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Shell == none || Spike == none)
	{
		class'UR_Log'.static.Add("Intro: movie " $ Movie $ " from the host, not on the main menu: ignored");
		return;
	}
	// The host goes to its mission: the main menu stays hidden until we are there (HostPlace: not "main menu" any more,
	// or UR_ShellListener.UpdateTransferScreen would close it).
	Spike.HostPlace = -1;
	Spike.TransferKind = 1;
	class'UR_UITransfer'.static.RecordMission(none); // not one we saw leave: no stale details of an earlier one (#22)
	if (Shell.Movie.Pres.ScreenStack.GetFirstInstanceOf(class'UR_UITransfer') == none)
	{
		Shell.Movie.Pres.ScreenStack.Push(Shell.Spawn(class'UR_UITransfer', Shell.Movie.Pres));
		++Spike.NumTransferScreens;
	}
	if (Movie == 1)
	{
		class'XComEngine'.static.PlayMovie(false, "CIN_XP_PreIntro.bk2", "X2_XP_01_PreIntro");
	}
	else
	{
		class'XComEngine'.static.StopCurrentMovie();
		class'XComEngine'.static.PlayMovie(false, "CIN_TP_Intro.bk2", "X2_001_Intro");
	}
	class'UR_Log'.static.Add("Intro: movie " $ Movie $ " played with the host");
}
