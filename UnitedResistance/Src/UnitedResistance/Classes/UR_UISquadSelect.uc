//---------------------------------------------------------------------------------------
//  FILE:    UR_UISquadSelect.uc
//  PURPOSE: The squad screen of a client on the host's Avenger (level 3, step 5): opened by UR_PostMission (not a class
//           override: the game looks for UISquadSelect by its exact class in many places; the host keeps the original): the client sees the host's squad screen while the host is
//           on it, refreshed with the host's changes. The squad (who goes) and the launch are the host's; on the client's
//           own soldiers, the loadout and the armory stay usable (their changes go to the host, UR_StrategyChanges),
//           removing them from the squad does not; the other soldiers are locked.
//---------------------------------------------------------------------------------------

class UR_UISquadSelect extends UISquadSelect;

simulated function UpdateData(optional bool bFillSquad)
{
	if (!class'UR_HQGame'.static.IsStrategyClient())
	{
		super.UpdateData(bFillSquad);
		return;
	}
	ApplyHostSquad();
	super.UpdateData(false); // the host fills its squad, not us
	// UpdateData ends on a pending copy of the HQ, then drops it (StoreGameStateChanges: our changes are blocked): its
	// XComHQ would be that emptied copy (measured: squad of 0, the entries without their soldier). Ours, with the host's squad.
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	`log("SquadSelect: shown, squad of " $ XComHQ.Squad.Length $ " (" $ XComHQ.Name $ ", frame " $ `XCOMHISTORY.GetNumGameStates() $ ")",, 'UnitedResistance');
	LockForClient();
}

/// Client: the host's squad (UR_PostMission: its screen's pending squad, not in the history before the launch), written
/// in our copy of the Avenger HQ: what UpdateData shows. Our copy only: we never submit it, the host's next history
/// replaces it.
simulated function ApplyHostSquad()
{
	local XComGameState_HeadquartersXCom HQ;
	local array<string> Parts;
	local StateObjectReference UnitRef;
	local int Idx;

	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ClientSquadKey == "")
		return;
	ParseStringIntoArray(class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ClientSquadKey, Parts, ",", false);
	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	HQ.Squad.Length = Parts.Length;
	for (Idx = 0; Idx < Parts.Length; ++Idx)
	{
		UnitRef.ObjectID = int(Parts[Idx]);
		HQ.Squad[Idx] = UnitRef;
	}
	`log("SquadSelect: the host's squad applied here: " $ class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ClientSquadKey $ " (" $ HQ.Squad.Length $ " slots, screen's HQ " $ (XComHQ == HQ ? "the same" : "another") $ ")",, 'UnitedResistance');
}

/// Client: the screen shows the host's squad (a history from the host brings its Avenger HQ again, with the squad of
/// the history: the one before the screen). Checked by UR_PostMission.ClientTick.
simulated function bool ShowsHostSquad()
{
	local string Key;
	local int Idx;

	if (XComHQ == none)
		return false;
	for (Idx = 0; Idx < XComHQ.Squad.Length; ++Idx)
		Key $= (Idx > 0 ? "," : "") $ XComHQ.Squad[Idx].ObjectID;
	return Key == class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ClientSquadKey;
}

/// Client: each soldier's entry: ours editable (but not removed from the squad), the others locked.
simulated function LockForClient()
{
	local UISquadSelect_ListItem Item;
	local bool bOurs;
	local int Idx;

	if (m_kSlotList == none)
		return;
	for (Idx = 0; Idx < m_kSlotList.ItemCount; ++Idx)
	{
		Item = UISquadSelect_ListItem(m_kSlotList.GetItem(Idx));
		if (Item == none)
			continue;
		bOurs = class'UR_StrategyClientListener'.static.IsOwnSoldier(Item.GetUnitRef().ObjectID);
		Item.UpdateData(Item.SlotIndex, !bOurs, true, !bOurs, Item.CannotEditSlots);
	}
}

/// Client: no pending copy of the HQ (the screen keeps making one, its XComHQ then pointing at it, and drops it: measured,
/// the entries lost their soldiers within a second). Our changes are blocked anyway: the screen works on our HQ, which
/// has the host's squad.
simulated function CreatePendingStates()
{
	if (!class'UR_HQGame'.static.IsStrategyClient())
	{
		super.CreatePendingStates();
		return;
	}
	UpdateState = none;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
}

simulated function StoreGameStateChanges()
{
	if (!class'UR_HQGame'.static.IsStrategyClient())
	{
		super.StoreGameStateChanges();
		return;
	}
	UpdateState = none;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
}

/// The original sets XComHQ from the pending copy (UpdateState.ModifyStateObject): without one (client), XComHQ became
/// none (measured: called every second, the entries lost their soldiers). Client: the squad read as it is.
function bool IsUnitOnSquad(StateObjectReference UnitRef)
{
	local XComGameState_HeadquartersXCom HQ;
	local int Idx;

	if (!class'UR_HQGame'.static.IsStrategyClient())
		return super.IsUnitOnSquad(UnitRef);
	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	for (Idx = 0; Idx < HQ.Squad.Length; ++Idx)
	{
		if (HQ.Squad[Idx].ObjectID == UnitRef.ObjectID)
			return true;
	}
	return false;
}

/// Client: a soldier put in or taken out of the squad: the host's.
simulated function ChangeSlot(optional StateObjectReference UnitRef)
{
	if (class'UR_HQGame'.static.IsStrategyClient())
	{
		class'UR_StrategyClientListener'.static.ShowHostOnlyWarning();
		return;
	}
	super.ChangeSlot(UnitRef);
}

simulated function OnLaunchMission(UIButton Button)
{
	if (class'UR_HQGame'.static.IsStrategyClient())
	{
		class'UR_StrategyClientListener'.static.ShowHostOnlyWarning();
		return;
	}
	super.OnLaunchMission(Button);
}
