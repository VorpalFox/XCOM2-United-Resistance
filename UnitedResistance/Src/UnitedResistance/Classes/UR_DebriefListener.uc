//---------------------------------------------------------------------------------------
//  FILE:    UR_DebriefListener.uc
//  PURPOSE: #95: the after-action screen (the host's UIAfterAction, a client's UR_UIAfterAction) gets its debrief
//           (UR_Debrief).
//---------------------------------------------------------------------------------------

class UR_DebriefListener extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	if (UIAfterAction(Screen) != none)
		class'UR_Debrief'.static.Ensure();
}

defaultproperties
{
	ScreenClass = none // (UIAfterAction and its subclass)
}
