//---------------------------------------------------------------------------------------
//  FILE:    UR_UISquadSelect.uc
//  PURPOSE: The squad screen of a client on the host's Avenger (level 3, step 5): opened by UR_PostMission (not a class
//           override: the game looks for UISquadSelect by its exact class in many places; the host keeps the original): the client sees the host's squad screen while the host is
//           on it, refreshed with the host's changes. The slots are shared out between the players (UR_Ownership
//           .SquadSlotOwner): in its slots the client puts or removes its own soldiers (sent to the host, which applies
//           them on its screen, UR_StrategyChanges.SendSquadSlot) and edits them (armory: the changes go to the host);
//           the other slots are locked; the launch is the host's.
//---------------------------------------------------------------------------------------

class UR_UISquadSelect extends UISquadSelect;

var bool bClosedByHost; // UR_PostMission: the host left its squad screen (the only way out here)
var bool bShownOnce;    // UpdateData done once: the pawns are there
var bool bLoggedWalkUp; // a refresh put off during the walk-up, said once
var bool bLockedReady;  // LockForClient: our slots locked as we were ready (#64)
var string LockedOwners; // LockForClient: the slots' players then (OwnersKey)

simulated function UpdateData(optional bool bFillSquad)
{
	if (!class'UR_HQGame'.static.IsStrategyClient())
	{
		super.UpdateData(bFillSquad);
		return;
	}
	// Not while the soldiers walk up: the pawns rebuilt in the middle of the walk-up hung the game (playtest of
	// 2026-12-20, final mission, SPARKs). UR_PostMission.ClientTick shows the host's squad once they are in line.
	if (bShownOnce && IsInState('Cinematic_PawnsWalkingUp'))
	{
		if (!bLoggedWalkUp)
			class'UR_Log'.static.Add("SquadSelect: the host's squad shown once the soldiers are in line");
		bLoggedWalkUp = true;
		return;
	}
	bShownOnce = true;
	ApplyHostSquad();
	ApplyHostOrder();
	super.UpdateData(false); // the host fills its squad, not us
	// UpdateData ends on a pending copy of the HQ, then drops it (StoreGameStateChanges: our changes are blocked): its
	// XComHQ would be that emptied copy (measured: squad of 0, the entries without their soldier). Ours, with the host's squad.
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	class'UR_Log'.static.Add("SquadSelect: shown, squad of " $ XComHQ.Squad.Length $ " (" $ XComHQ.Name $ ", frame " $ `XCOMHISTORY.GetNumGameStates() $ ")");
	LockForClient();
	LogEmptyBoxes();
}

/// Client: the mission's warnings as the soldiers walk up (wounded soldiers allowed, Chosen stronghold) are the host's,
/// shown here by UR_AlertSync: not twice (playtest of 2026-12-20: shown twice here, then the client's game hung).
function CheckForWalkupAlerts()
{
	if (!class'UR_HQGame'.static.IsStrategyClient())
		super.CheckForWalkupAlerts();
}

/// Client: the game makes its pending copy from the screen's own XComHQ, soon none here (#102): it asked for an object 0
/// each time a soldier list opened over the screen. The history's HQ, as UpdateData.
simulated function CreatePendingStates()
{
	if (class'UR_HQGame'.static.IsStrategyClient())
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	super.CreatePendingStates();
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
	class'UR_Log'.static.Add("SquadSelect: the host's squad applied here: " $ class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ClientSquadKey $ " (" $ HQ.Squad.Length $ " slots, screen's HQ " $ (XComHQ == HQ ? "the same" : "another") $ ")");
}

/// Client: the slots from the left to the right as on the host's screen (a mod's may have its own order, #28): the
/// players' slots, shared out by that order, stay side by side here too.
simulated function ApplyHostOrder()
{
	local array<int> Order, Shown;
	local UISquadSelect_ListItem Item;
	local int Idx;

	Order = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().SquadSlotOrder;
	if (Order.Length != SoldierSlotCount)
		class'UR_BiggerMissions'.static.GetSlotOrder(SoldierSlotCount, Order);
	for (Idx = 0; Idx < SlotListOrder.Length; ++Idx)
	{
		if (SlotListOrder[Idx] < SoldierSlotCount)
			Shown.AddItem(SlotListOrder[Idx]);
	}
	if (class'UR_Ownership'.static.JoinSlots(Order) == class'UR_Ownership'.static.JoinSlots(Shown))
		return;
	SlotListOrder = Order;
	class'UR_Log'.static.Add("SquadSelect: the slots from the left as on the host's screen: " $ class'UR_Ownership'.static.JoinSlots(Order));
	for (Idx = 0; m_kSlotList != none && Idx < m_kSlotList.ItemCount; ++Idx)
	{
		Item = UISquadSelect_ListItem(m_kSlotList.GetItem(Idx));
		if (Item != none)
			Item.bDirty = true; // (another slot now)
	}
}

/// Client: the soldier stands over its box: the scene's locations are in the game's order, the boxes in the host's.
simulated function XComUnitPawn CreatePawn(StateObjectReference UnitRef, int index)
{
	local array<int> GameOrder;
	local int Place;

	if (class'UR_HQGame'.static.IsStrategyClient())
	{
		class'UR_BiggerMissions'.static.GetSlotOrder(SoldierSlotCount, GameOrder);
		Place = class'UR_Ownership'.static.ScreenPlace(index, SoldierSlotCount);
		if (Place < GameOrder.Length)
			index = GameOrder[Place];
	}
	return super.CreatePawn(UnitRef, index);
}

/// Client: the screen shows the host's squad (a history from the host brings its Avenger HQ again, with the squad of
/// the history: the one before the screen). Checked by UR_PostMission.ClientTick. The history's HQ, which UpdateData
/// shows: the screen's own XComHQ is soon none (#102, measured: a pending copy the game drops; the screen was rebuilt
/// every second).
simulated function bool ShowsHostSquad()
{
	local XComGameState_HeadquartersXCom HQ;
	local string Key;
	local int Idx;

	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	if (HQ == none)
		return false;
	for (Idx = 0; Idx < HQ.Squad.Length; ++Idx)
		Key $= (Idx > 0 ? "," : "") $ HQ.Squad[Idx].ObjectID;
	return Key == class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ClientSquadKey;
}

/// Client: the mission from the history's HQ: the screen's own XComHQ is lost (none, #135), and with it the final
/// mission's departure movie here (GoToGeoscape, measured 2026-12-22: not played, the host's silence counted).
simulated function XComGameState_MissionSite GetMissionState()
{
	if (!class'UR_HQGame'.static.IsStrategyClient())
		return super.GetMissionState();
	return XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(class'UIUtilities_Strategy'.static.GetXComHQ().MissionRef.ObjectID));
}

/// Client: the squad's slots are shared out between the players (UR_Ownership.SquadSlotOwner): in ours, the soldier
/// can be removed or changed (for one of ours: the picker shows ours only) and edited; the other slots are locked. Once
/// we are ready, ours too (#64: only our READY button takes it back, UR_SquadReady.ClientUpdate locks again).
simulated function LockForClient()
{
	local UISquadSelect_ListItem Item;
	local bool bOurs;
	local int Idx;

	if (m_kSlotList == none)
		return;
	bLockedReady = IsReady();
	LockedOwners = OwnersKey();
	for (Idx = 0; Idx < m_kSlotList.ItemCount; ++Idx)
	{
		Item = UISquadSelect_ListItem(m_kSlotList.GetItem(Idx));
		if (Item == none)
			continue;
		bOurs = !bLockedReady && IsOurSlot(Item.SlotIndex);
		Item.UpdateData(Item.SlotIndex, !bOurs, !bOurs, !bOurs, Item.CannotEditSlots);
		if (bOurs)
		{
			Item.EnableMouseHit();
			Item.SetAlpha(100);
		}
		else
		{
			Item.DisableMouseHit();
			Item.SetAlpha(60);
		}
	}
}

/// #135 (playtest of 2026-12-21: only the first box filled, the squad right): a soldier's box drawn empty, logged.
simulated function LogEmptyBoxes()
{
	local string Empty;

	Empty = DescribeEmptyBoxes();
	if (Empty == "")
		return;
	++class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().NumEmptySquadBoxes;
	class'UR_Log'.static.Add("SquadSelect: soldiers' boxes drawn empty: " $ Empty $ " (" $ m_kSlotList.ItemCount $ " boxes)");
}

/// The squad's soldiers whose box is drawn empty ("slot 2: 7151, ..."), "" if none.
simulated function string DescribeEmptyBoxes()
{
	local UR_UISquadSelect_ListItem Item;
	local string Text;
	local int Idx;

	for (Idx = 0; m_kSlotList != none && Idx < m_kSlotList.ItemCount; ++Idx)
	{
		Item = UR_UISquadSelect_ListItem(m_kSlotList.GetItem(Idx));
		if (Item != none && !Item.bDisabled && Item.GetUnitRef().ObjectID > 0 && !Item.bShowsSoldier)
			Text $= (Text != "" ? ", " : "") $ "slot " $ Item.SlotIndex $ ": " $ Item.GetUnitRef().ObjectID;
	}
	return Text;
}

/// We are ready on the host's squad screen (UR_SquadReady).
simulated function bool IsReady()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bClientReady;
}

/// Each slot's player: the host may give a soldier of a mod's squad to someone while this screen is open, its slot goes
/// with it and the squad stays the same, so nothing else redraws the slots (#28).
simulated function string OwnersKey()
{
	local array<int> Owners;
	local int Slot;

	for (Slot = 0; Slot < SoldierSlotCount; ++Slot)
	{
		Owners.AddItem(class'UR_Ownership'.static.SquadSlotOwner(Slot, SoldierSlotCount));
	}
	return class'UR_Ownership'.static.JoinSlots(Owners);
}

/// What the slots were locked for has changed: us ready or not, or a slot's player.
simulated function bool IsLockOutdated()
{
	return bLockedReady != IsReady() || LockedOwners != OwnersKey();
}

simulated function bool IsOurSlot(int SlotIndex)
{
	return class'UR_Ownership'.static.SquadSlotOwner(SlotIndex, SoldierSlotCount) == class'UR_Ownership'.static.GetLocalOwner();
}

/// Client: a soldier put in, or taken out of, one of our slots goes to the host (UR_StrategyChanges.SendSquadSlot: the
/// host's squad screen holds the squad); the other slots are the other players'.
simulated function ChangeSlot(optional StateObjectReference UnitRef)
{
	if (!class'UR_HQGame'.static.IsStrategyClient())
	{
		super.ChangeSlot(UnitRef);
		return;
	}
	if (IsReady() || !IsOurSlot(m_iSelectedSlot) || (UnitRef.ObjectID > 0 && !class'UR_StrategyClientListener'.static.IsOwnSoldier(UnitRef.ObjectID)))
	{
		class'UR_StrategyClientListener'.static.ShowHostOnlyWarning((UnitRef.ObjectID > 0 ? class'UR_Intents'.static.ObjectName(UnitRef.ObjectID) : ""));
		return;
	}
	class'UR_StrategyChanges'.static.SendSquadSlot(m_iSelectedSlot, UnitRef.ObjectID);
}

/// Client: the screen is the host's, it closes when the host leaves it (UR_PostMission); our Back (measured: it took
/// the player back to the Avenger while the host stayed here) and its key do nothing.
simulated function CloseScreen()
{
	if (class'UR_HQGame'.static.IsStrategyClient() && !bClosedByHost)
	{
		class'UR_StrategyClientListener'.static.ShowHostOnlyWarning(class'UIUtilities_Text'.default.m_strGenericBack);
		return;
	}
	super.CloseScreen();
}

/// Client, the host launched the mission: the departure's animation, as UISquadSelect.CloseScreen does when launched
/// (the scene's remote event; without its game states: the host's), the screen hidden until the host's geoscape.
simulated function DepartLikeHost()
{
	local XComGameState_MissionSite MissionState;

	MissionState = GetMissionState();
	class'UR_UITransfer'.static.RecordMission(MissionState); // the transfer screen shows it, both ways (#22)
	if (MissionState != none && !MissionState.GetMissionSource().bRequiresSkyrangerTravel)
		`XCOMGRI.DoRemoteEvent('PreM_GoToAvengerDefense');
	else
		`XCOMGRI.DoRemoteEvent('PreM_GoToDeparture');
	if (`HQPRES != none)
		`HQPRES.m_kAvengerHUD.NavHelp.ClearButtonHelp();
	Hide();
}

/// Client, the end of the departure's animation (or of the cancel's, PreM_Exit). The game would carry on as if the squad
/// were cancelled here (the mission is launched on the host only): squad back, a flight home asked (blocked: "reserved to
/// the host"), the squad screen shown again (playtest 6). Only what is seen: the armory staff back, the screen gone; the
/// host's geoscape follows (UR_PostMission).
function GoToGeoscape()
{
	if (!class'UR_HQGame'.static.IsStrategyClient())
	{
		super.GoToGeoscape();
		return;
	}
	class'UR_Log'.static.Add("SquadSelect: the departure is over here, the screen goes");
	if (GetMissionState() != none && GetMissionState().GetMissionSource().DataName == 'MissionSource_Final')
		class'UR_NarrativeSync'.static.PlayFinalDeparture();
	`XCOMGRI.DoRemoteEvent('CIN_UnhideArmoryStaff');
	bClosedByHost = true;
	Movie.Stack.Pop(self);
}

/// Client: no navigation help (Back, strip the gear...: the host's).
simulated function UpdateNavHelp()
{
	super.UpdateNavHelp();
	if (class'UR_HQGame'.static.IsStrategyClient() && `HQPRES != none)
		`HQPRES.m_kAvengerHUD.NavHelp.ClearButtonHelp();
}

simulated function OnLaunchMission(UIButton Button)
{
	if (class'UR_HQGame'.static.IsStrategyClient())
	{
		class'UR_StrategyClientListener'.static.ShowHostOnlyWarning(Button != none ? Button.Text : m_strLaunch);
		return;
	}
	super.OnLaunchMission(Button);
}
