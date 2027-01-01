//---------------------------------------------------------------------------------------
//  FILE:    UR_UIStrategyPolicy.uc
//  PURPOSE: #18, the resistance orders screen (ModClassOverride). At the end of the month (bResistanceReport) in a
//           co-op session it is a shared window: it opens on every player with the host's (UR_AlertSync), a player
//           cannot close it (no Continue, Escape and its other ways refused): it closes with the host's (HostClosed).
//           One that is not the copy of an open window of the host can be closed: nothing else would close it (#154).
//           Every player drags the cards; on a client a move is an intent the host runs (UR_Intents.Orders), the game's
//           code changing nothing here. Every side follows the slots as they change, whoever moved a card (FollowSlots).
//           Elsewhere (a client looking at the orders during the month, a single-player game), the game's screen.
//---------------------------------------------------------------------------------------

class UR_UIStrategyPolicy extends UIStrategyPolicy;

//#region Constants

const FOLLOW_INTERVAL = 0.5;

//#endregion

var bool bHostClosed; // client: the host closed its window, ours goes too
var string SlotsKey;  // the slots as last shown (FollowSlots)
var string ClosedByMod; // host: the other mod's class that closed our window ("Package.Class"), if any

simulated function OnInit()
{
	local array<UIScreen> Before;
	local int Idx;

	Before = Movie.Pres.ScreenStack.Screens;
	super.OnInit();
	// Client: the new orders' popups the game just opened here come from the host too (UR_AlertSync): ours closed
	if (IsSharedClient())
	{
		for (Idx = Movie.Pres.ScreenStack.Screens.Length - 1; Idx >= 0; --Idx)
		{
			if (UIAlert(Movie.Pres.ScreenStack.Screens[Idx]) != none && Before.Find(Movie.Pres.ScreenStack.Screens[Idx]) == INDEX_NONE)
			{
				class'UR_Log'.static.Add("Orders: our own copy of " $ UIAlert(Movie.Pres.ScreenStack.Screens[Idx]).eAlertName $ " closed, the host's comes");
				Movie.Pres.ScreenStack.Screens[Idx].CloseScreen();
			}
		}
	}
	SlotsKey = ReadSlotsKey();
	if (IsShared())
		SetTimer(FOLLOW_INTERVAL, true, nameof(FollowSlots));
}

/// A shared window: the end of the month's orders in a co-op session.
function bool IsShared()
{
	return bResistanceReport && class'UR_Ownership'.static.IsCoopSession();
}

function bool IsSharedClient()
{
	return bResistanceReport && class'UR_StrategyClientListener'.static.IsStrategyClient();
}

/// Client: the copy of a window still open on the host, which closes it (#154: any other one is the player's to close).
function bool IsHeldByHost()
{
	return IsSharedClient() && !bHostClosed && class'UR_AlertSync'.static.IsOpenHostCopy(self);
}

/// Client: the game's "the screen is open" state is the host's (its own window submits it).
function InitializeStrategyData()
{
	if (class'UR_StrategyClientListener'.static.IsStrategyClient())
		return;
	super.InitializeStrategyData();
}

/// Both: the slots changed (another player's move, ours run by the host): shown again, unless a card is being dragged.
function FollowSlots()
{
	local string Key;

	Key = ReadSlotsKey();
	if (Key == SlotsKey || bDragging)
		return;
	SlotsKey = Key;
	ClearInspector(false);
	RefreshAllDecks();
}

/// The cards in every slot, and in the hand.
function string ReadSlotsKey()
{
	local XComGameState_ResistanceFaction Faction;
	local XComGameState_HeadquartersResistance ResHQ;
	local array<StateObjectReference> Cards;
	local StateObjectReference CardRef;
	local string Key;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_ResistanceFaction', Faction)
	{
		Cards = Faction.GetCardSlots();
		foreach Cards(CardRef)
			Key $= CardRef.ObjectID $ ",";
		Key $= "|";
	}
	ResHQ = GetResistanceHQ();
	Cards = ResHQ.GetWildCardSlots();
	foreach Cards(CardRef)
		Key $= CardRef.ObjectID $ ",";
	Cards = ResHQ.GetHandCards();
	return Key $ "|" $ Cards.Length;
}

/// Client: a card dropped on another (or chosen, then another): the move the game's code makes, sent to the host.
function SelectCard(UIStrategyPolicy_Card TargetCard)
{
	local UIStrategyPolicy_Card Source;
	local XComGameState_ResistanceFaction TargetFaction;

	// (no move: a card looked at, or another one of the hand)
	if (!IsSharedClient() || InspectingCard == none || (IsInHand(InspectingCard) && IsInHand(TargetCard)))
	{
		super.SelectCard(TargetCard);
		return;
	}
	Source = InspectingCard;
	TargetFaction = GetColumnFaction(TargetCard.ColumnIndex);
	if (Source == TargetCard)
		`SOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
	else if (!IsInHand(Source) && IsInHand(TargetCard))
		SendOrder(class'UR_Intents'.const.VERB_UNASSIGN, Source.CardRef.ObjectID, "");
	else if (!TargetCard.bLocked && !IsInHand(TargetCard)
		&& (TargetFaction == none || TargetFaction.GetMyTemplateName() == Source.AssociatedFactionName))
		SendOrder(class'UR_Intents'.const.VERB_ASSIGN, Source.CardRef.ObjectID, (TargetFaction != none ? TargetFaction.ObjectID : 0) $ ":" $ TargetCard.ColumnSlot);
	else
		`SOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
	ClearInspector();
	RefreshAllDecks();
}

/// Client: a card dropped on the hand: taken out of its slot by the host.
function DropCardBackInToHand(UIStrategyPolicy_Card TargetCard)
{
	if (!IsSharedClient())
	{
		super.DropCardBackInToHand(TargetCard);
		return;
	}
	if (TargetCard != none && !IsInHand(TargetCard) && TargetCard.CardRef.ObjectID != 0)
		SendOrder(class'UR_Intents'.const.VERB_UNASSIGN, TargetCard.CardRef.ObjectID, "");
	ClearInspector(false);
	EndDrag(false);
	HighlightDeckRow(false);
	RefreshAllDecks();
}

function SendOrder(string Verb, int CardID, string Data)
{
	`XSTRATEGYSOUNDMGR.PlayPersistentSoundEvent("ResistanceOrders_CardPlace");
	class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_ORDERS, Verb, CardID, Data);
}

/// Client: the window is the host's to close.
simulated function OnClickedContinue()
{
	if (IsSharedClient())
	{
		CloseScreen(); // (refused while the host's is open; the game's code confirms the orders, the host's to do)
		return;
	}
	super.OnClickedContinue();
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (IsSharedClient() && (cmd == class'UIUtilities_Input'.const.FXS_BUTTON_B || cmd == class'UIUtilities_Input'.const.FXS_KEY_ESCAPE
		|| cmd == class'UIUtilities_Input'.const.FXS_R_MOUSE_DOWN || cmd == class'UIUtilities_Input'.const.FXS_BUTTON_START
		|| cmd == class'UIUtilities_Input'.const.FXS_KEY_ENTER))
	{
		if (CheckInputIsReleaseOrDirectionRepeat(cmd, arg))
			CloseScreen();
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

/// Client: no Continue (the host's).
simulated function UpdateNavHelp()
{
	super.UpdateNavHelp();
	if (IsHeldByHost() && NavHelp != none)
		NavHelp.ClearButtonHelp();
}

function RefuseClosing()
{
	`SOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
	class'UR_Intents'.static.Banner(class'UR_Intents'.default.m_strOrdersHostCloses, "", eUIState_Warning);
}

/// Client: closed only with the host's (HostClosed); the covert actions that follow it on the host are the host's.
simulated function CloseScreen()
{
	if (IsHeldByHost())
	{
		RefuseClosing();
		return;
	}
	ClearTimer(nameof(FollowSlots));
	if (!class'UR_StrategyClientListener'.static.IsStrategyClient())
	{
		ClosedByMod = class'UR_ModCompat'.static.CallingModClass();
		if (ClosedByMod != "")
			class'UR_Log'.static.Add("Orders: closed by another mod (" $ ClosedByMod $ ")");
		super.CloseScreen();
		return;
	}
	`HQPRES.m_kAvengerHUD.NavHelp.ClearButtonHelp();
	super(UIScreen).CloseScreen();
}

/// Client: the host closed its window (UR_AlertSync.OnReceiveClose).
function HostClosed()
{
	class'UR_Log'.static.Add("Orders: the host closed the resistance orders, ours too");
	bHostClosed = true;
	CloseScreen();
}
