//---------------------------------------------------------------------------------------
//  FILE:    UR_AutoTestListener.uc
//  PURPOSE: (dev) On every screen, make sure the current map has a UR_AutoTestRunner when the
//           automated test mode is active (see UR_AutoTest). Does nothing otherwise.
//---------------------------------------------------------------------------------------

class UR_AutoTestListener extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	EnsureRunner("screen " $ Screen.Class.Name);
}

/// Also called by UR_HostRuleset when it starts: a mission launched from the Avenger waits for a key before any
/// screen opens, and the test must press it (UR_AutoTest.HostTick).
static function EnsureRunner(string Where)
{
	local UR_AutoTest Test;
	local UR_AutoTestRunner Runner;
	local WorldInfo World;

	World = class'WorldInfo'.static.GetWorldInfo();
	Test = class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest();
	if (Test == none || !Test.IsActive(World))
		return;

	foreach World.DynamicActors(class'UR_AutoTestRunner', Runner)
	{
		return; // already running on this map
	}
	Runner = World.Spawn(class'UR_AutoTestRunner');
	Runner.Test = Test;
	Test.NextPhase();
	class'UR_Log'.static.Add("AUTOTEST runner started on " $ Where $ " (role " $ Test.Role $ ")");
}

defaultproperties
{
	ScreenClass = none // every screen
}
