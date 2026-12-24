//---------------------------------------------------------------------------------------
//  FILE:    UR_ModCompat.uc
//  PURPOSE: Compatibility with other mods, none of them known by name (#28):
//           - a journal of what another mod may have lost in a co-op game (changes blocked, tactical changes dropped,
//             changes made to a client's history behind the ruleset, mod screens opened), each thing once with its count.
//             It goes with the bug reports: the game's log lines alone are too many, the last ones only are sent;
//           - the game classes both this mod and another one replace (ModClassOverrides: the engine keeps one);
//           - what is a mod's screen or control: its class comes from a script package that is not the game's nor ours.
//             On a client, such a screen is view only (UR_StrategyClientListener.DisableControls);
//           - the squad screen's slots, wherever the screen keeps them (a mod's squad screen may not use m_kSlotList).
//  NOTE:    the notes live in UR_NetSpike, for the whole game: texts and counts only, no reference.
//---------------------------------------------------------------------------------------

class UR_ModCompat extends Object;

const MAX_NOTES = 60;   // different things noted (a report stays readable, its summary goes in one piece)
const MAX_DEPTH = 40;   // as UR_StrategyClientListener
const OUR_PACKAGE = "UnitedResistance";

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

/// A game state lost on this client: what the change calls itself, and what it holds.
static function NoteState(string Kind, XComGameState NewState)
{
	local XComGameState_BaseObject StateObject;
	local array<string> Names;
	local string Text, ClassText;

	if (NewState == none)
		return;
	foreach NewState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		ClassText = DescribeClass(StateObject.Class);
		if (Names.Find(ClassText) != INDEX_NONE)
			continue;
		Names.AddItem(ClassText);
		Text $= (Text == "" ? "" : ", ") $ ClassText;
	}
	Note(Kind $ ": " $ (NewState.GetContext() != none ? NewState.GetContext().SummaryString() : "no context") $ " (" $ Text $ ")");
}

/// Client on the Avenger: only the host's histories add game states. More than it sent: something added its own without
/// the ruleset (XComGameStateHistory.AddGameStateToHistory), the two games differ from now on.
static function CheckLocalHistory()
{
	local UR_NetSpike Spike;
	local int NumStates;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	NumStates = `XCOMHISTORY.GetNumGameStates();
	if (Spike == none || Spike.ReceivedBaseStates <= 0 || NumStates <= Spike.ReceivedBaseStates || NumStates == Spike.CompatLocalStates)
		return;
	Spike.CompatLocalStates = NumStates;
	NoteState("added to our history, not by the host", `XCOMHISTORY.GetGameStateFromHistory(`XCOMHISTORY.GetCurrentHistoryIndex()));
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
	local string PackageName;

	if (SomeClass == none)
		return false;
	if (SomeClass.Name == 'UR_TestModScreen')
		return true; // (automated test) ours, playing another mod's
	PackageName = PathName(SomeClass);
	PackageName = Left(PackageName, InStr(PackageName, "."));
	return !(PackageName ~= "XComGame" || PackageName ~= OUR_PACKAGE || PackageName ~= "X2WOTCCommunityHighlander" || Left(PackageName, 4) ~= "DLC_"
		|| PackageName ~= "TLE" || PackageName ~= "XCom_DLC_Day0");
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
