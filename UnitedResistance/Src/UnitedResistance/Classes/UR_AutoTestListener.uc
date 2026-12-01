//---------------------------------------------------------------------------------------
//  FILE:    UR_AutoTestListener.uc
//  PURPOSE: (dev) On every screen, make sure the current map has a UR_AutoTestRunner when the
//           automated test mode is active (see UR_AutoTest). Does nothing otherwise.
//---------------------------------------------------------------------------------------

class UR_AutoTestListener extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	local UR_AutoTest Test;
	local UR_AutoTestRunner Runner;
	local WorldInfo World;

	World = class'WorldInfo'.static.GetWorldInfo();
	Test = class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest();
	if (Test == none || !Test.IsActive(World))
		return;

	foreach World.AllActors(class'UR_AutoTestRunner', Runner)
	{
		return; // already running on this map
	}
	Runner = World.Spawn(class'UR_AutoTestRunner');
	Runner.Test = Test;
	Test.NextPhase();
	`log("AUTOTEST runner started on screen " $ Screen.Class.Name $ " (role " $ Test.Role $ ")",, 'UnitedResistance');
}

defaultproperties
{
	ScreenClass = none // every screen
}
