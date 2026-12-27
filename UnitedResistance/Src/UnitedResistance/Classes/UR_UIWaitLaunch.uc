//---------------------------------------------------------------------------------------
//  FILE:    UR_UIWaitLaunch.uc
//  PURPOSE: Client, the mission launched with everyone ready (UR_SquadReady): from its geoscape until the host confirms
//           the mission on the Skyranger's arrival (UISkyrangerArrives, the host's) or cancels it. Nothing can be done
//           meanwhile: the line "waiting for the host to launch the mission" and every key and click taken (playtest 6:
//           the client came back to its geoscape and could act or leave it while the host confirmed). UR_PostMission
//           opens it and closes it: the host cancelled (the client is free again), or the mission loads. Once the
//           Skyranger is there, a second line tells what the host can choose, view only.
//---------------------------------------------------------------------------------------

class UR_UIWaitLaunch extends UIScreen;

var localized string m_strArrival; // "%CHOICES"

var UIBGBox Background;
var UIText Arrival;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIText Line;

	super.InitScreen(InitController, InitMovie, InitName);
	Background = Spawn(class'UIBGBox', self).InitBG('UR_WaitLaunchBG', Movie.UI_RES_X / 2 - 420, 90, 840, 60);
	Background.SetAlpha(85);
	Line = Spawn(class'UIText', self).InitText('UR_WaitLaunchLine');
	Line.SetPosition(Movie.UI_RES_X / 2 - 400, 103);
	Line.SetWidth(800);
	Line.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(class'UR_GeoscapeSync'.default.m_strWaitingLaunch, eUIState_Warning, 26));
	Arrival = Spawn(class'UIText', self).InitText('UR_WaitLaunchArrival');
	Arrival.SetPosition(Movie.UI_RES_X / 2 - 400, 148);
	Arrival.SetWidth(800);
}

/// The Skyranger is there: the host's choices ("": not yet).
simulated function ShowArrival(string Text)
{
	if (Text != "")
		Text = class'UIUtilities_Text'.static.AlignCenter(class'UIUtilities_Text'.static.GetColoredText(Text, eUIState_Normal, 22));
	if (Arrival.HtmlText == Text)
		return;
	Arrival.SetHtmlText(Text);
	Background.SetHeight(Text != "" ? 100 : 60);
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	return true; // (the geoscape under it, and the pause menu, stay out of reach)
}

defaultproperties
{
	InputState = eInputState_Consume;
	bConsumeMouseEvents = true;
}
