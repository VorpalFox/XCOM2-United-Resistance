//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategyClientListener.uc
//  PURPOSE: Level 3, step 2: on the host's Avenger, the client sees what it cannot do. Every
//           change is blocked anyway (UR_StrategyClientRuleset, the safety net); here, on every strategy screen:
//           - a line at the top: the Avenger is the host's, view only ("reserved to the host" for a few seconds when
//             the player tries an action);
//           - every control that acts is greyed or removed: buttons (UIButton and its subclasses: large buttons,
//             personnel entries), list entries (UIListItemString, UIMechaListItem; the list's clicks only warn),
//             controls without a disabled state (staff slots, resistance order cards, loadout and promotion
//             entries: mouse off, faded), covert action slots (their own DisableAllSlots), the geoscape's scan buttons (hidden, they fly the Avenger and scan).
//           Left usable, to look around: the Avenger's grid and its shortcut bar, the navigation help (back,
//           close), alerts and dialogs (to close them), the pause menu and the options, the geoscape's map, the
//           soldier lists that only show a soldier (barracks, armory list), the armory's main screen (its menu
//           greyed).
//           Screens rebuild their controls (another soldier, refresh): re-applied every POLL_INTERVAL.
//           3.0: the screens of the actions the host allows stay active (IsIntentScreen), their confirmation sent to
//           the host as an intent (OnIntentConfirm, UR_Intents).
//  NOTE:    no reference to a screen or a panel is kept (listeners live for the whole game, see UR_ShellListener).
//---------------------------------------------------------------------------------------

class UR_StrategyClientListener extends UIScreenListener;

const POLL_INTERVAL = 0.25;
const WARNING_DURATION = 3.0;
const START_DELAY = 5.0;  // seconds on the map before controls are touched (a client crashed when it was done while the Avenger loaded)
const MAX_DEPTH = 40;    // the panels' tree is walked through ChildPanels (only real children: ParentPanel; a walk without it crashed the game)

var localized string m_strReadOnly;   // the line on every screen
var localized string m_strHostOnly;   // the warning after an action, and the greyed entries' tooltip
var localized string m_strGiveTo;     // host, soldier detail: "%PLAYER" (the soldier's player; a click gives it to the next)
var localized string m_strLegend;     // soldier lists: the colours' legend title
var localized string m_strOtherPlayer; // a soldier of another player (greyed in the picker)

// The armory screens' soldier, by screen (its name: no reference kept): from another player's soldier to ours (the
// arrows at the bottom), the controls greyed for the previous one are given back (measured: they looked active, stayed blocked).
var array<string> ArmoryScreenNames;
var array<int> ArmoryUnitIDs;
var float LastPollTime; // Poll: every screen has its timer, the work done once per POLL_INTERVAL (#74)
var name FilledSquadScreen; // host: the squad screen whose slots were given to their players (FillSlotsWithOwners)
var string PendingIntentCategory; // client: a project confirmed while another runs, waiting for the switch window (OnSwitchConfirmed)
var int PendingIntentID;
var int PendingStaffSlotID; // client: the slot whose drop-down list is ours (HookStaffLists)


static function bool IsStrategyClient()
{
	return class'UR_HQGame'.static.IsStrategyClient() && `TACTICALRULES == none;
}

/// The host with players on its Avenger (UR_UIPersonnel_SoldierListItem.IsCoopSession): its soldier screens follow the
/// players' soldiers too (HostApplyTo).
static function bool IsCoopHost()
{
	return !class'UR_HQGame'.static.IsStrategyClient() && `TACTICALRULES == none && class'UR_UIPersonnel_SoldierListItem'.static.IsCoopSession();
}

event OnInit(UIScreen Screen)
{
	// (audit: what the game's network tests see in a session, once per Avenger)
	if (UIAvengerHUD(Screen) != none && (IsCoopHost() || IsStrategyClient()))
		class'UR_Log'.static.Add("Audit: Avenger, NetMode " $ Screen.WorldInfo.NetMode $ ", multiplayer game " $ `XENGINE.IsMultiplayerGame()
			$ ", single player game " $ `XENGINE.IsSinglePlayerGame());
	if (UIStrategyMap(Screen) != none && (IsCoopHost() || IsStrategyClient()))
		DropOlderGeoscape(UIStrategyMap(Screen));
	if (IsCoopHost())
	{
		HostApplyTo(Screen);
		Screen.SetTimer(POLL_INTERVAL, true, nameof(Poll), self);
		return;
	}
	if (!IsStrategyClient())
		return;
	ApplyTo(Screen);
	Screen.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the screen
}

event OnReceiveFocus(UIScreen Screen)
{
	if (IsStrategyClient() || IsCoopHost())
		RefreshIfStale(Screen);
	if (IsStrategyClient())
		ApplyTo(Screen);
}

/// Timer of every strategy screen: re-apply on the screens still there (no reference kept: looked up).
function Poll()
{
	local XComPlayerController PC;
	local float Now;
	local int Idx;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none || PC.Pres == none)
		return;
	// (each screen's timer calls this: N screens, N walks of the N screens every POLL_INTERVAL before #74)
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (Now >= LastPollTime && Now - LastPollTime < POLL_INTERVAL * 0.8)
		return;
	LastPollTime = Now;
	class'UR_Effect_Suppression'.static.SyncDescriptionValue(); // (audit S3: the description's suppression penalty)
	if (IsCoopHost())
	{
		for (Idx = 0; Idx < PC.Pres.ScreenStack.Screens.Length; ++Idx)
			HostApplyTo(PC.Pres.ScreenStack.Screens[Idx]);
		UpdateColourLegend(XComHQPresentationLayer(PC.Pres));
		RestoreFactionContinue(XComHQPresentationLayer(PC.Pres));
		class'UR_BugReport'.static.MarkSharedGame("Avenger (host)");
		return;
	}
	if (!IsStrategyClient())
		return;
	for (Idx = 0; Idx < PC.Pres.ScreenStack.Screens.Length; ++Idx)
	{
		// (a hidden screen: done again when it gets the focus back, OnReceiveFocus; its line hidden: #74)
		if (PC.Pres.ScreenStack.Screens[Idx] != none && !PC.Pres.ScreenStack.Screens[Idx].bIsVisible
			&& PC.Pres.ScreenStack.Screens[Idx] != PC.Pres.ScreenStack.GetCurrentScreen())
		{
			HideOurLines(PC.Pres.ScreenStack.Screens[Idx]);
			continue;
		}
		ApplyTo(PC.Pres.ScreenStack.Screens[Idx]);
	}
	UpdateDismissButton(XComHQPresentationLayer(PC.Pres));
	UpdateColourLegend(XComHQPresentationLayer(PC.Pres));
	RestoreFactionContinue(XComHQPresentationLayer(PC.Pres)); // (the host's two popups come here too: playtest of 2026-12-11)
	class'UR_BugReport'.static.MarkSharedGame("Avenger (client)");
}

/// Screens left as they are: only for looking around (or closing).
static function bool IsFreeScreen(UIScreen Screen)
{
	return UIFacilityGrid(Screen) != none || UIAvengerHUD(Screen) != none || UIAlert(Screen) != none || UR_UIGiveSoldier(Screen) != none
		|| (IsOverlayScreen(Screen) && UIStrategyPolicy(Screen) == none) // overlays: their own buttons only close them
		|| UIDialogueBox(Screen) != none || UIPauseMenu(Screen) != none || UIOptionsPCScreen(Screen) != none
		|| UIPersonnel_Armory(Screen) != none
		|| UISoldierBondScreen(Screen) != none || UISoldierBondConfirmScreen(Screen) != none || UISoldierBondAlert(Screen) != none // bonds: our players' (UR_SoldierBonds)
		|| (Screen.Class == class'UIPersonnel' && UIPersonnel(Screen).onSelectedDelegate == none) // a soldier list to look at
		|| Screen.IsA('UIKeybindingsPCScreen') || Screen.IsA('UISaveGame') || Screen.IsA('UILoadGame') || Screen.IsA('UITutorialBox')
		|| Screen.IsA('UIRedScreen') || Screen.IsA('UIProgressDialogue') || Screen.IsA('UINarrativeCommLink');
}

function ApplyTo(UIScreen Screen)
{
	local UISimpleCommodityScreen Commodity;

	if (Screen == none || !Screen.bIsInited)
		return;
	ShowLine(Screen);
	UpdateJoinButton(Screen);
	if (class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds < START_DELAY)
		return; // the map is still starting
	if (UIStrategyMap(Screen) != none)
	{
		DisableMapItems(Screen, 0);
		return;
	}
	// The soldier picker of the squad screen: our soldiers only (the squad is shared out by slots, UR_UISquadSelect).
	if (UIPersonnel_SquadSelect(Screen) != none)
	{
		LockOthersInPicker(UIPersonnel(Screen));
		return;
	}
	if (UIAvengerHUD(Screen) != none)
		TakeShortcutClicks(UIAvengerHUD(Screen).Shortcuts);
	if (UIAlert(Screen) != none)
		ArrangeClientAlert(UIAlert(Screen));
	if (UR_UISquadSelect(Screen) != none)
		class'UR_SquadReady'.static.ClientUpdate(UR_UISquadSelect(Screen), self);
	if (UIArmory_MainMenu(Screen) != none)
		UpdateGiveButton(UIArmory_MainMenu(Screen));
	// 3.0 (#12): the screens of the actions the host allows stay active; their confirmation becomes an intent (UR_Intents).
	if (IsIntentScreen(Screen))
	{
		HookIntentScreen(Screen);
		return;
	}
	if (UIFacilityGrid(Screen) != none)
		HookFacilityOverlays(UIFacilityGrid(Screen));
	if (IsFreeScreen(Screen))
		return;
	// Level 3, step 4: our own soldier's armory screens stay active (the changes go to the host, UR_StrategyChanges),
	// dismissing it too (the host runs it: UR_StrategyChanges.TryForwardDismiss).
	if (UIArmory(Screen) != none && ArmorySoldierChanged(Screen) && IsOwnSoldier(UIArmory(Screen).GetUnitRef().ObjectID))
	{
		EnableControls(Screen, 0);
		RefreshArmoryScreen(Screen); // the game greys again what it greys itself
	}
	if (UIArmory(Screen) != none && IsOwnSoldier(UIArmory(Screen).GetUnitRef().ObjectID))
		return;
	// Its customization too (appearance, name, country, voice, weapon): on leaving, the game submits the soldier ("Unit
	// Customize") and its weapon ("Weapon Customize"), which go to the host like the armory's changes.
	if (UICustomize(Screen) != none && IsOwnSoldier(UICustomize(Screen).UnitRef.ObjectID))
		return;
	if (UIFacility_ProvingGround(Screen) != none)
		HookProvingQueue(UIFacility_ProvingGround(Screen));
	if (UIFacility(Screen) != none)
		HookStaffList(UIFacility(Screen).m_kStaffSlotContainer);
	if (UIRoom(Screen) != none)
		HookStaffList(UIRoom(Screen).m_kStaffSlotContainer);
	if (UIRoom(Screen) != none && UIRoom(Screen).ExcavateButton != none && class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_BUILD)
		&& UIRoom(Screen).ExcavateButton.OnClickedDelegate != OnExcavateClicked)
		UIRoom(Screen).ExcavateButton.OnClickedDelegate = OnExcavateClicked;
	Commodity = UISimpleCommodityScreen(Screen);
	if (Commodity != none && Commodity.List != none)
		Commodity.List.OnItemDoubleClicked = OnBlockedClick; // its entries' button and the keyboard use it
	DisableControls(Screen, 0);
}

/// A second geoscape screen opened over the first (playtest of 2026-12-11, the faction reveal: each entry makes a new
/// UIStrategyMap; leaving closed the newest only, the older one stayed under the Avenger's view, drawn over it, and
/// nothing answered any more). The older one goes; the new one is the geoscape. Its removal pauses the time and plays
/// the Avenger's music (UIStrategyMap.OnRemoved): the geoscape's put back.
static function DropOlderGeoscape(UIStrategyMap NewMap)
{
	local UIScreen Screen;
	local string Stack;
	local int Idx;

	for (Idx = 0; Idx < NewMap.Movie.Pres.ScreenStack.Screens.Length; ++Idx)
		Stack $= (Idx > 0 ? " < " : "") $ NewMap.Movie.Pres.ScreenStack.Screens[Idx].Class.Name;
	for (Idx = 0; Idx < NewMap.Movie.Pres.ScreenStack.Screens.Length; ++Idx)
	{
		Screen = NewMap.Movie.Pres.ScreenStack.Screens[Idx];
		if (UIStrategyMap(Screen) == none || Screen == NewMap)
			continue;
		class'UR_Log'.static.Add("StrategyClient: a second geoscape screen opened, the older one removed (stack, top first: " $ Stack $ ")");
		NewMap.Movie.Pres.ScreenStack.Pop(Screen, false);
		`HQPRES.StrategyMap2D = NewMap;
		`XSTRATEGYSOUNDMGR.PlayGeoscapeMusic();
		return;
	}
}

/// Host and client: a faction popup on top without its Continue button. Playtest 6, the faction reveal: two popups of the same faction
/// opened over each other (one before the faction hero's class movie, one at its end); they share the HUD's Continue
/// button, so closing the top one removed the button of the one under it, and the host was stuck (only Enter or Escape
/// closed it). The button goes back on the popup on top.
static function RestoreFactionContinue(XComHQPresentationLayer Pres)
{
	local UIFactionPopup Popup;

	if (Pres == none || Pres.m_kAvengerHUD == none || Pres.m_kAvengerHUD.NavHelp == none)
		return;
	Popup = UIFactionPopup(Pres.ScreenStack.GetCurrentScreen());
	if (Popup == none || !Popup.bIsInited || Pres.m_kAvengerHUD.NavHelp.bContinueButton)
		return;
	class'UR_Log'.static.Add("StrategyClient: a faction popup without its Continue button, put back");
	Pres.m_kAvengerHUD.NavHelp.AddContinueButton(Popup.OnContinue);
}

/// Host, every screen (OnInit, Poll): the players' soldiers are theirs. Their armory and customization greyed (the
/// navigation stays: look at them); the soldier detail has a "player: ..." button to give a soldier to another player
/// (UR_Ownership.CyclePlannedOwner); on the squad screen, the other players' slots do not answer; the soldier picker
/// shows ours only.
function HostApplyTo(UIScreen Screen)
{
	local int UnitID;

	if (Screen == none || !Screen.bIsInited)
		return;
	if (UIArmory_MainMenu(Screen) != none)
		UpdateGiveButton(UIArmory_MainMenu(Screen));
	if (UIArmory(Screen) != none || UICustomize(Screen) != none)
	{
		UnitID = UIArmory(Screen) != none ? UIArmory(Screen).GetUnitRef().ObjectID : UICustomize(Screen).UnitRef.ObjectID;
		if (UIArmory(Screen) != none && ArmorySoldierChanged(Screen) && IsOwnSoldier(UnitID))
		{
			EnableControls(Screen, 0);
			RefreshArmoryScreen(Screen);
		}
		if (!IsOwnSoldier(UnitID))
			DisableControls(Screen, 0);
		return;
	}
	if (UISquadSelect(Screen) != none)
	{
		LockOtherSlots(UISquadSelect(Screen), class'UR_SquadReady'.static.IsHostReady(UISquadSelect(Screen)));
		FillSlotsWithOwners(UISquadSelect(Screen));
		class'UR_SquadReady'.static.HostUpdate(UISquadSelect(Screen), self);
		return;
	}
	if (UIPersonnel_SquadSelect(Screen) != none)
		LockOthersInPicker(UIPersonnel(Screen));
	// The after-action line-up: the players' soldiers are promoted by their players (C1).
	if (UIAfterAction(Screen) != none)
		LockOthersInAfterAction(UIAfterAction(Screen));
}

/// Host's after-action screen: the entries of the other players' soldiers greyed (promotion, bond: theirs).
function LockOthersInAfterAction(UIAfterAction AfterAction)
{
	local UIAfterAction_ListItem Item;
	local int Idx;

	if (AfterAction.m_kSlotList == none)
		return;
	for (Idx = 0; Idx < AfterAction.m_kSlotList.ItemCount; ++Idx)
	{
		Item = UIAfterAction_ListItem(AfterAction.m_kSlotList.GetItem(Idx));
		if (Item != none && Item.UnitReference.ObjectID > 0 && !IsOwnSoldier(Item.UnitReference.ObjectID))
			DisableControls(Item, 0);
	}
}

/// Host's squad screen, once per screen: the game filled the squad with the best soldiers, whoever's they are (C7). A
/// slot holding another player's soldier gets its player's best soldier able to go, or stays empty. The soldiers the
/// mission requires (special soldiers) stay.
function FillSlotsWithOwners(UISquadSelect Squad)
{
	local XComGameState_MissionSite MissionState;
	local XComGameState_Unit Unit, Best;
	local StateObjectReference EmptyRef;
	local int Slot, SlotOwner, MinRank, MaxRank, NumChanged;
	local bool bRankLimits;

	if (FilledSquadScreen == Squad.Name || Squad.bLaunched || Squad.m_kSlotList == none || Squad.m_kSlotList.ItemCount == 0 || Squad.XComHQ == none)
		return;
	FilledSquadScreen = Squad.Name;
	MissionState = Squad.GetMissionState();
	bRankLimits = MissionState != none && MissionState.HasRankLimits(MinRank, MaxRank);
	for (Slot = 0; Slot < Squad.SoldierSlotCount && Slot < Squad.XComHQ.Squad.Length; ++Slot)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Squad.XComHQ.Squad[Slot].ObjectID));
		SlotOwner = class'UR_Ownership'.static.SquadSlotOwner(Slot, Squad.SoldierSlotCount);
		if (Unit == none || !Unit.IsSoldier() || class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID) == SlotOwner
			|| (MissionState != none && MissionState.GeneratedMission.Mission.SpecialSoldiers.Find(Unit.GetMyTemplateName()) != INDEX_NONE))
			continue;
		Best = BestSoldierOf(SlotOwner, Squad.XComHQ, bRankLimits, MinRank, MaxRank);
		Squad.m_iSelectedSlot = Slot;
		Squad.ChangeSlot(Best != none ? Best.GetReference() : EmptyRef);
		++NumChanged;
		class'UR_Log'.static.Add("SquadSelect: slot " $ Slot $ " (" $ class'UR_Players'.static.SlotName(SlotOwner) $ ") had " $ Unit.GetFullName() $ ", now "
			$ (Best != none ? Best.GetFullName() : "empty"));
	}
	if (NumChanged > 0)
		Squad.UpdateData();
}

/// The best soldier of this player able to go (highest rank, ready, in the rank limits), not already in the squad.
static function XComGameState_Unit BestSoldierOf(int PlayerSlot, XComGameState_HeadquartersXCom XComHQ, bool bRankLimits, int MinRank, int MaxRank)
{
	local XComGameState_Unit Unit, Best;
	local int Idx;

	for (Idx = 0; Idx < XComHQ.Crew.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Crew[Idx].ObjectID));
		if (Unit == none || !Unit.IsSoldier() || class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID) != PlayerSlot
			|| XComHQ.Squad.Find('ObjectID', Unit.ObjectID) != INDEX_NONE || !Unit.CanGoOnMission() || Unit.GetMentalState() != eMentalState_Ready
			|| (bRankLimits && (Unit.GetRank() < MinRank || Unit.GetRank() > MaxRank)))
			continue;
		if (Best == none || Unit.GetRank() > Best.GetRank())
			Best = Unit;
	}
	return Best;
}

/// Client, our copy of a host's alert (C11, rule of 2026-12-05): opened with the host's, closed when we want. An action
/// of the host (investigate, launch, scan...: two buttons) goes; the other button closes ("CLOSE"). One button only:
/// an acknowledgement, kept. The alerts that only take the player somewhere keep their action (UR_AlertSync.SetLocalCallback).
function ArrangeClientAlert(UIAlert Alert)
{
	if (!Alert.bIsInited || Alert.Button1 == none || Alert.Button2 == none || !Alert.Button2.bIsVisible || !Alert.Button1.bIsVisible
		|| !class'UR_AlertSync'.static.IsHostActionAlert(Alert))
		return;
	Alert.Button1.Hide();
	Alert.Button2.SetText(class'UR_AlertSync'.default.m_strClose);
	Alert.Button2.OnClickedDelegate = OnClientAlertClose;
	class'UR_Log'.static.Add("StrategyClient: the host's alert " $ Alert.DisplayPropertySet.SecondaryRoutingKey $ ": its action is the host's, a close button here");
}

/// The game's overlay windows (rule of 2026-12-05, playtest 3: shown with the host's, closed by each player on its own
/// game, never with the host's): alerts, the loot screen, research report, faction, end of month, Chosen...
static function bool IsOverlayScreen(UIScreen Screen)
{
	return UIAlert(Screen) != none || UIInventory_LootRecovered(Screen) != none || UIResearchReport(Screen) != none
		|| UIFactionPopup(Screen) != none || UIRewardsRecap(Screen) != none || UIAdventOperations(Screen) != none
		|| UIResistanceReport_ChosenEvents(Screen) != none || UIResistanceReport_FactionEvents(Screen) != none
		|| UIChosenLevelUp(Screen) != none || UIChosenFragmentRecovered(Screen) != none || UIStrategyPolicy(Screen) != none;
}

/// Client: a CLOSE button for the overlay on top (IsOverlayScreen, or a window of the host: UR_AlertSync) that is not an
/// alert (those have their own) nor a mission window. One button, on the 2D screen always there (the geoscape's map,
/// else the Avenger's HUD), top centre: on the overlay itself it was not seen (3D screens: the loot screen, a research
/// report; measured, playtests 3 and 4).
function UpdateDismissButton(XComHQPresentationLayer Pres)
{
	local UIScreen Top, Holder;
	local UIButton Button;
	local UR_NetSpike Spike;
	local bool bShow;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Pres == none || Spike == none)
		return;
	Top = Pres.ScreenStack.GetCurrentScreen();
	bShow = Top != none && UIAlert(Top) == none && UIMission(Top) == none
		&& (IsOverlayScreen(Top) || Spike.ClientAlertScreenNames.Find(string(Top.Name)) != INDEX_NONE);
	Holder = Pres.m_kAvengerHUD;
	if (Pres.StrategyMap2D != none)
		Holder = Pres.StrategyMap2D;
	if (Holder == none || !Holder.bIsInited)
		return;
	Button = UIButton(class'UR_PlayerPlaces'.static.DirectChild(Holder, 'UR_DismissButton')); // (direct child: the map's tree is big, #84)
	if (Button == none)
	{
		if (!bShow)
			return;
		Button = Holder.Spawn(class'UIButton', Holder).InitButton('UR_DismissButton', class'UR_AlertSync'.default.m_strClose, OnClientAlertClose);
		Button.AnchorTopCenter();
		Button.SetPosition(-60, 75);
	}
	if (bShow && !Button.bIsVisible)
		Button.Show();
	else if (!bShow && Button.bIsVisible)
		Button.Hide();
}

/// Soldier lists (their entries tinted with the players' colours): the legend at the top right, on the Avenger's HUD
/// (2D: the lists are on a 3D plane, where our panels are not shown).
function UpdateColourLegend(XComHQPresentationLayer Pres)
{
	local UIPanel LegendBox;
	local UIText Legend;
	local array<int> Slots;
	local string Text;
	local int Idx;
	local bool bShow;

	if (Pres == none || Pres.m_kAvengerHUD == none || !Pres.m_kAvengerHUD.bIsInited)
		return;
	bShow = UIPersonnel(Pres.ScreenStack.GetCurrentScreen()) != none && class'UR_UIPersonnel_SoldierListItem'.static.IsCoopSession();
	LegendBox = class'UR_PlayerPlaces'.static.DirectChild(Pres.m_kAvengerHUD, 'UR_LegendBox'); // (direct child, #84)
	if (LegendBox == none)
	{
		if (!bShow)
			return;
		LegendBox = Pres.m_kAvengerHUD.Spawn(class'UIPanel', Pres.m_kAvengerHUD).InitPanel('UR_LegendBox');
		LegendBox.AnchorTopRight();
		LegendBox.SetPosition(-330, 130);
		Pres.m_kAvengerHUD.Spawn(class'UIBGBox', LegendBox).InitBG('UR_LegendBG', 0, 0, 310, 70).SetAlpha(80);
		Legend = Pres.m_kAvengerHUD.Spawn(class'UIText', LegendBox).InitText('UR_LegendText');
		Legend.SetPosition(12, 8);
		Legend.SetWidth(290);
	}
	if (!bShow)
	{
		if (LegendBox.bIsVisible)
			LegendBox.Hide();
		return;
	}
	class'UR_Ownership'.static.GetAssignableSlots(Slots);
	for (Idx = 0; Idx < Slots.Length; ++Idx)
		Text $= (Idx == 0 ? "" : "   ") $ class'UR_Players'.static.ColoredSlotLabel(Slots[Idx]);
	Legend = UIText(class'UR_PlayerPlaces'.static.DirectChild(LegendBox, 'UR_LegendText'));
	if (Legend != none)
		Legend.SetHtmlText(class'UIUtilities_Text'.static.GetColoredText(default.m_strLegend, eUIState_Header, 18) $ "<br/>" $ class'UIUtilities_Text'.static.GetSizedText(Text, 22));
	if (!LegendBox.bIsVisible)
		LegendBox.Show();
}

/// (automated test) The CLOSE button of the overlay on top, if shown.
static function UIButton FindDismissButton()
{
	local XComHQPresentationLayer Pres;
	local UIScreen Holder;
	local UIButton Button;

	Pres = `HQPRES;
	if (Pres == none)
		return none;
	Holder = Pres.m_kAvengerHUD;
	if (Pres.StrategyMap2D != none)
		Holder = Pres.StrategyMap2D;
	Button = Holder != none ? UIButton(class'UR_PlayerPlaces'.static.DirectChild(Holder, 'UR_DismissButton')) : none;
	return (Button != none && Button.bIsVisible) ? Button : none;
}

function OnClientAlertClose(UIButton Button)
{
	local UIScreen Top;

	// the overlay on top (UpdateDismissButton), or the alert the button belongs to (ArrangeClientAlert)
	Top = Button.Screen != none ? Button.Screen.Movie.Pres.ScreenStack.GetCurrentScreen() : none;
	if (UIAlert(Button.Screen) != none)
		Button.Screen.CloseScreen();
	else if (Top != none && UIAlert(Top) == none && UIMission(Top) == none && (IsOverlayScreen(Top)
		|| class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ClientAlertScreenNames.Find(string(Top.Name)) != INDEX_NONE))
		Top.CloseScreen();
	UpdateDismissButton(XComHQPresentationLayer(Button.Screen.Movie.Pres));
}

/// Client: the shortcuts at the bottom of the Avenger (C3). Leaving the labs, the game first asks the room whether to
/// interrupt (UIAvengerShortcuts.CheckForInterrupt: it stores its callback in a game state, blocked here: the click did
/// nothing). Here the category goes straight to its room (the interruption is about the host's research).
function TakeShortcutClicks(UIAvengerShortcuts Shortcuts)
{
	local int Idx;

	if (Shortcuts == none || !Shortcuts.bIsInited)
		return;
	for (Idx = 0; Idx < Shortcuts.Categories.Length; ++Idx)
	{
		if (Shortcuts.Categories[Idx].Button != none && Shortcuts.Categories[Idx].Button.OnClickedDelegate != OnShortcutClicked)
			Shortcuts.Categories[Idx].Button.OnClickedDelegate = OnShortcutClicked;
	}
}

function OnShortcutClicked(UIButton Button)
{
	local UIAvengerShortcuts Shortcuts;
	local int Category;

	Shortcuts = `HQPRES.m_kAvengerHUD.Shortcuts;
	Category = int(GetRightMost(Button.MCName));
	if (Shortcuts == none || Category < 0 || Category >= Shortcuts.Categories.Length)
		return;
	if (Shortcuts.Categories[Category].Button.IsDisabled || `HQPRES.ScreenStack.HasInstanceOf(class'UIAlert'))
	{
		Shortcuts.SelectCategory(Category); // as the game: nothing, or the disabled look
		return;
	}
	`HQPRES.SelectAvengerShortcut(Category, Shortcuts.CurrentCategory);
	Shortcuts.RequestedNewCategory = Category;
	Shortcuts.OnReturnFromInterrupt(true);
}

/// Host's squad screen: the slots of the other players do not answer (each player fills its own, UR_UISquadSelect);
/// once the host is ready, its own slots neither (#64: only its READY button takes it back).
static function LockOtherSlots(UISquadSelect Squad, bool bReady)
{
	local UISquadSelect_ListItem Item;
	local int Idx;
	local bool bOurs;

	if (Squad.m_kSlotList == none)
		return;
	for (Idx = 0; Idx < Squad.m_kSlotList.ItemCount; ++Idx)
	{
		Item = UISquadSelect_ListItem(Squad.m_kSlotList.GetItem(Idx));
		if (Item == none)
			continue;
		bOurs = !bReady && class'UR_Ownership'.static.SquadSlotOwner(Item.SlotIndex, Squad.SoldierSlotCount) == class'UR_Ownership'.static.GetLocalOwner();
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

/// The soldier picker: the other players' soldiers greyed (their clicks ignored).
static function LockOthersInPicker(UIPersonnel Picker)
{
	local UIPersonnel_ListItem Item;
	local int Idx;

	if (Picker.m_kList == none)
		return;
	for (Idx = 0; Idx < Picker.m_kList.ItemCount; ++Idx)
	{
		Item = UIPersonnel_ListItem(Picker.m_kList.GetItem(Idx));
		if (Item != none && !Item.IsDisabled && !IsOwnSoldier(Item.UnitRef.ObjectID))
			Item.SetDisabled(true, default.m_strOtherPlayer);
	}
}

/// Soldier detail, every player: an entry "PLAYER: <name>" at the end of its list, after Dismiss (the game knows its
/// entries by their place: one before Dismiss would run the dismissal; playtest: the button at the top was not seen).
/// On our own soldiers a click gives it to the next player (for the next missions); greyed on the others' (each player
/// gives its own: decision of 2026-12-05).
function UpdateGiveButton(UIArmory_MainMenu Screen)
{
	local UIListItemString Entry;
	local string Label;
	local bool bOurs;
	local int Idx;

	if (Screen.List == none || Screen.List.ItemCount == 0)
		return;
	for (Idx = 0; Idx < Screen.List.ItemCount; ++Idx)
	{
		if (Screen.List.GetItem(Idx).Tag == 'UR_GiveEntry')
			Entry = UIListItemString(Screen.List.GetItem(Idx));
	}
	Label = Repl(default.m_strGiveTo, "%PLAYER", class'UR_Players'.static.ColoredSlotLabel(class'UR_Ownership'.static.OwnerSlotOf(Screen.GetUnitRef().ObjectID)));
	bOurs = IsOwnSoldier(Screen.GetUnitRef().ObjectID);
	if (Entry == none)
	{
		Entry = Screen.Spawn(class'UIListItemString', Screen.List.ItemContainer);
		Entry.Tag = 'UR_GiveEntry';
		Entry.InitListItem(Label);
	}
	else if (Entry.Text != Label)
	{
		Entry.SetText(Label);
	}
	if (Entry.bDisabled == bOurs)
		Entry.SetDisabled(!bOurs, default.m_strOtherPlayer);
	// its click (the list's: the game's handler knows its own entries by their place, ours is past them)
	if (bOurs && Screen.List.OnItemClicked != OnArmoryEntryClicked)
		Screen.List.OnItemClicked = OnArmoryEntryClicked;
}

/// The soldier detail's list, our soldier: our entry gives it; the game's entries as the game (UIArmory_MainMenu.OnItemClicked).
function OnArmoryEntryClicked(UIList List, int ItemIndex)
{
	local UIArmory_MainMenu Screen;
	local int UnitID;

	Screen = UIArmory_MainMenu(List.Screen);
	if (Screen == none)
		return;
	if (List.GetItem(ItemIndex) == none || List.GetItem(ItemIndex).Tag != 'UR_GiveEntry')
	{
		Screen.OnItemClicked(List, ItemIndex);
		return;
	}
	UnitID = Screen.GetUnitRef().ObjectID;
	if (!IsOwnSoldier(UnitID))
		return;
	OpenGiveSoldier(Screen, UnitID);
}

/// To whom: UR_UIGiveSoldier (a button per other player, and Cancel).
static function UR_UIGiveSoldier OpenGiveSoldier(UIScreen Screen, int UnitID)
{
	local UR_UIGiveSoldier Give;

	Give = Screen.Movie.Pres.Spawn(class'UR_UIGiveSoldier', Screen.Movie.Pres);
	Give.UnitID = UnitID;
	Screen.Movie.Pres.ScreenStack.Push(Give, Screen.Movie.Pres.Get2DMovie());
	return Give;
}

/// The soldier detail's "player" entry (UpdateGiveButton), none if not there.
static function UIListItemString GiveEntry(UIArmory_MainMenu Screen)
{
	local int Idx;

	for (Idx = 0; Screen.List != none && Idx < Screen.List.ItemCount; ++Idx)
	{
		if (Screen.List.GetItem(Idx).Tag == 'UR_GiveEntry')
			return UIListItemString(Screen.List.GetItem(Idx));
	}
	return none;
}

/// Our own panels on the game's screens (the line, the geoscape line, READY, CLOSE): left as they are.
static function bool IsOurPanel(UIPanel Panel)
{
	return Panel.MCName == 'UR_ReadOnlyLine' || Panel.MCName == 'UR_JoinGeoscape' || Panel.MCName == 'UR_ReadyButton'
		|| Panel.MCName == 'UR_ReadyLine' || Panel.MCName == 'UR_ReadyBG' || Panel.MCName == 'UR_DismissButton';
}

function OnHostReadyClicked(UIButton Button)
{
	class'UR_SquadReady'.static.ToggleHostReady();
}

function OnClientReadyClicked(UIButton Button)
{
	class'UR_SquadReady'.static.ToggleClientReady();
}

/// The soldier is ours (level 3, step 3: our player id stored on it).
static function bool IsOwnSoldier(int UnitID)
{
	local XComGameState_Unit Unit;

	Unit = UnitID > 0 ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID)) : none;
	if (Unit == none)
		return false;
	if (!class'UR_HQGame'.static.IsStrategyClient()) // the host: the soldiers of no other player of the session
		return class'UR_Ownership'.static.OwnerSlotOf(UnitID) == class'UR_Players'.const.HOST_SLOT;
	return class'UR_Ownership'.static.GetStoredPlayerId(Unit) == class'UR_Settings'.static.GetPlayerId();
}

/// The armory screen shows another soldier than at the previous check (recorded, by screen).
function bool ArmorySoldierChanged(UIScreen Screen)
{
	local string Key;
	local int Idx, UnitID;

	Key = string(Screen.Name);
	UnitID = UIArmory(Screen).GetUnitRef().ObjectID;
	Idx = ArmoryScreenNames.Find(Key);
	if (Idx == INDEX_NONE)
	{
		if (ArmoryScreenNames.Length > 20) // screens come and go: keep the list short
		{
			ArmoryScreenNames.Remove(0, 1);
			ArmoryUnitIDs.Remove(0, 1);
		}
		ArmoryScreenNames.AddItem(Key);
		ArmoryUnitIDs.AddItem(UnitID);
		return false;
	}
	if (ArmoryUnitIDs[Idx] == UnitID)
		return false;
	ArmoryUnitIDs[Idx] = UnitID;
	return true;
}

/// What DisableControls did, undone (buttons, list entries, mouse and fading).
function EnableControls(UIPanel Panel, int Depth)
{
	local UIPanel Child;

	if (Depth > MAX_DEPTH)
		return;
	foreach Panel.ChildPanels(Child)
	{
		if (Child == none || Child.ParentPanel != Panel || !Child.bIsInited || IsOurPanel(Child))
			continue;
		if (UIButton(Child) != none && UIButton(Child).IsDisabled)
			UIButton(Child).SetDisabled(false);
		else if (UIMechaListItem(Child) != none && UIMechaListItem(Child).bDisabled)
			UIMechaListItem(Child).SetDisabled(false);
		else if (UIListItemString(Child) != none && UIListItemString(Child).bDisabled)
			UIListItemString(Child).SetDisabled(false);
		else if (UIArmory_LoadoutItem(Child) != none || UIArmory_PromotionItem(Child) != none)
		{
			Child.EnableMouseHit();
			Child.SetAlpha(100);
		}
		EnableControls(Child, Depth + 1);
	}
}

/// The armory screen rebuilt by the game (its own greyed entries come back).
static function RefreshArmoryScreen(UIScreen Screen)
{
	if (UIArmory_Loadout(Screen) != none)
		UIArmory_Loadout(Screen).UpdateData(true);
	else if (UIArmory_MainMenu(Screen) != none)
		UIArmory_MainMenu(Screen).PopulateData();
	else if (UIArmory_Promotion(Screen) != none)
		UIArmory_Promotion(Screen).PopulateData();
}

/// Geoscape: its places (map items) do not answer the mouse (measured: a click selected a place, the camera flew there,
/// the client stayed stuck: the travel is the host's). Its scan buttons stay to show the scan's progress (their meter:
/// the scan's end, from the host's history, against the host's clock, UR_PostMission.ClientTimeTick) but no longer
/// answer the mouse either (they fly the Avenger, scan; were hidden before). One walk for both (#85).
function DisableMapItems(UIPanel Panel, int Depth)
{
	local UIPanel Child;

	if (Depth > MAX_DEPTH)
		return;
	foreach Panel.ChildPanels(Child)
	{
		if (Child == none || Child.ParentPanel != Panel)
			continue;
		// #14: the black market's button, the Avenger landed at the open market: opens its screen.
		if (UIScanButton(Child) != none && UIStrategyMapItem_BlackMarket(Panel) != none && IsMarketOpenHere(UIStrategyMapItem_BlackMarket(Panel)))
		{
			UIScanButton(Child).onClickDefaultDelegate = OnMarketClicked; // (never the scan: time is the host's)
			UIScanButton(Child).onClickFactionDelegate = OnMarketClicked;
			if (Child.bIsInited && Child.bHitTestDisabled)
				Child.EnableMouseHit();
			continue;
		}
		if (UIScanButton(Child) != none)
		{
			if (Child.bIsInited && !Child.bHitTestDisabled)
				Child.DisableMouseHit();
			continue;
		}
		// the places, and the mission icons of the geoscape's bar (playtest 4: a click on one started a flight here,
		// blocked, the map stayed in flight mode)
		if (UIStrategyMapItem(Child) != none || UIStrategyMap_MissionIcon(Child) != none)
		{
			if (!Child.bHitTestDisabled)
				Child.DisableMouseHit();
			// its 3D model on the globe (faction HQs, havens...) hands its clicks to the item itself (playtest 6: the
			// Skirmishers' base could be clicked here)
			if (UIStrategyMapItem(Child) != none && UIStrategyMapItem(Child).MapItem3D != none && UIStrategyMapItem(Child).MapItem3D.MapItem != none)
				UIStrategyMapItem(Child).MapItem3D.MapItem = none;
			if (UIStrategyMap_MissionIcon(Child) != none && UIStrategyMap_MissionIcon(Child).OnClickedDelegate != none)
				UIStrategyMap_MissionIcon(Child).OnClickedDelegate = none;
			if (!Child.bIsInited)
				continue; // (a place's scan button: under it)
		}
		DisableMapItems(Child, Depth + 1);
	}
}

/// Client, a partial history of the host arrived: the armory screens show the soldier again (our change came back).
static function RefreshArmoryScreens()
{
	local XComPlayerController PC;
	local UIScreen Screen;
	local int Idx;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none || PC.Pres == none || !IsStrategyClient())
		return;
	for (Idx = 0; Idx < PC.Pres.ScreenStack.Screens.Length; ++Idx)
	{
		Screen = PC.Pres.ScreenStack.Screens[Idx];
		if (UR_UISquadSelect(Screen) != none && Screen.bIsInited && Screen.bIsVisible)
		{
			UR_UISquadSelect(Screen).UpdateData(false); // the host's squad (step 5)
			continue;
		}
	}
	RefreshOpenScreens();
}

/// Reactivity (playtest of 2026-12-04): the other side changed the campaign (client: a partial history of the host;
/// host: a change of a client applied), the open screens of the strategy show it now, without leaving and coming back.
/// Each screen rebuilt by its own function of the game, from the latest states (its copy of the Avenger HQ read again),
/// its list keeping its selection. A hidden screen is only marked, refreshed as it gets the focus back (#75). Not
/// refreshed: the squad screens (done apart). Customization: see RefreshCustomization.
static function RefreshOpenScreens()
{
	local XComHQPresentationLayer Pres;
	local UR_NetSpike Spike;
	local UIScreen Screen;
	local int Idx, NumRefreshed;

	Pres = XComHQPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres);
	if (Pres == none)
		return;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (RefreshCustomization(Pres))
		++NumRefreshed;
	NumRefreshed += RefreshArmoryPawns(Pres);
	// (the marks of screens closed while hidden dropped)
	for (Idx = Spike != none ? Spike.StaleScreens.Length - 1 : -1; Idx >= 0; --Idx)
	{
		if (!IsInStack(Pres, Spike.StaleScreens[Idx]))
			Spike.StaleScreens.Remove(Idx, 1);
	}
	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		Screen = Pres.ScreenStack.Screens[Idx];
		if (Screen == none || !Screen.bIsInited)
			continue;
		// A hidden screen: marked, refreshed when it gets the focus back (OnReceiveFocus, #75). (Its name: no reference
		// to the map's actors in UR_NetSpike.)
		if (!Screen.bIsVisible && Screen != Pres.ScreenStack.GetCurrentScreen() && Spike != none && IsRefreshable(Screen))
		{
			if (Spike.StaleScreens.Find(Screen.Name) == INDEX_NONE)
				Spike.StaleScreens.AddItem(Screen.Name);
			continue;
		}
		if (RefreshScreen(Screen))
			++NumRefreshed;
	}
	if (Pres.m_kAvengerHUD != none && Pres.m_kAvengerHUD.bIsInited)
	{
		Pres.m_kAvengerHUD.UpdateResources();
		// the shortcuts at the bottom (research in progress, its orange alert...: playtest C4), as the game does
		if (Pres.m_kAvengerHUD.Shortcuts != none && Pres.m_kAvengerHUD.Shortcuts.bIsInited)
			Pres.m_kAvengerHUD.Shortcuts.UpdateCategories();
	}
	if (NumRefreshed > 0 && Spike != none)
		++Spike.NumScreenRefreshes;
	if (NumRefreshed > 0)
		class'UR_Log'.static.Add("Reactivity: " $ NumRefreshed $ " open screen(s) refreshed");
}

/// A screen of that name in the stack.
static function bool IsInStack(XComHQPresentationLayer Pres, name ScreenName)
{
	local int Idx;

	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		if (Pres.ScreenStack.Screens[Idx] != none && Pres.ScreenStack.Screens[Idx].Name == ScreenName)
			return true;
	}
	return false;
}

/// A screen RefreshScreen redraws.
static function bool IsRefreshable(UIScreen Screen)
{
	return UIArmory(Screen) != none || UIAfterAction(Screen) != none || UIRecruitSoldiers(Screen) != none || UIPersonnel(Screen) != none
		|| UIBlackMarket_Sell(Screen) != none
		|| UIFacilityGrid(Screen) != none || UIFacility(Screen) != none || UIRoom(Screen) != none
		|| (UIInventory(Screen) != none && (UISimpleCommodityScreen(Screen) != none || UIInventory_BuildItems(Screen) != none
			|| UIInventory_Storage(Screen) != none));
}

/// One open screen redrawn from the latest history (the other side's change); false if it is not one we redraw.
static function bool RefreshScreen(UIScreen Screen)
{
	local UIList List;
	local int Selected;

	if (UIArmory(Screen) != none)
	{
		RefreshArmoryScreen(Screen);
	}
	else if (UIAfterAction(Screen) != none)
	{
		// promotions made by the other side (B2); its pawns are kept (made only once)
		UIAfterAction(Screen).XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		UIAfterAction(Screen).UpdateData();
	}
	else if (UIInventory(Screen) != none && (UISimpleCommodityScreen(Screen) != none || UIInventory_BuildItems(Screen) != none
		|| UIInventory_Storage(Screen) != none))
	{
		// research, proving ground, engineering, storage
		List = UIInventory(Screen).List;
		Selected = List != none ? List.SelectedIndex : -1;
		UIInventory(Screen).XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ(true);
		if (UISimpleCommodityScreen(Screen) != none)
			UISimpleCommodityScreen(Screen).GetItems();
		UIInventory(Screen).PopulateData();
	}
	else if (UIBlackMarket_Sell(Screen) != none)
	{
		UIBlackMarket_Sell(Screen).XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ(true);
		UIBlackMarket_Sell(Screen).SaleAmount = 0;
		UIBlackMarket_Sell(Screen).PopulateData(); // what is left to sell
		UIBlackMarket_Sell(Screen).UpdateTotalValue();
	}
	else if (UIRecruitSoldiers(Screen) != none)
	{
		List = UIRecruitSoldiers(Screen).List;
		Selected = List != none ? List.SelectedIndex : -1;
		UIRecruitSoldiers(Screen).UpdateData();
	}
	else if (UIPersonnel(Screen) != none)
	{
		List = UIPersonnel(Screen).m_kList;
		Selected = List != none ? List.SelectedIndex : -1;
		UIPersonnel(Screen).RefreshData();
	}
	else if (UIFacilityGrid(Screen) != none)
	{
		UIFacilityGrid(Screen).UpdateData(); // the rooms (a facility built by the other side: playtest 3)
	}
	else if (UIFacility_ProvingGround(Screen) != none)
	{
		UIFacility_ProvingGround(Screen).UpdateBuildQueue(); // its queue (a project started, moved, cancelled by another player)
		UIFacility_ProvingGround(Screen).UpdateBuildProgress();
		UIFacility(Screen).RealizeStaffSlots();
	}
	else if (UIFacility_Powercore(Screen) != none)
	{
		UIFacility_Powercore(Screen).UpdateData(); // the labs: the research in progress (C4)
		UIFacility(Screen).RealizeStaffSlots();
	}
	else if (UIFacility(Screen) != none)
	{
		UIFacility(Screen).RealizeStaffSlots();
		RefreshStaffList(UIFacility(Screen).m_kStaffSlotContainer);
	}
	else if (UIRoom(Screen) != none)
	{
		UIRoom(Screen).RealizeStaffSlots(); // its engineers (#16)
		RefreshStaffList(UIRoom(Screen).m_kStaffSlotContainer);
	}
	else
	{
		return false;
	}
	if (List != none && Selected >= 0 && Selected < List.ItemCount)
		List.SetSelectedIndex(Selected);
	return true;
}

/// #16: the slots' list, open, redrawn (another player's staffing changed who is free).
static function RefreshStaffList(UIStaffContainer Container)
{
	if (Container != none && Container.m_kPersonnelDropDown != none && Container.m_kPersonnelDropDown.bIsVisible)
		Container.m_kPersonnelDropDown.UpdateData();
}

/// A screen marked stale while hidden (RefreshOpenScreens) redrawn as it gets the focus back.
static function RefreshIfStale(UIScreen Screen)
{
	local UR_NetSpike Spike;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Idx = Spike != none ? Spike.StaleScreens.Find(Screen.Name) : INDEX_NONE;
	if (Idx == INDEX_NONE)
		return;
	Spike.StaleScreens.Remove(Idx, 1);
	if (Screen.bIsInited && RefreshScreen(Screen))
		class'UR_Log'.static.Add("Reactivity: " $ Screen.Class.Name $ " refreshed as it came back (changed while hidden)");
}

/// Reactivity (2.0 #10): a soldier of another player whose look that player changed. The armory screens showing it make
/// its pawn again from the latest state (as UIArmory.CycleToSoldier, for the same soldier). Not under an open customization:
/// its manager holds the pawn then (RefreshCustomization). Returns the screens refreshed.
static function int RefreshArmoryPawns(XComHQPresentationLayer Pres)
{
	local array<UIArmory> Stale;
	local UIArmory Armory;
	local XComGameState_Unit Unit;
	local Rotator Rotation;
	local int Idx;

	if (Pres.ScreenStack.GetFirstInstanceOf(class'UICustomize') != none)
		return 0;
	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		Armory = UIArmory(Pres.ScreenStack.Screens[Idx]);
		if (Armory == none || !Armory.bIsInited || XComHumanPawn(Armory.ActorPawn) == none)
			continue;
		Unit = Armory.GetUnit();
		if (Unit == none || IsOwnSoldier(Unit.ObjectID) || XComHumanPawn(Armory.ActorPawn).m_kAppearance == Unit.kAppearance)
			continue;
		Stale.AddItem(Armory);
	}
	foreach Stale(Armory)
	{
		Rotation = Armory.ActorPawn != none ? Armory.ActorPawn.Rotation : Rotation;
		Armory.ReleasePawn(true);
		Armory.CreateSoldierPawn(Rotation);
	}
	if (Stale.Length > 0)
		class'UR_Log'.static.Add("Reactivity: the look of " $ Stale[0].GetUnit().GetFullName() $ " shown again on " $ Stale.Length $ " armory screen(s) (changed by its player)");
	return Stale.Length;
}

/// Reactivity, customization screens (UICustomize and its menus): they show the soldier of the customization manager
/// (XComCharacterCustomization: its own copy, Unit / UpdatedUnitState, and its pawn). A soldier of another player (read
/// only here) changed by that player: the manager takes the latest state and makes the pawn again (XComCharacterCustomization.Refresh,
/// as when the soldier shown changes, without its CommitChanges), the screens show it.
/// Not for our own soldier: its edit in progress is kept (our change comes back from the other side anyway).
static function bool RefreshCustomization(XComHQPresentationLayer Pres)
{
	local XComCharacterCustomization Manager;
	local XComGameState_Unit Latest;
	local UICustomize Customize;
	local int Idx;

	Manager = Pres.m_kCustomizeManager;
	if (Manager == none || Manager.Unit == none || Pres.ScreenStack.GetFirstInstanceOf(class'UICustomize') == none)
		return false;
	Latest = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Manager.Unit.ObjectID));
	if (Latest == none || Latest == Manager.Unit || IsOwnSoldier(Latest.ObjectID))
		return false;
	// (its Unit can only be set by itself: Refresh, given as "previous" the new state, which is not its Unit: no commit;
	// the pawn of this soldier released and made again)
	Manager.Refresh(Latest, Latest);
	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		Customize = UICustomize(Pres.ScreenStack.Screens[Idx]);
		if (Customize == none || !Customize.bIsInited)
			continue;
		Customize.Unit = Latest;
		Customize.UpdateData();
	}
	class'UR_Log'.static.Add("Reactivity: customization of " $ Latest.GetFullName() $ " shown again (changed by its player)");
	return true;
}

/// Every control of the panel's tree (except the navigation) greyed, or mouse off and faded.
function DisableControls(UIPanel Panel, int Depth)
{
	local UIPanel Child;
	local UIListItemString Entry;

	if (Depth > MAX_DEPTH)
		return;
	foreach Panel.ChildPanels(Child)
	{
		// The after-action line-up: our own soldiers' entries (promote) stay active, see UR_PostMission.
		if (UIAfterAction_ListItem(Child) != none && IsOwnSoldier(UIAfterAction_ListItem(Child).UnitReference.ObjectID))
			continue;
		// The squad screen: our own soldiers' entries (loadout, utility items) too (UR_UISquadSelect locks the rest).
		if (UISquadSelect_ListItem(Child) != none && UR_UISquadSelect(Child.Screen) != none && UR_UISquadSelect(Child.Screen).IsOurSlot(UISquadSelect_ListItem(Child).SlotIndex))
			continue;
		if (Child == none || Child.ParentPanel != Panel || !Child.bIsInited || UINavigationHelp(Child) != none || UIAvengerShortcuts(Child) != none
			|| IsOurPanel(Child) || UIScrollbar(Child) != none)
			continue;
		// #15: a room's EXCAVATE (OnExcavateClicked)
		if (UIRoom(Child.Screen) != none && Child == UIRoom(Child.Screen).ExcavateButton && class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_BUILD))
			continue;
		// 3.0 (#13): the proving ground's "start a project" button opens its project screen (an intent screen).
		if (UIRoomContainer(Child) != none && UIFacility_ProvingGround(Child.Screen) != none && class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_PROVING))
			continue;
		if (UIButton(Child) != none)
		{
			if (IsCloseButton(UIButton(Child)))
				continue; // closing a window (cancel, back, ignore) stays possible
			UIButton(Child).OnDisabledClickedDelegate = OnDisabledButtonClick;
			if (!UIButton(Child).IsDisabled)
				UIButton(Child).SetDisabled(true, m_strHostOnly);
			continue;
		}
		if (UIMechaListItem(Child) != none)
		{
			if (!UIMechaListItem(Child).bDisabled)
				UIMechaListItem(Child).SetDisabled(true, m_strHostOnly);
			continue;
		}
		Entry = UIListItemString(Child);
		if (Entry != none)
		{
			if (!Entry.bDisabled)
				Entry.SetDisabled(true, m_strHostOnly);
			if (Entry.List != none)
			{
				Entry.List.OnItemClicked = OnBlockedClick;
				Entry.List.OnItemDoubleClicked = OnBlockedClick;
			}
			continue;
		}
		// #16: the engineers' and scientists' slots and their list (HookStaffLists)
		if ((UIStaffSlot(Child) != none && IsStaffableSlot(UIStaffSlot(Child).StaffSlotRef.ObjectID)) || (UIPersonnel_DropDown(Child) != none && IsStaffingAllowed()))
			continue;
		if (UIStaffSlot(Child) != none || UIStrategyPolicy_Card(Child) != none || UIArmory_LoadoutItem(Child) != none
			|| UIArmory_PromotionItem(Child) != none)
		{
			if (!Child.bHitTestDisabled)
			{
				Child.DisableMouseHit();
				Child.SetAlpha(50);
			}
			continue;
		}
		if (UIScanButton(Child) != none)
		{
			if (!Child.bHitTestDisabled)
				Child.DisableMouseHit(); // its meter stays (the scan's progress, from the host's clock)
			continue;
		}
		if (UICovertActionSlotContainer(Child) != none)
			UICovertActionSlotContainer(Child).DisableAllSlots(); // its slots ("+ add soldier") are drawn by the movie
		DisableControls(Child, Depth + 1);
	}
}

/// #14: the black market open, the host's Avenger landed there, and the players allowed to buy or sell.
static function bool IsMarketOpenHere(UIStrategyMapItem_BlackMarket Item)
{
	local XComGameState_BlackMarket Market;

	Market = class'UIUtilities_Strategy'.static.GetBlackMarket();
	return Market != none && Market.bIsOpen && Item.IsAvengerLandedHere()
		&& (class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_MARKET_BUY) || class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_MARKET_SELL));
}

/// (automated test) Controls of the panel's tree still active (what DisableControls handles, not done), with their
/// classes in Found.
static function int CountActiveControls(UIPanel Panel, out string Found, optional int Depth, optional bool bScanButtonsOnly)
{
	local UIPanel Child;
	local int Count;
	local bool bActive;

	if (Depth > MAX_DEPTH)
		return 0;
	foreach Panel.ChildPanels(Child)
	{
		if (Child == none || Child.ParentPanel != Panel || !Child.bIsInited || UINavigationHelp(Child) != none || UIAvengerShortcuts(Child) != none || IsOurPanel(Child)
			|| UIScrollbar(Child) != none || !Child.bIsVisible)
			continue;
		bActive = false;
		if (bScanButtonsOnly && UIScanButton(Child) == none)
			bActive = false;
		else if (UIButton(Child) != none)
			bActive = !UIButton(Child).IsDisabled && !IsCloseButton(UIButton(Child));
		else if (UIMechaListItem(Child) != none)
			bActive = !UIMechaListItem(Child).bDisabled;
		else if (UIListItemString(Child) != none)
			bActive = !UIListItemString(Child).bDisabled;
		else if (UIStaffSlot(Child) != none || UIStrategyPolicy_Card(Child) != none || UIArmory_LoadoutItem(Child) != none || UIArmory_PromotionItem(Child) != none)
			bActive = !Child.bHitTestDisabled;
		else if (UIScanButton(Child) != none)
			bActive = !Child.bHitTestDisabled; // visible: its meter, but deaf
		if (bActive == false && UIButton(Child) == none && UIMechaListItem(Child) == none && UIListItemString(Child) == none
			&& UIStaffSlot(Child) == none && UIStrategyPolicy_Card(Child) == none && UIArmory_LoadoutItem(Child) == none
			&& UIArmory_PromotionItem(Child) == none && UIScanButton(Child) == none)
		{
			Count += CountActiveControls(Child, Found, Depth + 1, bScanButtonsOnly);
			continue;
		}
		if (bActive)
		{
			++Count;
			if (InStr(Found, string(Child.Class.Name)) == INDEX_NONE)
				Found $= (Found == "" ? "" : ", ") $ Child.Class.Name;
		}
	}
	return Count;
}

/// A button that only closes its window: a mission window's cancel button (UIMission: Button2, LockedButton, or the
/// "IgnoreButton"; not Button2 in the guerrilla ops window, where it picks a mission), or "Cancel", "Back", "Ignore"
/// in its text (which may hold an icon; often empty: set by the Flash movie).
static function bool IsCloseButton(UIButton Button)
{
	local UIMission Mission;
	local string Text;

	if (Button.MCName == 'IgnoreButton')
		return true;
	Mission = UIMission(Button.Screen);
	if (Mission != none && (Button == Mission.LockedButton || (Button == Mission.Button2 && UIMission_GOps(Mission) == none)))
		return true;
	Text = Caps(Button.Text);
	return (class'UIUtilities_Text'.default.m_strGenericCancel != "" && InStr(Text, Caps(class'UIUtilities_Text'.default.m_strGenericCancel)) != INDEX_NONE)
		|| (class'UIUtilities_Text'.default.m_strGenericBack != "" && InStr(Text, Caps(class'UIUtilities_Text'.default.m_strGenericBack)) != INDEX_NONE)
		|| (class'UIMission'.default.m_strIgnore != "" && InStr(Text, Caps(class'UIMission'.default.m_strIgnore)) != INDEX_NONE);
}

function OnDisabledButtonClick(UIButton Button)
{
	ShowHostOnlyWarning();
}

function OnBlockedClick(UIList ContainerList, int ItemIndex)
{
	ShowHostOnlyWarning();
}

/// 3.0: a screen whose confirmation goes to the host as an intent, if the host allows its category: research and the
/// Shadow Chamber (UIChooseResearch), the proving ground (UIChooseProject). Not the archives (subclasses, to look only).
static function bool IsIntentScreen(UIScreen Screen)
{
	if (UIChooseResearch(Screen) != none && UIResearchArchives(Screen) == none && UISchematicArchives(Screen) == none
		&& UIShadowChamberArchives(Screen) == none)
		return class'UR_Intents'.static.IsAllowed(UIChooseResearch(Screen).bShadowChamber ? class'UR_Intents'.const.CAT_SHADOW : class'UR_Intents'.const.CAT_RESEARCH);
	if (UIChooseProject(Screen) != none)
		return class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_PROVING);
	if (UIInventory_BuildItems(Screen) != none)
		return class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_BUILD);
	if (UIBlackMarket_Buy(Screen) != none)
		return class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_MARKET_BUY);
	if (UIBlackMarket_Sell(Screen) != none)
		return class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_MARKET_SELL);
	if (UIChooseFacility(Screen) != none)
		return class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_BUILD);
	if (UIChooseUpgrade(Screen) != none)
		return class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_UPGRADE);
	if (UIRecruitSoldiers(Screen) != none) // its confirmation: UR_UIRecruitSoldiers
		return class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_RECRUIT);
	if (UIBlackMarket(Screen) != none) // its two buttons: buy, sell (HookIntentScreen)
		return class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_MARKET_BUY) || class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_MARKET_SELL);
	return false;
}

/// An intent screen's confirmation taken (OnIntentConfirm, OnSellConfirm); the black market's denied button greyed.
function HookIntentScreen(UIScreen Screen)
{
	local UIList List;
	local UIBlackMarket Market;

	if (UIBlackMarket_Sell(Screen) != none)
	{
		if (UIBlackMarket_Sell(Screen).ConfirmButton != none && UIBlackMarket_Sell(Screen).ConfirmButton.OnClickedDelegate != OnSellConfirm)
			UIBlackMarket_Sell(Screen).ConfirmButton.OnClickedDelegate = OnSellConfirm;
		return;
	}
	Market = UIBlackMarket(Screen);
	if (Market != none)
	{
		if (Market.Button1 != none && !Market.Button1.IsDisabled && !class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_MARKET_BUY))
			Market.Button1.SetDisabled(true, m_strHostOnly);
		if (Market.Button2 != none && !Market.Button2.IsDisabled && !class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_MARKET_SELL))
			Market.Button2.SetDisabled(true, m_strHostOnly);
		return;
	}
	List = UIInventory(Screen) != none ? UIInventory(Screen).List : none;
	if (UIChooseFacility(Screen) != none)
		List = UIChooseFacility(Screen).m_List;
	if (UIChooseUpgrade(Screen) != none)
		List = UIChooseUpgrade(Screen).m_List;
	if (List != none && List.OnItemDoubleClicked != OnIntentConfirm)
		List.OnItemDoubleClicked = OnIntentConfirm; // its entries' button and the keyboard use it
}

/// 3.0 (#13): a project confirmed on an intent screen (in place of the screen's OnPurchaseClicked). The game's code does
/// not run here: the host runs it (UR_Intents). Switching the current research first asks, with the game's own window
/// (its progress paused, an inspiration or a breakthrough lost).
function OnIntentConfirm(UIList ContainerList, int ItemIndex)
{
	local UISimpleCommodityScreen Screen;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Tech CurrentTech;
	local TDialogueBoxData DialogData;
	local XGParamTag LocTag;
	local bool bShadow;

	// #14: engineering, the black market
	if (UIInventory_BuildItems(ContainerList.Screen) != none)
	{
		ConfirmBuild(UIInventory_BuildItems(ContainerList.Screen), ItemIndex);
		return;
	}
	if (UIBlackMarket_Buy(ContainerList.Screen) != none)
	{
		ConfirmBuy(UIBlackMarket_Buy(ContainerList.Screen), ItemIndex);
		return;
	}
	// #15: a facility, an upgrade (the game's screen closes, as its own OnAccept does)
	if (UIChooseFacility(ContainerList.Screen) != none || UIChooseUpgrade(ContainerList.Screen) != none)
	{
		ConfirmFacility(ContainerList.Screen, ItemIndex);
		return;
	}
	Screen = UISimpleCommodityScreen(ContainerList.Screen);
	if (Screen == none || ItemIndex < 0 || ItemIndex >= Screen.m_arrRefs.Length || !Screen.CanAffordItem(ItemIndex))
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		return;
	}
	PendingIntentID = Screen.m_arrRefs[ItemIndex].ObjectID;
	if (UIChooseProject(Screen) != none)
	{
		// (the game's screen stays open: more projects may be queued)
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("BuildItem");
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_PROVING, class'UR_Intents'.const.VERB_START, PendingIntentID);
		return;
	}
	bShadow = UIChooseResearch(Screen).bShadowChamber;
	PendingIntentCategory = bShadow ? class'UR_Intents'.const.CAT_SHADOW : class'UR_Intents'.const.CAT_RESEARCH;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	CurrentTech = bShadow ? XComHQ.GetCurrentShadowTech() : XComHQ.GetCurrentResearchTech();
	if (CurrentTech == none || CurrentTech.ObjectID == PendingIntentID || (bShadow ? !XComHQ.HasActiveShadowProject() : !XComHQ.HasResearchProject()))
	{
		SendPendingIntent();
		return;
	}
	// The host lets the players start a project, not replace the one in progress (UR_Intents.RIGHT_START): said here.
	if (class'UR_Intents'.static.RightOf(PendingIntentCategory) < class'UR_Intents'.const.RIGHT_FULL)
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		class'UR_Intents'.static.Banner(class'UR_Intents'.default.m_strRefused,
			class'UR_Intents'.static.ReasonText(class'UR_Intents'.const.REASON_NO_REPLACE, CurrentTech.GetDisplayName()), eUIState_Bad);
		return;
	}
	// UIChooseResearch.ConfirmSwitchResearchPopup / ConfirmSwitchShadowProjectPopup
	LocTag = XGParamTag(`XEXPANDCONTEXT.FindTag("XGParam"));
	LocTag.StrValue0 = CurrentTech.GetDisplayName();
	DialogData.eType = (!bShadow && CurrentTech.bBreakthrough) ? eDialog_Alert : eDialog_Normal;
	DialogData.strTitle = bShadow ? class'UIChooseResearch'.default.m_strSwitchShadowProjectTitle : class'UIChooseResearch'.default.m_strSwitchResearchTitle;
	if (bShadow)
		DialogData.strText = `XEXPAND.ExpandString(class'UIChooseResearch'.default.m_strSwitchShadowProjectText);
	else if (CurrentTech.bBreakthrough)
		DialogData.strText = `XEXPAND.ExpandString(class'UIChooseResearch'.default.m_strSwitchBreakthroughText);
	else if (CurrentTech.bInspired)
		DialogData.strText = `XEXPAND.ExpandString(class'UIChooseResearch'.default.m_strSwitchInspiredText);
	else
		DialogData.strText = `XEXPAND.ExpandString(class'UIChooseResearch'.default.m_strSwitchResearchText);
	DialogData.strAccept = class'UIDialogueBox'.default.m_strDefaultAcceptLabel;
	DialogData.strCancel = class'UIDialogueBox'.default.m_strDefaultCancelLabel;
	DialogData.fnCallback = OnSwitchConfirmed;
	`HQPRES.UIRaiseDialog(DialogData);
}

/// #14: an item to build, its template's name to the host (the game's screen stays open: more may be built).
function ConfirmBuild(UIInventory_BuildItems Screen, int ItemIndex)
{
	local UIInventory_ListItem Entry;

	Entry = UIInventory_ListItem(Screen.List.GetItem(ItemIndex));
	if (Entry == none || Entry.ItemTemplate == none || !Screen.CanBuildItem(Entry.ItemTemplate))
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		return;
	}
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("BuildItem");
	class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_BUILD, class'UR_Intents'.const.VERB_START, 0, string(Entry.ItemTemplate.DataName));
}

/// #15: a facility for the room (UIChooseFacility) or an upgrade of the facility (UIChooseUpgrade), if the screen
/// allows it (its own checks: the entry greyed otherwise).
function ConfirmFacility(UIScreen Screen, int ItemIndex)
{
	local UIChooseFacility Facility;
	local UIChooseUpgrade Upgrade;
	local UIListItemString Entry;

	Facility = UIChooseFacility(Screen);
	Upgrade = UIChooseUpgrade(Screen);
	Entry = UIListItemString(Facility != none ? Facility.m_List.GetItem(ItemIndex) : Upgrade.m_List.GetItem(ItemIndex));
	if (Entry == none || Entry.bDisabled || (Facility != none && (ItemIndex >= Facility.m_arrFacilities.Length || !Facility.CanBuildInRoom(Facility.m_RoomRef)))
		|| (Upgrade != none && ItemIndex >= Upgrade.m_arrUpgrades.Length))
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		return;
	}
	if (Facility != none)
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_FACILITY_BUILD, class'UR_Intents'.const.VERB_START, Facility.m_RoomRef.ObjectID,
			string(Facility.m_arrFacilities[ItemIndex].DataName));
	else
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_FACILITY_UPGRADE, class'UR_Intents'.const.VERB_START, Upgrade.m_FacilityRef.ObjectID,
			string(Upgrade.m_arrUpgrades[ItemIndex].DataName));
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("StrategyUI_Facility_Upgrade");
	Screen.CloseScreen();
}

/// #15: the Avenger's grid on a client: a room's CANCEL (its construction or clearing) and a facility's REMOVE as
/// intents if allowed, greyed otherwise. The rest of the grid is the game's (look, enter).
function HookFacilityOverlays(UIFacilityGrid Grid)
{
	local UIFacilityGrid_FacilityOverlay Overlay;
	local XComGameState_HeadquartersRoom Room;
	local bool bCancel, bRemove;

	bCancel = class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_CANCEL);
	bRemove = class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_REMOVE);
	foreach Grid.FacilityOverlays(Overlay)
	{
		if (Overlay == none || !Overlay.bIsInited)
			continue;
		if (Overlay.RemoveButton != none && bRemove)
		{
			if (Overlay.RemoveButton.IsDisabled)
				Overlay.RemoveButton.SetDisabled(false);
			if (Overlay.RemoveButton.OnClickedDelegate != OnRemoveFacility)
				Overlay.RemoveButton.OnClickedDelegate = OnRemoveFacility;
		}
		else if (Overlay.RemoveButton != none && !Overlay.RemoveButton.IsDisabled)
		{
			Overlay.RemoveButton.SetDisabled(true, m_strHostOnly);
			Overlay.RemoveButton.OnDisabledClickedDelegate = OnDisabledButtonClick;
		}
		if (Overlay.CancelConstructionButton == none)
			continue;
		Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Overlay.RoomRef.ObjectID));
		if (bCancel && Room != none)
		{
			if (Overlay.CancelConstructionButton.IsDisabled)
				Overlay.CancelConstructionButton.SetDisabled(false);
			if (Overlay.CancelConstructionButton.OnClickedDelegate != OnCancelConstruction)
				Overlay.CancelConstructionButton.OnClickedDelegate = OnCancelConstruction;
		}
		else if (!Overlay.CancelConstructionButton.IsDisabled)
		{
			Overlay.CancelConstructionButton.SetDisabled(true, m_strHostOnly);
			Overlay.CancelConstructionButton.OnDisabledClickedDelegate = OnDisabledButtonClick;
		}
	}
}

/// #15: a room's construction cancelled: the game's window first (UIFacilityGrid_FacilityOverlay.OnCancelConstruction).
function OnCancelConstruction(UIButton Button)
{
	local UIFacilityGrid_FacilityOverlay Overlay;
	local XComGameState_HeadquartersRoom Room;
	local XComGameState_FacilityXCom Facility;
	local XComGameState_HeadquartersProjectBuildFacility Project;
	local TDialogueBoxData DialogData;
	local XGParamTag LocTag;

	Overlay = UIFacilityGrid_FacilityOverlay(Button.ParentPanel);
	Room = Overlay != none ? XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Overlay.RoomRef.ObjectID)) : none;
	Project = (Room != none && Room.UnderConstruction) ? class'UIUtilities_Strategy'.static.GetXComHQ().GetFacilityProject(Room.GetReference()) : none;
	if (Project == none && (Room == none || !Room.ClearingRoom))
	{
		ShowHostOnlyWarning();
		return;
	}
	Facility = Project != none ? XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Project.ProjectFocus.ObjectID)) : none;
	PendingIntentID = Room.ObjectID;
	LocTag = XGParamTag(`XEXPANDCONTEXT.FindTag("XGParam"));
	LocTag.StrValue0 = Facility != none ? Facility.GetMyTemplate().DisplayName : (Room.HasSpecialFeature() ? Room.GetSpecialFeature().ClearingInProgressText : "");
	DialogData.eType = eDialog_Warning;
	DialogData.strTitle = class'UIFacilityGrid_FacilityOverlay'.default.m_strCancelConstructionTitle;
	DialogData.strText = `XEXPAND.ExpandString(Room.ClearingRoom ? class'UIFacilityGrid_FacilityOverlay'.default.m_strCancelClearRoomDescription
		: class'UIFacilityGrid_FacilityOverlay'.default.m_strCancelConstructionDescription);
	DialogData.strAccept = class'UIFacilityGrid_FacilityOverlay'.default.m_strCancelConstructionConfirm;
	DialogData.strCancel = class'UIFacilityGrid_FacilityOverlay'.default.m_strCancelConstructionCancel;
	DialogData.fnCallback = OnCancelConstructionConfirmed;
	`HQPRES.UIRaiseDialog(DialogData);
}

/// #15: a facility removed: the game's window first (UIFacilityGrid_FacilityOverlay.OnRemoveClicked), or its "cannot".
function OnRemoveFacility(UIButton Button)
{
	local UIFacilityGrid_FacilityOverlay Overlay;
	local XComGameState_FacilityXCom Facility;
	local TDialogueBoxData DialogData;
	local XGParamTag LocTag;

	Overlay = UIFacilityGrid_FacilityOverlay(Button.ParentPanel);
	Facility = Overlay != none ? Overlay.GetFacility() : none;
	if (Facility == none)
		return;
	LocTag = XGParamTag(`XEXPANDCONTEXT.FindTag("XGParam"));
	LocTag.StrValue0 = Facility.GetMyTemplate().DisplayName;
	DialogData.eType = eDialog_Alert;
	if (!Facility.CanRemove())
	{
		DialogData.strTitle = class'UIFacilityGrid_FacilityOverlay'.default.m_strCantRemoveFacilityTitle;
		DialogData.strText = Facility.GetMyTemplate().CantBeRemovedText;
		DialogData.strAccept = class'UIUtilities_Text'.default.m_strGenericOK;
		`HQPRES.UIRaiseDialog(DialogData);
		return;
	}
	PendingIntentID = Facility.ObjectID;
	DialogData.strTitle = class'UIFacilityGrid_FacilityOverlay'.default.m_strRemoveFacilityTitle;
	DialogData.strText = `XEXPAND.ExpandString(class'UIFacilityGrid_FacilityOverlay'.default.m_strRemoveFacilityDescription);
	DialogData.strAccept = class'UIUtilities_Text'.default.m_strGenericConfirm;
	DialogData.strCancel = class'UIUtilities_Text'.default.m_strGenericCancel;
	DialogData.fnCallback = OnRemoveFacilityConfirmed;
	`HQPRES.UIRaiseDialog(DialogData);
}

function OnRemoveFacilityConfirmed(name eAction)
{
	if (eAction == 'eUIAction_Accept')
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_FACILITY_REMOVE, class'UR_Intents'.const.VERB_REMOVE, PendingIntentID);
}

/// #16: staffing allowed at all (either right).
static function bool IsStaffingAllowed()
{
	return class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_STAFF_ASSIGN) || class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_STAFF_MOVE);
}

/// #16: a slot of engineers or scientists (not soldiers': 3.1), staffing allowed.
static function bool IsStaffableSlot(int SlotID)
{
	local XComGameState_StaffSlot Slot;

	Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(SlotID));
	return Slot != none && !Slot.IsSoldierSlot() && IsStaffingAllowed();
}

/// #16: the slots' drop-down list (UIStaffContainer.ShowDropDown points it to the slot clicked): its choice is ours.
function HookStaffList(UIStaffContainer Container)
{
	if (Container == none || Container.m_kPersonnelDropDown == none)
		return;
	if (Container.m_kPersonnelDropDown.onSelectedDelegate != OnStaffPicked)
		Container.m_kPersonnelDropDown.onSelectedDelegate = OnStaffPicked;
	PendingStaffSlotID = Container.m_kPersonnelDropDown.SlotRef.ObjectID;
}

/// #16: a unit picked in a slot's list (in place of UIStaffSlot.OnPersonnelSelected): "empty" unassigns; a free unit in
/// an empty slot is assigned; else someone leaves a slot (moved, replaced): the other right.
function OnStaffPicked(StaffUnitInfo UnitInfo)
{
	local XComGameState_StaffSlot Slot;
	local XComGameState_Unit Unit;
	local string Category;

	Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(PendingStaffSlotID));
	if (Slot == none || Slot.IsSoldierSlot())
		return;
	if (UnitInfo.UnitRef.ObjectID == 0)
	{
		if (!Slot.IsSlotFilled())
			return;
		if (!class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_STAFF_MOVE))
		{
			ShowStaffRefusal();
			return;
		}
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("StrategyUI_Staff_Remove");
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_STAFF_MOVE, class'UR_Intents'.const.VERB_UNASSIGN, Slot.ObjectID);
		return;
	}
	if (Slot.GetAssignedStaffRef().ObjectID == UnitInfo.UnitRef.ObjectID && !UnitInfo.bGhostUnit)
		return;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitInfo.UnitRef.ObjectID));
	Category = class'UR_Intents'.static.IsStaffMove(Slot, Unit, UnitInfo) ? class'UR_Intents'.const.CAT_STAFF_MOVE : class'UR_Intents'.const.CAT_STAFF_ASSIGN;
	if (!class'UR_Intents'.static.IsAllowed(Category))
	{
		ShowStaffRefusal();
		return;
	}
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("StrategyUI_Staff_Assign");
	class'UR_Intents'.static.Send(Category, class'UR_Intents'.const.VERB_ASSIGN, Slot.ObjectID,
		UnitInfo.UnitRef.ObjectID $ ":" $ (UnitInfo.bGhostUnit ? "1" : "0") $ ":" $ UnitInfo.GhostLocation.ObjectID $ ":" $ UnitInfo.PairUnitRef.ObjectID);
}

static function ShowStaffRefusal()
{
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
	class'UR_Intents'.static.Banner(class'UR_Intents'.default.m_strRefused, class'UR_Intents'.static.ReasonText(class'UR_Intents'.const.REASON_DENIED, ""), eUIState_Bad);
}

/// #15: a room's EXCAVATE (UIRoom.StartExcavation), as an intent; the screen closes as the game's does.
function OnExcavateClicked(UIButton Button)
{
	local UIRoom Screen;

	Screen = UIRoom(Button.Screen);
	if (Screen == none)
		return;
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuSelect");
	if (Screen.GetRoom().GetClearRoomProject() == none)
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_FACILITY_BUILD, class'UR_Intents'.const.VERB_CLEAR, Screen.RoomRef.ObjectID);
	Screen.CloseScreen();
}

function OnCancelConstructionConfirmed(name eAction)
{
	if (eAction == 'eUIAction_Accept')
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_FACILITY_CANCEL, class'UR_Intents'.const.VERB_CANCEL, PendingIntentID);
}

/// #14: a reward of the black market, asked first with the game's window (UIBlackMarket_Buy.DisplayConfirmBuyDialog).
function ConfirmBuy(UIBlackMarket_Buy Screen, int ItemIndex)
{
	local TDialogueBoxData DialogData;

	if (ItemIndex < 0 || ItemIndex >= Screen.arrItems.Length || !Screen.CanAffordItem(ItemIndex))
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		return;
	}
	PendingIntentID = Screen.arrItems[ItemIndex].RewardRef.ObjectID;
	DialogData.eType = eDialog_Warning;
	DialogData.strTitle = class'UIBlackMarket_Buy'.default.m_strBuyConfirmTitle;
	DialogData.strText = Repl(class'UIBlackMarket_Buy'.default.m_strBuyConfirmText, "<amount>", Caps(class'UIUtilities_Strategy'.static.GetStrategyCostString(
		Screen.arrItems[ItemIndex].Cost, Screen.arrItems[ItemIndex].CostScalars, Screen.arrItems[ItemIndex].DiscountPercent)));
	DialogData.strAccept = class'UIUtilities_Text'.default.m_strGenericConfirm;
	DialogData.strCancel = class'UIUtilities_Text'.default.m_strGenericCancel;
	DialogData.fnCallback = OnBuyConfirmed;
	`HQPRES.UIRaiseDialog(DialogData);
}

function OnBuyConfirmed(name eAction)
{
	if (eAction != 'eUIAction_Accept')
		return;
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("StrategyUI_Purchase_Item");
	class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_MARKET_BUY, class'UR_Intents'.const.VERB_START, PendingIntentID);
}

/// #14: the black market's sale (its confirm button): every item with a quantity chosen, to the host.
function OnSellConfirm(UIButton Button)
{
	local UIBlackMarket_Sell Screen;
	local UIBlackMarket_SellItem Entry;
	local string Data;
	local int Idx;

	Screen = UIBlackMarket_Sell(Button.Screen);
	if (Screen == none || Button.IsDisabled)
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		return;
	}
	for (Idx = 0; Idx < Screen.List.ItemCount; ++Idx)
	{
		Entry = UIBlackMarket_SellItem(Screen.List.GetItem(Idx));
		if (Entry != none && Entry.NumSelling > 0)
			Data $= (Data == "" ? "" : ",") $ Entry.ItemPrice.ItemRef.ObjectID $ ":" $ Entry.NumSelling;
	}
	if (Data == "")
		return;
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("StrategyUI_Sell_Item");
	class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_MARKET_SELL, class'UR_Intents'.const.VERB_START, 0, Data);
}

/// #14: the black market's button on the geoscape, the Avenger landed there: its screen (the client cannot fly there).
function OnMarketClicked()
{
	if (`HQPRES.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket') == none)
		`HQPRES.UIBlackMarket();
}

function OnSwitchConfirmed(name eAction)
{
	if (eAction == 'eUIAction_Accept')
		SendPendingIntent();
}

/// The research goes to the host; the screen closes, as the game's does once a research is chosen.
function SendPendingIntent()
{
	local UIScreen Screen;
	local int Idx;

	class'UR_Intents'.static.Send(PendingIntentCategory, class'UR_Intents'.const.VERB_START, PendingIntentID);
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("ResearchConfirm");
	for (Idx = `HQPRES.ScreenStack.Screens.Length - 1; Idx >= 0; --Idx)
	{
		Screen = `HQPRES.ScreenStack.Screens[Idx];
		if (UIChooseResearch(Screen) != none && IsIntentScreen(Screen))
		{
			`HQPRES.m_kAvengerHUD.NavHelp.ClearButtonHelp();
			Screen.CloseScreen();
			break;
		}
	}
}

/// 3.0 (#13): the proving ground's queue on a client: its buttons (up, down, cancel) as the host's rights allow, their
/// clicks sent as intents. (The game sets them again at each redraw of the queue: done at every poll. Its items take the
/// queue's handlers only when they are made: both set.)
function HookProvingQueue(UIFacility_ProvingGround Screen)
{
	local UIEventQueue Queue;
	local UIEventQueue_ListItem Item;
	local bool bMove, bCancel;
	local int Idx;

	Queue = Screen.m_NewBuildQueue;
	if (Queue == none || Queue.List == none)
		return;
	bMove = class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_PROVING);
	bCancel = class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_PROVING_CANCEL);
	Queue.OnUpButtonClicked = OnQueueUp;
	Queue.OnDownButtonClicked = OnQueueDown;
	Queue.OnCancelButtonClicked = OnQueueCancel;
	for (Idx = 0; Idx < Queue.List.ItemCount; ++Idx)
	{
		Item = UIEventQueue_ListItem(Queue.List.GetItem(Idx));
		if (Item == none)
			continue;
		Item.OnUpButtonClicked = OnQueueUp;
		Item.OnDownButtonClicked = OnQueueDown;
		Item.OnCancelButtonClicked = OnQueueCancel;
		Item.AS_SetButtonsEnabled(bMove && Idx > 0, bMove && Idx < Queue.List.ItemCount - 1, bCancel);
	}
}

function OnQueueUp(int ItemIndex)
{
	SendQueueIntent(class'UR_Intents'.const.CAT_PROVING, class'UR_Intents'.const.VERB_MOVE_UP, ItemIndex);
}

function OnQueueDown(int ItemIndex)
{
	SendQueueIntent(class'UR_Intents'.const.CAT_PROVING, class'UR_Intents'.const.VERB_MOVE_DOWN, ItemIndex);
}

/// Cancelling first asks, with the game's own window (UIFacility_ProvingGround.CancelProjectPopup).
function OnQueueCancel(int ItemIndex)
{
	local XComGameState_HeadquartersProjectProvingGround Project;
	local TDialogueBoxData DialogData;
	local XGParamTag LocTag;

	PendingIntentID = QueuedProjectID(ItemIndex);
	Project = XComGameState_HeadquartersProjectProvingGround(`XCOMHISTORY.GetGameStateForObjectID(PendingIntentID));
	if (Project == none || !class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_PROVING_CANCEL))
	{
		ShowHostOnlyWarning();
		return;
	}
	LocTag = XGParamTag(`XEXPANDCONTEXT.FindTag("XGParam"));
	LocTag.StrValue0 = class'UR_Intents'.static.ObjectName(Project.ProjectFocus.ObjectID);
	DialogData.eType = eDialog_Alert;
	DialogData.strTitle = class'UIFacility_ProvingGround'.default.m_strCancelProvingGroundProjectTitle;
	DialogData.strText = `XEXPAND.ExpandString(class'UIFacility_ProvingGround'.default.m_strCancelProvingGroundProjectBody);
	DialogData.strAccept = class'UIDialogueBox'.default.m_strDefaultAcceptLabel;
	DialogData.strCancel = class'UIDialogueBox'.default.m_strDefaultCancelLabel;
	DialogData.fnCallback = OnQueueCancelConfirmed;
	`HQPRES.UIRaiseDialog(DialogData);
}

function OnQueueCancelConfirmed(name eAction)
{
	if (eAction == 'eUIAction_Accept')
		class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_PROVING_CANCEL, class'UR_Intents'.const.VERB_CANCEL, PendingIntentID);
}

function SendQueueIntent(string Category, string Verb, int ItemIndex)
{
	local int ProjectID;

	ProjectID = QueuedProjectID(ItemIndex);
	if (ProjectID <= 0 || !class'UR_Intents'.static.IsAllowed(Category))
	{
		ShowHostOnlyWarning();
		return;
	}
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuSelect");
	class'UR_Intents'.static.Send(Category, Verb, ProjectID);
}

/// The project at this place of the proving ground's queue (the queue's items are its projects, in order).
static function int QueuedProjectID(int ItemIndex)
{
	local XComGameState_FacilityXCom Facility;

	Facility = class'UIUtilities_Strategy'.static.GetXComHQ().GetFacilityByName('ProvingGround');
	if (Facility == none || ItemIndex < 0 || ItemIndex >= Facility.BuildQueue.Length)
		return 0;
	return Facility.BuildQueue[ItemIndex].ObjectID;
}

/// The player tried an action reserved to the host: the line shows the warning for a while. (Only explicit clicks
/// warn: the game also submits changes by itself, e.g. while loading, blocked silently by UR_StrategyClientRuleset.)
static function ShowHostOnlyWarning()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().StrategyWarningUntil
		= class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds + WARNING_DURATION;
	if (PC != none && PC.Pres != none && PC.Pres.ScreenStack.GetCurrentScreen() != none)
		ShowLine(PC.Pres.ScreenStack.GetCurrentScreen());
	class'UR_Log'.static.Add("StrategyClient: action reserved to the host (warning shown)");
}

/// The line "waiting for the launch" under the read-only line, on the geoscape once the squad left (the host confirms it).
function UpdateJoinButton(UIScreen Screen)
{
	local UIText Line;
	local string Text;
	local bool bShow, bWaitLaunch;

	Line = UIText(class'UR_PlayerPlaces'.static.DirectChild(Screen, 'UR_JoinGeoscape'));
	bWaitLaunch = UIStrategyMap(Screen) != none && class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ClientSquadLaunched;
	bShow = bWaitLaunch && Screen.Movie != none && Screen.Movie.Pres != none
		&& Screen == Screen.Movie.Pres.ScreenStack.GetCurrentScreen();
	if (Line == none)
	{
		if (!bShow)
			return;
		Line = Screen.Spawn(class'UIText', Screen).InitText('UR_JoinGeoscape');
		Line.AnchorTopCenter();
		Line.SetPosition(-400, 34);
		Line.SetWidth(800);
	}
	// the mission launched, us on the geoscape: the host confirms the mission (playtest 4). (Where the host is: UR_PlayerPlaces.)
	Text = class'UR_GeoscapeSync'.default.m_strWaitingLaunch;
	if (Line.HtmlText != class'UIUtilities_Text'.static.GetColoredText(Text, eUIState_Warning, 24))
		Line.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(Text, eUIState_Warning, 24));
	if (bShow)
		Line.Show();
	else
		Line.Hide();
}

/// A hidden screen's lines hidden (only the top screen shows them).
static function HideOurLines(UIScreen Screen)
{
	local UIPanel Line;

	Line = class'UR_PlayerPlaces'.static.DirectChild(Screen, 'UR_ReadOnlyLine');
	if (Line != none && Line.bIsVisible)
		Line.Hide();
	Line = class'UR_PlayerPlaces'.static.DirectChild(Screen, 'UR_JoinGeoscape');
	if (Line != none && Line.bIsVisible)
		Line.Hide();
}

/// The line at the top of the screen (created once per screen, its text updated).
static function ShowLine(UIScreen Screen)
{
	local UIText Line;
	local string NewText;
	local bool bWarning;

	Line = UIText(class'UR_PlayerPlaces'.static.DirectChild(Screen, 'UR_ReadOnlyLine'));
	// Only on the top screen: the screens below often stay visible (measured: two lines over each other in the armory).
	if (Screen.Movie != none && Screen.Movie.Pres != none && Screen != Screen.Movie.Pres.ScreenStack.GetCurrentScreen())
	{
		if (Line != none)
			Line.Hide();
		return;
	}
	// (3.0: a screen whose actions the host allows is not view only; the host's refusals show in the game's banner)
	if (IsIntentScreen(Screen))
	{
		if (Line != none)
			Line.Hide();
		return;
	}
	if (Line == none)
	{
		Line = Screen.Spawn(class'UIText', Screen).InitText('UR_ReadOnlyLine');
		Line.AnchorTopCenter();
		Line.SetPosition(-400, 4);
		Line.SetWidth(800);
	}
	bWarning = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds < class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().StrategyWarningUntil;
	NewText = class'UIUtilities_Text'.static.GetColoredText(bWarning ? default.m_strHostOnly : default.m_strReadOnly,
		bWarning ? eUIState_Bad : eUIState_Warning, 20);
	Line.SetCenteredText(NewText); // only sent to the movie when it changed (UIText.SetHtmlText)
	Line.Show();
}

/// (automated test) How the line of the current screen looks.
static function string LineDesc()
{
	local XComPlayerController PC;
	local UIText Line;
	local UIScreen Screen;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Screen = (PC != none && PC.Pres != none) ? PC.Pres.ScreenStack.GetCurrentScreen() : none;
	if (Screen == none)
		return "no screen";
	Line = UIText(Screen.GetChildByName('UR_ReadOnlyLine', false));
	return Screen.Class.Name $ ": " $ (Line == none ? "no line" : "visible=" $ Line.bIsVisible $ " text=" $ Line.HtmlText);
}

/// (automated test) The line of the current screen shows this text.
static function bool LineShows(string Text)
{
	local XComPlayerController PC;
	local UIText Line;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none || PC.Pres == none || PC.Pres.ScreenStack.GetCurrentScreen() == none)
		return false;
	Line = UIText(PC.Pres.ScreenStack.GetCurrentScreen().GetChildByName('UR_ReadOnlyLine', false));
	return Line != none && Line.bIsVisible && InStr(Line.HtmlText, Text) != INDEX_NONE;
}

defaultproperties
{
	ScreenClass = none // any screen: only the client's strategy screens are used, see OnInit
}
