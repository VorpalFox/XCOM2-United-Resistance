//---------------------------------------------------------------------------------------
//  FILE:    UR_Action_ExitCover.uc
//  PURPOSE: Replaces X2Action_ExitCover, the start of a shot / ability: the unit leaves its cover,
//           the fog of war is revealed around it and the camera frames it (ModClassOverrides).
//           In MP the base class never reveals the fog and only frames enemies visible to the local
//           player. During a co-op session (host or client, see UR_Session), behave like the solo game; elsewhere, unchanged.
//---------------------------------------------------------------------------------------

class UR_Action_ExitCover extends X2Action_ExitCover;

simulated state Executing
{
	function bool ShouldRevealFOW()
	{
		if (class'UR_Session'.static.IsCoopSessionActive())
			return !bSkipFOWReveal; // solo behaviour
		return super.ShouldRevealFOW();
	}

	function bool ShouldFrameCamera()
	{
		if (class'UR_Session'.static.IsCoopSessionActive())
			return !bDoNotAddFramingCamera && !bNewUnitSelected; // solo behaviour
		return super.ShouldFrameCamera();
	}
}
