//---------------------------------------------------------------------------------------
//  FILE:    UR_UITransfer.uc
//  PURPOSE: Client, between the host's Avenger and its mission (both ways): a dark screen "with the host, on the
//           way…" over the main menu, with the mission's picture (the game's, from its mission window; #22: a still
//           screen, not a loading movie: the game's network goes silent while a movie plays, and this is a reconnection). The host's server goes down while it creates the mission or travels back to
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

const IMAGE_WIDTH = 640;
const IMAGE_HEIGHT = 360;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Background, Frame;
	local UIImage Picture;
	local UR_NetSpike Spike;
	local float LineY;

	super.InitScreen(InitController, InitMovie, InitName);
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Background = Spawn(class'UIPanel', self).InitPanel('UR_TransferBG', class'UIUtilities_Controls'.const.MC_GenericPixel);
	// (well past the screen's edges: the UI's area is not the whole screen on every aspect ratio; playtest 4)
	Background.SetPosition(-2000, -2000);
	Background.SetSize(Movie.UI_RES_X + 4000, Movie.UI_RES_Y + 4000);
	Background.SetColor("000000");
	// #22: the mission left for (recorded on the squad screen, RecordMission): its picture in a thin frame of the
	// game's colour, its name, its details, the squad; then the way and the Cancel button. Centred as a whole.
	LineY = Movie.UI_RES_Y / 2 - ((Spike != none && Spike.TransferImage != "") ? 340 : 60);
	if (Spike != none && Spike.TransferImage != "")
	{
		Frame = Spawn(class'UIPanel', self).InitPanel('UR_TransferFrame', class'UIUtilities_Controls'.const.MC_GenericPixel);
		Frame.SetPosition(Movie.UI_RES_X / 2 - IMAGE_WIDTH / 2 - 2, LineY - 2);
		Frame.SetSize(IMAGE_WIDTH + 4, IMAGE_HEIGHT + 4);
		Frame.SetColor(class'UIUtilities_Colors'.const.NORMAL_HTML_COLOR);
		Picture = Spawn(class'UIImage', self).InitImage('UR_TransferPicture', Spike.TransferImage);
		Picture.SetPosition(Movie.UI_RES_X / 2 - IMAGE_WIDTH / 2, LineY);
		Picture.SetSize(IMAGE_WIDTH, IMAGE_HEIGHT);
		LineY += IMAGE_HEIGHT + 20;
	}
	if (Spike != none && Spike.TransferOpName != "")
	{
		AddLine('UR_TransferOpName', LineY, class'UIUtilities_Text'.static.GetColoredText(Caps(Spike.TransferOpName), eUIState_Header, 32));
		LineY += 45;
	}
	if (Spike != none && Spike.TransferDetails != "")
	{
		AddLine('UR_TransferDetails', LineY, class'UIUtilities_Text'.static.GetColoredText(Spike.TransferDetails, eUIState_Normal, 20));
		LineY += 35;
	}
	if (Spike != none && Spike.TransferSquad != "")
	{
		AddLine('UR_TransferSquad', LineY, class'UIUtilities_Text'.static.AddFontInfo(Spike.TransferSquad, false,,, 20));
		LineY += 60;
	}
	AddLine('UR_TransferTitle', LineY, class'UIUtilities_Text'.static.GetColoredText(
		(Spike != none && Spike.TransferKind == 1) ? m_strToMission : m_strToAvenger, eUIState_Header, 26));
	LineY += 45;
	AddLine('UR_TransferLine', LineY, class'UIUtilities_Text'.static.GetColoredText(m_strConnecting, eUIState_Normal, 20));
	LineY += 55;
	CancelButton = Spawn(class'UIButton', self).InitButton('UR_TransferCancel', class'UIDialogueBox'.default.m_strDefaultCancelLabel, OnCancelClicked);
	CancelButton.SetPosition(Movie.UI_RES_X / 2 - 75, LineY);
	CancelButton.SetWidth(150);
}

/// A centred line of text at this height.
simulated function AddLine(name LineName, float LineY, string Text)
{
	local UIText Line;

	Line = Spawn(class'UIText', self).InitText(LineName);
	Line.SetPosition(Movie.UI_RES_X / 2 - 700, LineY);
	Line.SetWidth(1400);
	Line.SetCenteredText(Text);
}

/// Client, the host launched the mission (UR_UISquadSelect.DepartLikeHost): what the transfer screen shows of it, both
/// ways (#22): its picture (its mission window's), its operation's name, its kind, objective, region and difficulty,
/// and the squad, each soldier in its player's colour.
static function RecordMission(XComGameState_MissionSite MissionState)
{
	local UR_NetSpike Spike;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference UnitRef;
	local string Details;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return;
	Spike.TransferImage = "";
	Spike.TransferOpName = "";
	Spike.TransferDetails = "";
	Spike.TransferSquad = "";
	if (MissionState == none)
		return;
	Spike.TransferImage = MissionState.GetMissionSource().MissionImage;
	Spike.TransferOpName = MissionState.GeneratedMission.BattleOpName;
	Details = MissionState.GetMissionSource().MissionPinLabel;
	if (MissionState.GetMissionObjectiveText() != "")
		Details $= (Details != "" ? "  -  " : "") $ MissionState.GetMissionObjectiveText();
	if (MissionState.GetWorldRegion() != none)
		Details $= (Details != "" ? "  -  " : "") $ MissionState.GetWorldRegion().GetMyTemplate().DisplayName;
	if (MissionState.GetMissionDifficultyLabel(true) != "")
		Details $= (Details != "" ? "  -  " : "") $ MissionState.GetMissionDifficultyLabel(true);
	Spike.TransferDetails = Details;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	if (XComHQ == none)
		return;
	foreach XComHQ.Squad(UnitRef)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitRef.ObjectID));
		if (Unit == none)
			continue;
		Spike.TransferSquad $= (Spike.TransferSquad != "" ? "   " : "") $ "<font color='#"
			$ class'UR_Players'.static.SlotHtmlColor(class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID)) $ "'>" $ Unit.GetName(eNameType_RankFull) $ "</font>";
	}
	class'UR_Log'.static.Add("Transfer: the mission recorded for the transfer screen: " $ Spike.TransferOpName $ " (" $ Details $ "), "
		$ XComHQ.Squad.Length $ " soldier(s)");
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
