//---------------------------------------------------------------------------------------
//  FILE:    UR_CareerListener.uc
//  PURPOSE: #95: the soldier detail (UIArmory_MainMenu) gets a CAREER button above its list, solo or co-op, on every
//           soldier: it opens the soldier's career sheet (UR_UICareer).
//---------------------------------------------------------------------------------------

class UR_CareerListener extends UIScreenListener;

const BUTTON_NAME = 'UR_CareerButton';
const BUTTON_WIDTH = 200;

var localized string m_strButton;

event OnInit(UIScreen Screen)
{
	AddButton(UIArmory_MainMenu(Screen));
}

event OnReceiveFocus(UIScreen Screen)
{
	AddButton(UIArmory_MainMenu(Screen));
}

function AddButton(UIArmory_MainMenu Screen)
{
	local UIButton Button;

	if (Screen == none || Screen.List == none)
		return;
	Button = UIButton(Screen.GetChildByName(BUTTON_NAME, false));
	if (Button == none)
	{
		Button = Screen.Spawn(class'UIButton', Screen).InitButton(BUTTON_NAME, m_strButton, OnCareerClicked);
		Button.SetWidth(BUTTON_WIDTH);
	}
	Button.SetPosition(Screen.List.X, Screen.List.Y - 45);
}

function OnCareerClicked(UIButton Button)
{
	local UIArmory_MainMenu Screen;
	local UR_UICareer Career;

	Screen = UIArmory_MainMenu(Button.Screen);
	if (Screen == none)
		return;
	Career = Screen.Movie.Pres.Spawn(class'UR_UICareer', Screen.Movie.Pres);
	Career.UnitID = Screen.GetUnitRef().ObjectID;
	Screen.Movie.Pres.ScreenStack.Push(Career, Screen.Movie.Pres.Get2DMovie());
}

defaultproperties
{
	ScreenClass = class'UIArmory_MainMenu'
}
