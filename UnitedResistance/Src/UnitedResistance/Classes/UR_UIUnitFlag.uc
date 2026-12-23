//---------------------------------------------------------------------------------------
//  FILE:    UR_UIUnitFlag.uc
//  PURPOSE: Replaces UIUnitFlag, the flag above each unit (ModClassOverrides).
//           Work item 2: during a co-op session (or while the client loads it), the soldiers controlled
//           by the other player show a "PARTNER" tag next to their nickname, so that each player sees
//           at a glance which soldiers are theirs. With more than 2 players, the tag is the owner's
//           number instead ("PLAYER 3"). Unchanged elsewhere.
//           #123: an enemy's debuff realized again twice a second, the Pincer rule's (UR_Effect_Pincer) following the
//           units' moves (the base flag realizes it only when the enemy's own state changes), and a short flyover above
//           the enemy as it becomes Outflanked (each machine from its own history: the host and the clients alike).
//---------------------------------------------------------------------------------------

class UR_UIUnitFlag extends UIUnitFlag;

var localized string m_strPartnerTag;
var localized string m_strPlayerTag; // "PLAYER %N"

const DEBUFF_REFRESH_SECONDS = 0.5;

const FLYOVER_SECONDS = 2.0;

var float NextDebuffRefresh;
var bool bPincerKnown; // (the first look only notes the state: no flyover on a loaded mission)
var bool bWasPincered;

simulated function SetNames(string unitName, string unitNickName)
{
	local string OwnerTag;

	if (IsPartnerUnit())
	{
		OwnerTag = (CountPlayers() > 2) ? Repl(m_strPlayerTag, "%N", string(class'UR_Ownership'.static.GetOwner(StoredObjectID) + 1)) : m_strPartnerTag;
		OwnerTag = class'UR_Players'.static.ColorForSlot(OwnerTag, class'UR_Ownership'.static.GetOwner(StoredObjectID));
		unitNickName = (unitNickName == "") ? OwnerTag : (unitNickName @ "-" @ OwnerTag);
	}
	super.SetNames(unitName, unitNickName);
}

simulated function Update(XGUnit kNewActiveUnit)
{
	local XComGameState_Unit Unit;

	super.Update(kNewActiveUnit);
	if (WorldInfo.TimeSeconds < NextDebuffRefresh)
		return;
	NextDebuffRefresh = WorldInfo.TimeSeconds + DEBUFF_REFRESH_SECONDS;
	Unit = XComGameState_Unit(History.GetGameStateForObjectID(StoredObjectID));
	if (Unit != none && (Unit.GetTeam() == eTeam_Alien || Unit.GetTeam() == eTeam_TheLost) && class'UR_Pincer'.static.IsActive())
	{
		RealizeDebuffs(Unit);
		ShowPincerChange(Unit);
	}
}

/// The flyover as the enemy becomes Outflanked (UR_Pincer), shown at once as the game's own flyovers are
/// (X2Action_PlaySoundAndFlyOver): queued, it was a new game state holding XCOM's whole HQ (XComHQ.QueuedDynamicPopups),
/// which the host sent to every player with the next move (#139: 180 KB to 760 KB more for a move).
simulated function ShowPincerChange(XComGameState_Unit Unit)
{
	local XGUnit Visualizer;
	local bool bPincered;

	bPincered = class'UR_Pincer'.static.IsPincered(Unit);
	Visualizer = XGUnit(Unit.GetVisualizer());
	if (bPincerKnown && bPincered && !bWasPincered && Visualizer != none)
		`PRES.QueueWorldMessage(class'UR_Pincer'.default.m_strPincered, Visualizer.GetLocation(), Unit.GetReference(), eColor_Bad,,,,,, FLYOVER_SECONDS,, class'UR_Pincer'.const.PINCER_ICON,,,,,,,, true);
	bPincerKnown = true;
	bWasPincered = bPincered;
}

static function int CountPlayers()
{
	local UR_NetSpike Spike;
	local int Slot, Count;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] != class'UR_Players'.const.STATE_EMPTY)
			++Count;
	}
	return Count;
}

/// True if this flag's unit is an XCOM soldier controlled by another player (not one the host holds for an absent player).
simulated function bool IsPartnerUnit()
{
	local XComGameState_Unit Unit;

	if (!class'UR_Session'.static.IsCoopSessionOrLoading() || class'UR_Ownership'.static.IsHeldForAbsentPlayer(StoredObjectID))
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
