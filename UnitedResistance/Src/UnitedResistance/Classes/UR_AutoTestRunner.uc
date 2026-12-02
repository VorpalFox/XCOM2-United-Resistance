//---------------------------------------------------------------------------------------
//  FILE:    UR_AutoTestRunner.uc
//  PURPOSE: (dev) Drives UR_AutoTest every frame. One per map (actors die with the map):
//           spawned by UR_AutoTestListener when the test mode is active.
//---------------------------------------------------------------------------------------

class UR_AutoTestRunner extends Actor;

var UR_AutoTest Test;

event Tick(float DeltaTime)
{
	if (Test != none && Test.bActive)
		Test.Tick(DeltaTime, self);
}

defaultproperties
{
	TickGroup = TG_PreAsyncWork
	bAlwaysTick = true // also while the game is paused (loading of a mission launched from the Avenger)
}
