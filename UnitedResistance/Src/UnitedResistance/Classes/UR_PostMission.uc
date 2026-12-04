//---------------------------------------------------------------------------------------
//  FILE:    UR_PostMission.uc
//  PURPOSE: Level 3: the screens of the return from a mission, on the clients too. The host's game shows them by itself
//           (XGGeoscape: XComHQ.bReturningFromMission): the after-action screen (the squad lined up, promotions,
//           UIAfterAction), then the loot (UIInventory_LootRecovered), then the Avenger. A client opens the Avenger like
//           a loaded save, which skips them: the host tells it where it is (CMD_POST_MISSION, stage), the client opens the
//           same screens and follows. Only the host moves on: on the client, Continue only shows "reserved to the host"
//           (UR_UIAfterAction, UR_UIInventory_LootRecovered); its own soldiers' promotions stay possible (armory).
//---------------------------------------------------------------------------------------

class UR_PostMission extends Object;

const CMD_POST_MISSION = "UR_PostMission"; // H -> C (all): int stage
const STAGE_NONE = 0;
const STAGE_AFTER_ACTION = 1;
const STAGE_LOOT = 2;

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
	return STAGE_NONE;
}

/// Host, on the Avenger (UR_NetSpike.HostStrategyTick): the stage changed, or bAlways (a share): to every client.
static function HostTick(bool bAlways)
{
	local UR_NetSpike Spike;
	local array<byte> Params;
	local int Stage;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Stage = HostStage();
	if (Stage == Spike.HostPostMissionStage && !bAlways)
		return;
	if (Stage != Spike.HostPostMissionStage)
		`log("PostMission: the host's stage " $ Spike.HostPostMissionStage $ " -> " $ Stage,, 'UnitedResistance');
	Spike.HostPostMissionStage = Stage;
	class'UR_Players'.static.AddInt(Stage, Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_POST_MISSION, Params);
}

/// Client: the host's stage.
static function OnReceive(array<byte> Params)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Spike.ClientPostMissionTarget = class'UR_Players'.static.GetInt(Params);
	`log("PostMission: the host is at stage " $ Spike.ClientPostMissionTarget,, 'UnitedResistance');
}

/// Client on the host's Avenger (UR_StrategyMarker): follow the host's stage once the Avenger is up.
static function ClientTick()
{
	local UR_NetSpike Spike;
	local XComHQPresentationLayer Pres;
	local UR_UIAfterAction AfterAction;
	local UR_UIInventory_LootRecovered Loot;
	local int Target;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Pres = `HQPRES;
	if (Spike == none || !Spike.bIsStrategyClient || Pres == none || Pres.ScreenStack == none || Pres.IsBusy()
		|| Pres.ScreenStack.GetScreen(class'UIAvengerHUD') == none
		|| class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds < class'UR_StrategyClientListener'.const.START_DELAY)
		return;
	AfterAction = UR_UIAfterAction(Pres.ScreenStack.GetFirstInstanceOf(class'UIAfterAction'));
	Loot = UR_UIInventory_LootRecovered(Pres.ScreenStack.GetFirstInstanceOf(class'UIInventory_LootRecovered'));
	// The screens build their navigation help again and again (the line-up's animation): keep Continue greyed.
	if (AfterAction != none || Loot != none)
		GreyContinue();
	Target = Spike.ClientPostMissionTarget;
	if (Target == Spike.ClientPostMissionShown)
		return;
	if (Target == STAGE_AFTER_ACTION && Spike.ClientPostMissionShown == STAGE_NONE)
	{
		`log("PostMission: the host's after-action screen, opened here",, 'UnitedResistance');
		Pres.UIAfterAction();
	}
	else if (Target == STAGE_LOOT)
	{
		if (AfterAction != none)
			AfterAction.CloseLikeHost();
		if (Loot == none)
		{
			`log("PostMission: the host's loot screen, opened here",, 'UnitedResistance');
			Pres.UIInventory_LootRecovered();
		}
	}
	else if (Target == STAGE_NONE)
	{
		`log("PostMission: the host is back on the Avenger, the screens of the return close here",, 'UnitedResistance');
		if (AfterAction != none)
			AfterAction.CloseLikeHost();
		if (Loot != none)
			Loot.CloseLikeHost();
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
