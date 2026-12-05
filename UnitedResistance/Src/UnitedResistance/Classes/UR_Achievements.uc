//---------------------------------------------------------------------------------------
//  FILE:    UR_Achievements.uc
//  PURPOSE: Audit S5 (docs/audit_solo_multi.md): the mission achievements in a co-op session. The game's achievement
//           tracker (X2AchievementTracker, registered by native code) skips the mission ones while a connection exists
//           (IsSinglePlayerGame false). Here, on the co-op host only, copies of its listeners run instead (registered by
//           X2EventListener_UnitedResistance, on the same events); an achievement unlocked here is unlocked on the
//           host and sent to the players (UR_Achievement), who unlock it too: the team earns it (not the two counted in
//           the host's profile: 500 kills, every heavy weapon).
//           Copied whole (only the single player test changed): KillMail, WeaponKillType, OnMissionObjectiveComplete,
//           FocusLevelChanged, AbilityActivated. Rewritten: the end of the mission's three (same class, Codex brain,
//           tired squad; their data kept here, as the game's end listener clears its own), the unit deaths (the game
//           calls its tracker directly, with the cause of death: from the event, without it: no claymore or car
//           kills). Not restored: hacking a Sectopod, the best hack reward (inside the hack's own code), the DLC ones.
//---------------------------------------------------------------------------------------

class UR_Achievements extends Object
	dependson(X2AchievementTracker);

const CMD_ACHIEVEMENT = "UR_Achievement"; // H -> C (all): int the achievement (EAchievementType)

/// The co-op host, in a session: these copies run (the game's do in solo).
static function bool IsCoopHost()
{
	return class'UR_Session'.static.IsCoopHostActive();
}

/// Unlocked here and on the players' games.
static function Unlock(EAchievementType Achievement)
{
	local array<byte> Params;

	`ONLINEEVENTMGR.UnlockAchievement(Achievement);
	// counted in the host's own profile (all its games): the host's alone (measured: unlocked by a host whose profile
	// already had them, they would have gone to the players too)
	if (Achievement == AT_Kill500 || Achievement == AT_KillWithEveryHeavyWeapon)
	{
		`log("Achievements: " $ Achievement $ " unlocked (the host's profile: not sent)",, 'UnitedResistance');
		return;
	}
	`log("Achievements: " $ Achievement $ " unlocked, sent to the players",, 'UnitedResistance');
	class'UR_Players'.static.AddInt(Achievement, Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_ACHIEVEMENT, Params);
}

/// Client: the host's team earned it.
static function OnReceive(array<byte> Params)
{
	local int Achievement;

	Achievement = class'UR_Players'.static.GetInt(Params);
	`log("Achievements: " $ EAchievementType(Achievement) $ " earned with the host, unlocked here",, 'UnitedResistance');
	`ONLINEEVENTMGR.UnlockAchievement(EAchievementType(Achievement));
}

/// Mission start: our own data for the end's achievements (the game's end listener clears its own data first).
static function EventListenerReturn OnTacticalBeginPlay(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local UR_NetSpike Spike;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference UnitRef;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return ELR_NoInterrupt;
	Spike.bAchCyberusKilled = false;
	Spike.bAchAllTiredAtStart = true;
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
	{
		Spike.bAchAllTiredAtStart = false;
		return ELR_NoInterrupt;
	}
	foreach XComHQ.Squad(UnitRef)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitRef.ObjectID));
		if (Unit != none && Unit.GetMentalState() > eMentalState_Tired)
		{
			Spike.bAchAllTiredAtStart = false;
			break;
		}
	}
	return ELR_NoInterrupt;
}

/// As X2AchievementTracker.OnTacticalGameEnd, its three single player achievements only (the others run there).
static function EventListenerReturn OnTacticalGameEnd(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local UR_NetSpike Spike;
	local XComGameState_BattleData Battle;
	local XComGameState_CampaignSettings Settings;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit, LastUnit;
	local StateObjectReference UnitRef;
	local bool SameClass, bNoCasualties;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (!IsCoopHost() || Spike == none || `ONLINEEVENTMGR.bIsChallengeModeGame)
		return ELR_NoInterrupt;
	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	Battle = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	if (Battle == none || !(Battle.bLocalPlayerWon && !Battle.bMissionAborted))
		return ELR_NoInterrupt;
	// a squad of soldiers of the same class (no rookie), at least two
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!Unit.IsPlayerControlled() || !Unit.IsSoldier())
			continue;
		if (Unit.GetRank() == 0)
		{
			SameClass = false;
			break;
		}
		if (LastUnit != none)
		{
			SameClass = true;
			if (Unit.GetSoldierClassTemplate() != LastUnit.GetSoldierClassTemplate())
			{
				SameClass = false;
				break;
			}
		}
		LastUnit = Unit;
	}
	if (Settings != none && Settings.LowestDifficultySetting >= 2 && SameClass)
		Unlock(AT_BeatMissionSameClass);
	if (Spike.bAchCyberusKilled && !class'X2TacticalGameRulesetDataStructures'.static.TacticalOnlyGameMode())
		Unlock(AT_RecoverCodexBrain);
	if (Spike.bAchAllTiredAtStart)
	{
		XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
		bNoCasualties = true;
		foreach XComHQ.Squad(UnitRef)
		{
			Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitRef.ObjectID));
			if (Unit != none && (Unit.IsDead() || Unit.bCaptured))
			{
				bNoCasualties = false;
				break;
			}
		}
		if (bNoCasualties)
			Unlock(AT_CompleteMissionTiredSoldiers);
	}
	return ELR_NoInterrupt;
}

/// As X2AchievementTracker.OnUnitDied (called by the game with the cause of death; here from the 'UnitDied' event,
/// after the fact: the killing ability from the state's context; no destructible kills: car explosion, claymore).
static function EventListenerReturn OnUnitDied(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local UR_NetSpike Spike;
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameState_AchievementData AchievementData;
	local XComGameState_Unit Unit, SourceUnit;
	local XComGameStateContext_Ability AbilityContext;
	local X2AbilityTemplate WeaponAbilityTemplate;
	local name CharacterGroupName;
	local UnitKills NewUnitKills;
	local int iIndex;

	Unit = XComGameState_Unit(EventData);
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (!IsCoopHost() || Unit == none || Spike == none || `ONLINEEVENTMGR.bIsChallengeModeGame)
		return ELR_NoInterrupt;
	History = `XCOMHISTORY;
	`log("Achievements: " $ Unit.GetMyTemplate().CharacterGroupName $ " died, checked for the co-op achievements",, 'UnitedResistance');
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR_Achievements.OnUnitDied");
	AchievementData = class'X2AchievementTracker'.static.GetAchievementData(NewGameState);
	AchievementData.arrUnitsKilledThisTurn.AddItem(Unit.ObjectID);
	AbilityContext = XComGameStateContext_Ability(GameState.GetContext());
	CharacterGroupName = Unit.GetMyTemplate().CharacterGroupName;
	if (CharacterGroupName == 'AdventPsiWitch' && !class'X2TacticalGameRulesetDataStructures'.static.TacticalOnlyGameMode())
	{
		Unlock(AT_KillAvatar);
	}
	else if (CharacterGroupName == 'Berserker')
	{
		if (AbilityContext != none)
		{
			WeaponAbilityTemplate = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(AbilityContext.InputContext.AbilityTemplateName);
			if (WeaponAbilityTemplate != none && WeaponAbilityTemplate.IsMelee())
				Unlock(AT_KillBerserkerMelee);
		}
	}
	else if (CharacterGroupName == 'Cyberus')
	{
		Spike.bAchCyberusKilled = true;
	}
	else if (CharacterGroupName == 'Sectoid')
	{
		if (Unit.IsUnitApplyingEffectName(class'X2Effect_MindControl'.default.EffectName))
			Unlock(AT_KillSectoidMindControlling);
	}
	else if (CharacterGroupName == 'Sectopod')
	{
		if (AchievementData.arrRevealedUnitsThisTurn.Find(Unit.ObjectID) != INDEX_NONE)
			Unlock(AT_InstaKillSectopod);
	}
	else if (CharacterGroupName == 'Viper')
	{
		if (Unit.IsUnitApplyingEffectName(class'X2Ability_Viper'.default.BindSustainedEffectName) ||
			Unit.IsUnitApplyingEffectName(class'X2Ability_Viper'.default.BindAbilityName))
			Unlock(AT_KillViperStrangling);
	}
	if (AbilityContext != none && AbilityContext.InputContext.PrimaryTarget.ObjectID != 0)
	{
		SourceUnit = XComGameState_Unit(History.GetGameStateForObjectID(AbilityContext.InputContext.SourceObject.ObjectID));
		if (CharacterGroupName == 'TheLost' && (class'X2Effect_TheLostHeadshot'.default.ValidHeadshotAbilities.Find(AbilityContext.InputContext.AbilityTemplateName) != INDEX_NONE))
		{
			AchievementData.iLostKillsThisTurn++;
			if (AchievementData.iLostKillsThisTurn >= 15)
				Unlock(AT_LostHeadshots);
		}
	}
	if (SourceUnit != none && SourceUnit.GetSoldierClassTemplateName() == 'Reaper' && SourceUnit.bHasSuperConcealment && SourceUnit.IsConcealed())
	{
		iIndex = AchievementData.arrReaperShadowKillsThisMission.Find('UnitID', SourceUnit.ObjectID);
		if (iIndex == INDEX_NONE)
		{
			NewUnitKills.UnitID = SourceUnit.ObjectID;
			NewUnitKills.NumKills++;
			AchievementData.arrReaperShadowKillsThisMission.AddItem(NewUnitKills);
		}
		else
		{
			AchievementData.arrReaperShadowKillsThisMission[iIndex].NumKills++;
			if (AchievementData.arrReaperShadowKillsThisMission[iIndex].NumKills >= 4)
				Unlock(AT_ReaperShadowKills);
		}
	}
	if (GameState.GetContext().IsA('XComGameStateContext_Falling') && Unit.GetTeam() == eTeam_Alien)
		Unlock(AT_KillViaFalling);
	`TACTICALRULES.SubmitGameState(NewGameState);
	return ELR_NoInterrupt;
}

//---------------------------------------------------------------------------------------
// Copies of X2AchievementTracker's listeners (War of the Chosen), the single player test replaced by IsCoopHost()
//---------------------------------------------------------------------------------------

static function EventListenerReturn OnKillMail(Object EventData, Object EventSource, XComGameState NewGameState, Name Event, Object CallbackData)
{
	local XComGameState_AchievementData AchievementData;
	local XComGameState_Unit SourceUnit;
	local XComGameState_Unit KilledUnit;
	local int i;
	local UnitKills NewUnitKill;
	local bool found;

	if (NewGameState.GetContext( ).InterruptionStatus == eInterruptionStatus_Interrupt)
	{
		return ELR_NoInterrupt;
	}

	SourceUnit = XComGameState_Unit(EventSource);
	if (SourceUnit == none)
		return ELR_NoInterrupt;

	KilledUnit = XComGameState_Unit(EventData);

	// Achievement: Kill 3 enemies in a single turn, with a single soldier, without explosives
	if (IsCoopHost() && !(`ONLINEEVENTMGR.bIsChallengeModeGame))
	{
		if (SourceUnit.IsEnemyUnit(KilledUnit) && !KilledUnit.bKilledByExplosion) //Don't count friendly-fire or explosive kills
		{
			NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("X2AchievementTracker.OnKillMail");
			AchievementData = class'X2AchievementTracker'.static.GetAchievementData(NewGameState);

			found = false;
			for (i = 0; i < AchievementData.arrKillsPerUnitThisTurn.Length; i++)
			{
				if (AchievementData.arrKillsPerUnitThisTurn[i].UnitId == SourceUnit.ObjectID)
				{
					AchievementData.arrKillsPerUnitThisTurn[i].NumKills++;
					if (SourceUnit.IsPlayerControlled() && AchievementData.arrKillsPerUnitThisTurn[i].NumKills == 3) //Achievement can only trigger on player-controlled units
					{
						Unlock(AT_TripleKill);
					}

					found = true;
					break;
				}
			}

			if (!found)
			{
				NewUnitKill.UnitID = SourceUnit.ObjectID;
				NewUnitKill.NumKills = 1;

				AchievementData.arrKillsPerUnitThisTurn.AddItem(NewUnitKill);
			}
			
			`TACTICALRULES.SubmitGameState(NewGameState);
		}

		// Achievement: Kill 500 aliens (does not have to be in same game)
		if ( SourceUnit.IsPlayerControlled() && SourceUnit.IsEnemyUnit(KilledUnit) && (KilledUnit.IsAlien() || KilledUnit.IsAdvent()) )
		{
			`XPROFILESETTINGS.Data.m_iGlobalAlienKills++;

			if (`XPROFILESETTINGS.Data.m_iGlobalAlienKills >= 500)
				Unlock(AT_Kill500);

			`ONLINEEVENTMGR.SaveProfileSettings();
		}
	}

	return ELR_NoInterrupt;
}


static function EventListenerReturn OnWeaponKillType(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_Ability Ability;
	local XComGameState_Item Item;
	local name TemplateName;
	local XComGameStateHistory History;	

	if (GameState.GetContext( ).InterruptionStatus == eInterruptionStatus_Interrupt)
	{
		return ELR_NoInterrupt;
	}
	
	if (IsCoopHost() && !(`ONLINEEVENTMGR.bIsChallengeModeGame))
	{
		Ability = XComGameState_Ability(EventData);

		History = `XCOMHISTORY;
		
		Item = XComGameState_Item(History.GetGameStateForObjectID(Ability.SourceWeapon.ObjectID));
		if (Item == none)
			return ELR_NoInterrupt;

		TemplateName = Item.GetMyTemplateName();

		switch (TemplateName)
		{
		case 'RocketLauncher':
			`XPROFILESETTINGS.Data.m_HeavyWeaponKillMask = `XPROFILESETTINGS.Data.m_HeavyWeaponKillMask | (0x1 << 0);
			break;

		case 'ShredderGun':
			`XPROFILESETTINGS.Data.m_HeavyWeaponKillMask = `XPROFILESETTINGS.Data.m_HeavyWeaponKillMask | (0x1 << 1);
			break;

		case 'Flamethrower':
			`XPROFILESETTINGS.Data.m_HeavyWeaponKillMask = `XPROFILESETTINGS.Data.m_HeavyWeaponKillMask | (0x1 << 2);
			break;

		case 'FlamethrowerMk2':
			`XPROFILESETTINGS.Data.m_HeavyWeaponKillMask = `XPROFILESETTINGS.Data.m_HeavyWeaponKillMask | (0x1 << 3);
			break;

		case 'BlasterLauncher':
			`XPROFILESETTINGS.Data.m_HeavyWeaponKillMask = `XPROFILESETTINGS.Data.m_HeavyWeaponKillMask | (0x1 << 4);
			break;

		case 'PlasmaBlaster':
			`XPROFILESETTINGS.Data.m_HeavyWeaponKillMask = `XPROFILESETTINGS.Data.m_HeavyWeaponKillMask | (0x1 << 5);
			break;

		case 'ShredstormCannon':
			`XPROFILESETTINGS.Data.m_HeavyWeaponKillMask = `XPROFILESETTINGS.Data.m_HeavyWeaponKillMask | (0x1 << 6);
			break;
		}

		// Achievement: Kill an enemy with every heavy weapon in the game (Doesn't have to be in the same game)
		if (`XPROFILESETTINGS.Data.m_HeavyWeaponKillMask == ((0x1 << 7) - 1)) // (7: the game's HeavyWeaponKill count, its values above as numbers: the enum is not reachable from here)
		{
			Unlock(AT_KillWithEveryHeavyWeapon);
		}

		`ONLINEEVENTMGR.SaveProfileSettings();
	}
	
	return ELR_NoInterrupt;
}


static function EventListenerReturn OnMissionObjectiveComplete(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_BattleData BattleData;
	local MissionObjectiveDefinition MissionObjective;
	local XComGameState_Unit Unit;
	local bool IsSquadConcealed;
	
	if (GameState.GetContext( ).InterruptionStatus == eInterruptionStatus_Interrupt)
	{
		return ELR_NoInterrupt;
	}

	if (IsCoopHost() && !(`ONLINEEVENTMGR.bIsChallengeModeGame))
	{
		BattleData = XComGameState_BattleData(EventData);

		// Reach the objective item in a Guerilla Ops mission with the entire squad still concealed
		foreach BattleData.MapData.ActiveMission.MissionObjectives(MissionObjective)
		{
			if (MissionObjective.bCompleted &&
				(string(MissionObjective.ObjectiveName) == "Hack" ||
					string(MissionObjective.ObjectiveName) == "Recover" ||
					string(MissionObjective.ObjectiveName) == "ProtectDevice" ||
					string(MissionObjective.ObjectiveName) == "DestroyObject"))
			{
				IsSquadConcealed = true;
				foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
				{
					if (Unit.IsPlayerControlled() && Unit.IsSoldier())
					{
						if (!Unit.IsSquadConcealed())
						{
							IsSquadConcealed = false;
							break;
						}
					}
				}

				if (IsSquadConcealed)
				{
					Unlock(AT_GuerillaWarfare);
				}
			}
		}
	}

	return ELR_NoInterrupt;
}


static function EventListenerReturn OnFocusLevelChanged(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState NewGameState;
	local XComGameState_Unit UnitState;
	local XComGameState_Effect_TemplarFocus FocusState;
	local XComGameState_AchievementData AchievementData;
	local FocusCycle FocusCycleData;
	local int iIndex;

	if (GameState.GetContext().InterruptionStatus == eInterruptionStatus_Interrupt)
	{
		return ELR_NoInterrupt;
	}
	
	if (IsCoopHost() && !(`ONLINEEVENTMGR.bIsChallengeModeGame))
	{
		FocusState = XComGameState_Effect_TemplarFocus(EventData);
		UnitState = XComGameState_Unit(EventSource);

		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("X2AchievementTracker.OnFocusLevelChanged");
		AchievementData = class'X2AchievementTracker'.static.GetAchievementData(NewGameState);

		// Ensure the Templar has an entry in the data array for this mission
		if (AchievementData.arrTemplarFocusCyclesThisMission.Find('UnitID', UnitState.ObjectID) == INDEX_NONE)
		{
			FocusCycleData.UnitID = UnitState.ObjectID;
			AchievementData.arrTemplarFocusCyclesThisMission.AddItem(FocusCycleData);
		}

		// Update the Focus Cycle data for the Templar
		iIndex = AchievementData.arrTemplarFocusCyclesThisMission.Find('UnitID', UnitState.ObjectID);
		if (iIndex != INDEX_NONE)
		{
			FocusCycleData = AchievementData.arrTemplarFocusCyclesThisMission[iIndex];

			if (FocusState.FocusLevel == FocusState.GetMaxFocus(UnitState))
			{
				// Award the achievement if the Templar has completed the Focus cycle
				if (FocusCycleData.bReachedMaxFocus && FocusCycleData.bSpentAllFocus)
				{
					`log("War of the Chosen Achievement Awarded: Circle of Psi");
					Unlock(AT_TemplarFocusCycle);
				}
				else // If the Templar has reached max focus, they have completed step 1
				{
					FocusCycleData.bReachedMaxFocus = true;
				}
			}

			// If the Templar was at max focus and are now at zero again, flag completing step 2
			if (FocusState.FocusLevel == 0 && FocusCycleData.bReachedMaxFocus)
			{
				FocusCycleData.bSpentAllFocus = true;
			}

			// Resave the modified Focus Cycle data
			AchievementData.arrTemplarFocusCyclesThisMission[iIndex] = FocusCycleData;
		}

		`TACTICALRULES.SubmitGameState(NewGameState);
	}

	return ELR_NoInterrupt;
}


static function EventListenerReturn OnAbilityActivated(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameStateHistory History;
	local XComGameStateContext_Ability AbilityContext;
	local XComGameState_Ability AbilityState;
	local X2AbilityTemplate	AbilityTemplate;
	local XComGameState_Unit Shooter, NewShooter;
	local array<StateObjectReference> AllTargets;
	local StateObjectReference TargetRef;
	local XComGameState NewGameState;
	local UnitValue TargetValue;
	local name TargetName;

	History = `XCOMHISTORY;

	if (IsCoopHost() && !(`ONLINEEVENTMGR.bIsChallengeModeGame))
	{
		AbilityContext = XComGameStateContext_Ability(GameState.GetContext());
		if (AbilityContext == none)
			return ELR_NoInterrupt;

		if (AbilityContext.InterruptionStatus == eInterruptionStatus_Interrupt)
		{
			return ELR_NoInterrupt;
		}

		AbilityState = XComGameState_Ability(EventData);
		if (AbilityState == none)
			return ELR_NoInterrupt;

		AbilityTemplate = AbilityState.GetMyTemplate();

		// Achievement for a Skirmisher to use offensive actions against the same target multiple times in a single turn.
		Shooter = XComGameState_Unit(History.GetGameStateForObjectID(AbilityContext.InputContext.SourceObject.ObjectID));
		if ((Shooter.GetSoldierClassTemplateName() == 'Skirmisher') && (AbilityTemplate.Hostility == eHostility_Offensive) &&
			(Shooter.GetTeam() == eTeam_XCom) && AbilityContext.IsResultContextHit() && (AbilityTemplate.DataName != 'SkirmisherPostAbilityMelee'))
		{
			AllTargets = AbilityContext.InputContext.MultiTargets;
			if (AllTargets.Find('ObjectID', AbilityContext.InputContext.PrimaryTarget.ObjectID) == INDEX_NONE)
				AllTargets.AddItem(AbilityContext.InputContext.PrimaryTarget);

			if (AllTargets.Length > 0)
			{
				NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("X2AchievementTracker.OnAbilityActivated");
				NewShooter = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Shooter.ObjectID));

				foreach AllTargets(TargetRef)
				{
					TargetName = name("SKIRMISHER_ACHIEVEMENT_"$TargetRef.ObjectID);
					if (!NewShooter.GetUnitValue(TargetName, TargetValue))
					{
						TargetValue.fValue = 0.0;
					}
					TargetValue.fValue += 1.0;
					NewShooter.SetUnitFloatValue(TargetName, TargetValue.fValue, eCleanup_BeginTurn);

					if (TargetValue.fValue >= class'X2AchievementTracker'.default.SKIRMISHER_MULTI_ACTION_REQUIREMENT)
					{
						Unlock(AT_SkirmisherMultiActions);
						`log("War of the Chosen Achievement Awarded: Can't Stop the Fighting");
					}
				}

				`TACTICALRULES.SubmitGameState(NewGameState);
				NewShooter = none;
			}
		}
	}

	return ELR_NoInterrupt;
}

