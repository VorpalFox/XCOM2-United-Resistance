//---------------------------------------------------------------------------------------
//  FILE:    UR_PauseMenuListener.uc
//  PURPOSE: During a co-op mission (host or client), a "Co-op" entry, second in the pause menu (after "Return to
//           game"), opens the Co-op screen (UR_UICoopScreen: players, soldiers; the host gives the soldiers there).
//           The menu runs its entries by index (UIPauseMenu.OnChildClicked: m_optSave...): the game's indices after
//           ours are moved down by one, so the keyboard and the clicks reach the right entry. The menu's clicks go
//           through its list's OnItemClicked: ours is checked first, every other item goes to the game's function.
//           Its keys (Enter, Space, A) run UIPauseMenu.OnChildClicked directly, which selects the entry first: that
//           selection of ours opens the screen (OnSetSelectedIndex, #23; no class override: the game looks the menu up
//           by its exact class).
//  NOTE:    no reference to the menu or its panels is kept (listeners live for the whole game, see
//           UR_ShellListener): CoopItemIndex is a plain int.
//---------------------------------------------------------------------------------------

class UR_PauseMenuListener extends UIScreenListener;

var localized string m_strCoop;

const COOP_ITEM_POSITION = 1; // right after "Return to game"

var int CoopItemIndex;

event OnInit(UIScreen Screen)
{
	local UIPauseMenu Menu;

	Menu = UIPauseMenu(Screen);
	if (Menu == none)
		return;
	// Out of a mission (the Avenger in a campaign), the host's menu pauses like in solo: the game skips its pause
	// while IsMultiPlayerGame() is true, and the geoscape's time would go on. UIPauseMenu.OnRemoved unpauses.
	if (`TACTICALRULES == none && class'UR_AutosaveMgr'.static.IsHostingSession() && !Menu.IsA('UIShellStrategy'))
	{
		Menu.PC.SetPause(true);
		class'UR_Log'.static.Add("Pause menu: paused (host out of a mission)");
	}
	if (!class'UR_Session'.static.IsCoopSessionActive())
		return;
	// After the game built its list (BuildMenu, from its OnInit).
	Menu.SetTimer(0.05, false, nameof(AddCoopItem), self);
}

event OnReceiveFocus(UIScreen Screen)
{
	if (UIPauseMenu(Screen) != none && class'UR_Session'.static.IsCoopSessionActive())
		AddCoopItem(); // the menu may have rebuilt its list
}

static function UIPauseMenu FindMenu()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UIPauseMenu(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIPauseMenu')) : none;
}

function AddCoopItem()
{
	local UIPauseMenu Menu;
	local UIListItemString Item;
	local int Idx;

	Menu = FindMenu();
	if (Menu == none || Menu.List == none)
		return;
	for (Idx = 0; Idx < Menu.List.ItemCount; ++Idx)
	{
		if (Menu.List.GetItem(Idx).MCName == 'UR_CoopItem')
			return;
	}
	Item = UIListItemString(Menu.List.CreateItem());
	Item.InitPanel('UR_CoopItem'); // like InitListItem, with our MCName for the lookups above
	Item.SetText(m_strCoop);
	MoveItemTo(Menu.List, Item, COOP_ITEM_POSITION);
	ShiftGameOptions(Menu, COOP_ITEM_POSITION);
	CoopItemIndex = Menu.List.GetItemIndex(Item);
	Menu.MAX_OPTIONS = Menu.List.ItemCount; // keyboard / pad navigation reaches it
	Menu.List.OnItemClicked = OnItemClicked;
	Menu.List.OnItemDoubleClicked = OnItemClicked;
	Menu.List.OnSetSelectedIndex = OnSetSelectedIndex;
	class'UR_Log'.static.Add("Pause menu: Co-op entry added (item " $ CoopItemIndex $ ")");
}

/// Like UIList.MoveItemToTop, to any position.
static function MoveItemTo(UIList List, UIPanel Item, int Position)
{
	local int Idx;

	Idx = List.GetItemIndex(Item);
	if (Idx == INDEX_NONE || Position >= List.ItemCount)
		return;
	if (List.SelectedIndex > INDEX_NONE && List.SelectedIndex < List.ItemCount)
		List.GetSelectedItem().OnLoseFocus();
	while (Idx > Position)
	{
		List.ItemContainer.SwapChildren(Idx, Idx - 1);
		--Idx;
	}
	List.RealizeItems();
	if (List.SelectedIndex > INDEX_NONE && List.SelectedIndex < List.ItemCount)
		List.GetSelectedItem().OnReceiveFocus();
}

/// The game's entries at or after Position moved down by one: their indices too.
static function ShiftGameOptions(UIPauseMenu Menu, int Position)
{
	ShiftOption(Menu.m_optReturnToGame, Position);
	ShiftOption(Menu.m_optSave, Position);
	ShiftOption(Menu.m_optLoad, Position);
	ShiftOption(Menu.m_optRestart, Position);
	ShiftOption(Menu.m_optChangeDifficulty, Position);
	ShiftOption(Menu.m_optViewSecondWave, Position);
	ShiftOption(Menu.m_optControllerMap, Position);
	ShiftOption(Menu.m_optOptions, Position);
	ShiftOption(Menu.m_optExitGame, Position);
	ShiftOption(Menu.m_optQuitGame, Position);
	ShiftOption(Menu.m_optAcceptInvite, Position);
}

static function ShiftOption(out int Option, int Position)
{
	if (Option >= Position)
		++Option;
}

function OnItemClicked(UIList ContainerList, int ItemIndex)
{
	local UIPauseMenu Menu;

	Menu = FindMenu();
	if (ItemIndex == CoopItemIndex || (ContainerList.GetItem(ItemIndex) != none && ContainerList.GetItem(ItemIndex).MCName == 'UR_CoopItem'))
	{
		class'UR_UICoopScreen'.static.Open();
		return;
	}
	if (Menu != none && ItemIndex == Menu.m_optExitGame)
		class'UR_BugReport'.static.QuitClicked(); // (a normal way out of the co-op game, not a crash)
	if (Menu != none && ItemIndex == Menu.m_optQuitGame && class'UR_AutosaveMgr'.static.IsHostingSession())
	{
		// the host quits the game: the game's dialog, but its Accept tells the players first
		if (Menu.m_bIsIronman)
			`AUTOSAVEMGR.DoAutosave();
		RaiseQuitDialog(Menu);
		return;
	}
	if (Menu != none)
		Menu.OnChildClicked(ContainerList, ItemIndex);
}

/// The list's selection set (moved to, or by UIPauseMenu.OnChildClicked): our entry chosen with a key (#23) opens the
/// Co-op screen. (A click goes through OnItemClicked, never to the game's function for our entry.)
function OnSetSelectedIndex(UIList ContainerList, int ItemIndex)
{
	if (ContainerList.GetItem(ItemIndex) == none || ContainerList.GetItem(ItemIndex).MCName != 'UR_CoopItem')
		return;
	if (InStr(GetScriptTrace(), "OnChildClicked") == INDEX_NONE)
		return;
	class'UR_UICoopScreen'.static.Open();
}

/// Like UIPauseMenu.QuitGameDialogue (the host's game is never a ranked one).
function RaiseQuitDialog(UIPauseMenu Menu)
{
	local TDialogueBoxData DialogData;

	DialogData.eType = eDialog_Warning;
	DialogData.strTitle = Menu.m_kQuitGameDialogue_title;
	DialogData.strText = Menu.m_kQuitGameDialogue_body;
	DialogData.strAccept = Menu.m_sAccept;
	DialogData.strCancel = Menu.m_sCancel;
	DialogData.fnCallback = OnQuitDialog;
	Menu.Movie.Pres.UIRaiseDialog(DialogData);
}

function OnQuitDialog(Name eAction)
{
	if (eAction == 'eUIAction_Accept')
		class'UR_NetSpike'.static.QuitGameTellingPlayers(FindMenu());
}

/// (automated test) Index of the Co-op entry in the open pause menu, -1 if none.
static function int FindCoopItemIndex()
{
	local UIPauseMenu Menu;
	local int Idx;

	Menu = FindMenu();
	if (Menu == none || Menu.List == none)
		return -1;
	for (Idx = 0; Idx < Menu.List.ItemCount; ++Idx)
	{
		if (Menu.List.GetItem(Idx).MCName == 'UR_CoopItem')
			return Idx;
	}
	return -1;
}

defaultproperties
{
	ScreenClass = class'UIPauseMenu'
	CoopItemIndex = -1
}
