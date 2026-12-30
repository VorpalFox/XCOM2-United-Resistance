//---------------------------------------------------------------------------------------
//  FILE:    UR_ModCompat.uc
//  PURPOSE: Compatibility with other mods, none of them known by name (#28):
//           - a journal of what another mod may have lost in a co-op game (changes blocked, tactical changes dropped,
//             changes made to a client's history behind the ruleset, mod screens opened), each thing once with its count.
//             Of what is blocked, only what a mod had a part in (NoteBlocked); the game's own changes are just counted.
//             It goes with the bug reports: the game's log lines alone are too many, the last ones only are sent;
//           - the game classes both this mod and another one replace (ModClassOverrides: the engine keeps one);
//           - what is a mod's screen or control: its class comes from a script package that is not the game's nor ours.
//             On a client, such a screen is view only (UR_StrategyClientListener.DisableControls);
//           - the squad screen's slots, wherever the screen keeps them (a mod's squad screen may not use m_kSlotList);
//           - the proving ground's decks: the cards an uninstalled mod left in the campaign (#136).
//  NOTE:    the notes live in UR_NetSpike, for the whole game: texts and counts only, no reference.
//---------------------------------------------------------------------------------------

class UR_ModCompat extends Object;

const MAX_NOTES = 60;   // different things noted (a report stays readable, its summary goes in one piece)
const MAX_DEPTH = 40;   // as UR_StrategyClientListener
const OUR_PACKAGE = "UnitedResistance";
const GAME_PACKAGES = "|Core|Engine|GameFramework|GFxUI|GFxUIEditor|IpDrv|OnlineSubsystemSteamworks|AkAudio|UnrealEd|XComEditor|XComGame|TLE|XCom_DLC_Day0|X2WOTCCommunityHighlander|";

var localized string m_strModScreen; // under "reserved to the host": this screen is another mod's

//---------------------------------------------------------------------------------------
// The journal
//---------------------------------------------------------------------------------------

/// Something another mod may have lost, written to the log the first time only, then counted.
static function Note(string What)
{
	local UR_NetSpike Spike;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return;
	Idx = Spike.CompatNotes.Find(What);
	if (Idx != INDEX_NONE)
	{
		++Spike.CompatCounts[Idx];
		return;
	}
	if (Spike.CompatNotes.Length >= MAX_NOTES)
		return;
	Spike.CompatNotes.AddItem(What);
	Spike.CompatCounts.AddItem(1);
	class'UR_Log'.static.Add("ModCompat: " $ What);
}

/// A change or an order lost on this client. Noted if a mod had a part in it: it holds something of a mod's
/// (bModContent), a mod's class called for it, or a mod's screen is on top. The game's own (its screens submit many) are
/// counted only: their log line has the detail.
static function NoteBlocked(string What, bool bModContent)
{
	local UR_NetSpike Spike;
	local string Caller;

	Caller = CallingModClass();
	if (Caller != "" || bModContent || IsModScreenOnTop())
	{
		Note(What $ (Caller != "" ? " from " $ Caller : ""));
		return;
	}
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none)
		++Spike.CompatGameBlocked;
}

static function NoteBlockedState(string Kind, XComGameState NewState)
{
	local string Text;
	local int NumModClasses;

	if (NewState == none)
		return;
	Text = DescribeState(NewState, NumModClasses);
	NoteBlocked(Kind $ ": " $ Text, NumModClasses > 0);
}

/// The first class of another mod in the script's call stack ("Package.Class"), "" if none. The stack starts again at
/// each call from the engine (a timer, an event's listener).
static function string CallingModClass()
{
	local array<string> Lines;
	local string Line;
	local int Idx;

	Lines = SplitString(GetScriptTrace(), Chr(10), true);
	foreach Lines(Line)
	{
		// "	Function Package.Class:FunctionName"
		Idx = InStr(Line, "Function ");
		if (Idx == INDEX_NONE)
			continue;
		Line = Mid(Line, Idx + Len("Function "));
		Idx = InStr(Line, ":");
		if (Idx != INDEX_NONE)
			Line = Left(Line, Idx);
		if (IsModPath(Line))
			return Line;
	}
	return "";
}

/// A game state: what the change calls itself, and what it holds (NumModClasses: how many of its classes are a mod's).
static function string DescribeState(XComGameState NewState, optional out int NumModClasses)
{
	local XComGameState_BaseObject StateObject;
	local array<string> Names;
	local string Text, ClassText;

	NumModClasses = (NewState.GetContext() != none && IsModClass(NewState.GetContext().Class)) ? 1 : 0;
	foreach NewState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		ClassText = DescribeClass(StateObject.Class);
		if (Names.Find(ClassText) != INDEX_NONE)
			continue;
		Names.AddItem(ClassText);
		if (IsModClass(StateObject.Class))
			++NumModClasses;
		Text $= (Text == "" ? "" : ", ") $ ClassText;
	}
	return (NewState.GetContext() != none ? NewState.GetContext().SummaryString() : "no context") $ " (" $ Text $ ")";
}

/// Client on the Avenger: only the host's histories add game states. More than it sent: something added its own without
/// the ruleset (XComGameStateHistory.AddGameStateToHistory), the two games differ from now on.
static function CheckLocalHistory()
{
	local UR_NetSpike Spike;
	local XComGameState LastState;
	local int NumStates;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	NumStates = `XCOMHISTORY.GetNumGameStates();
	if (Spike == none || Spike.ReceivedBaseStates <= 0 || NumStates <= Spike.ReceivedBaseStates || NumStates == Spike.CompatLocalStates)
		return;
	Spike.CompatLocalStates = NumStates;
	LastState = `XCOMHISTORY.GetGameStateFromHistory(`XCOMHISTORY.GetCurrentHistoryIndex());
	if (LastState != none)
		Note("added to our history, not by the host: " $ DescribeState(LastState));
}

/// The bug reports' "compat" line.
static function string ReportText()
{
	local UR_NetSpike Spike;
	local string Text;
	local int Idx;

	Text = SharedOverrides();
	Text = "classes also replaced by another mod: " $ (Text != "" ? Text : "none");
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	for (Idx = 0; Idx < Spike.CompatNotes.Length; ++Idx)
		Text $= Chr(10) $ Spike.CompatCounts[Idx] $ "x " $ Spike.CompatNotes[Idx];
	if (Spike.CompatGameBlocked > 0)
		Text $= Chr(10) $ Spike.CompatGameBlocked $ " changes of the game itself blocked";
	return Text;
}

//---------------------------------------------------------------------------------------
// Class overrides
//---------------------------------------------------------------------------------------

/// The game classes replaced by us and by another mod, with every replacement ("" if none). The engine uses one only;
/// which one depends on the mods' loading order, so both are named.
static function string SharedOverrides()
{
	local Engine LocalEngine;
	local string Text, Others, BaseName;
	local int Idx, Other;

	LocalEngine = class'Engine'.static.GetEngine();
	for (Idx = 0; Idx < LocalEngine.ModClassOverrides.Length; ++Idx)
	{
		if (!IsOurOverride("" $ LocalEngine.ModClassOverrides[Idx].ModClass))
			continue;
		BaseName = "" $ LocalEngine.ModClassOverrides[Idx].BaseGameClass;
		Others = "";
		for (Other = 0; Other < LocalEngine.ModClassOverrides.Length; ++Other)
		{
			if (("" $ LocalEngine.ModClassOverrides[Other].BaseGameClass) ~= BaseName && !IsOurOverride("" $ LocalEngine.ModClassOverrides[Other].ModClass))
				Others $= (Others == "" ? "" : ", ") $ LocalEngine.ModClassOverrides[Other].ModClass;
		}
		if (Others != "")
			Text $= (Text == "" ? "" : "; ") $ BaseName $ " (" $ Others $ ")";
	}
	return Text;
}

/// Whether an entry's class is ours. The package may be left out in the config: then ours only if we have such a class.
static function bool IsOurOverride(string ModClass)
{
	if (InStr(ModClass, ".") == INDEX_NONE)
		return DynamicLoadObject(OUR_PACKAGE $ "." $ ModClass, class'Class', true) != none;
	return Left(ModClass, Len(OUR_PACKAGE) + 1) ~= (OUR_PACKAGE $ ".");
}

/// At startup, templates created: the mods that change the overrides themselves have done it.
static function LogSharedOverrides()
{
	local string Text;

	Text = SharedOverrides();
	`log("ModCompat: game classes also replaced by another mod: " $ (Text != "" ? Text : "none"),, 'UnitedResistance');
}

//---------------------------------------------------------------------------------------
// Another mod's screens and controls
//---------------------------------------------------------------------------------------

/// A class from another mod: not the game's (the Highlander keeps its package's name), a DLC's or ours.
static function bool IsModClass(class SomeClass)
{
	return SomeClass != none && IsModPath(PathName(SomeClass));
}

/// The same for a class's path, "Package.Class".
static function bool IsModPath(string ClassPath)
{
	local string PackageName;

	if (Left(ClassPath, Len(OUR_PACKAGE $ ".UR_TestMod")) ~= (OUR_PACKAGE $ ".UR_TestMod"))
		return true; // (automated test) ours, playing another mod's
	PackageName = Left(ClassPath, InStr(ClassPath, "."));
	return PackageName != "" && !(PackageName ~= OUR_PACKAGE) && !(Left(PackageName, 4) ~= "DLC_")
		&& InStr(GAME_PACKAGES, "|" $ PackageName $ "|", false, true) == INDEX_NONE;
}

/// Its name, with its package for a mod's.
static function string DescribeClass(class SomeClass)
{
	return IsModClass(SomeClass) ? PathName(SomeClass) : string(SomeClass.Name);
}

/// Another mod's screen, but not one opened from the options (a mod's settings, this player's own).
static function bool IsModScreen(UIScreen Screen)
{
	return Screen != none && IsModClass(Screen.Class) && !Screen.Movie.Pres.ScreenStack.HasInstanceOf(class'UIOptionsPCScreen');
}

/// The screen on top is another mod's.
static function bool IsModScreenOnTop()
{
	local XComPresentationLayerBase Pres;

	Pres = class'UR_BugReport'.static.GetPres();
	return Pres != none && Pres.ScreenStack != none && IsModScreen(Pres.ScreenStack.GetCurrentScreen());
}

/// A control the game's classes do not describe that takes the clicks itself: a mod's, or any on a mod's screen. Not
/// what a list needs to scroll (the list, its background), nor what holds a close button (its mouse off reaches it too).
static function bool IsClickablePanel(UIPanel Panel)
{
	return Panel.bProcessesMouseEvents && UIList(Panel) == none && UIList(Panel.ParentPanel) == none
		&& (IsModClass(Panel.Class) || IsModScreen(Panel.Screen)) && !HoldsCloseButton(Panel, 0);
}

static function bool HoldsCloseButton(UIPanel Panel, int Depth)
{
	local UIPanel Child;

	if (Depth > MAX_DEPTH)
		return false;
	foreach Panel.ChildPanels(Child)
	{
		if (Child == none || Child == Panel || Child.ParentPanel != Panel)
			continue;
		if (UIButton(Child) != none && class'UR_StrategyClientListener'.static.IsCloseButton(UIButton(Child)))
			return true;
		if (HoldsCloseButton(Child, Depth + 1))
			return true;
	}
	return false;
}

//---------------------------------------------------------------------------------------
// The squad screen's slots
//---------------------------------------------------------------------------------------

/// Host: this squad screen only edits a mod's squad, no mission leaves from it: opened over a mod's own screen, its launch
/// button made another one's (before the screen is ready: not known yet, taken for one).
static function bool IsSquadEditor(UISquadSelect Squad)
{
	local delegate<UIButton.OnClickedDelegate> LaunchDelegate, NextDelegate;

	if (!IsOverModScreen(Squad))
		return false;
	if (!Squad.bIsInited || Squad.LaunchButton == none)
		return true;
	LaunchDelegate = Squad.OnLaunchMission;
	NextDelegate = Squad.OnNextSquad;
	return Squad.LaunchButton.OnClickedDelegate != LaunchDelegate && Squad.LaunchButton.OnClickedDelegate != NextDelegate;
}

/// Host: a mod's own screen under this squad screen (not a mod's geoscape or mission window: a mission leaves from those).
static function bool IsOverModScreen(UISquadSelect Squad)
{
	local UIScreenStack Stack;
	local int Idx;

	Stack = `HQPRES.ScreenStack;
	for (Idx = Stack.Screens.Find(Squad) + 1; Idx < Stack.Screens.Length; ++Idx)
	{
		if (UIStrategyMap(Stack.Screens[Idx]) == none && UIMission(Stack.Screens[Idx]) == none && IsModClass(Stack.Screens[Idx].Class))
			return true;
	}
	return false;
}

/// The slots of a squad screen: the game's list, or for a mod's screen that keeps its slots elsewhere, every slot entry
/// among its panels. Empty while the screen builds them.
static function GetSquadItems(UISquadSelect Squad, out array<UISquadSelect_ListItem> Items)
{
	local UISquadSelect_ListItem Item;
	local int Idx;

	Items.Length = 0;
	if (Squad.m_kSlotList != none)
	{
		for (Idx = 0; Idx < Squad.m_kSlotList.ItemCount; ++Idx)
		{
			Item = UISquadSelect_ListItem(Squad.m_kSlotList.GetItem(Idx));
			if (Item != none)
				Items.AddItem(Item);
		}
	}
	if (Items.Length == 0)
		FindSquadItems(Squad, Items, 0);
}

/// The squad's slots (their indexes) from the left to the right on this screen: its own order with the game's list, else
/// its entries' places. False while the screen builds them, or if its entries are not the squad's slots, once each.
static function bool GetSlotOrder(UISquadSelect Squad, out array<int> Order)
{
	local array<UISquadSelect_ListItem> Items;
	local UISquadSelect_ListItem Item;
	local array<float> Places;
	local float Place;
	local int Idx;

	Order.Length = 0;
	if (Squad.m_kSlotList != none && Squad.m_kSlotList.ItemCount > 0)
	{
		for (Idx = 0; Idx < Squad.SlotListOrder.Length; ++Idx)
		{
			if (Squad.SlotListOrder[Idx] < Squad.SoldierSlotCount)
				Order.AddItem(Squad.SlotListOrder[Idx]);
		}
	}
	else
	{
		GetSquadItems(Squad, Items);
		foreach Items(Item)
		{
			Place = PlaceFromLeft(Item);
			Idx = 0;
			while (Idx < Places.Length && Places[Idx] <= Place)
			{
				++Idx;
			}
			Places.InsertItem(Idx, Place);
			Order.InsertItem(Idx, Item.SlotIndex);
		}
	}
	for (Idx = 0; Idx < Squad.SoldierSlotCount; ++Idx)
	{
		if (Order.Find(Idx) == INDEX_NONE)
			return false;
	}
	return Order.Length > 0 && Order.Length == Squad.SoldierSlotCount;
}

static function float PlaceFromLeft(UIPanel Panel)
{
	local float Place;

	while (Panel != none && UIScreen(Panel) == none)
	{
		Place += Panel.X;
		Panel = Panel.ParentPanel;
	}
	return Place;
}

static function FindSquadItems(UIPanel Panel, out array<UISquadSelect_ListItem> Items, int Depth)
{
	local UIPanel Child;

	if (Depth > MAX_DEPTH)
		return;
	foreach Panel.ChildPanels(Child)
	{
		if (Child == none || Child == Panel || Child.ParentPanel != Panel)
			continue;
		if (UISquadSelect_ListItem(Child) != none)
			Items.AddItem(UISquadSelect_ListItem(Child));
		else
			FindSquadItems(Child, Items, Depth + 1);
	}
}

//---------------------------------------------------------------------------------------
// The proving ground's decks
//---------------------------------------------------------------------------------------

/// A mod's items added to a project's random rewards stay in the campaign's deck once the mod is uninstalled: drawn, the
/// project is paid and gives nothing (#136). Those cards removed. A deck without a single known item is left alone: a
/// mod's project may hold something else than items in it.
static function RemoveMissingRewardCards()
{
	local array<X2StrategyElementTemplate> Templates;
	local X2StrategyElementTemplate Template;
	local X2TechTemplate Tech;
	local array<name> Decks;

	if (class'UR_NetSpike'.static.GetRole() == "client")
		return; // the host draws
	Templates = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().GetAllTemplatesOfClass(class'X2TechTemplate');
	foreach Templates(Template)
	{
		Tech = X2TechTemplate(Template);
		if (Tech == none || Tech.RewardDeck == '' || Decks.Find(Tech.RewardDeck) != INDEX_NONE)
			continue;
		Decks.AddItem(Tech.RewardDeck);
		CleanRewardDeck(Tech.RewardDeck);
	}
}

static function CleanRewardDeck(name Deck)
{
	local array<string> Cards, MissingCards;
	local string Card, Text;

	class'X2CardManager'.static.GetCardManager().GetAllCardsInDeck(Deck, Cards);
	foreach Cards(Card)
	{
		if (class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(name(Card)) == none)
			MissingCards.AddItem(Card);
	}
	if (MissingCards.Length == 0 || MissingCards.Length == Cards.Length)
		return;
	foreach MissingCards(Card)
	{
		class'X2CardManager'.static.GetCardManager().RemoveCardFromDeck(Deck, Card);
		Text $= (Text != "" ? ", " : "") $ Card;
	}
	class'UR_Log'.static.Add("ModCompat: cards without an item removed from the deck " $ Deck $ ": " $ Text);
}
