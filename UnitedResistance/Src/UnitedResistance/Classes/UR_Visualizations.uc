//---------------------------------------------------------------------------------------
//  FILE:    UR_Visualizations.uc
//  PURPOSE: Copies of base game ability visualization functions whose only difference is an
//           IsMultiPlayerGame() test, which is true during a co-op session (see UR_Session).
//           X2DownloadableContentInfo_UnitedResistance.PatchVisualizationTemplates puts them in the
//           ability templates that used the original. Outside a co-op session they behave exactly
//           like the original.
//---------------------------------------------------------------------------------------

class UR_Visualizations extends Object;

//---------------------------------------------------------------------------------------
// "Sync" visualizations, rebuilt when a game is loaded (so when the client joins a mission).
// The originals skip them in MP; in a co-op session (or while the client loads it) they run like solo.
//---------------------------------------------------------------------------------------

/// Copy of X2Ability_Archon.BlazingPinionsStage1_BuildVisualizationSync (Archon up in the air, about to strike).
static simulated function BlazingPinionsStage1_BuildVisualizationSync(name EffectName, XComGameState VisualizeGameState, out VisualizationActionMetadata ActionMetadata)
{
	local X2Action_MoveTurn MoveTurnAction;
	local XComGameStateContext_Ability  AbilityContext;
	local X2AbilityTemplate AbilityTemplate;
	local X2Action_PlayAnimation PlayAnimation;
	local X2Action_MoveTeleport MoveTeleport;
	local PathingInputData PathingData;
	local PathingResultData ResultData;
	local vector PathEndPos;
	local int i, LastPathIndex;

	if ((!`XENGINE.IsMultiplayerGame() || class'UR_Session'.static.IsCoopSessionOrLoading()) && EffectName == 'BlazingPinionsStage1Delay')
	{
		AbilityContext = XComGameStateContext_Ability(VisualizeGameState.GetContext());
		AbilityTemplate = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(AbilityContext.InputContext.AbilityTemplateName);

		//The unit may be dead when loading a save. Don't try to make the archon fly around if so
		if (XComGameState_Unit(ActionMetadata.StateObject_NewState).IsAlive())
		{
			// Turn to face the target action. The target location is the center of the ability's radius, stored in the 0 index of the TargetLocations
			MoveTurnAction = X2Action_MoveTurn(class'X2Action_MoveTurn'.static.AddToVisualizationTree(ActionMetadata, AbilityContext));
			MoveTurnAction.m_vFacePoint = AbilityContext.InputContext.TargetLocations[0];

			// Fly up actions
			PathingData = AbilityContext.InputContext.MovementPaths[0];
			ResultData = AbilityContext.ResultContext.PathResults[0];
			LastPathIndex = PathingData.MovementData.Length - 1;
			PathEndPos = PathingData.MovementData[LastPathIndex].Position;
			MoveTeleport = X2Action_MoveTeleport(class'X2Action_MoveTeleport'.static.AddToVisualizationTree(ActionMetadata, AbilityContext));
			MoveTeleport.ParsePathSetParameters(LastPathIndex, PathEndPos, 0, PathingData, ResultData);
			MoveTeleport.SnapToGround = false;

			// Play the animation to get him to his looping idle
			PlayAnimation = X2Action_PlayAnimation(class'X2Action_PlayAnimation'.static.AddToVisualizationTree(ActionMetadata, AbilityContext));
			PlayAnimation.Params.AnimName = 'HL_FlyBlazingPinionsFire';
		}

		// The references to the shooter effect instances in the input context don't restore to be the references to the ability
		// template that they should.  Which is okay, we'll just use the effects directly.
		for (i = 0; i < AbilityTemplate.AbilityShooterEffects.Length; ++i)
		{
			AbilityTemplate.AbilityShooterEffects[i].AddX2ActionsForVisualization(VisualizeGameState, ActionMetadata,
				AbilityContext.ResultContext.ShooterEffectResults.ApplyResults[i]);
		}
	}
}

/// Copy of X2Ability_Cyberus.PsiBombStage1_BuildAffectedVisualization (warning FX where the psi bomb will fall).
static simulated function PsiBombStage1_BuildAffectedVisualization(name EffectName, XComGameState VisualizeGameState, out VisualizationActionMetadata ActionMetadata)
{
	if ((!`XENGINE.IsMultiplayerGame() || class'UR_Session'.static.IsCoopSessionOrLoading()) && EffectName == class'X2Ability_Cyberus'.default.Stage1PsiBombEffectName)
		AddDelayedAreaWarning(VisualizeGameState, ActionMetadata, "FX_Psi_Bomb.P_Psi_Bomb_Warning", AkEvent'SoundX2CyberusFX.Cyberus_Psi_Bomb_Target_Activate');
}

/// Copy of X2Ability_PsiWitch.DimensionalRigt1_BuildAffectedVisualization (warning FX of the Avatar's dimensional rift).
static simulated function DimensionalRift1_BuildAffectedVisualization(name EffectName, XComGameState VisualizeGameState, out VisualizationActionMetadata ActionMetadata)
{
	if ((!`XENGINE.IsMultiplayerGame() || class'UR_Session'.static.IsCoopSessionOrLoading()) && EffectName == class'X2Ability_PsiWitch'.default.DelayedDimensionalRiftEffectName)
		AddDelayedAreaWarning(VisualizeGameState, ActionMetadata, "FX_Psi_Dimensional_Rift.P_Psi_Dimensional_Rift_Warning", AkEvent'SoundX2AvatarFX.Avatar_Ability_Dimensional_Rift_Target_Activate');
}

/// Shared body of the two functions above (identical in the base game except the FX and the sound).
static simulated function AddDelayedAreaWarning(XComGameState VisualizeGameState, out VisualizationActionMetadata ActionMetadata, string FXName, AkEvent TargetSound)
{
	local XComGameStateContext_Ability Context;
	local X2Action_PlayEffect EffectAction;
	local X2Action_StartStopSound SoundAction;
	local XComGameState_Unit SourceUnit;
	local XComWorldData World;
	local vector TargetLocation;
	local TTile TargetTile;

	Context = XComGameStateContext_Ability(VisualizeGameState.GetContext());
	SourceUnit = XComGameState_Unit(ActionMetadata.StateObject_NewState);
	if (Context == none || SourceUnit == none)
		return;

	World = `XWORLD;

	// Display the Warning FX (convert to tile and back to vector because stage 2 is at the GetPositionFromTileCoordinates coord
	EffectAction = X2Action_PlayEffect(class'X2Action_PlayEffect'.static.AddToVisualizationTree(ActionMetadata, Context, false, ActionMetadata.LastActionAdded));
	EffectAction.EffectName = FXName;
	TargetLocation = Context.InputContext.TargetLocations[0];
	TargetTile = World.GetTileCoordinatesFromPosition(TargetLocation);
	EffectAction.EffectLocation = World.GetPositionFromTileCoordinates(TargetTile);

	// Play Target Activate Sound
	SoundAction = X2Action_StartStopSound(class'X2Action_StartStopSound'.static.AddToVisualizationTree(ActionMetadata, Context, false, ActionMetadata.LastActionAdded));
	SoundAction.Sound = new class'SoundCue';
	SoundAction.Sound.AkEventOverride = TargetSound;
	SoundAction.iAssociatedGameStateObjectId = SourceUnit.ObjectID;
	SoundAction.bStartPersistentSound = true;
	SoundAction.bIsPositional = true;
	SoundAction.vWorldPosition = EffectAction.EffectLocation;
}

/// Copy of X2Ability_ChryssalidCocoon.Cocoon_BuildVisualizationSyncDelegate (the cocoon's look, rebuilt on load).
static simulated function Cocoon_BuildVisualizationSyncDelegate(name EffectName, XComGameState VisualizeGameState, out VisualizationActionMetadata ActionMetadata)
{
	local XComGameStateContext_Ability AbilityContext;
	local XComGameState_Unit CocoonUnitState;
	local XComGameState_Unit DeadUnitState;
	local XComGameState_Ability CocoonAbility;
	local X2Action_CreateDoppelganger DoppelgangerAction;
	local X2Action_SyncOnLoadChryssalidCocoon SyncAction;

	//Only run on the Immunity effect
	if ((`XENGINE.IsMultiplayerGame() && !class'UR_Session'.static.IsCoopSessionOrLoading()) || EffectName != 'ChryssalidCocoonImmunity')
		return;

	//Find the context and unit states associated with the cocoon ability used
	AbilityContext = XComGameStateContext_Ability(VisualizeGameState.GetContext());
	if (AbilityContext == None || AbilityContext.InputContext.MultiTargets.Length != 1)
		return;

	// The unit that died with parthenogenic poison and is host to the cocoon is stored in the first index of the multi targets
	CocoonUnitState = XComGameState_Unit(ActionMetadata.StateObject_NewState);
	DeadUnitState = XComGameState_Unit(VisualizeGameState.GetGameStateForObjectID(AbilityContext.InputContext.MultiTargets[0].ObjectID));
	if (CocoonUnitState == None || DeadUnitState == None)
		return;

	CocoonAbility = XComGameState_Ability(VisualizeGameState.GetGameStateForObjectID(AbilityContext.InputContext.AbilityRef.ObjectID));
	if (CocoonAbility == none)
		return;

	DoppelgangerAction = X2Action_CreateDoppelganger(class'X2Action_CreateDoppelganger'.static.AddToVisualizationTree(ActionMetadata, AbilityContext));
	DoppelgangerAction.OriginalUnitState = DeadUnitState;
	DoppelgangerAction.ReanimatorAbilityState = CocoonAbility;
	DoppelgangerAction.ShouldCopyAppearance = true;
	DoppelgangerAction.bIgnorePose = true;
	DoppelgangerAction.bReplacingOriginalUnit = false;
	DoppelgangerAction.bAllowNewAnimationsOnDoppelganger = false;

	SyncAction = X2Action_SyncOnLoadChryssalidCocoon(class'X2Action_SyncOnLoadChryssalidCocoon'.static.AddToVisualizationTree(ActionMetadata, AbilityContext));
	SyncAction.OriginalUnitState = DeadUnitState;
}

/// Copy of X2Ability_DefaultAbilitySet.OverwatchAbility_BuildVisualization (going on overwatch: camera on the
/// unit, flyover). The original only frames the unit in MP when it is visible to the local player; solo
/// frames it always (e.g. an enemy going on overwatch out of sight).
static simulated function OverwatchAbility_BuildVisualization(XComGameState VisualizeGameState)
{
	local XComGameStateHistory History;
	local XComGameStateContext_Ability  Context;
	local StateObjectReference          InteractingUnitRef;

	local VisualizationActionMetadata        EmptyTrack;
	local VisualizationActionMetadata        ActionMetadata;

	local X2Action_CameraFrameAbility FrameAction;
	local X2Action_PlaySoundAndFlyOver SoundAndFlyOver;
	local X2Action_CameraRemove RemoveCameraAction;
	local UnitValue EverVigilantValue;
	local XComGameState_Unit UnitState;
	local X2AbilityTemplate AbilityTemplate;
	local string FlyOverText, FlyOverImage;
	local XGUnit UnitVisualizer;

	History = `XCOMHISTORY;

	Context = XComGameStateContext_Ability(VisualizeGameState.GetContext());
	InteractingUnitRef = Context.InputContext.SourceObject;

	//Configure the visualization track for the shooter
	ActionMetadata = EmptyTrack;
	ActionMetadata.StateObject_OldState = History.GetGameStateForObjectID(InteractingUnitRef.ObjectID, eReturnType_Reference, VisualizeGameState.HistoryIndex - 1);
	ActionMetadata.StateObject_NewState = VisualizeGameState.GetGameStateForObjectID(InteractingUnitRef.ObjectID);
	ActionMetadata.VisualizeActor = History.GetVisualizer(InteractingUnitRef.ObjectID);

	UnitState = XComGameState_Unit(ActionMetadata.StateObject_NewState);

	// Only turn the camera on the overwatcher if it is visible to the local player (MP only; solo rule in co-op).
	if( !`XENGINE.IsMultiPlayerGame() || class'UR_Session'.static.IsCoopSessionActive()
		|| class'X2TacticalVisibilityHelpers'.static.IsUnitVisibleToLocalPlayer(UnitState.ObjectID, VisualizeGameState.HistoryIndex) )
	{
		FrameAction = X2Action_CameraFrameAbility(class'X2Action_CameraFrameAbility'.static.AddToVisualizationTree(ActionMetadata, Context, false, ActionMetadata.LastActionAdded));
		FrameAction.AbilitiesToFrame.AddItem(Context);
		FrameAction.CameraTag = 'OverwatchCamera';
	}

	if (UnitState != none && UnitState.GetUnitValue(class'X2Ability_SpecialistAbilitySet'.default.EverVigilantEffectName, EverVigilantValue) && EverVigilantValue.fValue > 0)
	{
		AbilityTemplate = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate('EverVigilant');
		if (UnitState.HasSoldierAbility('CoveringFire'))
			FlyOverText = class'XLocalizedData'.default.EverVigilantWithCoveringFire;
		else
			FlyOverText = AbilityTemplate.LocFlyOverText;
		FlyOverImage = AbilityTemplate.IconImage;
	}
	else if (UnitState != none && UnitState.HasSoldierAbility('CoveringFire'))
	{
		AbilityTemplate = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate('CoveringFire');
		FlyOverText = AbilityTemplate.LocFlyOverText;
		FlyOverImage = AbilityTemplate.IconImage;
	}
	else if (UnitState != none && UnitState.HasSoldierAbility('SkirmisherAmbush'))
	{
		AbilityTemplate = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate('SkirmisherAmbush');
		FlyOverText = AbilityTemplate.LocFlyOverText;
		FlyOverImage = AbilityTemplate.IconImage;
	}
	else
	{
		AbilityTemplate = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(Context.InputContext.AbilityTemplateName);
		FlyOverText = AbilityTemplate.LocFlyOverText;
		FlyOverImage = AbilityTemplate.IconImage;
	}
	SoundAndFlyOver = X2Action_PlaySoundAndFlyOver(class'X2Action_PlaySoundAndFlyOver'.static.AddToVisualizationTree(ActionMetadata, Context, false, ActionMetadata.LastActionAdded));

	if (UnitState != none)
	{
		UnitVisualizer = XGUnit(UnitState.GetVisualizer());
		if( (UnitVisualizer != none) && !UnitVisualizer.IsMine())
		{
			SoundAndFlyOver.SetSoundAndFlyOverParameters(SoundCue'SoundUI.OverwatchCue', FlyOverText, 'Overwatch', eColor_Bad, FlyOverImage);
		}
		else
		{
			SoundAndFlyOver.SetSoundAndFlyOverParameters(none, FlyOverText, 'Overwatch', eColor_Good, FlyOverImage);
		}
	}

	if( FrameAction != none )
	{
		RemoveCameraAction = X2Action_CameraRemove(class'X2Action_CameraRemove'.static.AddToVisualizationTree(ActionMetaData, Context));
		RemoveCameraAction.CameraTagToRemove = 'OverwatchCamera';
	}
}
