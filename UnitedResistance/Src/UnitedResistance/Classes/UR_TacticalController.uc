//---------------------------------------------------------------------------------------
//  FILE:    UR_TacticalController.uc
//  PURPOSE: Replaces XComTacticalController, the player controller of the solo game, i.e. the host's
//           (ModClassOverrides). Behaves exactly like the original, except during a co-op session on
//           the host (UR_Session.IsCoopHostActive):
//           - Visualizer_SelectUnit: work item 2, the host only selects its own XCOM soldiers (click,
//             Tab, the game's automatic selection: they all go through this function, and the unit
//             cycling just tries the next unit when it returns false).
//           - CheckForTutorialMoments: the "first time" help windows (Skirmisher, Reaper, Templar, target preview,
//             dazed, bonds...) of the solo game, kept in a session (the game shows them in solo only: audit S1). A
//             copy of the game's function, its test widened. The host also checks every XCOM soldier every 2 s (a
//             client's soldier is selected on the client): the window goes through the history, the players see it.
//           - Left_Mouse_Button_Press/Release: Alt + left click pings the place under the cursor (UR_Pings, #25).
//           The client's controller is UR_MPTacticalController (the MP game creates that subclass).
//---------------------------------------------------------------------------------------

class UR_TacticalController extends XComTacticalController;

var bool bPingClick; // the left button's press was a ping: its release is ours too

exec function Left_Mouse_Button_Press()
{
	bPingClick = class'UR_Pings'.static.TryPingAtCursor(self);
	if (!bPingClick)
		super.Left_Mouse_Button_Press();
}

exec function Left_Mouse_Button_Release()
{
	if (bPingClick)
	{
		bPingClick = false;
		return;
	}
	super.Left_Mouse_Button_Release();
}

simulated function bool Visualizer_SelectUnit(XComGameState_Unit SelectedUnit)
{
	if (SelectedUnit != none && SelectedUnit.GetTeam() == eTeam_XCom && class'UR_Session'.static.IsCoopHostActive()
		&& !class'UR_Ownership'.static.IsLocallyControlled(SelectedUnit.ObjectID))
	{
		return false;
	}
	// Diagnosis (a manual test saw the host select every soldier): the host selected a soldier of another player.
	if (SelectedUnit != none && SelectedUnit.ObjectID != ControllingUnit.ObjectID && class'UR_Session'.static.IsCoopSessionActive()
		&& class'UR_Ownership'.static.GetOwner(SelectedUnit.ObjectID) != class'UR_Players'.const.HOST_SLOT)
	{
		class'UR_Log'.static.Add("TacticalController: the host selects " $ SelectedUnit.GetFullName() $ " of "
			$ class'UR_Ownership'.static.OwnerName(class'UR_Ownership'.static.GetOwner(SelectedUnit.ObjectID))
			$ " (team " $ SelectedUnit.GetTeam() $ ", held for an absent player: " $ class'UR_Ownership'.static.IsHeldForAbsentPlayer(SelectedUnit.ObjectID) $ ")");
	}
	return super.Visualizer_SelectUnit(SelectedUnit);
}

/// Work item 3: during a co-op session, the host's End turn only ends the turn once the client is ready too.
simulated function bool PerformEndTurn(EPlayerEndTurnType eEndTurnType)
{
	// #24: pressed again while waiting for the others, the End turn is taken back
	if (eEndTurnType == ePlayerEndTurnType_PlayerInput && class'UR_Session'.static.IsCoopHostActive()
		&& class'UR_TurnSync'.static.CheckXComTurn() == "" && class'UR_TurnSync'.static.IsReadyThisTurn(class'UR_Players'.const.HOST_SLOT))
	{
		class'UR_TurnSync'.static.TakeBack(class'UR_Players'.const.HOST_SLOT);
		PlaySound(SoundCue'SoundUI.PositiveUISelctionCue', true, true);
		return true;
	}
	if (eEndTurnType == ePlayerEndTurnType_PlayerInput && class'UR_Session'.static.IsCoopHostActive()
		&& class'UR_TurnSync'.static.CheckXComTurn() == "" && !class'UR_TurnSync'.static.OnHostEndTurn())
	{
		PlaySound(SoundCue'SoundUI.PositiveUISelctionCue', true, true);
		return true; // waiting for the client
	}
	return super.PerformEndTurn(eEndTurnType);
}

/// Host: after the ownership table changed, do not keep a soldier of the client selected.
static function SelectOwnUnitIfNeeded()
{
	local XComTacticalController PC;
	local XComGameState_Unit CurrentUnit;
	local array<XComGameState_Unit> Units;
	local int Idx;

	PC = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none)
		return;
	CurrentUnit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(PC.ControllingUnit.ObjectID));
	if (CurrentUnit == none || class'UR_Ownership'.static.IsLocallyControlled(CurrentUnit.ObjectID))
		return;
	if (PC.Visualizer_SelectNextUnit())
		return;
	// None of the host's soldiers can act: one of them all the same (it cannot act), never the other player's, which
	// the host could otherwise still play (playtest of 2026-12-18: the last soldier given, then played by both)
	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		if (class'UR_Ownership'.static.IsLocallyControlled(Units[Idx].ObjectID) && PC.Visualizer_SelectUnit(Units[Idx]))
		{
			class'UR_Log'.static.Add("TacticalController: no soldier of the host can act, " $ Units[Idx].GetFullName() $ " selected all the same");
			return;
		}
	}
	// no soldier of the host left at all: nothing selected (the turn's end is UR_TurnSync.AutoReady's)
	PC.Visualizer_ReleaseControl();
	class'UR_Log'.static.Add("TacticalController: the host has no soldier left to select, control released");
}

simulated event PostBeginPlay()
{
	super.PostBeginPlay();
	SetTimer(2.0, true, nameof(CheckSquadTutorialMoments));
}

/// Co-op host: the "first time" help windows for every XCOM soldier (the players' are selected on their games).
function CheckSquadTutorialMoments()
{
	local XComGameState_Unit Unit;

	// (on our turn only, as the game: it checks when a soldier is selected)
	if (!class'UR_Session'.static.IsCoopHostActive() || `TACTICALRULES == none || `TACTICALRULES.GetUnitActionTeam() != eTeam_XCom)
		return;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() == eTeam_XCom && Unit.IsSoldier() && Unit.IsAlive() && !Unit.bRemovedFromPlay)
			CheckForTutorialMoments(Unit);
	}
}

// ---- Copy of XComTacticalController.CheckForTutorialMoments (War of the Chosen), its single player test widened ----
simulated function CheckForTutorialMoments(XComGameState_Unit UnitState)
{
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_CampaignSettings CampaignSettings;
	local XComGameState_Unit DazedUnit;
	local XComGameState_MissionSite MissionState;
	local StateObjectReference UnitRef, BondmateRef;
	local XComKeybindingData kKeyData;
	local string key, label;
	
	History = `XCOMHISTORY;
	CampaignSettings = XComGameState_CampaignSettings(History.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings'));

	kKeyData = `PRES.m_kKeybindingData;
	if (CampaignSettings != none && !CampaignSettings.bSuppressFirstTimeNarrative)
	{
		if ((`XENGINE.IsSinglePlayerGame() || class'UR_Session'.static.IsCoopHostActive()) && !(`ONLINEEVENTMGR.bIsChallengeModeGame)) // United Resistance: in a co-op session too (audit S1)
		{
			XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
			if (XComHQ != none)
			{
				MissionState = XComGameState_MissionSite(History.GetGameStateForObjectID(XComHQ.MissionRef.ObjectID));
				if (!XComHQ.bHasSeenTacticalTutorialTargetPreview && MissionState != none && MissionState.GetMissionSource().DataName == 'MissionSource_GuerillaOp')
				{
					NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Tactical Tutorial Target Preview");
					XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
					XComHQ.bHasSeenTacticalTutorialTargetPreview = true;
					`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
					
					if (`ISCONTROLLERACTIVE)
					{
						label = class'XLocalizedData'.default.TargetPreviewTutorialControllerText;
					}
					else
					{
						key = kKeyData.GetPrimaryOrSecondaryKeyStringForAction(PlayerInput, eTBC_ToggleEnemyPreview);
						label = Repl(class'XLocalizedData'.default.TargetPreviewTutorialText, "%TARGET_BINDING", key);
					}

					class'XComGameStateContext_TutorialBox'.static.AddModalTutorialBoxToHistoryExplicit(
						class'XLocalizedData'.default.TargetPreviewTutorialTitle,
						label,
						class'UIUtilities_Image'.static.GetTutorialImage_TargetPreview());
				}

				if (!XComHQ.bHasSeenTacticalTutorialDazed)
				{
					foreach XComHQ.Squad(UnitRef)
					{
						DazedUnit = XComGameState_Unit(History.GetGameStateForObjectID(UnitRef.ObjectID));
						if (DazedUnit != none && DazedUnit.IsDazed())
						{
							NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Tactical Tutorial Dazed");
							XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = BuildVisualizationForDazedTutorial;

							XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
							XComHQ.bHasSeenTacticalTutorialDazed = true;

							`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);

							class'XComGameStateContext_TutorialBox'.static.AddModalTutorialBoxToHistoryExplicit(
								class'XLocalizedData'.default.DazedTutorialTitle,
								class'XLocalizedData'.default.DazedTutorialText,
								class'UIUtilities_Image'.static.GetTutorialImage_Dazed());

							break; // Only show the popup once
						}
					}
				}

				if (!XComHQ.bHasSeenTacticalTutorialSoldierBonds && UnitState.HasSoldierBond(BondmateRef))
				{
					foreach XComHQ.Squad(UnitRef)
					{
						if (UnitRef.ObjectID == BondmateRef.ObjectID)
						{
							// The bondmate is also in the squad, so trigger the tutorial event and flag XComHQ that the tutorial has been shown
							NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Tactical Tutorial Soldier Bonds");
							XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = BuildVisualizationForSoldierBondTutorial;

							XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
							XComHQ.bHasSeenTacticalTutorialSoldierBonds = true;

							`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);

							class'XComGameStateContext_TutorialBox'.static.AddModalTutorialBoxToHistoryExplicit(
								class'XLocalizedData'.default.SoldierBondTutorialTitle,
								class'XLocalizedData'.default.SoldierBondTutorialText,
								class'UIUtilities_Image'.static.GetTutorialImage_SoldierBonds());

							break;
						}
					}
				}

				if (!XComHQ.bHasSeenTacticalTutorialTrackingShot && UnitState.IsUnitAffectedByEffectName('TrackingShotMarkTargetEffect'))
				{
					NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Tactical Tutorial Chosen Hunter Tracking Shot");
					XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = BuildVisualizationForTrackingShotTutorial;

					XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
					XComHQ.bHasSeenTacticalTutorialTrackingShot = true;

					`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);

					class'XComGameStateContext_TutorialBox'.static.AddModalTutorialBoxToHistoryExplicit(
						class'XLocalizedData'.default.TrackingShotTutorialTitle,
						class'XLocalizedData'.default.TrackingShotTutorialText,
						class'UIUtilities_Image'.static.GetTutorialImage_TrackingShot());
				}

				if (!XComHQ.bHasSeenTacticalTutorialReaper && (UnitState.GetMyTemplateName() == 'ReaperSoldier' || UnitState.GetMyTemplateName() == 'LostAndAbandonedElena'))
				{
					NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Tactical Tutorial Reaper");
					XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = BuildVisualizationForReaperTutorial;

					XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
					XComHQ.bHasSeenTacticalTutorialReaper = true;

					`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);

					class'XComGameStateContext_TutorialBox'.static.AddModalTutorialBoxToHistoryExplicit(
						class'XLocalizedData'.default.ReaperTutorialTitle,
						class'XLocalizedData'.default.ReaperTutorialText,
						class'UIUtilities_Image'.static.GetTutorialImage_Reaper());
				}
				else if (!XComHQ.bHasSeenTacticalTutorialTemplar && UnitState.GetMyTemplateName() == 'TemplarSoldier')
				{
					NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Tactical Tutorial Templar");
					XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = BuildVisualizationForTemplarTutorial;

					XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
					XComHQ.bHasSeenTacticalTutorialTemplar = true;

					`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);

					class'XComGameStateContext_TutorialBox'.static.AddModalTutorialBoxToHistoryExplicit(
						class'XLocalizedData'.default.TemplarTutorialTitle,
						class'XLocalizedData'.default.TemplarTutorialText,
						class'UIUtilities_Image'.static.GetTutorialImage_Templar());
				}
				else if (!XComHQ.bHasSeenTacticalTutorialTemplarMomentum && UnitState.GetMyTemplateName() == 'TemplarSoldier' && UnitState.ActionPoints.Find('Momentum') != INDEX_NONE)
				{
					NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Tactical Tutorial Templar");
					XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = BuildVisualizationForTemplarMomentumTutorial;

					XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
					XComHQ.bHasSeenTacticalTutorialTemplarMomentum = true;

					`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);

					class'XComGameStateContext_TutorialBox'.static.AddModalTutorialBoxToHistoryExplicit(
						class'XLocalizedData'.default.TemplarMomentumTutorialTitle,
						class'XLocalizedData'.default.TemplarMomentumTutorialText,
						class'UIUtilities_Image'.static.GetTutorialImage_TemplarMomentum());
				}
				else if (!XComHQ.bHasSeenTacticalTutorialSkirmisher && (UnitState.GetMyTemplateName() == 'SkirmisherSoldier' || UnitState.GetMyTemplateName() == 'LostAndAbandonedMox'))
				{
					NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Tactical Tutorial Skirmisher");
					XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = BuildVisualizationForSkirmisherTutorial;

					XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
					XComHQ.bHasSeenTacticalTutorialSkirmisher = true;

					`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);

					class'XComGameStateContext_TutorialBox'.static.AddModalTutorialBoxToHistoryExplicit(
						class'XLocalizedData'.default.SkirmisherTutorialTitle,
						class'XLocalizedData'.default.SkirmisherTutorialText,
						class'UIUtilities_Image'.static.GetTutorialImage_Skirmisher());
				}
			}
		}
	}
}
