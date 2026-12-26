//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategyChanges.uc
//  PURPOSE: Level 3, step 4: a client on the host's Avenger changes its own soldiers.
//
//           The strategy screens change the campaign with "change container" game states. On a client, its strategy
//           ruleset (UR_StrategyClientRuleset) forwards the ones that only touch its soldiers to the host instead of
//           blocking them: XComGameStateNetworkManager.SendGameState, which only carries the state (measured: neither
//           side adds it to its history; SendMergeGameState, on the contrary, writes it straight into both histories,
//           without a frame and before any check: not used). The state is tagged in its context's ChangeInfo with the
//           sender's slot, the history frame it was built on and the ObjectIDs of the objects it creates.
//
//           The host checks it (CheckState: only that player's soldiers and their items, the Avenger HQ for its
//           inventory along with them, nothing the host changed since the client's frame, new objects only with
//           ObjectIDs the host has not given yet), copies its objects into a game state of its own
//           (XComGameState.CopyGameState) and submits it: the change reaches every client, the sender included, with
//           the next partial history (UR_NetSpike.HostStrategyTick). The sender learns the outcome
//           (CMD_STRATEGY_RESULT); a refused change shows the "reserved to the host" line.
//
//           New objects: equipping an item kept in a stack (or infinite) creates a new item state
//           (XComGameState_HeadquartersXCom.GetItemFromInventory), its ObjectID drawn from the client's history. The host
//           takes it only if it has not given that ObjectID yet (XComGameStateHistory.GetNextObjectID, which also
//           reserves it), then reserves every ObjectID up to it, so that it never gives it again.
//---------------------------------------------------------------------------------------

class UR_StrategyChanges extends Object;

const CMD_GIVE_SOLDIER = "UR_Give";          // C -> H (slot): int soldier, int player: the player gives its soldier to that player (UR_UIGiveSoldier)
const CMD_DISMISS = "UR_Dismiss";              // C -> H (slot): int soldier: the player dismisses its soldier (armory "Dismiss")
const CMD_CLASS_MOVIE = "UR_ClassMovie";        // C -> H (slot): string soldier class: its intro cinematic seen by the player (#67)
const CMD_SQUAD_SLOT = "UR_SquadSlot";          // C -> H (slot): int squad slot, int soldier (0: empty) (level 3, squad slots)
const CMD_STRATEGY_RESULT = "UR_StrategyResult"; // H -> C (slot): int accepted (0/1), string reason
const TAG_PREFIX = "UR|";                        // ChangeInfo of a forwarded state: UR|slot|base frame|new ObjectIDs (a,b)|original info
const MAX_ID_RESERVE = 10000;                    // ObjectIDs the host reserves at most for one change

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client: a recruit hired here (XComGameState_HeadquartersResistance.GiveRecruit, whatever the screen: the game's or
/// another mod's, #28): an intent instead, the host hires it for this player (UR_Intents.Recruit). True if it was one, sent
/// or refused.
static function bool TryForwardRecruit(XComGameState NewState)
{
	local XComGameStateContext_ChangeContainer Context;
	local XComGameState_Unit Recruit;

	Context = XComGameStateContext_ChangeContainer(NewState.GetContext());
	if (Context == none || Context.ChangeInfo != "Order Recruit")
		return false;
	foreach NewState.IterateByClassType(class'XComGameState_Unit', Recruit)
	{
		break; // (the only soldier in it)
	}
	if (Recruit == none)
		return false;
	if (class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_RECRUIT))
	{
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_RECRUIT, class'UR_Intents'.const.VERB_START, Recruit.ObjectID);
		return true;
	}
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
	class'UR_Intents'.static.Banner(class'UR_Intents'.default.m_strRefused,
		class'UR_Intents'.static.ReasonText(class'UR_Intents'.const.REASON_NO_SPEND_SUPPLIES, ""), eUIState_Bad);
	return true;
}

/// Client: a soldier class's intro cinematic seen here (X2StrategyGameRulesetDataStructures.ShowClassMovie, at its
/// first promotion). The campaign's list of the cinematics seen is the host's: it records it (OnClassMovieSeen), else
/// the player would see it again at each first promotion of that class (#67). True if sent.
static function bool TryForwardClassMovie(XComGameState NewState)
{
	local XComGameStateContext_ChangeContainer Context;
	local XComGameState_HeadquartersXCom NewHQ, XComHQ;
	local array<byte> Params;
	local name ClassName;
	local bool bSent;

	Context = XComGameStateContext_ChangeContainer(NewState.GetContext());
	if (Context == none || Context.ChangeInfo != "Soldier Class Movie")
		return false;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	foreach NewState.IterateByClassType(class'XComGameState_HeadquartersXCom', NewHQ)
	{
		foreach NewHQ.SeenClassMovies(ClassName)
		{
			if (XComHQ.SeenClassMovies.Find(ClassName) != INDEX_NONE)
				continue;
			Params.Length = 0;
			class'UR_Players'.static.AddString(string(ClassName), Params);
			class'UR_Players'.static.SendToHost(CMD_CLASS_MOVIE, Params);
			class'UR_Log'.static.Add("StrategyChanges: the intro cinematic of the " $ ClassName $ " class seen here, sent to the host");
			bSent = true;
		}
	}
	return bSent;
}

/// Host: a player saw a soldier class's intro cinematic: the campaign records it (seen once for the whole game).
static function OnClassMovieSeen(int PlayerSlot, array<byte> Params)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState NewGameState;
	local name ClassName;

	ClassName = name(class'UR_Players'.static.GetString(Params));
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	if (ClassName == '' || XComHQ == none || XComHQ.SeenClassMovies.Find(ClassName) != INDEX_NONE)
		return;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Soldier Class Movie");
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	XComHQ.SeenClassMovies.AddItem(ClassName);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'UR_Log'.static.Add("StrategyChanges: the intro cinematic of the " $ ClassName $ " class seen by the "
		$ class'UR_Players'.static.SlotName(PlayerSlot) $ ", recorded in the campaign");
}

/// Client on the Avenger: the state goes to the host if it may (true); else it is blocked as before (false).
/// Either way, the caller drops the local pending state: the change comes back from the host.
static function bool TryForward(XComGameState NewState)
{
	local XComGameStateContext_ChangeContainer Context;
	local XComGameState_BaseObject StateObject, Current;
	local UR_NetSpike Spike;
	local array<int> NewIDs;
	local string Reason;
	local int BaseFrame;

	Spike = GetSpike();
	Context = XComGameStateContext_ChangeContainer(NewState.GetContext());
	if (Spike == none || Context == none || Spike.LocalSlot <= 0)
		return false;
	// The objects this change creates. CreateNewStateObject registers them in the history at once, so the history
	// may already return them: new is "unknown" or "known only through this pending state".
	foreach NewState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		Current = `XCOMHISTORY.GetGameStateForObjectID(StateObject.ObjectID);
		if (Current == none || Current == StateObject || Current.GetParentGameState() == NewState)
			NewIDs.AddItem(StateObject.ObjectID);
	}
	BaseFrame = `XCOMHISTORY.GetNumGameStates();
	if (!CheckState(NewState, class'UR_Settings'.static.GetPlayerId(), BaseFrame, NewIDs, Reason))
	{
		class'UR_Log'.static.Add("StrategyChanges: not ours, blocked (" $ Context.SummaryString() $ "): " $ Reason);
		return false;
	}
	Context.ChangeInfo = MakeTag(Spike.LocalSlot, BaseFrame, NewIDs) $ Context.ChangeInfo;
	class'UR_NetSpike'.static.GetNetMgr().SendGameState(NewState, `XCOMHISTORY.GetCurrentHistoryIndex());
	++Spike.NumStrategyForwarded;
	Spike.StrategyForwardedWhat = ChangedSoldierName(NewState);
	class'UR_Log'.static.Add("StrategyChanges: sent to the host (" $ DescribeObjects(NewState) $ "), frame " $ BaseFrame
		$ (NewIDs.Length > 0 ? ", new objects " $ JoinInts(NewIDs) : ""));
	return true;
}

/// UR|slot|base frame|new ObjectIDs| (then the original ChangeInfo).
static function string MakeTag(int Slot, int BaseFrame, array<int> NewIDs)
{
	return TAG_PREFIX $ Slot $ "|" $ BaseFrame $ "|" $ JoinInts(NewIDs) $ "|";
}

/// Client: the host's answer.
static function ReceiveResult(array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Accepted;
	local string Reason;

	Spike = GetSpike();
	Accepted = class'UR_Players'.static.GetInt(Params);
	Reason = class'UR_Players'.static.GetString(Params);
	if (Accepted != 0)
	{
		++Spike.NumStrategyAccepted;
		class'UR_Log'.static.Add("StrategyChanges: the host applied our change");
		return;
	}
	++Spike.NumStrategyRefused;
	class'UR_Log'.static.Add("StrategyChanges: the host refused our change: " $ Reason);
	class'UR_StrategyClientListener'.static.ShowHostOnlyWarning(Spike.StrategyForwardedWhat);
}

/// The name of the first soldier a change holds, empty if none (the refused action named, #109).
static function string ChangedSoldierName(XComGameState NewState)
{
	local XComGameState_Unit Unit;

	foreach NewState.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.IsSoldier())
			return Unit.GetFullName();
	}
	return "";
}

/// Client, the armory's "Dismiss" confirmed for one of our soldiers: the game's order (XComGameStateContext_HeadquartersOrder,
/// FireStaff: crew, staff slot, items back in the Avenger's inventory) is the host's to run (UR_StrategyClientRuleset
/// catches it here). True if sent.
static function bool TryForwardDismiss(XComGameStateContext Context)
{
	local XComGameStateContext_HeadquartersOrder Order;
	local array<byte> Params;

	Order = XComGameStateContext_HeadquartersOrder(Context);
	if (Order == none || Order.InputContext.OrderType != eHeadquartersOrderType_FireStaff
		|| !class'UR_StrategyClientListener'.static.IsOwnSoldier(Order.InputContext.AcquireObjectReference.ObjectID))
		return false;
	class'UR_Log'.static.Add("StrategyChanges: dismissing our soldier " $ Order.InputContext.AcquireObjectReference.ObjectID $ ", sent to the host");
	class'UR_Players'.static.AddInt(Order.InputContext.AcquireObjectReference.ObjectID, Params);
	class'UR_Players'.static.SendToHost(CMD_DISMISS, Params);
	++GetSpike().NumStrategyForwarded;
	return true;
}

/// Client: our soldier goes to this player (UR_UIGiveSoldier); the host runs it.
static function SendGiveSoldier(int UnitID, int TargetSlot)
{
	local array<byte> Params;

	class'UR_Log'.static.Add("StrategyChanges: giving our soldier " $ UnitID $ " to the " $ class'UR_Players'.static.SlotName(TargetSlot) $ ", sent to the host");
	class'UR_Players'.static.AddInt(UnitID, Params);
	class'UR_Players'.static.AddInt(TargetSlot, Params);
	class'UR_Players'.static.SendToHost(CMD_GIVE_SOLDIER, Params);
	++GetSpike().NumStrategyForwarded;
}

/// Host: a player gives one of its soldiers to another player (stored in the campaign, the players learn it).
static function OnGiveSoldier(int PlayerSlot, array<byte> Params)
{
	local int UnitID, TargetSlot;

	UnitID = class'UR_Players'.static.GetInt(Params);
	TargetSlot = class'UR_Players'.static.GetInt(Params);
	if (XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID)) == none || class'UR_Ownership'.static.OwnerSlotOf(UnitID) != PlayerSlot
		|| !class'UR_Ownership'.static.IsAssignableSlot(TargetSlot) || TargetSlot == PlayerSlot)
	{
		class'UR_Log'.static.Add("StrategyChanges: the " $ class'UR_Players'.static.SlotName(PlayerSlot) $ " cannot give soldier " $ UnitID $ " (not its own)");
		++GetSpike().NumStrategyRefused;
		SendResult(PlayerSlot, false, "not its soldier");
		return;
	}
	class'UR_UIGiveSoldier'.static.Give(UnitID, TargetSlot);
	++GetSpike().NumStrategyApplied;
	SendResult(PlayerSlot, true, "");
}

/// Host: a player dismisses one of its soldiers (only its player may: the host's armory greys it for the others).
static function OnDismiss(int PlayerSlot, array<byte> Params)
{
	local XComGameState_Unit Unit;
	local StateObjectReference UnitRef;
	local string Reason;

	UnitRef.ObjectID = class'UR_Players'.static.GetInt(Params);
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitRef.ObjectID));
	if (Unit == none || !Unit.IsSoldier())
		Reason = "soldier " $ UnitRef.ObjectID $ " not found";
	else if (class'UR_Ownership'.static.OwnerSlotOf(UnitRef.ObjectID) != PlayerSlot)
		Reason = Unit.GetFullName() $ " is not the player's";
	else if (class'XComGameState_HeadquartersXCom'.static.AnyTutorialObjectivesInProgress())
		Reason = "the tutorial is in progress";
	else if (`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect') != none && UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect')).XComHQ.Squad.Find('ObjectID', UnitRef.ObjectID) != INDEX_NONE)
		Reason = Unit.GetFullName() $ " is in the squad being prepared";
	if (Reason != "")
	{
		class'UR_Log'.static.Add("StrategyChanges: dismissal by the " $ class'UR_Players'.static.SlotName(PlayerSlot) $ " refused: " $ Reason);
		++GetSpike().NumStrategyRefused;
		SendResult(PlayerSlot, false, Reason);
		return;
	}
	// our screens showing it go first (an armory of a dismissed soldier would point at nothing)
	CloseScreensOfUnit(UnitRef.ObjectID);
	class'UIUtilities_Strategy'.static.GetXComHQ().FireStaff(UnitRef);
	++GetSpike().NumStrategyApplied;
	class'UR_Log'.static.Add("StrategyChanges: " $ Unit.GetFullName() $ " dismissed by the " $ class'UR_Players'.static.SlotName(PlayerSlot));
	class'UR_StrategyClientListener'.static.RefreshOpenScreens();
	SendResult(PlayerSlot, true, "");
}

/// Host: closes our armory and customization screens of this soldier (from the top).
static function CloseScreensOfUnit(int UnitID)
{
	local UIScreen Screen;
	local int Idx;

	for (Idx = `HQPRES.ScreenStack.Screens.Length - 1; Idx >= 0; --Idx)
	{
		Screen = `HQPRES.ScreenStack.Screens[Idx];
		if ((UIArmory(Screen) != none && UIArmory(Screen).GetUnitRef().ObjectID == UnitID)
			|| (UICustomize(Screen) != none && UICustomize(Screen).UnitRef.ObjectID == UnitID))
			Screen.CloseScreen();
	}
}

/// Client: put this soldier (0: none) in this slot of the host's squad screen (one of our slots, one of our soldiers).
static function SendSquadSlot(int SlotIndex, int UnitID)
{
	local array<byte> Params;

	class'UR_Log'.static.Add("StrategyChanges: squad slot " $ SlotIndex $ " <- soldier " $ UnitID $ ", sent to the host");
	class'UR_Players'.static.AddInt(SlotIndex, Params);
	class'UR_Players'.static.AddInt(UnitID, Params);
	class'UR_Players'.static.SendToHost(CMD_SQUAD_SLOT, Params);
	++GetSpike().NumStrategyForwarded;
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host: a game state from a client (XComGameStateNetworkManager.OnReceiveGameState).
static function OnHostReceived(XComGameState GameState)
{
	local XComGameStateHistory History;
	local XComGameStateContext_ChangeContainer Context;
	local XComGameState NewGameState;
	local UISquadSelect SquadScreen;
	local UR_NetSpike Spike;
	local array<string> Parts;
	local array<int> NewIDs;
	local string Reason, OriginalInfo;
	local int Slot, BaseFrame, NextID, MaxNewID, NewID, Guard;

	Spike = GetSpike();
	History = `XCOMHISTORY;
	if (Spike == none || class'UR_NetSpike'.static.GetRole() != "host" || GameState == none)
		return;
	Context = XComGameStateContext_ChangeContainer(GameState.GetContext());
	if (Context == none || Left(Context.ChangeInfo, Len(TAG_PREFIX)) != TAG_PREFIX)
	{
		class'UR_Log'.static.Add("StrategyChanges: a game state without our tag, ignored (" $ (GameState.GetContext() != none ? GameState.GetContext().SummaryString() : "no context") $ ")");
		return;
	}
	ParseStringIntoArray(Context.ChangeInfo, Parts, "|", false);
	if (Parts.Length < 4) // (the original info may be empty)
	{
		class'UR_Log'.static.Add("StrategyChanges: malformed tag, ignored (" $ Context.ChangeInfo $ ")");
		return;
	}
	Slot = int(Parts[1]);
	BaseFrame = int(Parts[2]);
	NewIDs = SplitInts(Parts[3]);
	OriginalInfo = Mid(Context.ChangeInfo, Len(TAG_PREFIX $ Parts[1] $ "|" $ Parts[2] $ "|" $ Parts[3] $ "|"));
	if (Slot <= 0 || Slot >= Spike.PlayerStates.Length || class'UR_Players'.static.GetState(Slot) != class'UR_Players'.const.STATE_AVENGER)
		Reason = "the player (slot " $ Slot $ ") is not on the Avenger";
	else if (`TACTICALRULES != none || `XCOMGAME.GameRuleset == none)
		Reason = "the host is not on the Avenger";
	else
		CheckState(GameState, class'UR_Ownership'.static.SlotToPlayerId(Slot), BaseFrame, NewIDs, Reason);
	// New objects: only with ObjectIDs we have not given yet (GetNextObjectID reserves the one it returns).
	if (Reason == "" && NewIDs.Length > 0)
	{
		NextID = History.GetNextObjectID();
		foreach NewIDs(NewID)
		{
			MaxNewID = Max(MaxNewID, NewID);
			if (NewID < NextID)
				Reason = "ObjectID " $ NewID $ " already given on the host (next " $ NextID $ ")";
		}
		class'UR_Log'.static.Add("StrategyChanges: new objects " $ JoinInts(NewIDs) $ ", host's next ObjectID " $ NextID);
	}
	if (Reason != "")
	{
		++Spike.NumStrategyRefused;
		class'UR_Log'.static.Add("StrategyChanges: change of the " $ class'UR_Players'.static.SlotName(Slot) $ " refused (" $ OriginalInfo $ "): " $ Reason);
		SendResult(Slot, false, Reason);
		return;
	}
	// The host's squad screen may hold a pending change of the Avenger HQ (its squad, UISquadSelect.UpdateState): submitted
	// after ours it would put back the HQ's inventory as it was (the item the player took would be in both places).
	SquadScreen = UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	if (SquadScreen != none && SquadScreen.UpdateState != none)
	{
		class'UR_Log'.static.Add("StrategyChanges: the host's squad screen had a pending change, stored first");
		SquadScreen.StoreGameStateChanges();
	}
	if (SquadScreen != none)
		class'UR_SquadGear'.static.HostCheck(SquadScreen); // (up to here: what follows is the player's own change)
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState(OriginalInfo);
	GameState.CopyGameState(NewGameState, true);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'UR_SquadGear'.static.SkipChanges();
	if (SquadScreen != none)
		SquadScreen.UpdateData(false); // its copy of the HQ and the soldiers' gear, as they are now
	// The host's armory screens show the inventory as it is now (measured: a loadout list left as before let the host
	// equip the medikit the player had just taken: the same item on two soldiers).
	// The other open screens too (reactivity: lists of soldiers, storage...).
	class'UR_StrategyClientListener'.static.RefreshOpenScreens();
	// Never give the new objects' ObjectIDs again.
	while (NewIDs.Length > 0 && NextID <= MaxNewID && Guard++ < MAX_ID_RESERVE)
		NextID = History.GetNextObjectID();
	++Spike.NumStrategyApplied;
	class'UR_Log'.static.Add("StrategyChanges: change of the " $ class'UR_Players'.static.SlotName(Slot) $ " applied (" $ OriginalInfo $ ": "
		$ DescribeObjects(NewGameState) $ "), frames now " $ History.GetNumGameStates()
		$ (NewIDs.Length > 0 ? ", ObjectIDs reserved up to " $ NextID : ""));
	SendResult(Slot, true, "");
}

/// Host: a player puts a soldier in (or takes it out of) one of its slots of our squad screen: checked, then done like
/// our own click (UISquadSelect.ChangeSlot on our screen, which holds the squad).
static function OnSquadSlot(int PlayerSlot, array<byte> Params)
{
	local UISquadSelect Squad;
	local XComGameState_Unit Unit;
	local StateObjectReference UnitRef;
	local string Reason;
	local int SlotIndex;

	SlotIndex = class'UR_Players'.static.GetInt(Params);
	UnitRef.ObjectID = class'UR_Players'.static.GetInt(Params);
	Squad = UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	Unit = UnitRef.ObjectID > 0 ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitRef.ObjectID)) : none;
	if (Squad == none || Squad.bLaunched || class'UR_ModCompat'.static.IsSquadEditor(Squad))
		Reason = "the host is not on its squad screen";
	else if (SlotIndex < 0 || SlotIndex >= Squad.SoldierSlotCount || class'UR_Ownership'.static.SquadSlotOwner(SlotIndex, Squad.SoldierSlotCount) != PlayerSlot)
		Reason = "slot " $ SlotIndex $ " is not the player's";
	else if (UnitRef.ObjectID > 0 && (Unit == none || class'UR_Ownership'.static.OwnerSlotOf(UnitRef.ObjectID) != PlayerSlot))
		Reason = "soldier " $ UnitRef.ObjectID $ " is not the player's";
	else if (Unit != none && (!Unit.CanGoOnMission() || Squad.XComHQ.Squad.Find('ObjectID', UnitRef.ObjectID) != INDEX_NONE))
		Reason = Unit.GetFullName() $ " cannot go (busy, hurt, or already in the squad)";
	if (Reason != "")
	{
		class'UR_Log'.static.Add("StrategyChanges: squad slot of the " $ class'UR_Players'.static.SlotName(PlayerSlot) $ " refused: " $ Reason);
		++GetSpike().NumStrategyRefused;
		SendResult(PlayerSlot, false, Reason);
		return;
	}
	Squad.m_iSelectedSlot = SlotIndex;
	Squad.ChangeSlot(UnitRef);
	Squad.UpdateData();
	++GetSpike().NumStrategyApplied;
	class'UR_Log'.static.Add("StrategyChanges: squad slot " $ SlotIndex $ " <- " $ (Unit != none ? Unit.GetFullName() : "none") $ " for the " $ class'UR_Players'.static.SlotName(PlayerSlot));
	SendResult(PlayerSlot, true, "");
}

static function SendResult(int Slot, bool bAccepted, string Reason)
{
	local array<byte> Params;

	if (Slot <= 0)
		return;
	class'UR_Players'.static.AddInt(bAccepted ? 1 : 0, Params);
	class'UR_Players'.static.AddString(Reason, Params);
	class'UR_Players'.static.SendToSlot(Slot, CMD_STRATEGY_RESULT, Params);
}

//---------------------------------------------------------------------------------------
// Rules (both sides: the client checks before sending, the host decides)
//---------------------------------------------------------------------------------------

/// True if the player (id) may make this change, built on the history up to BaseFrame (excluded), creating the objects
/// NewIDs: its own soldiers (UR_Ownership.GetStoredPlayerId), items that are theirs or in the Avenger's inventory, the
/// Avenger HQ (inventory) along with one of its soldiers; new objects: items only; nothing changed in the history
/// since BaseFrame. Else false, the reason in Reason.
static function bool CheckState(XComGameState GameState, string PlayerId, int BaseFrame, array<int> NewIDs, out string Reason)
{
	local XComGameStateHistory History;
	local XComGameState_BaseObject StateObject, Current;
	local XComGameState_Item Item;
	local XComGameState_Unit Unit;
	local int NumObjects;
	local bool bPlayerObject;

	History = `XCOMHISTORY;
	Reason = "";
	if (PlayerId == "")
		Reason = "unknown player";
	foreach GameState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		if (Reason != "")
			break;
		++NumObjects;
		Current = History.GetGameStateForObjectID(StateObject.ObjectID);
		// On the client, an object just created is already known to the history, through this very state.
		if (Current != none && (Current == StateObject || Current.GetParentGameState() == GameState))
			Current = none;
		if (NewIDs.Find(StateObject.ObjectID) != INDEX_NONE)
		{
			// A new object: an item for the player's soldiers or the Avenger's inventory.
			Item = XComGameState_Item(StateObject);
			if (Current != none)
				Reason = "new object " $ StateObject.ObjectID $ " already exists on the host (" $ Current.Class.Name $ ")";
			else if (Item == none)
				Reason = "new " $ StateObject.Class.Name $ " reserved to the host";
			else if (!IsPlayerOrHQOwner(Item.OwnerStateObject.ObjectID, PlayerId))
				Reason = "new item " $ Item.GetMyTemplateName() $ " is not for the player";
			else if (IsPlayerSoldier(Item.OwnerStateObject.ObjectID, PlayerId))
				bPlayerObject = true;
		}
		else if (Current == none)
		{
			Reason = "unknown object " $ StateObject.Class.Name $ " " $ StateObject.ObjectID;
		}
		else if (Current.Class != StateObject.Class)
		{
			Reason = "object " $ StateObject.ObjectID $ " is a " $ Current.Class.Name $ ", not a " $ StateObject.Class.Name;
		}
		else if (Current.GetParentGameState() != none && Current.GetParentGameState().HistoryIndex >= BaseFrame)
		{
			Reason = StateObject.Class.Name $ " " $ StateObject.ObjectID $ " changed meanwhile on the host (frame "
				$ Current.GetParentGameState().HistoryIndex $ ", change built on " $ BaseFrame $ ")";
		}
		else if (XComGameState_Unit(StateObject) != none)
		{
			Unit = XComGameState_Unit(Current);
			if (!Unit.IsSoldier() || class'UR_Ownership'.static.GetStoredPlayerId(Unit) != PlayerId)
				Reason = "soldier " $ Unit.GetFullName() $ " is not the player's";
			bPlayerObject = true;
		}
		else if (XComGameState_Item(StateObject) != none)
		{
			Item = XComGameState_Item(StateObject);
			if (!IsPlayerOrHQOwner(Item.OwnerStateObject.ObjectID, PlayerId)
				|| !IsPlayerOrHQOwner(XComGameState_Item(Current).OwnerStateObject.ObjectID, PlayerId))
				Reason = "item " $ Item.GetMyTemplateName() $ " is not the player's";
			if (IsPlayerSoldier(Item.OwnerStateObject.ObjectID, PlayerId) || IsPlayerSoldier(XComGameState_Item(Current).OwnerStateObject.ObjectID, PlayerId))
				bPlayerObject = true; // equipped on, or taken from, one of the player's soldiers
		}
		else if (XComGameState_HeadquartersXCom(StateObject) == none)
		{
			Reason = StateObject.Class.Name $ " is reserved to the host";
		}
	}
	if (Reason == "" && NumObjects == 0)
		Reason = "empty change";
	// The Avenger HQ and its inventory only along with one of the player's soldiers (e.g. equipping it): alone, it is a
	// change of the campaign (measured: opening a mission window submits "Update Chosen Spawning Tags", the HQ alone).
	if (Reason == "" && !bPlayerObject)
		Reason = "none of the player's soldiers in the change";
	return Reason == "";
}

/// The item's owner may be one of the player's soldiers, or nobody / the Avenger HQ (its inventory).
static function bool IsPlayerOrHQOwner(int OwnerID, string PlayerId)
{
	local XComGameState_BaseObject Owner;

	if (OwnerID <= 0)
		return true;
	Owner = `XCOMHISTORY.GetGameStateForObjectID(OwnerID);
	if (XComGameState_HeadquartersXCom(Owner) != none)
		return true;
	return IsPlayerSoldier(OwnerID, PlayerId);
}

static function bool IsPlayerSoldier(int UnitID, string PlayerId)
{
	local XComGameState_Unit Unit;

	Unit = UnitID > 0 ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID)) : none;
	return Unit != none && class'UR_Ownership'.static.GetStoredPlayerId(Unit) == PlayerId;
}

static function string DescribeObjects(XComGameState GameState)
{
	local XComGameState_BaseObject StateObject;
	local string Text;

	foreach GameState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
		Text $= (Text == "" ? "" : ", ") $ StateObject.Class.Name $ " " $ StateObject.ObjectID;
	return Text;
}

static function string JoinInts(array<int> Values)
{
	local string Text;
	local int Idx;

	for (Idx = 0; Idx < Values.Length; ++Idx)
		Text $= (Idx == 0 ? "" : ",") $ Values[Idx];
	return Text;
}

static function array<int> SplitInts(string Text)
{
	local array<string> Parts;
	local array<int> Values;
	local int Idx;

	ParseStringIntoArray(Text, Parts, ",", true);
	for (Idx = 0; Idx < Parts.Length; ++Idx)
		Values.AddItem(int(Parts[Idx]));
	return Values;
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}
