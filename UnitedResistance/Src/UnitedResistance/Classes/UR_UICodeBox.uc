//---------------------------------------------------------------------------------------
//  FILE:    UR_UICodeBox.uc
//  PURPOSE: #108, the host's session code (its Steam game server's id) in a framed zone: a click anywhere on it copies
//           the code. It says so, lights up under the mouse, and says COPIED for a moment after the click.
//---------------------------------------------------------------------------------------

class UR_UICodeBox extends UIPanel;

const BOX_HEIGHT = 62;
const PADDING = 10;
const FILL_ALPHA = 60;
const HOVER_ALPHA = 35;
const COPIED_TIME = 2.5; // seconds

var localized string m_strTitle;
var localized string m_strHint;
var localized string m_strCopied;

var string Code;
var UIPanel Fill;
var UIText HintText, CodeText;

simulated function UR_UICodeBox InitCodeBox(name InitName, float BoxWidth)
{
	local UIBGBox Frame;

	InitPanel(InitName);
	Fill = Spawn(class'UIPanel', self).InitPanel('UR_CodeFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetSize(BoxWidth, BOX_HEIGHT);
	Fill.ProcessMouseEvents(OnFillMouseEvent); // (the only part that takes the mouse)
	Frame = Spawn(class'UIBGBox', self).InitBG('UR_CodeFrame', 0, 0, BoxWidth, BOX_HEIGHT);
	Frame.SetOutline(true, class'UIUtilities_Colors'.const.NORMAL_HTML_COLOR);
	Frame.DisableMouseHit();
	NewText('UR_CodeTitle', 4, BoxWidth).SetText(class'UIUtilities_Text'.static.GetColoredText(m_strTitle, eUIState_Normal, 14));
	HintText = NewText('UR_CodeHint', 4, BoxWidth);
	CodeText = NewText('UR_CodeText', 24, BoxWidth);
	ShowHover(false);
	ShowHint();
	return self;
}

simulated function UIText NewText(name TextName, float PosY, float BoxWidth)
{
	local UIText Text;

	Text = Spawn(class'UIText', self).InitText(TextName);
	Text.SetPosition(PADDING, PosY);
	Text.SetWidth(BoxWidth - 2 * PADDING);
	Text.DisableMouseHit();
	return Text;
}

simulated function SetCode(string NewCode)
{
	if (Code == NewCode)
		return;
	Code = NewCode;
	CodeText.SetText(class'UIUtilities_Text'.static.GetColoredText(Code, eUIState_Header, 26));
	ShowHint();
}

simulated function OnFillMouseEvent(UIPanel Panel, int Cmd)
{
	switch (Cmd)
	{
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_IN:
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_OVER:
		ShowHover(true);
		break;
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_OUT:
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_RELEASE_OUTSIDE:
		ShowHover(false);
		break;
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_UP:
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_DOUBLE_UP:
		CopyCode();
		break;
	}
}

simulated function CopyCode()
{
	Movie.Pres.GetALocalPlayerController().CopyToClipboard(Code);
	SetHint(m_strCopied, eUIState_Good);
	SetTimer(COPIED_TIME, false, nameof(ShowHint));
	class'UR_Log'.static.Add("Shell: session code copied to the clipboard: " $ Code);
}

simulated function ShowHover(bool bHover)
{
	Fill.SetColor(bHover ? class'UIUtilities_Colors'.const.NORMAL_HTML_COLOR : class'UIUtilities_Colors'.const.BLACK_HTML_COLOR);
	Fill.SetAlpha(bHover ? HOVER_ALPHA : FILL_ALPHA);
}

simulated function ShowHint()
{
	SetHint(m_strHint, eUIState_Normal);
}

simulated function SetHint(string Hint, EUIState HintState)
{
	HintText.SetHtmlText(class'UIUtilities_Text'.static.AlignRight(class'UIUtilities_Text'.static.GetColoredText(Hint, HintState, 14)));
}

defaultproperties
{
	bIsNavigable = false
}
