//---------------------------------------------------------------------------------------
//  FILE:    UR_TestMindControlEffect.uc
//  PURPOSE: (dev) Autotest -MindControl (#127): a mind control applied the way the Community Highlander applies it in
//           a multiplayer game (its issue 188): the unit is not moved to its controller's group. The release is the
//           game's own (the effect state looks up Mindspin's effect).
//---------------------------------------------------------------------------------------

class UR_TestMindControlEffect extends X2Effect_MindControl;

simulated function UpdateAIData(XComGameState NewGameState, XComGameState_Unit MindControlledUnit, bool MindControlAdded)
{
	if (!MindControlAdded)
		super.UpdateAIData(NewGameState, MindControlledUnit, MindControlAdded);
}
