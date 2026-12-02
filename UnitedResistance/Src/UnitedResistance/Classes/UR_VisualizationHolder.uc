//---------------------------------------------------------------------------------------
//  FILE:    UR_VisualizationHolder.uc
//  PURPOSE: Keeps the original BuildVisualizationFn of an ability template whose visualization
//           UR_Visualizations.CoopFraming_BuildVisualization wraps (one holder per template, see
//           UR_Visualizations.WrapFramingTemplates).
//---------------------------------------------------------------------------------------

class UR_VisualizationHolder extends Object;

var delegate<BuildVisualizationDelegate> OriginalFn;

delegate BuildVisualizationDelegate(XComGameState VisualizeGameState);

function CallOriginal(XComGameState VisualizeGameState)
{
	OriginalFn(VisualizeGameState);
}

/// (automated test) The kept original is the mod's overwatch copy.
function bool OriginalIsOverwatchCopy()
{
	local delegate<BuildVisualizationDelegate> CopyFn;

	CopyFn = class'UR_Visualizations'.static.OverwatchAbility_BuildVisualization;
	return OriginalFn == CopyFn;
}
