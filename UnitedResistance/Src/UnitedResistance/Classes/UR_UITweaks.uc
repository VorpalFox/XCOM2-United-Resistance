//---------------------------------------------------------------------------------------
//  FILE:    UR_UITweaks.uc
//  PURPOSE: Host: the mod's optional tweaks (UR_Tweaks), opened by the TWEAKS button of the main menu's co-op box once
//           hosting. A line per tweak: its name, what it does, and a button ON / OFF; a click switches it, kept in the
//           settings and sent to the players at once (UR_Tweaks.SetOn).
//---------------------------------------------------------------------------------------

class UR_UITweaks extends UIScreen;

const LINE_HEIGHT = 84; // a tweak: its name, its description on two lines
const FRAME_WIDTH = 860;
const BUTTON_WIDTH = 160;

var localized string m_strTitle;
var localized string m_strNote;  // what a tweak already gave stays
var localized string m_strClose;
var localized string m_strOn;
var localized string m_strOff;
var localized string m_strBlocked; // under the bigger missions: another mod manages the squad size, the rest still applies

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIBGBox Frame;
	local UIText Text;
	local UIButton Button;
	local int Tweak, Left, Top, FrameHeight, LineY;

	super.InitScreen(InitController, InitMovie, InitName);
	FrameHeight = 190 + LINE_HEIGHT * class'UR_Tweaks'.const.NUM_TWEAKS;
	Left = Movie.UI_RES_X / 2 - FRAME_WIDTH / 2;
	Top = Movie.UI_RES_Y / 2 - FrameHeight / 2;
	Frame = Spawn(class'UIBGBox', self).InitBG('UR_TweaksBG', Left, Top, FRAME_WIDTH, FrameHeight);
	Frame.SetAlpha(95);
	Text = Spawn(class'UIText', self).InitText('UR_TweaksTitle');
	Text.SetPosition(Left + 20, Top + 15);
	Text.SetWidth(FRAME_WIDTH - 40);
	Text.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(m_strTitle, eUIState_Header, 24));
	LineY = Top + 65;
	for (Tweak = 0; Tweak < class'UR_Tweaks'.const.NUM_TWEAKS; ++Tweak)
	{
		Text = Spawn(class'UIText', self).InitText(name("UR_TweakName" $ Tweak));
		Text.SetPosition(Left + 30, LineY + 2);
		Text.SetWidth(FRAME_WIDTH - BUTTON_WIDTH - 80);
		Text.SetText(class'UIUtilities_Text'.static.GetColoredText(Tweak < class'UR_Tweaks'.default.m_strNames.Length ? class'UR_Tweaks'.default.m_strNames[Tweak] : "", eUIState_Normal, 22));
		Text = Spawn(class'UIText', self).InitText(name("UR_TweakText" $ Tweak));
		Text.SetPosition(Left + 30, LineY + 30);
		Text.SetSize(FRAME_WIDTH - BUTTON_WIDTH - 80, LINE_HEIGHT - 30);
		if (Tweak == class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS && class'UR_BiggerMissions'.static.IsSquadSizeModded())
			Text.SetText(class'UIUtilities_Text'.static.GetColoredText(m_strBlocked, eUIState_Warning, 16));
		else
			Text.SetText(class'UIUtilities_Text'.static.GetColoredText(Tweak < class'UR_Tweaks'.default.m_strDescriptions.Length ? class'UR_Tweaks'.default.m_strDescriptions[Tweak] : "", eUIState_Disabled, 16));
		Button = Spawn(class'UIButton', self).InitButton(name("UR_Tweak" $ Tweak), "", OnTweakClicked);
		Button.SetPosition(Left + FRAME_WIDTH - BUTTON_WIDTH - 30, LineY + 8);
		Button.SetWidth(BUTTON_WIDTH);
		LineY += LINE_HEIGHT;
	}
	Text = Spawn(class'UIText', self).InitText('UR_TweaksNote');
	Text.SetPosition(Left + 30, LineY + 4);
	Text.SetWidth(FRAME_WIDTH - 60);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(m_strNote, eUIState_Warning, 16));
	Button = Spawn(class'UIButton', self).InitButton('UR_TweaksClose', m_strClose, OnCloseClicked);
	Button.SetPosition(Movie.UI_RES_X / 2 - 120, LineY + 50);
	Button.SetWidth(240);
	UpdateButtons();
}

function UpdateButtons()
{
	local UIButton Button;
	local int Tweak;
	local bool bOn;

	for (Tweak = 0; Tweak < class'UR_Tweaks'.const.NUM_TWEAKS; ++Tweak)
	{
		Button = UIButton(GetChildByName(name("UR_Tweak" $ Tweak), false));
		bOn = class'UR_Tweaks'.static.IsOn(Tweak);
		Button.SetText(bOn ? m_strOn : m_strOff);
		Button.SetBad(!bOn);
	}
}

function OnTweakClicked(UIButton Button)
{
	local int Tweak;

	Tweak = int(Mid(string(Button.MCName), Len("UR_Tweak")));
	if (Tweak < 0 || Tweak >= class'UR_Tweaks'.const.NUM_TWEAKS)
		return;
	class'UR_Tweaks'.static.SetOn(Tweak, !class'UR_Tweaks'.static.IsOn(Tweak));
	UpdateButtons();
}

function OnCloseClicked(UIButton Button)
{
	CloseScreen();
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (cmd == class'UIUtilities_Input'.const.FXS_KEY_ESCAPE || cmd == class'UIUtilities_Input'.const.FXS_BUTTON_B)
	{
		CloseScreen();
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

defaultproperties
{
	InputState = eInputState_Consume;
}
