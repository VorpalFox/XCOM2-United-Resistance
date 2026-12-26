//---------------------------------------------------------------------------------------
//  FILE:    UR_PostMission.uc
//  PURPOSE: Level 3: the host's screens a client follows: the squad screen (step 5, UR_UISquadSelect) and the screens of
//           the return from a mission. The host's game shows them by itself
//           (XGGeoscape: XComHQ.bReturningFromMission): the after-action screen (the squad lined up, promotions,
//           UIAfterAction), then the loot (UIInventory_LootRecovered), then the Avenger. A client opens the Avenger like
//           a loaded save, which skips them: the host tells it where it is (CMD_POST_MISSION, stage), the client opens the
//           same screens and follows. Only the host moves on: on the client, Continue only shows "reserved to the host"
//           (UR_UIAfterAction, UR_UIInventory_LootRecovered); its own soldiers' promotions stay possible (armory).
//---------------------------------------------------------------------------------------

class UR_PostMission extends Object;

const CMD_POST_MISSION = "UR_PostMission"; // H -> C (all): int stage, int the host's history size then, string squad (HostSquadKey), string loot (HostLootKey), int launched, string slots (HostSlotsKey), string arrival (HostArrivalChoices)
const STAGE_NONE = 0;
const STAGE_AFTER_ACTION = 1;
const STAGE_LOOT = 2;
const STAGE_SQUAD = 3;         // the squad screen (level 3, step 5, UR_UISquadSelect)
const STAGE_GEOSCAPE = 4;      // the geoscape: the host's time and map (the client follows, its time paused)
const STAGE_LAUNCH = 6;        // the Skyranger arrived: the host confirms the mission or cancels it (UISkyrangerArrives)
const STAGE_MISSION_READY = 7; // a mission launched without the squad screen waits for everyone's READY (UR_MissionReady)
const STAGE_DEPARTURE = 5;     // the mission launched from the squad screen: the soldiers board the Skyranger (its screen hidden, still there)
const CMD_GEOSCAPE_TIME = "UR_GeoTime"; // H -> C (all): int year, month, day, seconds of the day (the host's geoscape clock)
const TIME_SEND_INTERVAL = 0.5;

/// The host's stage, from its screens (GetFirstInstanceOf: the screens are our subclasses, GetScreen wants the exact class).
static function int HostStage()
{
	local XComHQPresentationLayer Pres;
	local UIScreen Screen;
	local UISquadSelect Squad;
	local bool bLoot, bSkyranger, bMissionReady;
	local int Idx;

	Pres = `HQPRES;
	if (Pres == none || Pres.ScreenStack == none)
		return STAGE_NONE;
	// one walk of the stack (every frame: #79)
	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		Screen = Pres.ScreenStack.Screens[Idx];
		if (UIAfterAction(Screen) != none)
			return STAGE_AFTER_ACTION;
		if (UIInventory_LootRecovered(Screen) != none)
			bLoot = true;
		else if (Squad == none && UISquadSelect(Screen) != none && !class'UR_ModCompat'.static.IsSquadEditor(UISquadSelect(Screen)))
			Squad = UISquadSelect(Screen);
		else if (UISkyrangerArrives(Screen) != none)
			bSkyranger = true;
		else if (UR_UIMissionReady(Screen) != none)
			bMissionReady = true;
	}
	if (bLoot)
		return STAGE_LOOT;
	// (not bIsVisible: it hides for a moment during the walk-up of the squad; bLaunched: hidden, the mission goes)
	if (Squad != none)
		return Squad.bLaunched ? STAGE_DEPARTURE : STAGE_SQUAD; // (departure: its animation, the screen goes when it ends)
	if (bMissionReady)
		return STAGE_MISSION_READY;
	if (bSkyranger)
		return STAGE_LAUNCH;
	if (Pres.StrategyMap2D != none) // (set when the geoscape opens, none when it closes)
		return STAGE_GEOSCAPE;
	return STAGE_NONE;
}

/// Host, on the Avenger (UR_NetSpike.HostStrategyTick): the stage changed, or bAlways (a share): to every client.
static function HostTick(bool bAlways)
{
	local UR_NetSpike Spike;
	local array<byte> Params;
	local int Stage;
	local string SquadKey, SlotsKey, LootKey, ArrivalKey;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Stage = HostStage();
	HostTimeTick(Spike, Stage == STAGE_GEOSCAPE || bAlways);
	class'UR_GeoscapeSync'.static.HostTick(Spike, Stage);
	class'UR_AlertSync'.static.HostTick(Spike);
	class'UR_NarrativeSync'.static.HostTick(Spike);
	class'UR_PlayerPlaces'.static.HostTick(Spike);
	class'UR_CovertActions'.static.HostTick(Spike);
	class'UR_MissionReady'.static.HostTick(Spike);
	if (Stage != STAGE_SQUAD && Stage != STAGE_DEPARTURE)
		class'UR_Ownership'.static.ClearSlotOrder();
	SquadKey = Stage == STAGE_SQUAD ? HostSquadKey() : "";
	SlotsKey = Stage == STAGE_SQUAD ? HostSlotsKey(Spike) : Spike.HostSquadSlotsKey; // (kept until the next squad screen)
	// (the loot screen's items do not change while it is open: looked up once, #79)
	if (Stage == STAGE_LOOT)
		LootKey = (Spike.HostPostMissionStage == STAGE_LOOT && Spike.HostLootKey != "") ? Spike.HostLootKey : HostLootKey();
	if (Stage == STAGE_LAUNCH)
		ArrivalKey = HostArrivalChoices();
	if (Stage != STAGE_GEOSCAPE && Stage != STAGE_DEPARTURE && Stage != STAGE_LAUNCH && Stage != STAGE_MISSION_READY)
		Spike.bSquadLaunched = false; // (the flight to the mission is over: back on the Avenger, a new squad screen, the next mission)
	if (Spike.HostPostMissionStage == STAGE_LAUNCH && Stage == STAGE_GEOSCAPE && Spike.bSquadLaunched)
	{
		// the host cancelled the mission on the Skyranger's arrival, or a mod keeps it for later: the players are free again
		Spike.bSquadLaunched = false;
		Spike.SquadMissionID = 0;
		class'UR_Log'.static.Add("PostMission: no mission started on the Skyranger's arrival");
	}
	if (Stage == Spike.HostPostMissionStage && SquadKey == Spike.HostSquadKey && SlotsKey == Spike.HostSquadSlotsKey && LootKey == Spike.HostLootKey
		&& ArrivalKey == Spike.HostArrivalKey && Spike.bSquadLaunched == Spike.HostSquadLaunchedSent && !bAlways)
		return;
	Spike.HostSquadLaunchedSent = Spike.bSquadLaunched;
	Spike.HostSquadKey = SquadKey;
	Spike.HostSquadSlotsKey = SlotsKey;
	Spike.HostLootKey = LootKey;
	Spike.HostArrivalKey = ArrivalKey;
	if (SquadKey != "")
		class'UR_Log'.static.Add("PostMission: the host's squad: " $ SquadKey);
	if (Stage != Spike.HostPostMissionStage)
		class'UR_Log'.static.Add("PostMission: the host's stage " $ Spike.HostPostMissionStage $ " -> " $ Stage);
	Spike.HostPostMissionStage = Stage;
	class'UR_Players'.static.AddInt(Stage, Params);
	class'UR_Players'.static.AddInt(`XCOMHISTORY.GetNumGameStates(), Params); // the client opens the screen once its history is there
	class'UR_Players'.static.AddString(SquadKey, Params); // the squad screen's squad: not in the history before the launch
	class'UR_Players'.static.AddString(LootKey, Params); // the loot screen's items: emptied in the history once it opened
	class'UR_Players'.static.AddInt(Spike.bSquadLaunched ? 1 : 0, Params); // the mission left with everyone ready: the players follow to the geoscape (UR_SquadReady)
	class'UR_Players'.static.AddString(SlotsKey, Params); // the squad screen's slots: how many, from the left to the right
	class'UR_Players'.static.AddString(ArrivalKey, Params); // the Skyranger's arrival: what the host can choose
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_POST_MISSION, Params);
}

/// Host: its squad screen's slots, "count|slots from the left to the right|each slot's player" (nothing: the game's order,
/// the even split).
static function string HostSlotsKey(UR_NetSpike Spike)
{
	local UISquadSelect Squad;

	Squad = UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	return (Squad != none ? Squad.SoldierSlotCount : 0) $ "|" $ class'UR_Ownership'.static.JoinSlots(Spike.SquadSlotOrder)
		$ "|" $ class'UR_Ownership'.static.JoinSlots(Spike.SquadOwners);
}

/// Host: the buttons of its Skyranger arrival screen, "|" between them (a mod may change what they do). A button the game
/// wrote itself has no text here: "1" or "2", its words are each player's (ArrivalText).
static function string HostArrivalChoices()
{
	local UISkyrangerArrives Arrival;

	Arrival = UISkyrangerArrives(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISkyrangerArrives'));
	if (Arrival == none || !Arrival.bIsInited || Arrival.Button1 == none || Arrival.Button2 == none)
		return "";
	return (Arrival.Button1.Text != "" ? Arrival.Button1.Text : "1")
		$ (Arrival.Button2.bIsVisible ? "|" $ (Arrival.Button2.Text != "" ? Arrival.Button2.Text : "2") : "");
}

/// Client: the host's choices on the Skyranger's arrival, "" if it is not there.
static function string ArrivalText(string Choices)
{
	local array<string> Parts;
	local string Text;
	local int Idx;

	ParseStringIntoArray(Choices, Parts, "|", true);
	for (Idx = 0; Idx < Parts.Length; ++Idx)
	{
		if (Parts[Idx] == "1")
			Parts[Idx] = class'UISkyrangerArrives'.default.m_strConfirmMission;
		else if (Parts[Idx] == "2")
			Parts[Idx] = class'UISkyrangerArrives'.default.m_strReturnToBase;
		Text $= (Idx > 0 ? " / " : "") $ Parts[Idx];
	}
	return Text != "" ? Repl(class'UR_UIWaitLaunch'.default.m_strArrival, "%CHOICES", Text) : "";
}

/// Client: the slots of the host's squad screen (HostSlotsKey).
static function ReadSlotsKey(UR_NetSpike Spike, string SlotsKey)
{
	local array<string> Parts;

	ParseStringIntoArray(SlotsKey, Parts, "|", false);
	Spike.ClientSquadSlots = Parts.Length > 0 ? int(Parts[0]) : 0;
	ReadSlotList(Parts.Length > 1 ? Parts[1] : "", Spike.SquadSlotOrder);
	ReadSlotList(Parts.Length > 2 ? Parts[2] : "", Spike.SquadOwners);
}

/// The reverse of UR_Ownership.JoinSlots.
static function ReadSlotList(string Text, out array<int> Slots)
{
	local array<string> Parts;
	local int Idx;

	Slots.Length = 0;
	ParseStringIntoArray(Text, Parts, ",", true);
	for (Idx = 0; Idx < Parts.Length; ++Idx)
		Slots.AddItem(int(Parts[Idx]));
}

/// Host: the items of its loot screen (ObjectIDs, "," between them): XComHQ.LootRecovered, emptied right after the screen
/// opened (measured: 0 left, 2 entries shown): the last version of the HQ that had them.
static function string HostLootKey()
{
	local XComGameState_HeadquartersXCom HQ;
	local string Key;
	local int Idx, Guard;

	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	while (HQ != none && HQ.LootRecovered.Length == 0 && Guard++ < 100)
		HQ = XComGameState_HeadquartersXCom(HQ.GetPreviousVersion());
	if (HQ == none)
		return "";
	for (Idx = 0; Idx < HQ.LootRecovered.Length; ++Idx)
		Key $= (Idx > 0 ? "," : "") $ HQ.LootRecovered[Idx].ObjectID;
	return Key;
}

/// Client: the loot screen with the host's items (its list is read when it opens, from our HQ: put the items there for
/// the moment, then as it was).
static function OpenLootScreen(XComHQPresentationLayer Pres, string LootKey)
{
	local XComGameState_HeadquartersXCom HQ;
	local array<StateObjectReference> Saved;
	local array<string> Parts;
	local StateObjectReference ItemRef;
	local int Idx;

	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Saved = HQ.LootRecovered;
	ParseStringIntoArray(LootKey, Parts, ",", true);
	HQ.LootRecovered.Length = 0;
	for (Idx = 0; Idx < Parts.Length; ++Idx)
	{
		ItemRef.ObjectID = int(Parts[Idx]);
		HQ.LootRecovered.AddItem(ItemRef);
	}
	Pres.UIInventory_LootRecovered();
	HQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	HQ.LootRecovered = Saved;
}

/// Host: the squad of its squad screen (ObjectIDs, "," between them, 0 for an empty slot). The screen works on a pending
/// game state (UISquadSelect.CreatePendingStates), submitted at the launch: the history has the previous squad.
static function string HostSquadKey()
{
	local UISquadSelect Squad;
	local string Key;
	local int Idx;

	Squad = UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	if (Squad == none || Squad.XComHQ == none)
		return "";
	for (Idx = 0; Idx < Squad.XComHQ.Squad.Length; ++Idx)
		Key $= (Idx > 0 ? "," : "") $ Squad.XComHQ.Squad[Idx].ObjectID;
	return Key;
}

/// Host: its geoscape clock to the clients (their geoscape stays paused: one time, the host's), when it changed, at
/// most every TIME_SEND_INTERVAL.
static function HostTimeTick(UR_NetSpike Spike, bool bOnGeoscape)
{
	local array<byte> Params;
	local string Key;
	local float Now;

	if (!bOnGeoscape || `STRATEGYRULES == none)
		return;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	Key = `STRATEGYRULES.GameTime.m_iYear $ "-" $ `STRATEGYRULES.GameTime.m_iMonth $ "-" $ `STRATEGYRULES.GameTime.m_iDay $ " " $ int(`STRATEGYRULES.GameTime.m_fTime);
	if (Key == Spike.HostTimeKey || Now - Spike.HostTimeSentAt < TIME_SEND_INTERVAL)
		return;
	Spike.HostTimeKey = Key;
	Spike.HostTimeSentAt = Now;
	class'UR_Players'.static.AddInt(`STRATEGYRULES.GameTime.m_iYear, Params);
	class'UR_Players'.static.AddInt(`STRATEGYRULES.GameTime.m_iMonth, Params);
	class'UR_Players'.static.AddInt(`STRATEGYRULES.GameTime.m_iDay, Params);
	class'UR_Players'.static.AddInt(int(`STRATEGYRULES.GameTime.m_fTime), Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_GEOSCAPE_TIME, Params);
}

/// Client: the host's geoscape clock.
static function OnReceiveTime(array<byte> Params)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Spike.ClientHostTime.m_iYear = class'UR_Players'.static.GetInt(Params);
	Spike.ClientHostTime.m_iMonth = class'UR_Players'.static.GetInt(Params);
	Spike.ClientHostTime.m_iDay = class'UR_Players'.static.GetInt(Params);
	Spike.ClientHostTime.m_fTime = class'UR_Players'.static.GetInt(Params);
	Spike.bClientHostTime = true;
	++Spike.NumHostTimes;
}

/// Client: our geoscape never runs its own time (its clock, its alien AI and calendar are the host's: measured, a client
/// let the time run and the clocks parted); the host's clock shown.
static function ClientTimeTick(UR_NetSpike Spike)
{
	local XGGeoscape Geoscape;

	if (`GAME == none)
		return;
	Geoscape = `GAME.GetGeoscape();
	if (Geoscape == none)
		return;
	Geoscape.m_fTimeScale = 0; // paused
	if (!Spike.bClientHostTime || (Geoscape.m_kDateTime.m_iYear == Spike.ClientHostTime.m_iYear && Geoscape.m_kDateTime.m_iMonth == Spike.ClientHostTime.m_iMonth
		&& Geoscape.m_kDateTime.m_iDay == Spike.ClientHostTime.m_iDay && int(Geoscape.m_kDateTime.m_fTime) == int(Spike.ClientHostTime.m_fTime)))
		return;
	Geoscape.m_kDateTime = Spike.ClientHostTime;
	`STRATEGYRULES.GameTime = Spike.ClientHostTime;
	if (`EARTH != none)
		`EARTH.SetTime(Spike.ClientHostTime);
	// the clock at the top (UIEventQueue): redrawn by the game only when its geoscape's time runs (never here; measured:
	// stuck while the host was on the geoscape and we were not)
	if (`HQPRES != none && `HQPRES.m_kAvengerHUD != none && `HQPRES.m_kAvengerHUD.EventQueue != none)
		`HQPRES.m_kAvengerHUD.EventQueue.RefreshDateTime();
}

/// Client: the host's stage.
static function OnReceive(array<byte> Params)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Spike.ClientPostMissionTarget = class'UR_Players'.static.GetInt(Params);
	Spike.ClientPostMissionFrames = class'UR_Players'.static.GetInt(Params);
	Spike.ClientSquadKey = class'UR_Players'.static.GetString(Params);
	Spike.ClientLootKey = class'UR_Players'.static.GetString(Params);
	Spike.ClientSquadLaunched = class'UR_Players'.static.GetInt(Params) != 0;
	ReadSlotsKey(Spike, class'UR_Players'.static.GetString(Params));
	Spike.ClientArrivalKey = class'UR_Players'.static.GetString(Params);
	// The host's way to the mission (2.0 #7): launched, until it cancels (back to a screen of the Avenger). Once it confirms on
	// the Skyranger's arrival its screens go (stage none) and the launch flag with them: the mission still comes.
	if (Spike.ClientSquadLaunched)
		Spike.bClientMissionComing = true;
	else if (Spike.ClientPostMissionTarget != STAGE_NONE)
		Spike.bClientMissionComing = false;
	if (UR_UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect')) != none && Spike.bIsStrategyClient)
		UR_UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect')).UpdateData(false); // the host changed its squad
	class'UR_Log'.static.Add("PostMission: the host is at stage " $ Spike.ClientPostMissionTarget);
}

/// Client on the host's Avenger (UR_StrategyMarker): follow the host's stage once the Avenger is up.
static function ClientTick()
{
	local UR_NetSpike Spike;
	local XComHQPresentationLayer Pres;
	local UR_UIAfterAction AfterAction;
	local UIInventory_LootRecovered Loot;
	local UISquadSelect Squad;
	local UR_UIWaitLaunch WaitLaunch;
	local int Target, Shown;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Pres = `HQPRES;
	// Where the players are: also while the camera moves (the way to the geoscape: seconds, playtest 7)
	if (Spike != none && Spike.bIsStrategyClient && Pres != none && Pres.ScreenStack != none && Pres.Get2DMovie().bIsInited
		&& class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds >= class'UR_StrategyClientListener'.const.START_DELAY)
		class'UR_PlayerPlaces'.static.ClientTick(Spike);
	if (Spike == none || !Spike.bIsStrategyClient || Pres == none || Pres.ScreenStack == none || Pres.IsBusy()
		|| Pres.ScreenStack.GetScreen(class'UIAvengerHUD') == none
		|| class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds < class'UR_StrategyClientListener'.const.START_DELAY)
		return;
	AfterAction = UR_UIAfterAction(Pres.ScreenStack.GetFirstInstanceOf(class'UIAfterAction'));
	Loot = UIInventory_LootRecovered(Pres.ScreenStack.GetFirstInstanceOf(class'UIInventory_LootRecovered'));
	Squad = UISquadSelect(Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	ClientTimeTick(Spike);
	class'UR_Intents'.static.ClientTick(Spike);
	class'UR_GeoscapeSync'.static.ClientTick(Spike, Pres);
	// (the geoscape: the client goes and leaves when it wants, to look: rule of 2026-12-05, UR_GeoscapeSync)
	// The mission left with everyone ready (UR_SquadReady): we follow the host to the geoscape (its flight).
	if (Spike.ClientSquadLaunched && (Spike.ClientPostMissionTarget == STAGE_GEOSCAPE || Spike.ClientPostMissionTarget == STAGE_LAUNCH) && Pres.StrategyMap2D == none
		&& class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - Spike.ClientFollowTime > 5.0)
	{
		Spike.ClientFollowTime = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
		class'UR_Log'.static.Add("PostMission: the mission left, we follow the host to the geoscape");
		class'UR_GeoscapeSync'.static.Join();
	}
	// The mission launched, the host flies to it and confirms it on the Skyranger's arrival: nothing to do here meanwhile
	// (playtest 6), a screen takes every key on our geoscape; it goes when the host cancels or the mission loads.
	WaitLaunch = UR_UIWaitLaunch(Pres.ScreenStack.GetFirstInstanceOf(class'UR_UIWaitLaunch'));
	if (Spike.ClientSquadLaunched && (Spike.ClientPostMissionTarget == STAGE_GEOSCAPE || Spike.ClientPostMissionTarget == STAGE_LAUNCH)
		&& Pres.StrategyMap2D != none && WaitLaunch == none
		&& (Pres.ScreenStack.GetCurrentScreen() == Pres.StrategyMap2D || UIMission(Pres.ScreenStack.GetCurrentScreen()) != none)) // (the final mission's window opens by itself there)
	{
		class'UR_Log'.static.Add("PostMission: on the geoscape until the host launches the mission, nothing to do here");
		Pres.ScreenStack.Push(Pres.Spawn(class'UR_UIWaitLaunch', Pres));
	}
	else if (WaitLaunch != none && !Spike.ClientSquadLaunched)
	{
		class'UR_Log'.static.Add("PostMission: the host started no mission, free again");
		WaitLaunch.CloseScreen();
	}
	else if (WaitLaunch != none)
	{
		WaitLaunch.ShowArrival(ArrivalText(Spike.ClientArrivalKey));
	}
	// The screens build their navigation help again and again (the line-up's animation): keep Continue greyed.
	// (only while it is on top: the loot screen over it has its own Continue, the player's: playtest 4)
	if (AfterAction != none && Pres.ScreenStack.GetCurrentScreen() == AfterAction)
		GreyContinue();
	else if (Loot != none && Pres.ScreenStack.GetCurrentScreen() == Loot && Pres.m_kAvengerHUD.NavHelp.ContinueButton != none
		&& Pres.m_kAvengerHUD.NavHelp.ContinueButton.IsDisabled)
		Pres.m_kAvengerHUD.NavHelp.ContinueButton.SetDisabled(false); // (greyed for the after-action under it)
	// The host's squad on its squad screen (step 5), shown again when a history of the host replaced it.
	if (UR_UISquadSelect(Squad) != none && Squad.bIsInited && Spike.ClientSquadKey != "" && !UR_UISquadSelect(Squad).ShowsHostSquad()
		&& class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - Spike.ClientSquadShownTime > 1.0)
	{
		Spike.ClientSquadShownTime = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds; // (rebuilds the pawns: at most once a second)
		++Spike.NumClientSquadRebuilds;
		Squad.UpdateData(false);
	}
	class'UR_MissionReady'.static.ClientTick(Spike, Pres);
	Target = Spike.ClientPostMissionTarget;
	Shown = Spike.ClientPostMissionShown;
	if (Target == Shown)
		return;
	// The mission launched (UR_SquadReady): the same departure here (the soldiers board the Skyranger, playtest 4: the
	// client went straight to the geoscape and waited for the host's animation); its geoscape when the host's comes. (Before the
	// history's wait below: the departure needs nothing of it.)
	if (Target == STAGE_DEPARTURE && Shown == STAGE_SQUAD && UR_UISquadSelect(Squad) != none && Squad.bIsVisible)
	{
		class'UR_Log'.static.Add("PostMission: the host's soldiers board the Skyranger, ours too");
		UR_UISquadSelect(Squad).DepartLikeHost();
		Spike.ClientPostMissionShown = Target;
		return;
	}
	// The host's stage comes before the history it goes with (measured: the squad screen opened here on the previous
	// mission, its squad not filled yet): open the screens once our history is as far as the host's was.
	if (Target != STAGE_NONE && `XCOMHISTORY.GetNumGameStates() < Spike.ClientPostMissionFrames)
		return;
	// The squad screen (step 5): opened while the host is on it, closed when the host leaves it.
	if ((Shown == STAGE_SQUAD || Shown == STAGE_DEPARTURE) && Squad != none && (Squad.bIsVisible || Shown == STAGE_DEPARTURE))
	{
		class'UR_Log'.static.Add("PostMission: the host left its squad screen, closed here");
		if (UR_UISquadSelect(Squad) != none)
			UR_UISquadSelect(Squad).bClosedByHost = true;
		Squad.CloseScreen();
	}
	if (Target == STAGE_GEOSCAPE)
	{
		// not taken there: the player goes when it wants (UR_GeoscapeSync: a line tells it)
		class'UR_Log'.static.Add("PostMission: the host is on the geoscape");
	}
	else 	if (Target == STAGE_SQUAD)
	{
		if (Squad == none)
		{
			class'UR_Log'.static.Add("PostMission: the host's squad screen, opened here");
			Pres.ScreenStack.Push(Pres.Spawn(class'UR_UISquadSelect', Pres)); // as XComHQPresentationLayer.UISquadSelect, with our class
		}
	}
	else if (Target == STAGE_AFTER_ACTION && Shown == STAGE_NONE)
	{
		class'UR_Log'.static.Add("PostMission: the host's after-action screen, opened here");
		Pres.ScreenStack.Push(Pres.Spawn(class'UR_UIAfterAction', Pres)); // as XComHQPresentationLayer.UIAfterAction, with our class
		`XSTRATEGYSOUNDMGR.PlayAfterActionMusic();
	}
	else if (Target == STAGE_LOOT)
	{
		if (AfterAction != none)
			AfterAction.CloseLikeHost();
		if (Loot == none)
		{
			class'UR_Log'.static.Add("PostMission: the host's loot screen, opened here (items " $ Spike.ClientLootKey $ ")");
			OpenLootScreen(Pres, Spike.ClientLootKey);
		}
	}
	else if (Target == STAGE_NONE && (Shown == STAGE_AFTER_ACTION || Shown == STAGE_LOOT))
	{
		class'UR_Log'.static.Add("PostMission: the host is back on the Avenger, the screens of the return close here");
		if (AfterAction != none)
			AfterAction.CloseLikeHost();
		// The loot screen: an overlay, closed by the player when it wants (rule of playtest 3; its own closing ends the
		// return: ExitPostMissionSequence, its game states blocked here).
		if (Loot == none && Shown == STAGE_AFTER_ACTION)
			ExitLikeHost(Pres);
	}
	Spike.ClientPostMissionShown = Target;
}
/// Client: the Avenger HUD's Continue button (UR_UIAfterAction, UR_UIInventory_LootRecovered) greyed.
static function GreyContinue()
{
	local XComHQPresentationLayer Pres;

	Pres = `HQPRES;
	if (Pres != none && Pres.m_kAvengerHUD != none && Pres.m_kAvengerHUD.NavHelp != none && Pres.m_kAvengerHUD.NavHelp.ContinueButton != none)
		Pres.m_kAvengerHUD.NavHelp.ContinueButton.SetDisabled(true, class'UR_StrategyClientListener'.default.m_strHostOnly);
}

/// The visible part of XComHQPresentationLayer.ExitPostMissionSequence (its game states are the host's).
static function ExitLikeHost(XComHQPresentationLayer Pres)
{
	`XCOMGRI.DoRemoteEvent('PostMissionDone');
	`GAME.GetGeoscape().m_kBase.SetPostMissionSequenceVisibility(false);
	`XSTRATEGYSOUNDMGR.PlayBaseViewMusic();
	Pres.ClearToFacilityMainMenu();
}
