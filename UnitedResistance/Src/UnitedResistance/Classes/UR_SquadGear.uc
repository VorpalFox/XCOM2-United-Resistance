//---------------------------------------------------------------------------------------
//  FILE:    UR_SquadGear.uc
//  PURPOSE: Host's squad screen: its buttons that take the soldiers' gear back to the storage (the game's: every soldier
//           out of the squad; a mod's may take the squad's too, #28) leave the other players' soldiers theirs. The screen
//           is the game's own class or a mod's, so the changes made while it is open are looked at instead of its
//           buttons: gear another player's soldier lost there is equipped again, with the game's own function
//           (XComGameState_Unit.EquipOldItems). The players' own changes are not looked at (UR_StrategyChanges).
//---------------------------------------------------------------------------------------

class UR_SquadGear extends Object
	dependson(X2TacticalGameRulesetDataStructures);

const MAX_FRAMES = 200; // more changes than that since the last look: not this screen's

/// A piece of gear a soldier lost.
struct LostGear
{
	var int UnitID;
	var EquipmentInfo Equipment;
};

/// Host, its squad screen (UR_StrategyClientListener.HostApplyTo, every 0.25 s): the changes since the last look.
static function HostCheck(UISquadSelect Squad)
{
	local UR_NetSpike Spike;
	local array<LostGear> Lost;
	local int Frame, LastFrame;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	LastFrame = `XCOMHISTORY.GetCurrentHistoryIndex();
	if (Spike.GearCheckScreen != Squad.Name || LastFrame - Spike.GearCheckedFrame > MAX_FRAMES)
	{
		Spike.GearCheckScreen = Squad.Name;
		Spike.GearCheckedFrame = LastFrame;
		return;
	}
	for (Frame = Spike.GearCheckedFrame + 1; Frame <= LastFrame; ++Frame)
	{
		CollectLostGear(Frame, Lost);
	}
	Spike.GearCheckedFrame = LastFrame;
	if (Lost.Length > 0 && !Squad.bLaunched)
		GiveBack(Squad, Lost);
}

/// Host: the changes up to now are right as they are.
static function SkipChanges()
{
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().GearCheckedFrame = `XCOMHISTORY.GetCurrentHistoryIndex();
}

/// The gear the other players' soldiers lost in this change and still miss.
static function CollectLostGear(int Frame, out array<LostGear> Lost)
{
	local XComGameStateHistory History;
	local XComGameState GameState;
	local XComGameState_Unit Unit, Before, Current;
	local XComGameState_Item Item;
	local LostGear Gear;
	local int Idx;

	History = `XCOMHISTORY;
	GameState = History.GetGameStateFromHistory(Frame);
	if (GameState == none)
		return;
	foreach GameState.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Current = XComGameState_Unit(History.GetGameStateForObjectID(Unit.ObjectID));
		Before = XComGameState_Unit(History.GetGameStateForObjectID(Unit.ObjectID,, Frame - 1));
		if (Before == none || !IsOtherPlayersSoldier(Current))
			continue;
		for (Idx = 0; Idx < Before.InventoryItems.Length; ++Idx)
		{
			if (Current.InventoryItems.Find('ObjectID', Before.InventoryItems[Idx].ObjectID) != INDEX_NONE
				|| Unit.InventoryItems.Find('ObjectID', Before.InventoryItems[Idx].ObjectID) != INDEX_NONE)
				continue;
			Item = XComGameState_Item(History.GetGameStateForObjectID(Before.InventoryItems[Idx].ObjectID,, Frame - 1));
			if (Item == none || !KeepsSlot(Current, Item.InventorySlot))
				continue;
			Gear.UnitID = Unit.ObjectID;
			Gear.Equipment.EquipmentRef = Item.GetReference();
			Gear.Equipment.eSlot = Item.InventorySlot;
			Lost.AddItem(Gear);
		}
	}
}

/// Not one dismissed or away on a covert action: the game takes its gear.
static function bool IsOtherPlayersSoldier(XComGameState_Unit Unit)
{
	return Unit != none && Unit.IsSoldier() && !Unit.IsDead() && !Unit.IsOnCovertAction()
		&& class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID) != class'UR_Players'.const.HOST_SLOT
		&& class'UIUtilities_Strategy'.static.GetXComHQ().Crew.Find('ObjectID', Unit.ObjectID) != INDEX_NONE;
}

/// The small items of a wounded or training soldier: the squad screen itself frees them
/// (UISquadSelect.MakeWoundedSoldierItemsAvailable). The backpack is emptied for everyone (BlastBackpacks).
static function bool KeepsSlot(XComGameState_Unit Unit, EInventorySlot Slot)
{
	switch (Slot)
	{
	case eInvSlot_Unknown:
	case eInvSlot_Backpack:
	case eInvSlot_Loot:
	case eInvSlot_Mission:
	case eInvSlot_CombatSim:
		return false;
	case eInvSlot_Utility:
	case eInvSlot_GrenadePocket:
	case eInvSlot_AmmoPocket:
		return !Unit.IsInjured() && !Unit.IsTraining();
	}
	return true;
}

static function GiveBack(UISquadSelect Squad, array<LostGear> Lost)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local array<UISquadSelect_ListItem> Items;
	local array<EquipmentInfo> OldItems;
	local array<int> UnitIDs;
	local int Idx, UnitIdx;

	// (its pending copy of the Avenger HQ would put back the storage as it was: UR_StrategyChanges.OnReceive)
	if (Squad.UpdateState != none)
		Squad.StoreGameStateChanges();
	for (Idx = 0; Idx < Lost.Length; ++Idx)
	{
		if (UnitIDs.Find(Lost[Idx].UnitID) == INDEX_NONE)
			UnitIDs.AddItem(Lost[Idx].UnitID);
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR: the players' soldiers keep their gear");
	for (UnitIdx = 0; UnitIdx < UnitIDs.Length; ++UnitIdx)
	{
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', UnitIDs[UnitIdx]));
		OldItems = Unit.OldInventoryItems; // (what the game itself has to equip again later)
		Unit.OldInventoryItems.Length = 0;
		for (Idx = 0; Idx < Lost.Length; ++Idx)
		{
			if (Lost[Idx].UnitID == Unit.ObjectID)
				Unit.OldInventoryItems.AddItem(Lost[Idx].Equipment);
		}
		Unit.EquipOldItems(NewGameState);
		Unit.OldInventoryItems = OldItems;
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	SkipChanges();
	class'UR_Log'.static.Add("SquadGear: " $ Lost.Length $ " item(s) taken from " $ UnitIDs.Length $ " soldier(s) of the other players, equipped again");
	class'UR_ModCompat'.static.GetSquadItems(Squad, Items);
	for (Idx = 0; Idx < Items.Length; ++Idx)
		Items[Idx].bDirty = true;
	Squad.UpdateData();
}
