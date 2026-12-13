//---------------------------------------------------------------------------------------
//  FILE:    UR_UIIntentRights.uc
//  PURPOSE: 3.0, host: what the players may do on its Avenger (UR_Intents), opened by the RIGHTS button of the main
//           menu's co-op box once hosting. The categories in groups under their title (UR_Intents.RIGHTS_GROUPS); a line
//           per category: its name, and a button with its right; a click goes to the next one (everything, the first
//           level, nothing for a category with levels; allowed, nothing for the others). Each change is kept in the
//           settings and sent to the players at once (UR_Intents.SetRight).
//---------------------------------------------------------------------------------------

class UR_UIIntentRights extends UIScreen;

const LINE_HEIGHT = 46;
const GROUP_HEIGHT = 44; // a group's title
const NUM_GROUPS = 3;
const FRAME_WIDTH = 860;
const BUTTON_WIDTH = 330;

var localized string m_strTitle;
var localized string m_strClose;
var localized string m_strGroupResearch;  // the groups' titles (UR_Intents.RIGHTS_GROUPS)
var localized string m_strGroupBuild;
var localized string m_strGroupSpend;

var array<string> Categories; // in the lines' order

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIBGBox Frame;
	local UIText Text;
	local UIButton Button;
	local int Idx, Left, Top, FrameHeight, LineY, Group, LastGroup;

	super.InitScreen(InitController, InitMovie, InitName);
	Categories = class'UR_Intents'.static.AllCategories();
	FrameHeight = 130 + LINE_HEIGHT * Categories.Length + GROUP_HEIGHT * NUM_GROUPS;
	Left = Movie.UI_RES_X / 2 - FRAME_WIDTH / 2;
	Top = Movie.UI_RES_Y / 2 - FrameHeight / 2;
	Frame = Spawn(class'UIBGBox', self).InitBG('UR_RightsBG', Left, Top, FRAME_WIDTH, FrameHeight);
	Frame.SetAlpha(95);
	Text = Spawn(class'UIText', self).InitText('UR_RightsTitle');
	Text.SetPosition(Left + 20, Top + 15);
	Text.SetWidth(FRAME_WIDTH - 40);
	Text.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(m_strTitle, eUIState_Header, 24));
	LineY = Top + 65;
	LastGroup = -1;
	for (Idx = 0; Idx < Categories.Length; ++Idx)
	{
		// a group's title before its first line
		Group = class'UR_Intents'.static.GroupOf(Categories[Idx]);
		if (Group != LastGroup)
		{
			LastGroup = Group;
			Text = Spawn(class'UIText', self).InitText(name("UR_RightsGroup" $ Group));
			Text.SetPosition(Left + 20, LineY + 6);
			Text.SetWidth(FRAME_WIDTH - 40);
			Text.SetText(class'UIUtilities_Text'.static.GetColoredText(GroupTitle(Group), eUIState_Highlight, 22));
			LineY += GROUP_HEIGHT;
		}
		Text = Spawn(class'UIText', self).InitText(name("UR_RightName" $ Idx));
		Text.SetPosition(Left + 45, LineY + 5);
		Text.SetWidth(FRAME_WIDTH - BUTTON_WIDTH - 85);
		Text.SetText(class'UIUtilities_Text'.static.GetColoredText(class'UR_Intents'.static.CategoryLabel(Categories[Idx]), eUIState_Normal, 20));
		Button = Spawn(class'UIButton', self).InitButton(name("UR_Right" $ Idx), "", OnRightClicked);
		Button.SetPosition(Left + FRAME_WIDTH - BUTTON_WIDTH - 30, LineY);
		Button.SetWidth(BUTTON_WIDTH);
		LineY += LINE_HEIGHT;
	}
	Button = Spawn(class'UIButton', self).InitButton('UR_RightsClose', m_strClose, OnCloseClicked);
	Button.SetPosition(Movie.UI_RES_X / 2 - 120, LineY + 15);
	Button.SetWidth(240);
	UpdateButtons();
}

function string GroupTitle(int Group)
{
	switch (Group)
	{
	case 0: return m_strGroupResearch;
	case 1: return m_strGroupBuild;
	}
	return m_strGroupSpend;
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

/// The next right: everything -> the first level -> nothing -> everything (allowed <-> nothing without levels).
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
	if (Right == class'UR_Intents'.const.RIGHT_FULL && class'UR_Intents'.static.HasLevels(Category))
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
