//---------------------------------------------------------------------------------------
//  FILE:    UR_HackRuleHolder.uc
//  PURPOSE: Keeps another mod's rule for the end of a hack (X2AbilityTemplate.BuildNewGameStateFn), run by
//           UR_AbilityRules.OtherModHack_BuildGameState (one holder per ability template).
//---------------------------------------------------------------------------------------

class UR_HackRuleHolder extends Object;

var delegate<BuildNewGameStateDelegate> OriginalFn;

delegate XComGameState BuildNewGameStateDelegate(XComGameStateContext Context);

function XComGameState CallOriginal(XComGameStateContext Context)
{
	return OriginalFn(Context);
}
