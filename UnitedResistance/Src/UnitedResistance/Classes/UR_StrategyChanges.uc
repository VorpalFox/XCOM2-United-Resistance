//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategyChanges.uc
//  PURPOSE: Level 3, step 4 (docs/level3_plan.md): a client on the host's Avenger changes its own soldiers.
//
//           The strategy screens change the campaign with "change container" game states. On a client, its strategy
//           ruleset (UR_StrategyClientRuleset) forwards the ones that only touch its soldiers to the host instead of
//           blocking them: XComGameStateNetworkManager.SendGameState, which only carries the state (measured: neither
//           side adds it to its history; SendMergeGameState, on the contrary, writes it straight into both histories,
//           without a frame and before any check: not used). The state is tagged in its context's ChangeInfo with the
//           sender's slot and the history frame it was built on.
//
//           The host checks it (CheckState: only that player's soldiers and their items, the Avenger HQ for its
//           inventory, nothing the host changed since the client's frame), copies its objects into a game state of
//           its own (XComGameState.CopyGameState) and submits it: the change reaches every client, the sender
//           included, with the next partial history (UR_NetSpike.HostStrategyTick). The sender learns the outcome
//           (CMD_STRATEGY_RESULT); a refused change shows the "reserved to the host" line.
//---------------------------------------------------------------------------------------

class UR_StrategyChanges extends Object;

const CMD_STRATEGY_RESULT = "UR_StrategyResult"; // H -> C (slot): int accepted (0/1), string reason
const TAG_PREFIX = "UR|";                        // ChangeInfo of a forwarded state: UR|slot|base frame|original info

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client on the Avenger: the state goes to the host if it may (true); else it is blocked as before (false).
/// Either way, the caller drops the local pending state: the change comes back from the host.
static function bool TryForward(XComGameState NewState)
{
	local XComGameStateContext_ChangeContainer Context;
	local UR_NetSpike Spike;
	local string Reason;
	local int BaseFrame;

	Spike = GetSpike();
	Context = XComGameStateContext_ChangeContainer(NewState.GetContext());
	if (Spike == none || Context == none || Spike.LocalSlot <= 0)
		return false;
	BaseFrame = `XCOMHISTORY.GetNumGameStates();
	if (!CheckState(NewState, class'UR_Settings'.static.GetPlayerId(), BaseFrame, Reason))
	{
		`log("StrategyChanges: not ours, blocked (" $ Context.SummaryString() $ "): " $ Reason,, 'UnitedResistance');
		return false;
	}
	Context.ChangeInfo = TAG_PREFIX $ Spike.LocalSlot $ "|" $ BaseFrame $ "|" $ Context.ChangeInfo;
	class'UR_NetSpike'.static.GetNetMgr().SendGameState(NewState, `XCOMHISTORY.GetCurrentHistoryIndex());
	++Spike.NumStrategyForwarded;
	`log("StrategyChanges: sent to the host (" $ DescribeObjects(NewState) $ "), frame " $ BaseFrame,, 'UnitedResistance');
	return true;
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
		`log("StrategyChanges: the host applied our change",, 'UnitedResistance');
		return;
	}
	++Spike.NumStrategyRefused;
	`log("StrategyChanges: the host refused our change: " $ Reason,, 'UnitedResistance');
	class'UR_StrategyClientListener'.static.ShowHostOnlyWarning();
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host: a game state from a client (XComGameStateNetworkManager.OnReceiveGameState).
static function OnHostReceived(XComGameState GameState)
{
	local XComGameStateContext_ChangeContainer Context;
	local XComGameState NewGameState;
	local UR_NetSpike Spike;
	local array<string> Parts;
	local string Reason, OriginalInfo;
	local int Slot, BaseFrame;

	Spike = GetSpike();
	if (Spike == none || class'UR_NetSpike'.static.GetRole() != "host" || GameState == none)
		return;
	Context = XComGameStateContext_ChangeContainer(GameState.GetContext());
	if (Context == none || Left(Context.ChangeInfo, Len(TAG_PREFIX)) != TAG_PREFIX)
	{
		`log("StrategyChanges: a game state without our tag, ignored (" $ (GameState.GetContext() != none ? GameState.GetContext().SummaryString() : "no context") $ ")",, 'UnitedResistance');
		return;
	}
	ParseStringIntoArray(Context.ChangeInfo, Parts, "|", false);
	if (Parts.Length < 3)
	{
		`log("StrategyChanges: malformed tag, ignored (" $ Context.ChangeInfo $ ")",, 'UnitedResistance');
		return;
	}
	Slot = int(Parts[1]);
	BaseFrame = int(Parts[2]);
	OriginalInfo = Mid(Context.ChangeInfo, Len(TAG_PREFIX $ Parts[1] $ "|" $ Parts[2] $ "|"));
	if (Slot <= 0 || Slot >= Spike.PlayerStates.Length || class'UR_Players'.static.GetState(Slot) != class'UR_Players'.const.STATE_AVENGER)
		Reason = "the player (slot " $ Slot $ ") is not on the Avenger";
	else if (`TACTICALRULES != none || `XCOMGAME.GameRuleset == none)
		Reason = "the host is not on the Avenger";
	else
		CheckState(GameState, class'UR_Ownership'.static.SlotToPlayerId(Slot), BaseFrame, Reason);
	if (Reason != "")
	{
		++Spike.NumStrategyRefused;
		`log("StrategyChanges: change of the " $ class'UR_Players'.static.SlotName(Slot) $ " refused (" $ OriginalInfo $ "): " $ Reason,, 'UnitedResistance');
		SendResult(Slot, false, Reason);
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState(OriginalInfo);
	GameState.CopyGameState(NewGameState, true);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	++Spike.NumStrategyApplied;
	`log("StrategyChanges: change of the " $ class'UR_Players'.static.SlotName(Slot) $ " applied (" $ OriginalInfo $ ": "
		$ DescribeObjects(NewGameState) $ "), frames now " $ `XCOMHISTORY.GetNumGameStates(),, 'UnitedResistance');
	SendResult(Slot, true, "");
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

/// True if the player (id) may make this change, built on the history up to BaseFrame (excluded): its own soldiers
/// (UR_Ownership.GetStoredPlayerId), items that are theirs or in the Avenger's inventory, the Avenger HQ (inventory);
/// and nothing changed in the history since BaseFrame. Else false, the reason in Reason.
static function bool CheckState(XComGameState GameState, string PlayerId, int BaseFrame, out string Reason)
{
	local XComGameStateHistory History;
	local XComGameState_BaseObject StateObject, Current;
	local XComGameState_Item Item;
	local XComGameState_Unit Unit;
	local int NumObjects;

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
		if (Current == none)
		{
			// (new object: its ObjectID comes from the client's history; not allowed until measured)
			Reason = "new object " $ StateObject.Class.Name $ " " $ StateObject.ObjectID;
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
		}
		else if (XComGameState_Item(StateObject) != none)
		{
			Item = XComGameState_Item(StateObject);
			if (!IsPlayerOrHQOwner(Item.OwnerStateObject.ObjectID, PlayerId)
				|| !IsPlayerOrHQOwner(XComGameState_Item(Current).OwnerStateObject.ObjectID, PlayerId))
				Reason = "item " $ Item.GetMyTemplateName() $ " is not the player's";
		}
		else if (XComGameState_HeadquartersXCom(StateObject) == none)
		{
			Reason = StateObject.Class.Name $ " is reserved to the host";
		}
	}
	if (Reason == "" && NumObjects == 0)
		Reason = "empty change";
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
	return XComGameState_Unit(Owner) != none && class'UR_Ownership'.static.GetStoredPlayerId(XComGameState_Unit(Owner)) == PlayerId;
}

static function string DescribeObjects(XComGameState GameState)
{
	local XComGameState_BaseObject StateObject;
	local string Text;

	foreach GameState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
		Text $= (Text == "" ? "" : ", ") $ StateObject.Class.Name $ " " $ StateObject.ObjectID;
	return Text;
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}
