//---------------------------------------------------------------------------------------
//  FILE:    UR_UIHackingScreen.uc
//  PURPOSE: Replaces UIHackingScreen (ModClassOverrides). Hacking is a two-step ability: the Hack
//           ability's visualization (X2Action_Hack) opens this screen and waits; the player picks a
//           reward and the screen submits the FinalizeHack ability, whose rule reads the choice
//           directly on this screen (X2HackRewardTemplateManager.AcquireHackRewards).
//
//           In a co-op session the screen opens on both machines. Modes (decided at InitScreen):
//           - Normal: no session, or the host hacking with its own soldier. Unchanged.
//           - ClientOwn: client, hack started by this client. The player chooses; the choice is sent
//             to the host (UR_HackChoice) instead of submitting FinalizeHack locally; the screen then
//             waits for the host's FinalizeHack frame and displays the host's real result.
//           - ClientSpectator: client, hack started by the host. No input, no local submission (the
//             replay behaviour would auto-submit FinalizeHack, which the client ruleset would forward
//             to the host!): wait for the host's result, display it, close.
//           - HostRemote: host, hack started by the client. The host's input is ignored; when the
//             client's choice arrives, the screen applies it and runs the normal InitiateHack (the
//             FinalizeHack rule reads the choice here), then closes by itself.
//---------------------------------------------------------------------------------------

class UR_UIHackingScreen extends UIHackingScreen;

enum EURHackMode
{
	eURHack_Normal,
	eURHack_ClientOwn,
	eURHack_ClientSpectator,
	eURHack_HostRemote,
};

const RESULT_POLL_INTERVAL = 0.25;
const HOST_CLOSE_DELAY = 2.0;
const SPECTATOR_CLOSE_DELAY = 2.5;

var EURHackMode CoopMode;
var bool bChoiceSent;        // ClientOwn: choice sent, waiting for the host's result
var bool bResultShown;
var int StartHistoryIndex;   // history index when the screen opened: the result frame comes after it
var int CheckedHistoryIndex; // PollHostResult: the frames up to this one already looked at (#79)

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UR_NetSpike Spike;

	super.InitScreen(InitController, InitMovie, InitName);
	// #111: the Specialists around add to the hack (shown, and rolled: the FinalizeHack rule reads this screen)
	HackOffense += class'UR_HackAssist'.static.AssistBonus(UnitState, HackTargetObject);
	class'UR_AbilityRules'.static.KeepOtherModRule(FinalizeHackAbility.GetMyTemplateName());

	StartHistoryIndex = `XCOMHISTORY.GetCurrentHistoryIndex();
	CheckedHistoryIndex = StartHistoryIndex;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	CoopMode = eURHack_Normal;
	if (class'UR_Session'.static.IsCoopClientActive())
		CoopMode = (Spike != none && Spike.PendingClientHackUnitID == UnitState.ObjectID) ? eURHack_ClientOwn : eURHack_ClientSpectator;
	else if (class'UR_Session'.static.IsCoopHostActive() && Spike != none && Spike.PendingRemoteHackUnitID == UnitState.ObjectID)
		CoopMode = eURHack_HostRemote;
	class'UR_Log'.static.Add("HackingScreen: " $ UnitState.GetFullName() $ " hacks, co-op mode " $ CoopMode);

	if (CoopMode == eURHack_ClientSpectator)
		SetTimer(RESULT_POLL_INTERVAL, true, nameof(PollHostResult));
	else if (CoopMode == eURHack_HostRemote && Spike.PendingRemoteHackOption > 0)
		SetTimer(1.0, false, nameof(ApplyPendingRemoteChoice)); // the choice arrived before the screen opened
}

function ApplyPendingRemoteChoice()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none && Spike.PendingRemoteHackOption > 0)
		ApplyRemoteChoice(Spike.PendingRemoteHackOption);
}

/// Flash screen ready: the player who does not hack sees no hack button (like the cancel button, CanCancel).
simulated function OnInit()
{
	super.OnInit();
	if (CoopMode == eURHack_ClientSpectator || CoopMode == eURHack_HostRemote)
	{
		AS_LocalizeButton("");
		MC.ChildSetBool("hackButton", "_visible", false);
	}
}

simulated function bool CanCancel()
{
	if (CoopMode == eURHack_ClientOwn)
		return !m_SkullJacking && !m_SkullMining; // the client is in replay, but this hack is its own
	if (CoopMode == eURHack_ClientSpectator || CoopMode == eURHack_HostRemote)
		return false;
	return super.CanCancel();
}

/// In replay (the client) the base screen starts the hack by itself after the intro: never on a co-op client.
simulated function StartScaryComputerLoopAkEvent()
{
	if (CoopMode == eURHack_ClientOwn || CoopMode == eURHack_ClientSpectator)
	{
		`Pres.SetHackUIBusy(true);
		WorldInfo.PlayAkEvent(AkEvent'SoundTacticalUI_Hacking.Scary_Computer_Loop');
		return;
	}
	super.StartScaryComputerLoopAkEvent();
}

function InitiateHack()
{
	if (CoopMode == eURHack_ClientOwn)
	{
		if (bChoiceSent)
			return;
		bChoiceSent = true;
		m_hackStarted = true;
		class'UR_Actions'.static.SendHackChoice(UnitState.ObjectID, SelectedHackRewardOption);
		SetTimer(RESULT_POLL_INTERVAL, true, nameof(PollHostResult));
		return;
	}
	if (CoopMode == eURHack_ClientSpectator)
		return;
	super.InitiateHack();
}

simulated function bool OnCancel(optional string arg = "")
{
	if (CoopMode == eURHack_ClientOwn)
	{
		if (m_hackStarted)
			return true;
		class'UR_Actions'.static.SendHackCancel(UnitState.ObjectID);
		ClearTimer('StartScaryComputerLoopAkEvent');
		WorldInfo.PlayAkEvent(AkEvent'SoundTacticalUI_Hacking.Stop_Hacking_All');
		HackEnded();
		return true;
	}
	if (CoopMode == eURHack_ClientSpectator)
		return true;
	return super.OnCancel(arg);
}

simulated function OnMouseEvent(int cmd, array<string> args)
{
	if (CoopMode == eURHack_ClientSpectator || CoopMode == eURHack_HostRemote)
		return; // not this player's hack
	super.OnMouseEvent(cmd, args);
}

simulated function bool OnUnrealCommand(int ucmd, int ActionMask)
{
	if (CoopMode == eURHack_ClientSpectator || CoopMode == eURHack_HostRemote)
		return true; // not this player's hack: consume everything
	if (CoopMode == eURHack_ClientOwn && bChoiceSent && !bResultShown)
		return true; // waiting for the host
	return super.OnUnrealCommand(ucmd, ActionMask);
}

simulated function OnCommand(string cmd, string arg)
{
	if (cmd == "HackEnded")
	{
		WorldInfo.PlayAkEvent(AkEvent'SoundTacticalUI_Hacking.Stop_Hack_Bar_Fill');
		switch (CoopMode)
		{
		case eURHack_ClientOwn:
			bWaitingForInput = true; // like solo: the player closes it
			return;
		case eURHack_ClientSpectator:
			SetTimer(SPECTATOR_CLOSE_DELAY, false, nameof(HackEnded));
			return;
		case eURHack_HostRemote:
			SetTimer(HOST_CLOSE_DELAY, false, nameof(HackEnded));
			return;
		}
	}
	super.OnCommand(cmd, arg);
}

/// The screen closes (result seen, canceled here or by the host): our hack is no longer pending.
function HackEnded()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (CoopMode == eURHack_ClientOwn && Spike != none && Spike.PendingClientHackUnitID == UnitState.ObjectID)
		Spike.PendingClientHackUnitID = 0;
	super.HackEnded();
}

//---------------------------------------------------------------------------------------
// Host: the client's choice
//---------------------------------------------------------------------------------------

/// Host, from UR_NetSpike (UR_HackChoice): the open screen of that unit applies the client's choice.
static function bool HostApplyClientChoice(int UnitID, int Option)
{
	local UR_UIHackingScreen OpenScreen;

	OpenScreen = FindOpenScreen();
	if (OpenScreen == none || OpenScreen.CoopMode != eURHack_HostRemote || OpenScreen.UnitState.ObjectID != UnitID)
		return false; // not open yet: UR_NetSpike keeps the choice, InitScreen applies it
	OpenScreen.ApplyRemoteChoice(Option);
	return true;
}

/// Host, from UR_NetSpike (UR_HackCancel).
static function bool HostApplyClientCancel(int UnitID)
{
	local UR_UIHackingScreen OpenScreen;

	OpenScreen = FindOpenScreen();
	if (OpenScreen == none || OpenScreen.CoopMode != eURHack_HostRemote || OpenScreen.UnitState.ObjectID != UnitID || OpenScreen.m_hackStarted)
		return false;
	OpenScreen.ClearRemoteHack();
	OpenScreen.CoopMode = eURHack_Normal; // run the base cancel
	return OpenScreen.OnCancel();
}

function ApplyRemoteChoice(int Option)
{
	if (m_hackStarted)
		return;
	class'UR_Log'.static.Add("HackingScreen: host applies the client's choice: reward option " $ Option);
	ClearRemoteHack();
	SelectedHackRewardOption = Option;
	RefreshPreviewState();
	super.InitiateHack(); // submits FinalizeHack here, the rule reads SelectedHackRewardOption on this screen
}

function ClearRemoteHack()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none)
	{
		Spike.PendingRemoteHackUnitID = 0;
		Spike.PendingRemoteHackOption = 0;
	}
}

static function UR_UIHackingScreen FindOpenScreen()
{
	local XComPresentationLayer Pres;

	Pres = XComPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres);
	// GetScreen only matches the exact class: GetFirstInstanceOf also matches this subclass.
	return Pres != none ? UR_UIHackingScreen(Pres.ScreenStack.GetFirstInstanceOf(class'UIHackingScreen')) : none;
}

//---------------------------------------------------------------------------------------
// Client: the host's result
//---------------------------------------------------------------------------------------

/// Timer: look for the host's FinalizeHack (result) or CancelHack frame for this unit.
function PollHostResult()
{
	local XComGameStateHistory History;
	local XComGameStateContext_Ability AbilityContext;
	local XComGameState GameState;
	local int Idx;

	History = `XCOMHISTORY;
	for (Idx = CheckedHistoryIndex + 1; Idx <= History.GetCurrentHistoryIndex(); ++Idx)
	{
		CheckedHistoryIndex = Idx;
		GameState = History.GetGameStateFromHistory(Idx);
		AbilityContext = GameState != none ? XComGameStateContext_Ability(GameState.GetContext()) : none;
		if (AbilityContext == none || AbilityContext.InputContext.SourceObject.ObjectID != UnitState.ObjectID)
			continue;
		if (AbilityContext.InputContext.AbilityRef.ObjectID == FinalizeHackAbility.ObjectID)
		{
			ClearTimer(nameof(PollHostResult));
			ShowHostResult(AbilityContext);
			return;
		}
		if (AbilityContext.InputContext.AbilityRef.ObjectID == CancelHackAbility.ObjectID)
		{
			ClearTimer(nameof(PollHostResult));
			class'UR_Log'.static.Add("HackingScreen: the host canceled the hack");
			HackEnded();
			return;
		}
	}
}

/// Same display as the end of UIHackingScreen.InitiateHack, with the host's roll.
function ShowHostResult(XComGameStateContext_Ability FinalContext)
{
	local int RewardIndex, DisplayedScore, SelectedHackChance;
	local string FinalPressButtonToContinueStr;

	bResultShown = true;
	m_hackStarted = true;
	SelectedHackChance = GetHackChance(SelectedHackRewardOption);
	DisplayedScore = 100 - FinalContext.ResultContext.StatContestResult;
	if (FinalContext.ResultContext.StatContestResult < SelectedHackChance)
	{
		RewardIndex = SelectedHackRewardOption;
	}
	else
	{
		RewardIndex = 0;
		DisplayedScore = Max(DisplayedScore, Rand(100 - SelectedHackChance - 1));
	}
	class'UR_Log'.static.Add("HackingScreen: host result received, roll " $ FinalContext.ResultContext.StatContestResult $ " -> reward " $ RewardIndex);

	AS_SetMeterRolledScore(DisplayedScore);
	FinalPressButtonToContinueStr = Repl(HackCompleteConsoleAnyKeyToContinue, "%A", class 'UIUtilities_Input'.static.HTML(class 'UIUtilities_Input'.static.GetAdvanceButtonIcon(),,-6));
	if (RewardIndex < HackRewards.Length)
	{
		AS_UpdateHackComplete(
			HackRewards[RewardIndex].bBadThing ? HackFailedLabel : HackSuccessLabel,
			HackRewards[RewardIndex].GetFriendlyName(),
			HackRewards[RewardIndex].GetDescription(None),
			`ISCONTROLLERACTIVE ? FinalPressButtonToContinueStr : HackCompleteAnyKeyToContinue,
			RewardIndex);
	}
	AS_InitHack();
	WorldInfo.PlayAkEvent(AkEvent'SoundTacticalUI_Hacking.Do_The_Hack');
}
