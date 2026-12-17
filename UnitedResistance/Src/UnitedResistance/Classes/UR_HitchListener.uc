//---------------------------------------------------------------------------------------
//  FILE:    UR_HitchListener.uc
//  PURPOSE: #81: the Avenger's screen events for UR_HitchLogger (which screen a slow frame comes after), solo included.
//  NOTE:    no reference to a screen or an actor is kept (listeners live for the whole game, see UR_ShellListener).
//---------------------------------------------------------------------------------------

class UR_HitchListener extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	class'UR_HitchLogger'.static.NoteScreenEvent("opened", Screen);
}

event OnReceiveFocus(UIScreen Screen)
{
	class'UR_HitchLogger'.static.NoteScreenEvent("back on top", Screen);
}

event OnRemoved(UIScreen Screen)
{
	class'UR_HitchLogger'.static.NoteScreenEvent("closed", Screen);
}

defaultproperties
{
	ScreenClass = none // any screen: only the Avenger's are used, see UR_HitchLogger.NoteScreenEvent
}
