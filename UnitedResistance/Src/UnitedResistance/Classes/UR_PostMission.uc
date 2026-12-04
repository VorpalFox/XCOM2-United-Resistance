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

const CMD_POST_MISSION = "UR_PostMission"; // H -> C (all): int stage, int the host's history size then, string squad (HostSquadKey), string loot (HostLootKey)
const STAGE_NONE = 0;
const STAGE_AFTER_ACTION = 1;
const STAGE_LOOT = 2;
const STAGE_SQUAD = 3;         // the squad screen (level 3, step 5, UR_UISquadSelect)

/// The host's stage, from its screens (GetFirstInstanceOf: the screens are our subclasses, GetScreen wants the exact class).
static function int HostStage()
{
	local XComHQPresentationLayer Pres;

	Pres = `HQPRES;
	if (Pres == none || Pres.ScreenStack == none)
		return STAGE_NONE;
	if (Pres.ScreenStack.GetFirstInstanceOf(class'UIAfterAction') != none)
		return STAGE_AFTER_ACTION;
	if (Pres.ScreenStack.GetFirstInstanceOf(class'UIInventory_LootRecovered') != none)
		return STAGE_LOOT;
	// (not bIsVisible: it hides for a moment during the walk-up of the squad; bLaunched: hidden, the mission goes)
	if (Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect') != none && !UISquadSelect(Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect')).bLaunched)
		return STAGE_SQUAD;
	return STAGE_NONE;
}

/// Host, on the Avenger (UR_NetSpike.HostStrategyTick): the stage changed, or bAlways (a share): to every client.
static function HostTick(bool bAlways)
{
	local UR_NetSpike Spike;
	local array<byte> Params;
	local int Stage;
	local string SquadKey, LootKey;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Stage = HostStage();
	SquadKey = Stage == STAGE_SQUAD ? HostSquadKey() : "";
	LootKey = Stage == STAGE_LOOT ? HostLootKey() : "";
	if (Stage == Spike.HostPostMissionStage && SquadKey == Spike.HostSquadKey && LootKey == Spike.HostLootKey && !bAlways)
		return;
	Spike.HostSquadKey = SquadKey;
	Spike.HostLootKey = LootKey;
	if (SquadKey != "")
		`log("PostMission: the host's squad: " $ SquadKey,, 'UnitedResistance');
	if (Stage != Spike.HostPostMissionStage)
		`log("PostMission: the host's stage " $ Spike.HostPostMissionStage $ " -> " $ Stage,, 'UnitedResistance');
	Spike.HostPostMissionStage = Stage;
	class'UR_Players'.static.AddInt(Stage, Params);
	class'UR_Players'.static.AddInt(`XCOMHISTORY.GetNumGameStates(), Params); // the client opens the screen once its history is there
	class'UR_Players'.static.AddString(SquadKey, Params); // the squad screen's squad: not in the history before the launch
	class'UR_Players'.static.AddString(LootKey, Params); // the loot screen's items: emptied in the history once it opened
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_POST_MISSION, Params);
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

/// Client: the host's stage.
static function OnReceive(array<byte> Params)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Spike.ClientPostMissionTarget = class'UR_Players'.static.GetInt(Params);
	Spike.ClientPostMissionFrames = class'UR_Players'.static.GetInt(Params);
	Spike.ClientSquadKey = class'UR_Players'.static.GetString(Params);
	Spike.ClientLootKey = class'UR_Players'.static.GetString(Params);
	if (UR_UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect')) != none && Spike.bIsStrategyClient)
		UR_UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect')).UpdateData(false); // the host changed its squad
	`log("PostMission: the host is at stage " $ Spike.ClientPostMissionTarget,, 'UnitedResistance');
}

/// Client on the host's Avenger (UR_StrategyMarker): follow the host's stage once the Avenger is up.
static function ClientTick()
{
	local UR_NetSpike Spike;
	local XComHQPresentationLayer Pres;
	local UR_UIAfterAction AfterAction;
	local UIInventory_LootRecovered Loot;
	local UISquadSelect Squad;
	local int Target, Shown;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Pres = `HQPRES;
	if (Spike == none || !Spike.bIsStrategyClient || Pres == none || Pres.ScreenStack == none || Pres.IsBusy()
		|| Pres.ScreenStack.GetScreen(class'UIAvengerHUD') == none
		|| class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds < class'UR_StrategyClientListener'.const.START_DELAY)
		return;
	AfterAction = UR_UIAfterAction(Pres.ScreenStack.GetFirstInstanceOf(class'UIAfterAction'));
	Loot = UIInventory_LootRecovered(Pres.ScreenStack.GetFirstInstanceOf(class'UIInventory_LootRecovered'));
	Squad = UISquadSelect(Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
	// The screens build their navigation help again and again (the line-up's animation): keep Continue greyed.
	if (AfterAction != none)
		GreyContinue();
	// The host's squad on its squad screen (step 5), shown again when a history of the host replaced it.
	if (UR_UISquadSelect(Squad) != none && Squad.bIsInited && Spike.ClientSquadKey != "" && !UR_UISquadSelect(Squad).ShowsHostSquad()
		&& class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - Spike.ClientSquadShownTime > 1.0)
	{
		Spike.ClientSquadShownTime = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds; // (rebuilds the pawns: at most once a second)
		Squad.UpdateData(false);
	}
	Target = Spike.ClientPostMissionTarget;
	Shown = Spike.ClientPostMissionShown;
	if (Target == Shown)
		return;
	// The host's stage comes before the history it goes with (measured: the squad screen opened here on the previous
	// mission, its squad not filled yet): open the screens once our history is as far as the host's was.
	if (Target != STAGE_NONE && `XCOMHISTORY.GetNumGameStates() < Spike.ClientPostMissionFrames)
		return;
	// The squad screen (step 5): opened while the host is on it, closed when the host leaves it.
	if (Shown == STAGE_SQUAD && Squad != none && Squad.bIsVisible)
	{
		`log("PostMission: the host left its squad screen, closed here",, 'UnitedResistance');
		Squad.CloseScreen();
	}
	if (Target == STAGE_SQUAD)
	{
		if (Squad == none)
		{
			`log("PostMission: the host's squad screen, opened here",, 'UnitedResistance');
			Pres.ScreenStack.Push(Pres.Spawn(class'UR_UISquadSelect', Pres)); // as XComHQPresentationLayer.UISquadSelect, with our class
		}
	}
	else if (Target == STAGE_AFTER_ACTION && Shown == STAGE_NONE)
	{
		`log("PostMission: the host's after-action screen, opened here",, 'UnitedResistance');
		Pres.ScreenStack.Push(Pres.Spawn(class'UR_UIAfterAction', Pres)); // as XComHQPresentationLayer.UIAfterAction, with our class
		`XSTRATEGYSOUNDMGR.PlayAfterActionMusic();
	}
	else if (Target == STAGE_LOOT)
	{
		if (AfterAction != none)
			AfterAction.CloseLikeHost();
		if (Loot == none)
		{
			`log("PostMission: the host's loot screen, opened here (items " $ Spike.ClientLootKey $ ")",, 'UnitedResistance');
			OpenLootScreen(Pres, Spike.ClientLootKey);
		}
	}
	else if (Target == STAGE_NONE && (Shown == STAGE_AFTER_ACTION || Shown == STAGE_LOOT))
	{
		`log("PostMission: the host is back on the Avenger, the screens of the return close here",, 'UnitedResistance');
		if (AfterAction != none)
			AfterAction.CloseLikeHost();
		// The loot screen: its own closing ends the return (ExitPostMissionSequence; its game states are blocked here).
		if (Loot != none)
			Loot.CloseScreen();
		else if (Shown == STAGE_AFTER_ACTION)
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
