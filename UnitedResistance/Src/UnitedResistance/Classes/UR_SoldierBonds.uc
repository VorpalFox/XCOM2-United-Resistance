//---------------------------------------------------------------------------------------
//  FILE:    UR_SoldierBonds.uc
//  PURPOSE: Level 3 (playtest 3): a first bond between two soldiers (the "BOND SOLDIERS" confirmation,
//           UR_UISoldierBondConfirmScreen) is their players' decision. Both soldiers of one player: that player
//           confirms. Soldiers of two players: each of them confirms, in any order; the bond forms at the second
//           confirmation. The host keeps the confirmations and forms the bond (the change reaches everyone with the
//           next partial history); a client sends its confirmation (CMD_BOND). The players concerned learn where it
//           stands from the host (CMD_BOND_NOTICE). #117: the first to confirm waits on a screen (UR_UIBondWaitScreen),
//           the other player's confirmation opens by itself on their side; their CANCEL declines, the waiting player's
//           CANCEL withdraws (CMD_BOND_NO), each told by a dialog box. The next bond levels are trained in a slot of the Avenger's
//           training center (#104, UR_Intents.SoldierSlot): two players' soldiers once both players asked for it
//           (AgreeTraining).
//---------------------------------------------------------------------------------------

class UR_SoldierBonds extends Object;

const CMD_BOND = "UR_Bond";                // C -> H (slot): int soldier 1, int soldier 2: the player confirms their bond
const CMD_BOND_NOTICE = "UR_BondNotice";   // H -> C (slot): int kind, int soldier 1, int soldier 2, int other player
const CMD_BOND_NO = "UR_BondNo";           // C -> H (slot): int soldier 1, int soldier 2: #117, the player says no (declines, or withdraws)

const NOTICE_WAITING = 1;   // our confirmation is kept, the other player has not confirmed yet (#117: the waiting screen)
const NOTICE_PROPOSED = 2;  // the other player confirmed, ours is awaited (#117: our confirmation opens)
const NOTICE_FORMED = 3;    // the bond is formed
const NOTICE_REFUSED = 4;   // not possible (not our soldiers, bond no longer possible)
const NOTICE_TRAIN_WAITING = 5;  // #104: our ask to train the bond is kept, the other player's awaited
const NOTICE_TRAIN_PROPOSED = 6; // #104: the other player asked to train it, ours is awaited
const NOTICE_DECLINED = 7;  // #117: the other player declined our bond
const NOTICE_WITHDRAWN = 8; // #117: the other player withdrew their bond (our confirmation closes)

var localized string m_strTitle;
var localized string m_strWaiting;   // "%PLAYER", "%SOLDIER1", "%SOLDIER2"
var localized string m_strProposed;  // (#117: only when the confirmation cannot open by itself)
var localized string m_strFormed;
var localized string m_strRefused;
var localized string m_strTrainWaiting;
var localized string m_strTrainProposed;
var localized string m_strDeclined;
var localized string m_strWithdrawn;

//---------------------------------------------------------------------------------------
// Both
//---------------------------------------------------------------------------------------

/// "BOND SOLDIERS" confirmed here, for a first bond in a co-op session.
static function Confirm(int UnitID1, int UnitID2)
{
	local array<byte> Params;

	if (class'UR_StrategyClientListener'.static.IsStrategyClient())
	{
		class'UR_Log'.static.Add("SoldierBonds: we confirm the bond " $ UnitID1 $ " - " $ UnitID2 $ ", sent to the host");
		class'UR_Players'.static.AddInt(UnitID1, Params);
		class'UR_Players'.static.AddInt(UnitID2, Params);
		class'UR_Players'.static.SendToHost(CMD_BOND, Params);
		return;
	}
	OnConfirm(class'UR_Players'.const.HOST_SLOT, UnitID1, UnitID2);
}

/// #117: the player says no to this pair: declines the other player's bond (their confirmation, opened here), or
/// withdraws ours (the waiting screen's CANCEL).
static function SayNo(int UnitID1, int UnitID2)
{
	local array<byte> Params;

	if (class'UR_StrategyClientListener'.static.IsStrategyClient())
	{
		class'UR_Players'.static.AddInt(UnitID1, Params);
		class'UR_Players'.static.AddInt(UnitID2, Params);
		class'UR_Players'.static.SendToHost(CMD_BOND_NO, Params);
		return;
	}
	OnNo(class'UR_Players'.const.HOST_SLOT, UnitID1, UnitID2);
}

/// What the host told us about this bond: #117, the waiting screen or our confirmation opened or closed, and a
/// dialog box (the names and the player in our language).
static function ShowNotice(int Kind, int UnitID1, int UnitID2, int OtherSlot)
{
	class'UR_Log'.static.Add("SoldierBonds: notice " $ Kind $ " (" $ UnitID1 $ " - " $ UnitID2 $ ", player slot " $ OtherSlot $ ")");
	switch (Kind)
	{
	case NOTICE_WAITING:
		class'UR_UIBondWaitScreen'.static.Open(UnitID1, UnitID2, OtherSlot);
		return;
	case NOTICE_PROPOSED:
		if (OpenConfirmation(UnitID1, UnitID2, OtherSlot))
			return;
		break; // (no Avenger here, or a confirmation already open: told instead)
	case NOTICE_FORMED:
	case NOTICE_REFUSED:
		// (a confirmation we opened ourselves for this pair too: nothing left to confirm)
		CloseConfirmation(UnitID1, UnitID2, true);
		class'UR_UIBondWaitScreen'.static.CloseFor(UnitID1, UnitID2);
		break;
	case NOTICE_DECLINED:
		class'UR_UIBondWaitScreen'.static.CloseFor(UnitID1, UnitID2);
		break;
	case NOTICE_WITHDRAWN:
		CloseConfirmation(UnitID1, UnitID2, false);
		break;
	}
	RaiseNotice(Kind, UnitID1, UnitID2, OtherSlot);
}

/// #117: the other player's bond, our confirmation opened for it (its CANCEL declines it); false if it cannot open.
/// Our own confirmation of this pair already open: that one stands for it (not a second one on top).
static function bool OpenConfirmation(int UnitID1, int UnitID2, int OtherSlot)
{
	local XComHQPresentationLayer HQPres;
	local UR_UISoldierBondConfirmScreen ConfirmScreen;
	local XComGameState_Unit Unit1, Unit2;

	HQPres = XComHQPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres);
	Unit1 = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID1));
	Unit2 = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID2));
	if (HQPres == none || Unit1 == none || Unit2 == none)
		return false;
	ConfirmScreen = FindConfirmation(UnitID1, UnitID2);
	if (ConfirmScreen != none && ConfirmScreen.UnitSlotState == none)
	{
		ConfirmScreen.bAskedBy = true;
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("StrategyUI_Staff_Assign");
		class'UR_Log'.static.Add("SoldierBonds: the " $ class'UR_Players'.static.SlotName(OtherSlot) $ "'s bond " $ UnitID1 $ " - " $ UnitID2 $ " awaits our confirmation, already open");
		return true;
	}
	// (the screen stack holds our subclass: GetFirstInstanceOf, not IsNotInStack)
	if (HQPres.ScreenStack.GetFirstInstanceOf(class'UISoldierBondConfirmScreen') != none)
		return false;
	// (our soldier first: the screen shows it on the left)
	if (class'UR_StrategyClientListener'.static.IsOwnSoldier(UnitID1))
		HQPres.UISoldierBondConfirm(Unit1, Unit2);
	else
		HQPres.UISoldierBondConfirm(Unit2, Unit1);
	ConfirmScreen = UR_UISoldierBondConfirmScreen(HQPres.ScreenStack.GetFirstInstanceOf(class'UISoldierBondConfirmScreen'));
	if (ConfirmScreen == none)
		return false;
	ConfirmScreen.bAskedBy = true;
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("StrategyUI_Staff_Assign");
	class'UR_Log'.static.Add("SoldierBonds: the " $ class'UR_Players'.static.SlotName(OtherSlot) $ "'s bond " $ UnitID1 $ " - " $ UnitID2 $ " opened for our confirmation");
	return true;
}

/// #117: our confirmation of this pair closed: the one the other player's bond opened here (they withdrew it), or
/// any (bAny: the bond formed, or no longer possible).
static function CloseConfirmation(int UnitID1, int UnitID2, bool bAny)
{
	local UR_UISoldierBondConfirmScreen ConfirmScreen;

	ConfirmScreen = FindConfirmation(UnitID1, UnitID2);
	if (ConfirmScreen != none && ConfirmScreen.UnitSlotState == none && (bAny || ConfirmScreen.bAskedBy))
		ConfirmScreen.CloseScreen();
}

/// The first bond confirmation open here for this pair (none if another pair's).
static function UR_UISoldierBondConfirmScreen FindConfirmation(int UnitID1, int UnitID2)
{
	local XComPlayerController PC;
	local UR_UISoldierBondConfirmScreen ConfirmScreen;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none || PC.Pres == none)
		return none;
	ConfirmScreen = UR_UISoldierBondConfirmScreen(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISoldierBondConfirmScreen'));
	if (ConfirmScreen == none || ConfirmScreen.bIsRemoved || PairKey(ConfirmScreen.Soldier1State.ObjectID, ConfirmScreen.Soldier2State.ObjectID) != PairKey(UnitID1, UnitID2))
		return none;
	return ConfirmScreen;
}

static function RaiseNotice(int Kind, int UnitID1, int UnitID2, int OtherSlot)
{
	local TDialogueBoxData DialogData;
	local XComPresentationLayerBase Pres;
	local string Text;

	switch (Kind)
	{
	case NOTICE_WAITING: Text = default.m_strWaiting; break;
	case NOTICE_PROPOSED: Text = default.m_strProposed; break;
	case NOTICE_FORMED: Text = default.m_strFormed; break;
	case NOTICE_TRAIN_WAITING: Text = default.m_strTrainWaiting; break;
	case NOTICE_TRAIN_PROPOSED: Text = default.m_strTrainProposed; break;
	case NOTICE_DECLINED: Text = default.m_strDeclined; break;
	case NOTICE_WITHDRAWN: Text = default.m_strWithdrawn; break;
	default: Text = default.m_strRefused; break;
	}
	Text = NoticeText(Text, UnitID1, UnitID2, OtherSlot);
	if (Kind == NOTICE_FORMED)
		`XSTRATEGYSOUNDMGR.PlayPersistentSoundEvent("SoldierBond1_Confirm");
	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none)
		return;
	DialogData.eType = (Kind == NOTICE_REFUSED || Kind == NOTICE_DECLINED) ? eDialog_Warning : eDialog_Normal;
	DialogData.strTitle = default.m_strTitle;
	DialogData.strText = Text;
	DialogData.strAccept = class'UIUtilities_Text'.default.m_strGenericOK;
	Pres.UIRaiseDialog(DialogData);
}

/// The text with the soldiers' names and the player's (in their colour).
static function string NoticeText(string Text, int UnitID1, int UnitID2, int OtherSlot)
{
	return Repl(Repl(Repl(Text, "%SOLDIER1", UnitName(UnitID1)), "%SOLDIER2", UnitName(UnitID2)), "%PLAYER", class'UR_Players'.static.ColoredSlotLabel(OtherSlot));
}

static function bool AreBonded(int UnitID1, int UnitID2)
{
	local XComGameState_Unit Unit;
	local StateObjectReference BondRef;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID1));
	return Unit != none && Unit.HasSoldierBond(BondRef) && BondRef.ObjectID == UnitID2;
}

static function string UnitName(int UnitID)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	return Unit != none ? Unit.GetName(eNameType_Full) : "?";
}

/// Client: the host's notice.
static function OnReceiveNotice(array<byte> Params)
{
	local int Kind, UnitID1, UnitID2, OtherSlot;

	Kind = class'UR_Players'.static.GetInt(Params);
	UnitID1 = class'UR_Players'.static.GetInt(Params);
	UnitID2 = class'UR_Players'.static.GetInt(Params);
	OtherSlot = class'UR_Players'.static.GetInt(Params);
	++GetSpike().NumBondNotices;
	ShowNotice(Kind, UnitID1, UnitID2, OtherSlot);
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host: a client's confirmation.
static function OnReceiveConfirm(int PlayerSlot, array<byte> Params)
{
	local int UnitID1, UnitID2;

	UnitID1 = class'UR_Players'.static.GetInt(Params);
	UnitID2 = class'UR_Players'.static.GetInt(Params);
	OnConfirm(PlayerSlot, UnitID1, UnitID2);
}

/// Host: this player confirms the bond; formed once each player of the two soldiers has.
static function OnConfirm(int PlayerSlot, int UnitID1, int UnitID2)
{
	local UR_NetSpike Spike;
	local XComGameState_Unit Unit1, Unit2;
	local int Owner1, Owner2, Other;
	local string Key;

	Spike = GetSpike();
	Unit1 = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID1));
	Unit2 = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID2));
	Owner1 = class'UR_Ownership'.static.OwnerSlotOf(UnitID1);
	Owner2 = class'UR_Ownership'.static.OwnerSlotOf(UnitID2);
	if (Unit1 == none || Unit2 == none || !class'X2StrategyGameRulesetDataStructures'.static.CanHaveBondAtLevel(Unit1, Unit2, 1)
		|| (PlayerSlot != Owner1 && PlayerSlot != Owner2))
	{
		class'UR_Log'.static.Add("SoldierBonds: the " $ class'UR_Players'.static.SlotName(PlayerSlot) $ " cannot bond " $ UnitID1 $ " - " $ UnitID2
			$ " (owners " $ Owner1 $ ", " $ Owner2 $ ")");
		Notify(PlayerSlot, NOTICE_REFUSED, UnitID1, UnitID2, PlayerSlot);
		return;
	}
	Key = PairKey(UnitID1, UnitID2) $ PlayerSlot;
	if (Spike.BondConfirms.Find(Key) == INDEX_NONE)
		Spike.BondConfirms.AddItem(Key);
	Other = PlayerSlot == Owner1 ? Owner2 : Owner1;
	if (Spike.BondConfirms.Find(PairKey(UnitID1, UnitID2) $ Other) == INDEX_NONE)
	{
		class'UR_Log'.static.Add("SoldierBonds: the " $ class'UR_Players'.static.SlotName(PlayerSlot) $ " confirms the bond " $ UnitID1 $ " - " $ UnitID2
			$ ", the " $ class'UR_Players'.static.SlotName(Other) $ " has not yet");
		Notify(PlayerSlot, NOTICE_WAITING, UnitID1, UnitID2, Other);
		Notify(Other, NOTICE_PROPOSED, UnitID1, UnitID2, PlayerSlot);
		return;
	}
	Form(Unit1, Unit2);
	Spike.BondConfirms.RemoveItem(PairKey(UnitID1, UnitID2) $ Owner1);
	Spike.BondConfirms.RemoveItem(PairKey(UnitID1, UnitID2) $ Owner2);
	Notify(Owner1, NOTICE_FORMED, UnitID1, UnitID2, Owner2);
	if (Owner2 != Owner1)
		Notify(Owner2, NOTICE_FORMED, UnitID1, UnitID2, Owner1);
}

/// Host, #117: a client's no.
static function OnReceiveNo(int PlayerSlot, array<byte> Params)
{
	local int UnitID1, UnitID2;

	UnitID1 = class'UR_Players'.static.GetInt(Params);
	UnitID2 = class'UR_Players'.static.GetInt(Params);
	OnNo(PlayerSlot, UnitID1, UnitID2);
}

/// Host, #117: this player says no to the bond: its own confirmation kept? Withdrawn (the other player's confirmation
/// closes). Else the other player's declined (their waiting screen closes). Both told.
static function OnNo(int PlayerSlot, int UnitID1, int UnitID2)
{
	local UR_NetSpike Spike;
	local int Owner1, Owner2, Other;
	local string Pair;

	Spike = GetSpike();
	Owner1 = class'UR_Ownership'.static.OwnerSlotOf(UnitID1);
	Owner2 = class'UR_Ownership'.static.OwnerSlotOf(UnitID2);
	if (PlayerSlot != Owner1 && PlayerSlot != Owner2)
		return;
	Other = PlayerSlot == Owner1 ? Owner2 : Owner1;
	Pair = PairKey(UnitID1, UnitID2);
	if (Spike.BondConfirms.Find(Pair $ PlayerSlot) != INDEX_NONE)
	{
		Spike.BondConfirms.RemoveItem(Pair $ PlayerSlot);
		class'UR_Log'.static.Add("SoldierBonds: the " $ class'UR_Players'.static.SlotName(PlayerSlot) $ " withdraws the bond " $ UnitID1 $ " - " $ UnitID2);
		Notify(Other, NOTICE_WITHDRAWN, UnitID1, UnitID2, PlayerSlot);
		return;
	}
	if (Spike.BondConfirms.Find(Pair $ Other) != INDEX_NONE)
	{
		Spike.BondConfirms.RemoveItem(Pair $ Other);
		class'UR_Log'.static.Add("SoldierBonds: the " $ class'UR_Players'.static.SlotName(PlayerSlot) $ " declines the bond " $ UnitID1 $ " - " $ UnitID2);
		Notify(Other, NOTICE_DECLINED, UnitID1, UnitID2, PlayerSlot);
	}
}

/// Host, #104: this player asks to train the bond of its soldier with another player's, in this slot; true once both
/// players asked (their asks forgotten then), else the two told where it stands.
static function bool AgreeTraining(int PlayerSlot, int OtherSlot, int UnitID1, int UnitID2, int SlotID)
{
	local UR_NetSpike Spike;
	local string Key;

	Spike = GetSpike();
	Key = "train|" $ SlotID $ "|" $ PairKey(UnitID1, UnitID2);
	if (Spike.BondConfirms.Find(Key $ OtherSlot) != INDEX_NONE)
	{
		Spike.BondConfirms.RemoveItem(Key $ OtherSlot);
		Spike.BondConfirms.RemoveItem(Key $ PlayerSlot);
		class'UR_Log'.static.Add("SoldierBonds: both players asked to train the bond " $ UnitID1 $ " - " $ UnitID2);
		return true;
	}
	if (Spike.BondConfirms.Find(Key $ PlayerSlot) == INDEX_NONE)
		Spike.BondConfirms.AddItem(Key $ PlayerSlot);
	class'UR_Log'.static.Add("SoldierBonds: the " $ class'UR_Players'.static.SlotName(PlayerSlot) $ " asks to train the bond " $ UnitID1 $ " - " $ UnitID2
		$ ", the " $ class'UR_Players'.static.SlotName(OtherSlot) $ " has not yet");
	Notify(PlayerSlot, NOTICE_TRAIN_WAITING, UnitID1, UnitID2, OtherSlot);
	Notify(OtherSlot, NOTICE_TRAIN_PROPOSED, UnitID1, UnitID2, PlayerSlot);
	return false;
}

/// "smaller|larger|": the same pair whichever soldier the screen started from.
static function string PairKey(int UnitID1, int UnitID2)
{
	return Min(UnitID1, UnitID2) $ "|" $ Max(UnitID1, UnitID2) $ "|";
}

/// Host: the bond, as the game's confirmation forms it (UISoldierBondConfirmScreen.ConfirmClicked, first bond).
static function Form(XComGameState_Unit Unit1, XComGameState_Unit Unit2)
{
	local XComGameState NewGameState;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Confirm Soldier Bond Project");
	Unit1 = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit1.ObjectID));
	Unit2 = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit2.ObjectID));
	class'X2StrategyGameRulesetDataStructures'.static.SetBondLevel(Unit1, Unit2, 1);
	class'X2StrategyGameRulesetDataStructures'.static.ResetNotBondedSoldierCohesion(NewGameState, Unit1, Unit2);
	`XEVENTMGR.TriggerEvent('BondCreated', Unit1, Unit2, NewGameState);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	++GetSpike().NumBondsFormed;
	class'UR_Log'.static.Add("SoldierBonds: bond formed between " $ Unit1.GetFullName() $ " and " $ Unit2.GetFullName());
	class'UR_StrategyClientListener'.static.RefreshOpenScreens();
}

/// Host: a notice to this player (here if it is the host).
static function Notify(int Slot, int Kind, int UnitID1, int UnitID2, int OtherSlot)
{
	local array<byte> Params;

	if (Slot == class'UR_Players'.const.HOST_SLOT)
	{
		ShowNotice(Kind, UnitID1, UnitID2, OtherSlot);
		return;
	}
	class'UR_Players'.static.AddInt(Kind, Params);
	class'UR_Players'.static.AddInt(UnitID1, Params);
	class'UR_Players'.static.AddInt(UnitID2, Params);
	class'UR_Players'.static.AddInt(OtherSlot, Params);
	class'UR_Players'.static.SendToSlot(Slot, CMD_BOND_NOTICE, Params);
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}
