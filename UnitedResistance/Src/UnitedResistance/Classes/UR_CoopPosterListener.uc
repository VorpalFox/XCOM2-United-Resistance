//---------------------------------------------------------------------------------------
//  FILE:    UR_CoopPosterListener.uc
//  PURPOSE: #125: the mission summary gets its co-op poster (UR_CoopPoster).
//---------------------------------------------------------------------------------------

class UR_CoopPosterListener extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	if (UIMissionSummary(Screen) != none)
		class'UR_CoopPoster'.static.Ensure();
}

defaultproperties
{
	ScreenClass = none // (UIMissionSummary, its subclasses)
}
