//---------------------------------------------------------------------------------------
//  FILE:    UR_Action_CameraFollowUnit.uc
//  PURPOSE: Replaces X2Action_CameraFollowUnit, the camera that follows a moving unit
//           (ModClassOverrides in XComEngine.ini).
//           In MP, the base class only follows the moves of concealed friendly units, so on a co-op
//           client the camera stayed on the squad while the enemies moved. On an interactive co-op
//           client, follow like the solo game; everywhere else, unchanged.
//           The move is only given a follow camera at all when it is visible to the local player
//           (X2VisualizerHelpers), like in solo.
//---------------------------------------------------------------------------------------

class UR_Action_CameraFollowUnit extends X2Action_CameraFollowUnit;

simulated state Executing
{
	function bool ShouldCameraFrameAction()
	{
		local XComGameState_Unit UnitState;
		local UR_AutoTest Test;

		if (class'UR_ClientRuleset'.static.IsCoopClientActive())
		{
			// (dev) count the enemy moves the camera follows, for the automated test
			UnitState = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(AbilityToFrame.InputContext.SourceObject.ObjectID));
			Test = class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest();
			if (!bNewUnitSelected && UnitState != none && UnitState.GetTeam() != eTeam_XCom && Test != none && Test.bActive)
				++Test.EnemyCameraFollows;
			return !bNewUnitSelected; // solo behaviour
		}
		return super.ShouldCameraFrameAction();
	}
}
