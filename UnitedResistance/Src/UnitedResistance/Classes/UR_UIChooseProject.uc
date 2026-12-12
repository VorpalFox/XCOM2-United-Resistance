//---------------------------------------------------------------------------------------
//  FILE:    UR_UIChooseProject.uc
//  PURPOSE: 3.0 (#13), host: a player's proving ground project. The game builds a proving ground project in the screen
//           itself (UIChooseProject.StartNewProvingGroundProject: the project, its cost, the facility's queue, the
//           event, the staff popup, the HQ's power), so the host runs it on an instance of the screen that is never
//           initialized nor shown (UR_Intents.StartProvingGround), instead of a copy of it.
//           Not a class override: the game's screen stays as it is everywhere.
//---------------------------------------------------------------------------------------

class UR_UIChooseProject extends UIChooseProject;

/// Starts the project as the screen's confirmation does, without the screen.
function StartHidden(StateObjectReference TechRef)
{
	History = `XCOMHISTORY;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	StartNewProvingGroundProject(TechRef);
}

/// The screen's own version reads its movie's stack: this one has no movie.
simulated function RefreshQueue()
{
	local UIFacility_ProvingGround QueueScreen;

	QueueScreen = UIFacility_ProvingGround(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UIFacility_ProvingGround'));
	if (QueueScreen != none)
	{
		QueueScreen.UpdateBuildQueue();
		QueueScreen.UpdateBuildProgress();
		QueueScreen.m_NewBuildQueue.DeactivateButtons();
	}
	`HQPRES.m_kAvengerHUD.UpdateResources();
}
