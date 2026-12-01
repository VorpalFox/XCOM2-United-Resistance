//---------------------------------------------------------------------------------------
//  FILE:    UR_Action_PlaySoundAndFlyOver.uc
//  PURPOSE: Replaces X2Action_PlaySoundAndFlyOver, the flyover message / sound above a unit,
//           often with a camera looking at it (ModClassOverrides in XComEngine.ini).
//           In MP the base class only plays it when the unit is visible to the local player. During a
//           co-op session the game believes it is MP on both sides (see UR_Session): play it like the
//           solo game (everything except concealed enemies); everywhere else, unchanged.
//---------------------------------------------------------------------------------------

class UR_Action_PlaySoundAndFlyOver extends X2Action_PlaySoundAndFlyOver;

function bool ShouldPlayFlyover()
{
	local bool bPlay;

	bPlay = DecideFlyover();
	if (class'UR_AutoTest'.static.TraceEnabled())
	{
		`log("AUTOTEST TRACE flyover: unit=" $ (Unit != none ? Unit.GetVisualizedGameState().GetFullName() : "none")
			@ "message='" $ FlyOverMessage $ "' lookAt=" $ LookAtDuration @ "play=" $ bPlay
			@ "coopSession=" $ class'UR_Session'.static.IsCoopSessionActive(),, 'UnitedResistance');
	}
	return bPlay;
}

function bool DecideFlyover()
{
	local XComGameState_Unit UnitState;

	if (!class'UR_Session'.static.IsCoopSessionActive())
		return super.ShouldPlayFlyover();

	// Solo behaviour: own units always, concealed enemies never, everything else yes.
	if (Unit != none && Unit.IsMine())
		return true;
	UnitState = XComGameState_Unit(Metadata.StateObject_NewState);
	return UnitState == none || !UnitState.IsConcealed();
}
