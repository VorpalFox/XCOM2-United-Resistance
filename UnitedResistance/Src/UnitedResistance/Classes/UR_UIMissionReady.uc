//---------------------------------------------------------------------------------------
//  FILE:    UR_UIMissionReady.uc
//  PURPOSE: The window of UR_MissionReady, on the host and the clients: the mission about to start, who is ready, our READY
//           button, and on the host the one that gives up the launch. It takes every key and click until then.
//---------------------------------------------------------------------------------------

class UR_UIMissionReady extends UIScreen;

var int MissionID;
var bool bCanCancel;    // host: a mission window to go back to
var float LaunchTime;   // host: everyone ready, the launch at this time (0: not yet)
var bool bLaunched;
var UIText Line;
var UIButton ReadyButton, CancelButton;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIBGBox Background;
	local UIText Title;
	local int Left, Top;

	super.InitScreen(InitController, InitMovie, InitName);
	Left = Movie.UI_RES_X / 2 - 460;
	Top = Movie.UI_RES_Y / 2 - 120;
	Background = Spawn(class'UIBGBox', self).InitBG('UR_MissionReadyBG', Left, Top, 920, 220);
	Background.SetAlpha(90);
	Title = Spawn(class'UIText', self).InitText('UR_MissionReadyTitle');
	Title.SetPosition(Left + 20, Top + 20);
	Title.SetWidth(880);
	Title.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(Repl(class'UR_MissionReady'.default.m_strTitle, "%MISSION",
		class'UR_MissionReady'.static.MissionName(MissionID)), eUIState_Warning, 28));
	Line = Spawn(class'UIText', self).InitText('UR_MissionReadyLine');
	Line.SetPosition(Left + 20, Top + 80);
	Line.SetWidth(880);
	ReadyButton = Spawn(class'UIButton', self).InitButton('UR_MissionReadyButton', class'UR_SquadReady'.default.m_strReady, OnReadyClicked);
	ReadyButton.SetPosition(Left + 20, Top + 165);
	if (!bCanCancel)
		return;
	CancelButton = Spawn(class'UIButton', self).InitButton('UR_MissionReadyCancel', class'UR_MissionReady'.default.m_strCancel, OnCancelClicked);
	CancelButton.SetPosition(Left + 620, Top + 165);
}

simulated function Update(bool bReady, string LineText)
{
	local string Label;

	Label = bReady ? class'UR_SquadReady'.default.m_strNotReady : class'UR_SquadReady'.default.m_strReady;
	if (ReadyButton.Text != Label)
		ReadyButton.SetText(Label);
	Line.SetHtmlText(LineText); // (only when it changed)
}

/// Everyone is ready: nothing to change any more.
simulated function Lock()
{
	if (!ReadyButton.bIsVisible)
		return;
	ReadyButton.Hide();
	if (CancelButton != none)
		CancelButton.Hide();
}

simulated function OnReadyClicked(UIButton Button)
{
	if (!ReadyButton.bIsVisible)
		return;
	if (class'UR_HQGame'.static.IsStrategyClient())
		class'UR_SquadReady'.static.ToggleClientReady();
	else
		class'UR_SquadReady'.static.ToggleHostReady();
}

simulated function OnCancelClicked(UIButton Button)
{
	class'UR_MissionReady'.static.HostCancel(self);
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (!CheckInputIsReleaseOrDirectionRepeat(cmd, arg))
		return true;
	switch (cmd)
	{
	case class'UIUtilities_Input'.const.FXS_BUTTON_A:
	case class'UIUtilities_Input'.const.FXS_KEY_ENTER:
		OnReadyClicked(ReadyButton);
		break;
	case class'UIUtilities_Input'.const.FXS_BUTTON_B:
	case class'UIUtilities_Input'.const.FXS_KEY_ESCAPE:
		OnCancelClicked(CancelButton);
		break;
	}
	return true; // (what is under it stays out of reach)
}

defaultproperties
{
	InputState = eInputState_Consume;
	bConsumeMouseEvents = true;
}
