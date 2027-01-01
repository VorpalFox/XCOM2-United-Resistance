//---------------------------------------------------------------------------------------
//  FILE:    UR_AlertSync.uc
//  PURPOSE: Level 3, geoscape G1: the host's alerts on the clients. Nearly every popup of the strategy layer (mission
//           found, resistance request, research done, facility built...) is a UIAlert built from plain data: its name
//           and a DynamicPropertySet (names, numbers, texts; XComPresentationLayerBase.CallUIAlert). When the host opens
//           one, its data goes to the clients, which open the same alert. Its callback (what a button does) stays on
//           the host: on a client the buttons only close its own copy. It closes on the clients when the host's closes.
//           G2, the same for the mission windows (UIMission_*, opened from the geoscape): the host sends which mission it
//           shows, the client opens it the game's way (XComHQPresentationLayer.OnMissionSelected: the right window for the
//           mission's source); launching is the host's (greyed, UR_StrategyClientListener).
//           G4, other screens of the geoscape opened by the game's functions with simple parameters (the end of the month:
//           ADVENT operations, Chosen and faction events, resistance orders, rewards; a Chosen levelling up, a fragment
//           recovered; a faction's popup): the host sends the class and the parameters, the client calls the same function
//           (OnReceiveHostScreen); their actions greyed (UR_StrategyClientListener); closed by each player, except the end of
//           the month's resistance orders, shared: closed with the host's (#18, UR_UIStrategyPolicy).
//           Another mod's windows (#28): a class that replaces one of the G4 screens is sent as the screen it replaces (each
//           game opens its own version); a mission window of a mod's own class, which no function of the game opens, by its
//           class (OpenModMissionWindow).
//---------------------------------------------------------------------------------------

class UR_AlertSync extends Object;

var localized string m_strClose; // client: the button that closes our copy of a host's alert (C11)

const CMD_ALERT = "UR_Alert";           // H -> C (all): string id (the host's screen), the property set (WriteSet)
const CMD_ALERT_CLOSE = "UR_AlertClose"; // H -> C (all): string id
const CMD_MISSION_WINDOW = "UR_MissionWin"; // H -> C (all): string id (the host's screen), int the mission shown (G2), string its class if a mod's
const CMD_HOST_SCREEN = "UR_HostScreen";  // H -> C (all): string id, string the game's class, int object, int flags (G4: HostScreenParams)
const MAX_DEPTH = 6;                     // nested property arrays (ValueArray)

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host, every tick on the Avenger (UR_PostMission.HostTick): its new alerts to the clients, its closed ones too.
static function HostTick(UR_NetSpike Spike)
{
	local XComHQPresentationLayer Pres;
	local UIAlert Alert;
	local UIMission Mission;
	local array<string> Open;
	local array<byte> Params;
	local string Id, Key, GameClass;
	local int Idx, Object, Flags;

	Pres = `HQPRES;
	if (Pres == none || Pres.ScreenStack == none)
		return;
	// From the bottom of the stack up (its top is index 0): several windows opened at once reach the players in the same
	// order, the host's top one on top there too (C12, measured: "new item available" sent last, under the next alert,
	// closed with the host's before it was seen).
	for (Idx = Pres.ScreenStack.Screens.Length - 1; Idx >= 0; --Idx)
	{
		if (HostScreenParams(Pres.ScreenStack.Screens[Idx], GameClass, Object, Flags) && !Pres.ScreenStack.Screens[Idx].bIsRemoved)
		{
			Id = string(Pres.ScreenStack.Screens[Idx].Name);
			Open.AddItem(Id);
			if (Spike.HostAlertIds.Find(Id) != INDEX_NONE)
				continue;
			Spike.HostAlertIds.AddItem(Id);
			class'UR_Log'.static.Add("AlertSync: the host's screen " $ Pres.ScreenStack.Screens[Idx].Class.Name $ " to the players");
			Params.Length = 0;
			class'UR_Players'.static.AddString(Id, Params);
			class'UR_Players'.static.AddString(GameClass, Params);
			class'UR_Players'.static.AddInt(Object, Params);
			class'UR_Players'.static.AddInt(Flags, Params);
			class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_HOST_SCREEN, Params);
			continue;
		}
		Mission = UIMission(Pres.ScreenStack.Screens[Idx]);
		if (Mission != none && !Mission.bIsRemoved)
		{
			Id = string(Mission.Name);
			Open.AddItem(Id);
			Key = Id $ ":" $ Mission.MissionRef.ObjectID;
			if (Spike.HostMissionKeys.Find(Key) != INDEX_NONE || Mission.MissionRef.ObjectID <= 0)
				continue;
			if (Spike.HostAlertIds.Find(Id) == INDEX_NONE)
				Spike.HostAlertIds.AddItem(Id);
			Spike.HostMissionKeys.AddItem(Key); // (a guerrilla op's window shows 2 or 3 missions: each choice sent)
			class'UR_Log'.static.Add("AlertSync: the host's mission window " $ Mission.Class.Name $ " (mission " $ Mission.MissionRef.ObjectID $ ") to the players");
			Params.Length = 0;
			class'UR_Players'.static.AddString(Id, Params);
			class'UR_Players'.static.AddInt(Mission.MissionRef.ObjectID, Params);
			class'UR_Players'.static.AddString(class'UR_ModCompat'.static.IsModClass(Mission.Class) ? PathName(Mission.Class) : "", Params);
			class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_MISSION_WINDOW, Params);
			continue;
		}
		Alert = UIAlert(Pres.ScreenStack.Screens[Idx]);
		if (Alert == none || Alert.bIsRemoved || IsPersonalAlert(Alert.eAlertName))
			continue;
		// a unit put in a slot: the intent's notice says it to everyone, the game's window closed (playtest)
		if (IsStaffAlert(Alert.eAlertName))
		{
			if (Alert.bIsInited)
			{
				class'UR_Log'.static.Add("AlertSync: the staff window " $ Alert.eAlertName $ " closed (the notice says it)");
				Alert.CloseScreen();
			}
			continue;
		}
		Id = string(Alert.Name);
		Open.AddItem(Id);
		if (Spike.HostAlertIds.Find(Id) != INDEX_NONE)
			continue;
		Spike.HostAlertIds.AddItem(Id);
		class'UR_Log'.static.Add("AlertSync: the host's alert " $ Alert.eAlertName $ " (" $ Id $ ") to the players");
		Params.Length = 0;
		class'UR_Players'.static.AddString(Id, Params);
		WriteSet(Alert.DisplayPropertySet, Params);
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_ALERT, Params);
	}
	for (Idx = Spike.HostAlertIds.Length - 1; Idx >= 0; --Idx)
	{
		if (Open.Find(Spike.HostAlertIds[Idx]) != INDEX_NONE)
			continue;
		Params.Length = 0;
		class'UR_Players'.static.AddString(Spike.HostAlertIds[Idx], Params);
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_ALERT_CLOSE, Params);
		ForgetMissionKeys(Spike, Spike.HostAlertIds[Idx]);
		Spike.HostAlertIds.Remove(Idx, 1);
	}
}

/// Host: a screen the clients get (G4): the game's class it is or replaces (ours or a mod's: its own class means nothing
/// to the game's functions), with its parameters: an object (a Chosen, a faction) and flags. False if not one.
static function bool HostScreenParams(UIScreen Screen, out string GameClass, out int Object, out int Flags)
{
	Object = 0;
	Flags = 0;
	GameClass = "";
	if (UIAdventOperations(Screen) != none)
	{
		GameClass = "UIAdventOperations";
		Flags = (UIAdventOperations(Screen).bResistanceReport ? 1 : 0) + (UIAdventOperations(Screen).bShowActiveEvents ? 2 : 0);
	}
	else if (UIResistanceReport_ChosenEvents(Screen) != none)
	{
		GameClass = "UIResistanceReport_ChosenEvents";
		Flags = UIResistanceReport_ChosenEvents(Screen).bSimpleView ? 1 : 0;
	}
	else if (UIStrategyPolicy(Screen) != none)
	{
		GameClass = "UIStrategyPolicy";
		Flags = UIStrategyPolicy(Screen).bResistanceReport ? 1 : 0;
	}
	else if (UIChosenLevelUp(Screen) != none)
	{
		GameClass = "UIChosenLevelUp";
		Object = UIChosenLevelUp(Screen).ChosenRef.ObjectID;
	}
	else if (UIChosenFragmentRecovered(Screen) != none)
	{
		GameClass = "UIChosenFragmentRecovered";
		Object = UIChosenFragmentRecovered(Screen).ChosenRef.ObjectID;
	}
	else if (UIResearchReport(Screen) != none)
	{
		GameClass = "UIResearchReport";
		Object = LastResearchedTech(); // (the screen keeps no reference: the last research done, the one it reports)
	}
	else if (UIFactionPopup(Screen) != none)
	{
		GameClass = "UIFactionPopup";
		Object = UIFactionPopup(Screen).FactionRef.ObjectID;
		Flags = UIFactionPopup(Screen).bInfluenceIncreased ? 1 : 0;
	}
	else if (UIResistanceReport_FactionEvents(Screen) != none)
		GameClass = "UIResistanceReport_FactionEvents";
	else if (UIRewardsRecap(Screen) != none)
		GameClass = "UIRewardsRecap";
	return GameClass != "";
}

/// A soldier's promotion (new class, rank, training done): it concerns the player who promoted it, not shared (playtest 3:
/// each player sees its own, on its own soldiers). A unit's staff info (the click on the "engineer unassigned" warning): the
/// host's own look.
/// The game's window after a unit is put in a slot (XComGameState_StaffSlot.FillSlot): not opened in a co-op session.
static function bool IsStaffAlert(name AlertName)
{
	return AlertName == 'eAlert_StaffSlotFilled' || AlertName == 'eAlert_ClearRoomSlotFilled' || AlertName == 'eAlert_BuildSlotFilled';
}

static function bool IsPersonalAlert(name AlertName)
{
	return AlertName == 'eAlert_ClassEarned' || AlertName == 'eAlert_SoldierPromoted' || AlertName == 'eAlert_TrainingComplete'
		|| AlertName == 'eAlert_PsiTrainingComplete' || AlertName == 'eAlert_PsiOperativeIntro' || AlertName == 'eAlert_StaffInfo';
}

/// The research done last (XComHQ.TechsResearched), 0 if none.
static function int LastResearchedTech()
{
	local XComGameState_HeadquartersXCom XComHQ;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ(true);
	return (XComHQ != none && XComHQ.TechsResearched.Length > 0) ? XComHQ.TechsResearched[XComHQ.TechsResearched.Length - 1].ObjectID : 0;
}

/// Host: a closed mission window's choices forgotten.
static function ForgetMissionKeys(UR_NetSpike Spike, string Id)
{
	local int Idx;

	for (Idx = Spike.HostMissionKeys.Length - 1; Idx >= 0; --Idx)
	{
		if (Left(Spike.HostMissionKeys[Idx], Len(Id) + 1) == (Id $ ":"))
			Spike.HostMissionKeys.Remove(Idx, 1);
	}
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client: the host opened an alert: the same here (on the host's Avenger only).
static function OnReceiveAlert(array<byte> Params)
{
	local UR_NetSpike Spike;
	local DynamicPropertySet Set;
	local XComHQPresentationLayer Pres;
	local array<name> Before;
	local string Id;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Id = class'UR_Players'.static.GetString(Params);
	ReadSet(Set, Params, 0);
	Pres = `HQPRES;
	if (!Spike.bIsStrategyClient || Pres == none || Pres.ScreenStack == none)
		return;
	// C11 (playtest of 2026-12-05): a button that only takes the player somewhere (to the labs...) does it here too: the
	// game's own callback; the others' buttons are the host's (UR_StrategyClientListener.ArrangeClientAlert).
	SetLocalCallback(Set, Pres);
	ListScreens(Pres, Before);
	Pres.CallUIAlert(Set);
	class'UR_Log'.static.Add("AlertSync: the host's alert " $ Set.SecondaryRoutingKey $ " shown here");
	BindNewScreen(Spike, Pres, Before, class'UIAlert', Id);
}

/// Client: the names of the screens open before a window of the host opens here.
static function ListScreens(XComHQPresentationLayer Pres, out array<name> Names)
{
	local UIScreen Screen;

	Names.Length = 0;
	foreach Pres.ScreenStack.Screens(Screen)
	{
		Names.AddItem(Screen.Name);
	}
}

/// Client: the screen of this class just opened, known from now on as the copy of the host's window; none if nothing
/// opened. Not merely the screen on top: a dialog box stays above what opens under it (UIScreenStack.ForceStackOrder),
/// and was taken for the window.
static function UIScreen BindNewScreen(UR_NetSpike Spike, XComHQPresentationLayer Pres, const out array<name> Before, class<UIScreen> ScreenClass, string Id)
{
	local UIScreen Screen;
	local int Idx;

	foreach Pres.ScreenStack.Screens(Screen)
	{
		if (Screen.bIsRemoved || !ClassIsChildOf(Screen.Class, ScreenClass) || Before.Find(Screen.Name) != INDEX_NONE)
			continue;
		// (names start again on each map: a window of an earlier one, its closing never received, hid this one, #154)
		for (Idx = 0; Idx < Spike.ClientAlertHostIds.Length; ++Idx)
		{
			if (Spike.ClientAlertHostIds[Idx] == Id || Spike.ClientAlertScreenNames[Idx] == string(Screen.Name))
				Spike.ClientAlertHostIds[Idx] = "";
		}
		Spike.ClientAlertHostIds.AddItem(Id);
		Spike.ClientAlertScreenNames.AddItem(string(Screen.Name));
		return Screen;
	}
	return none;
}

/// Client: the copy of a window the host has not closed yet.
static function bool IsOpenHostCopy(UIScreen Screen)
{
	local UR_NetSpike Spike;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	for (Idx = 0; Spike != none && Idx < Spike.ClientAlertHostIds.Length; ++Idx)
	{
		if (Spike.ClientAlertHostIds[Idx] != "" && Spike.ClientAlertScreenNames[Idx] == string(Screen.Name))
			return true;
	}
	return false;
}

/// Client: the game's callback of an alert whose action only takes the player somewhere (a room, a soldier's promotion),
/// true if it has one (its other branch, "later", submits at most a change: blocked here).
static function bool SetLocalCallback(out DynamicPropertySet Set, XComHQPresentationLayer Pres)
{
	switch (Set.SecondaryRoutingKey)
	{
	case 'eAlert_ResearchComplete': Set.CallbackFunction = Pres.ResearchCompletePopupCB; return true;
	case 'eAlert_ItemComplete': Set.CallbackFunction = Pres.ItemCompleteCB; return true;
	case 'eAlert_ProvingGroundProjectComplete': Set.CallbackFunction = Pres.ProvingGroundProjectCompleteCB; return true;
	case 'eAlert_FacilityComplete': Set.CallbackFunction = Pres.FacilityCompleteCB; return true;
	case 'eAlert_UpgradeComplete': Set.CallbackFunction = Pres.UpgradeCompleteCB; return true;
	case 'eAlert_ClearRoomComplete': Set.CallbackFunction = Pres.ClearRoomCompleteCB; return true;
	case 'eAlert_TrainingComplete':
	case 'eAlert_ClassEarned': Set.CallbackFunction = Pres.TrainingCompleteCB; return true;
	case 'eAlert_PsiTrainingComplete':
	case 'eAlert_PsiOperativeIntro': Set.CallbackFunction = Pres.PsiTrainingCompleteCB; return true;
	}
	return false;
}

/// Client: an alert with an action of the host only (investigate, launch...): true for our copies of the host's alerts
/// without a local callback.
static function bool IsHostActionAlert(UIAlert Alert)
{
	local UR_NetSpike Spike;
	local DynamicPropertySet Set;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || Spike.ClientAlertScreenNames.Find(string(Alert.Name)) == INDEX_NONE)
		return false;
	Set = Alert.DisplayPropertySet;
	return !SetLocalCallback(Set, `HQPRES);
}

/// Client: the host shows a mission window: the same here (the game's way), or the other mission of a guerrilla op's
/// window already open.
static function OnReceiveMissionWindow(array<byte> Params)
{
	local UR_NetSpike Spike;
	local XComHQPresentationLayer Pres;
	local XComGameState_MissionSite MissionSite;
	local UIMission Window;
	local class<UIMission> ModClass;
	local array<name> Before;
	local string Id, ModClassPath;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Id = class'UR_Players'.static.GetString(Params);
	MissionSite = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(class'UR_Players'.static.GetInt(Params)));
	ModClassPath = class'UR_Players'.static.GetString(Params);
	Pres = `HQPRES;
	if (!Spike.bIsStrategyClient || Pres == none || Pres.ScreenStack == none || MissionSite == none)
		return;
	Idx = Spike.ClientAlertHostIds.Find(Id);
	if (Idx != INDEX_NONE)
	{
		Window = UIMission(FindScreen(Pres, Spike.ClientAlertScreenNames[Idx]));
		if (Window != none)
		{
			Window.SelectMission(MissionSite);
			return;
		}
	}
	ListScreens(Pres, Before);
	if (ModClassPath != "")
		ModClass = class<UIMission>(DynamicLoadObject(ModClassPath, class'Class', true));
	if (ModClass != none)
		OpenModMissionWindow(Pres, ModClass, MissionSite);
	else
		Pres.OnMissionSelected(MissionSite, true);
	class'UR_Log'.static.Add("AlertSync: the host's mission window (mission " $ MissionSite.ObjectID $ ", " $ MissionSite.Source
		$ (ModClassPath != "" ? ", " $ ModClassPath $ (ModClass != none ? "" : " not found here") : "") $ ") shown here");
	Window = UIMission(BindNewScreen(Spike, Pres, Before, class'UIMission', Id));
	// (under a dialog box, the game could not pick the guerrilla op itself: it asks the screen on top)
	if (Window != none && Window.MissionRef.ObjectID != MissionSite.ObjectID)
		Window.SelectMission(MissionSite);
}

/// Client: a mission window of another mod's own class: opened as the game's functions open theirs. What the mod may set on
/// it before opening it is not known here: it shows the mission with its defaults, its actions greyed like the others'.
static function OpenModMissionWindow(XComHQPresentationLayer Pres, class<UIMission> ModClass, XComGameState_MissionSite MissionSite)
{
	local UIMission Window;

	Window = Pres.Spawn(ModClass, Pres);
	Window.MissionRef = MissionSite.GetReference();
	Window.bInstantInterp = true;
	Pres.ScreenStack.Push(Window);
}

/// Client: the host opened one of the G4 screens: the same here, by the game's function.
static function OnReceiveHostScreen(array<byte> Params)
{
	local UR_NetSpike Spike;
	local XComHQPresentationLayer Pres;
	local StateObjectReference Ref;
	local class<UIScreen> ScreenClass;
	local array<name> Before;
	local string Id, ClassName;
	local int Flags;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Id = class'UR_Players'.static.GetString(Params);
	ClassName = class'UR_Players'.static.GetString(Params);
	Ref.ObjectID = class'UR_Players'.static.GetInt(Params);
	Flags = class'UR_Players'.static.GetInt(Params);
	Pres = `HQPRES;
	if (!Spike.bIsStrategyClient || Pres == none || Pres.ScreenStack == none)
		return;
	ListScreens(Pres, Before);
	switch (ClassName)
	{
	case "UIAdventOperations": ScreenClass = class'UIAdventOperations'; Pres.UIAdventOperations((Flags & 1) != 0, (Flags & 2) != 0); break;
	case "UIResistanceReport_ChosenEvents": ScreenClass = class'UIResistanceReport_ChosenEvents'; Pres.UIResistanceReport_ChosenEvents((Flags & 1) != 0); break;
	case "UIResistanceReport_FactionEvents": ScreenClass = class'UIResistanceReport_FactionEvents'; Pres.UIResistanceReport_FactionEvents(); break;
	case "UIStrategyPolicy": ScreenClass = class'UIStrategyPolicy'; Pres.UIStrategyPolicy((Flags & 1) != 0, true); break;
	case "UIRewardsRecap": ScreenClass = class'UIRewardsRecap'; Pres.UIRewardsRecap(true); break;
	case "UIChosenLevelUp": ScreenClass = class'UIChosenLevelUp'; Pres.UIChosenLevelUp(Ref); break;
	case "UIResearchReport": ScreenClass = class'UIResearchReport'; if (Ref.ObjectID > 0) Pres.ResearchReportPopup(Ref, true); break;
	case "UIChosenFragmentRecovered": ScreenClass = class'UIChosenFragmentRecovered'; Pres.UIChosenFragmentRecovered(Ref); break;
	case "UIFactionPopup": ScreenClass = class'UIFactionPopup'; Pres.UIFactionPopup(XComGameState_ResistanceFaction(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID)), (Flags & 1) != 0); break;
	default: return;
	}
	class'UR_Log'.static.Add("AlertSync: the host's screen " $ ClassName $ " shown here");
	BindNewScreen(Spike, Pres, Before, ScreenClass, Id);
}

static function UIScreen FindScreen(XComHQPresentationLayer Pres, string ScreenName)
{
	local int Idx;

	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		if (string(Pres.ScreenStack.Screens[Idx].Name) == ScreenName && !Pres.ScreenStack.Screens[Idx].bIsRemoved)
			return Pres.ScreenStack.Screens[Idx];
	}
	return none;
}

/// Client: the host closed an alert: ours too (if we have not closed it already).
static function OnReceiveClose(array<byte> Params)
{
	local UR_NetSpike Spike;
	local UR_UIStrategyPolicy Policy;
	local string Id, ScreenName;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Id = class'UR_Players'.static.GetString(Params);
	Idx = Spike.ClientAlertHostIds.Find(Id);
	if (Idx == INDEX_NONE)
		return;
	// Rule of 2026-12-05 (playtest 3): the host's windows open here with the host's, but close when the player wants
	// (each has a way to close it: UR_StrategyClientListener). Ours stays; it is no longer the host's (its id forgotten:
	// a new window of the host opens a new one), still known as a host's window (its name kept).
	ScreenName = Spike.ClientAlertScreenNames[Idx];
	Spike.ClientAlertHostIds[Idx] = "";
	// #18: the end of the month's orders, shared and blocking: closed with the host's
	Policy = UR_UIStrategyPolicy(FindScreen(`HQPRES, ScreenName));
	if (Policy != none && Policy.IsSharedClient())
	{
		Policy.HostClosed();
		return;
	}
	class'UR_Log'.static.Add("AlertSync: the host closed its window, ours (" $ ScreenName $ ") stays until the player closes it");
}

//---------------------------------------------------------------------------------------
// The property set, written and read (the callback is not: it is the host's)
//---------------------------------------------------------------------------------------

static function WriteSet(const out DynamicPropertySet Set, out array<byte> Params)
{
	class'UR_Players'.static.AddString(string(Set.PrimaryRoutingKey), Params);
	class'UR_Players'.static.AddString(string(Set.SecondaryRoutingKey), Params);
	class'UR_Players'.static.AddInt((Set.bDisplayImmediate ? 1 : 0) + (Set.bDisplayOnAvengerSideViewIdle ? 2 : 0)
		+ (Set.bDisplayOnGeoscapeIdle ? 4 : 0) + (Set.bDisplayInTacticalIdle ? 8 : 0), Params);
	WriteProperties(Set.DynamicProperties, Params, 0);
}

static function WriteProperties(const out array<DynamicProperty> Properties, out array<byte> Params, int Depth)
{
	local int Idx;

	class'UR_Players'.static.AddInt(Depth < MAX_DEPTH ? Properties.Length : 0, Params);
	if (Depth >= MAX_DEPTH)
		return;
	for (Idx = 0; Idx < Properties.Length; ++Idx)
	{
		class'UR_Players'.static.AddString(string(Properties[Idx].Key), Params);
		class'UR_Players'.static.AddString(string(Properties[Idx].ValueName), Params);
		class'UR_Players'.static.AddInt(Properties[Idx].ValueInt, Params);
		class'UR_Players'.static.AddString(string(Properties[Idx].ValueFloat), Params);
		class'UR_Players'.static.AddString(Properties[Idx].ValueString, Params);
		class'UR_Players'.static.AddString(Properties[Idx].ValueVector.X $ "," $ Properties[Idx].ValueVector.Y $ "," $ Properties[Idx].ValueVector.Z, Params);
		WriteProperties(Properties[Idx].ValueArray, Params, Depth + 1);
	}
}

static function ReadSet(out DynamicPropertySet Set, out array<byte> Params, int Unused)
{
	local int Flags;

	Set.PrimaryRoutingKey = name(class'UR_Players'.static.GetString(Params));
	Set.SecondaryRoutingKey = name(class'UR_Players'.static.GetString(Params));
	Flags = class'UR_Players'.static.GetInt(Params);
	Set.bDisplayImmediate = (Flags & 1) != 0;
	Set.bDisplayOnAvengerSideViewIdle = (Flags & 2) != 0;
	Set.bDisplayOnGeoscapeIdle = (Flags & 4) != 0;
	Set.bDisplayInTacticalIdle = (Flags & 8) != 0;
	ReadProperties(Set.DynamicProperties, Params);
}

static function ReadProperties(out array<DynamicProperty> Properties, out array<byte> Params)
{
	local DynamicProperty Property;
	local array<string> Parts;
	local int Count, Idx;

	Count = class'UR_Players'.static.GetInt(Params);
	Properties.Length = 0;
	for (Idx = 0; Idx < Count; ++Idx)
	{
		Property.Key = name(class'UR_Players'.static.GetString(Params));
		Property.ValueName = name(class'UR_Players'.static.GetString(Params));
		Property.ValueInt = class'UR_Players'.static.GetInt(Params);
		Property.ValueFloat = float(class'UR_Players'.static.GetString(Params));
		Property.ValueString = class'UR_Players'.static.GetString(Params);
		ParseStringIntoArray(class'UR_Players'.static.GetString(Params), Parts, ",", false);
		Property.ValueVector.X = Parts.Length > 0 ? float(Parts[0]) : 0.0;
		Property.ValueVector.Y = Parts.Length > 1 ? float(Parts[1]) : 0.0;
		Property.ValueVector.Z = Parts.Length > 2 ? float(Parts[2]) : 0.0;
		Property.ValueArray.Length = 0;
		ReadProperties(Property.ValueArray, Params);
		Properties.AddItem(Property);
	}
}
