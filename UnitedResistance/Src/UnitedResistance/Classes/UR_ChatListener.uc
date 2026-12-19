//---------------------------------------------------------------------------------------
//  FILE:    UR_ChatListener.uc
//  PURPOSE: #99: on every screen, a UR_Chat on the current map (the chat's key, its messages on screen).
//---------------------------------------------------------------------------------------

class UR_ChatListener extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	class'UR_Chat'.static.Ensure();
}

defaultproperties
{
	ScreenClass = none // every screen
}
