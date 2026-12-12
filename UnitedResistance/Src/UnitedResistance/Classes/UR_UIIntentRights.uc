//---------------------------------------------------------------------------------------
//  FILE:    UR_UIIntentRights.uc
//  PURPOSE: 3.0, host: what the players may do on its Avenger (UR_Intents), opened by the RIGHTS button of the main
//           menu's co-op box once hosting. A line per action category: its name, and a button with its right; a click
//           goes to the next one (start and replace, start only, nothing; allowed, nothing where the game has no
//           replacement). Each change is kept in the settings and sent to the players at once (UR_Intents.SetRight).
//---------------------------------------------------------------------------------------

class UR_UIIntentRights extends UIScreen;

const LINE_HEIGHT = 50;
const FRAME_WIDTH = 800;
const BUTTON_WIDTH = 280;

var localized string m_strTitle;
var localized string m_strClose;

var array<string> Categories; // in the lines' order

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIBGBox Frame;
	local UIText Text;
	local UIButton Button;
	local int Idx, Left, Top;

	super.InitScreen(InitController, InitMovie, InitName);
	Categories = class'UR_Intents'.static.AllCategories();
	Left = Movie.UI_RES_X / 2 - FRAME_WIDTH / 2;
	Top = Movie.UI_RES_Y / 2 - (130 + LINE_HEIGHT * Categories.Length) / 2;
	Frame = Spawn(class'UIBGBox', self).InitBG('UR_RightsBG', Left, Top, FRAME_WIDTH, 130 + LINE_HEIGHT * Categories.Length);
	Frame.SetAlpha(95);
	Text = Spawn(class'UIText', self).InitText('UR_RightsTitle');
	Text.SetPosition(Left + 20, Top + 15);
	Text.SetWidth(FRAME_WIDTH - 40);
	Text.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(m_strTitle, eUIState_Header, 24));
	for (Idx = 0; Idx < Categories.Length; ++Idx)
	{
		Text = Spawn(class'UIText', self).InitText(name("UR_RightName" $ Idx));
		Text.SetPosition(Left + 30, Top + 70 + LINE_HEIGHT * Idx);
		Text.SetWidth(FRAME_WIDTH - BUTTON_WIDTH - 70);
		Text.SetText(class'UIUtilities_Text'.static.GetColoredText(class'UR_Intents'.static.CategoryLabel(Categories[Idx]), eUIState_Normal, 20));
		Button = Spawn(class'UIButton', self).InitButton(name("UR_Right" $ Idx), "", OnRightClicked);
		Button.SetPosition(Left + FRAME_WIDTH - BUTTON_WIDTH - 30, Top + 65 + LINE_HEIGHT * Idx);
		Button.SetWidth(BUTTON_WIDTH);
	}
	Button = Spawn(class'UIButton', self).InitButton('UR_RightsClose', m_strClose, OnCloseClicked);
	Button.SetPosition(Movie.UI_RES_X / 2 - 120, Top + 75 + LINE_HEIGHT * Categories.Length);
	Button.SetWidth(240);
	UpdateButtons();
}

function UpdateButtons()
{
	local UIButton Button;
	local int Idx, Right;

	for (Idx = 0; Idx < Categories.Length; ++Idx)
	{
		Button = UIButton(GetChildByName(name("UR_Right" $ Idx), false));
		Right = class'UR_Intents'.static.RightOf(Categories[Idx]);
		Button.SetText(class'UR_Intents'.static.RightLabel(Categories[Idx], Right));
		Button.SetBad(Right == class'UR_Intents'.const.RIGHT_NONE);
	}
}

/// The next right: start and replace -> start only -> nothing -> start and replace (allowed <-> nothing without replacement).
function OnRightClicked(UIButton Button)
{
	local int Idx;

	Idx = int(Mid(string(Button.MCName), Len("UR_Right")));
	if (Idx < 0 || Idx >= Categories.Length)
		return;
	class'UR_Intents'.static.SetRight(Categories[Idx], NextRight(Categories[Idx], class'UR_Intents'.static.RightOf(Categories[Idx])));
	UpdateButtons();
}

static function int NextRight(string Category, int Right)
{
	if (Right == class'UR_Intents'.const.RIGHT_NONE)
		return class'UR_Intents'.const.RIGHT_FULL;
	if (Right == class'UR_Intents'.const.RIGHT_FULL && class'UR_Intents'.static.HasReplace(Category))
		return class'UR_Intents'.const.RIGHT_START;
	return class'UR_Intents'.const.RIGHT_NONE;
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
