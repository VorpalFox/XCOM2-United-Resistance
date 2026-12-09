//---------------------------------------------------------------------------------------
//  FILE:    UR_UITransfer.uc
//  PURPOSE: Client, between the host's Avenger and its mission (both ways): a black screen "with the host, on the
//           way…" over the main menu. The host's server goes down while it creates the mission or travels back to
//           the Avenger, so the client goes through the main menu to join again (UR_NetSpike.TransferKind, set when
//           the connection is lost there); the player no longer sees that menu. It goes with the main menu when the
//           next map loads; UR_ShellListener removes it earlier when the join fails, or when the host is on its
//           main menu itself (UR_Players.CMD_HOST_PLACE). Its Cancel button (or Escape) leaves the session: the main menu
//           comes back at once (playtest: the host gone, the screen waited for it).
//---------------------------------------------------------------------------------------

class UR_UITransfer extends UIScreen;

var localized string m_strToMission;   // TransferKind 1
var localized string m_strToAvenger;   // TransferKind 2
var localized string m_strConnecting;  // the line below

var UIButton CancelButton;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Background;
	local UIText Title, Line;
	local UR_NetSpike Spike;

	super.InitScreen(InitController, InitMovie, InitName);
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Background = Spawn(class'UIPanel', self).InitPanel('UR_TransferBG', class'UIUtilities_Controls'.const.MC_GenericPixel);
	// (well past the screen's edges: the UI's area is not the whole screen on every aspect ratio; playtest 4)
	Background.SetPosition(-2000, -2000);
	Background.SetSize(Movie.UI_RES_X + 4000, Movie.UI_RES_Y + 4000);
	Background.SetColor("000000");
	Title = Spawn(class'UIText', self).InitText('UR_TransferTitle');
	Title.SetPosition(Movie.UI_RES_X / 2 - 600, Movie.UI_RES_Y / 2 - 40);
	Title.SetWidth(1200);
	Title.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(
		(Spike != none && Spike.TransferKind == 1) ? m_strToMission : m_strToAvenger, eUIState_Header, 32));
	Line = Spawn(class'UIText', self).InitText('UR_TransferLine');
	Line.SetPosition(Movie.UI_RES_X / 2 - 600, Movie.UI_RES_Y / 2 + 10);
	Line.SetWidth(1200);
	Line.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(m_strConnecting, eUIState_Normal, 20));
	CancelButton = Spawn(class'UIButton', self).InitButton('UR_TransferCancel', class'UIDialogueBox'.default.m_strDefaultCancelLabel, OnCancelClicked);
	CancelButton.SetPosition(Movie.UI_RES_X / 2 - 75, Movie.UI_RES_Y / 2 + 80);
	CancelButton.SetWidth(150);
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if ((cmd == class'UIUtilities_Input'.const.FXS_KEY_ESCAPE || cmd == class'UIUtilities_Input'.const.FXS_BUTTON_B
		|| cmd == class'UIUtilities_Input'.const.FXS_R_MOUSE_DOWN)
		&& CheckInputIsReleaseOrDirectionRepeat(cmd, arg))
		Cancel();
	return true; // the main menu under it stays out of reach
}

simulated function OnCancelClicked(UIButton Button)
{
	Cancel();
}

/// Not waiting for the host any more: out of its session, the main menu shown again.
simulated function Cancel()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	class'UR_Log'.static.Add("Transfer: cancelled by the player, leaving the session");
	if (Spike != none)
	{
		Spike.TransferKind = 0;
		Spike.TransferPolls = 0;
		Spike.bRejoinPending = false;
		Spike.LeaveSession();
	}
	CloseScreen();
}

defaultproperties
{
	InputState = eInputState_Consume;
	bConsumeMouseEvents = true;
}
