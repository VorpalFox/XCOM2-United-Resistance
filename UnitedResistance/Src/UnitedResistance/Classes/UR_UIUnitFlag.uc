//---------------------------------------------------------------------------------------
//  FILE:    UR_UIUnitFlag.uc
//  PURPOSE: Replaces UIUnitFlag, the flag above each unit (ModClassOverrides).
//           Work item 2: during a co-op session (or while the client loads it), the soldiers controlled
//           by the other player show a "PARTNER" tag next to their nickname, so that each player sees
//           at a glance which soldiers are theirs. Unchanged elsewhere.
//---------------------------------------------------------------------------------------

class UR_UIUnitFlag extends UIUnitFlag;

var localized string m_strPartnerTag;

simulated function SetNames(string unitName, string unitNickName)
{
	if (IsPartnerUnit())
		unitNickName = (unitNickName == "") ? m_strPartnerTag : (unitNickName @ "-" @ m_strPartnerTag);
	super.SetNames(unitName, unitNickName);
}

/// True if this flag's unit is an XCOM soldier controlled by the other player.
simulated function bool IsPartnerUnit()
{
	local XComGameState_Unit Unit;

	if (!class'UR_Session'.static.IsCoopSessionOrLoading() || class'UR_Ownership'.static.IsPartnerAway())
		return false;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(StoredObjectID));
	return Unit != none && Unit.GetTeam() == eTeam_XCom
		&& class'UR_Ownership'.static.GetOwner(Unit.ObjectID) != class'UR_Ownership'.static.GetLocalOwner();
}

/// After the ownership table changed: rewrite the names of every unit flag.
static function RefreshAll()
{
	local XComPresentationLayer Pres;
	local UIUnitFlag Flag;
	local XComGameState_Unit Unit;

	Pres = XComPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres);
	if (Pres == none || Pres.m_kUnitFlagManager == none)
		return;
	foreach Pres.m_kUnitFlagManager.m_arrFlags(Flag)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Flag.StoredObjectID));
		if (Unit != none && Unit.GetTeam() == eTeam_XCom)
			Flag.UpdateFromUnitState(Unit, true);
	}
}
