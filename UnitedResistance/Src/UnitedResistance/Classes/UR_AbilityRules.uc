//---------------------------------------------------------------------------------------
//  FILE:    UR_AbilityRules.uc
//  PURPOSE: Copies of base game ability rules (BuildNewGameStateFn) that must change for the mod's
//           class overrides to work. Put in the ability templates at startup by
//           X2DownloadableContentInfo_UnitedResistance.PatchAbilityRules.
//---------------------------------------------------------------------------------------

class UR_AbilityRules extends Object;

/// Copy of X2Ability_DefaultAbilitySet.FinalizeHackAbility_BuildGameState (second step of a hack: rolls
/// the reward chosen on the hacking screen). The original finds the screen with
/// ScreenStack.GetScreen(class'UIHackingScreen'), which only matches that exact class: with the mod's
/// UR_UIHackingScreen it would find nothing, and the hack would always succeed with the lowest reward.
/// GetFirstInstanceOf also matches the subclass. And the hack's progress (#111, UR_HackAssist). Everything else is
/// unchanged.
static simulated function XComGameState FinalizeHackAbility_BuildGameState(XComGameStateContext Context)
{
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameStateContext_Ability AbilityContext;
	local XComGameState_Ability AbilityState;
	local XComGameState_BaseObject TargetState;
	local XComGameState_Unit UnitState, TargetUnit;
	local XComGameState_InteractiveObject ObjectState;
	local XComGameState_Item SourceWeaponState;
	local XComGameState_BattleData BattleData;
	local X2AbilityTemplate AbilityTemplate;
	local array<XComInteractPoint> InteractionPoints;
	local X2EventManager EventManager;
	local bool bHackSuccess;
	local array<int> HackRollMods;
	local Hackable HackableObject;
	local UIHackingScreen HackingScreen;
	local int UserSelectedReward;

	EventManager = `XEVENTMGR;
	History = `XCOMHISTORY;

	//Build the new game state frame
	NewGameState = class'X2Ability'.static.TypicalAbility_BuildGameState(Context);

	AbilityContext = XComGameStateContext_Ability(Context);
	AbilityState = XComGameState_Ability(History.GetGameStateForObjectID(AbilityContext.InputContext.AbilityRef.ObjectID, eReturnType_Reference));
	AbilityTemplate = AbilityState.GetMyTemplate();
	UnitState = XComGameState_Unit(History.GetGameStateForObjectID(AbilityContext.InputContext.SourceObject.ObjectID));
	SourceWeaponState = XComGameState_Item(History.GetGameStateForObjectID(AbilityContext.InputContext.ItemObject.ObjectID));
	InteractionPoints = class'X2Condition_UnitInteractions'.static.GetUnitInteractionPoints(UnitState, eInteractionType_Hack);

	// add a copy of the unit and update apply the costs of the ability to him
	UnitState = XComGameState_Unit(NewGameState.ModifyStateObject(UnitState.Class, UnitState.ObjectID));
	if (SourceWeaponState != none)
		SourceWeaponState = XComGameState_Item(NewGameState.ModifyStateObject(SourceWeaponState.Class, SourceWeaponState.ObjectID));

	TargetState = History.GetGameStateForObjectID(AbilityContext.InputContext.PrimaryTarget.ObjectID);
	TargetState = NewGameState.ModifyStateObject(TargetState.Class, TargetState.ObjectID);

	HackableObject = Hackable(TargetState);

	ObjectState = XComGameState_InteractiveObject(TargetState);
	if (ObjectState == none)
		TargetUnit = XComGameState_Unit(TargetState);

	`assert(ObjectState != none || TargetUnit != none);     //  if we don't have an interactive object or a unit, what is going on?

	// UR: GetFirstInstanceOf instead of GetScreen, so that UR_UIHackingScreen is found.
	HackingScreen = UIHackingScreen(`SCREENSTACK.GetFirstInstanceOf(class'UIHackingScreen'));

	// The bottom values of 0 and 100.0f are for when the HackingScreen is not available.
	// When this is the case, the hack should always succeed and award the lowest valued reward, index 0.
	bHackSuccess = class'X2HackRewardTemplateManager'.static.AcquireHackRewards(
		HackingScreen,
		UnitState,
		TargetState,
		AbilityContext.ResultContext.StatContestResult,
		NewGameState,
		AbilityTemplate.DataName,
		UserSelectedReward,
		0,
		100.0f);

	if( ObjectState != none )
	{
		ObjectState.bHasBeenHacked = bHackSuccess;
		ObjectState.UserSelectedHackReward = UserSelectedReward;
		if( ObjectState.bHasBeenHacked )
		{
			// award all loot on the hacked object to the hacker
			ObjectState.MakeAvailableLoot(NewGameState);
			class'Helpers'.static.AcquireAllLoot(ObjectState, AbilityContext.InputContext.SourceObject, NewGameState);

			EventManager.TriggerEvent('ObjectHacked', UnitState, ObjectState, NewGameState);
			`TRIGGERXP('XpSuccessfulHack', UnitState.GetReference(), ObjectState.GetReference(), NewGameState);

			// automatically interact with the hacked object as well
			if( InteractionPoints.Length > 0 )
				ObjectState.Interacted(UnitState, NewGameState, InteractionPoints[0].InteractSocketName);
		}

		if( ObjectState.bOffersTacticalHackRewards )
		{
			BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
			BattleData = XComGameState_BattleData(NewGameState.ModifyStateObject(class'XComGameState_BattleData', BattleData.ObjectID));
			BattleData.bTacticalHackCompleted = true;
		}
	}
	else if( TargetUnit != none )
	{
		TargetUnit.bHasBeenHacked = bHackSuccess;
		TargetUnit.UserSelectedHackReward = UserSelectedReward;
		if( TargetUnit.bHasBeenHacked )
		{
			`TRIGGERXP('XpSuccessfulHack', UnitState.GetReference(), TargetUnit.GetReference(), NewGameState);
		}
	}

	HackableObject.SetHackRewardRollMods(HackRollMods);

	// UR #95: a successful hack is an objective in the debrief
	if (bHackSuccess)
		class'UR_DebriefStats'.static.AddHack(UnitState);

	// UR #111: the hacker (and the Specialists who helped, with Pair Programming) learn from the hack
	class'UR_HackAssist'.static.OnHackDone(NewGameState, UnitState, TargetState);

	//Return the game state we have created
	return NewGameState;
}

//---------------------------------------------------------------------------------------
// Another mod's hack rule (#28): a mod that replaces the FinalizeHack rule, ours included, or adds its own (its rule
// usually calls the game's). The game's looks for the hacking screen by its exact class and does not find ours: every hack
// would succeed, with the lowest reward. The mod's rule runs with a screen the game finds, holding our screen's values.
//---------------------------------------------------------------------------------------

/// The hacking screen opens: if another mod's rule ends this hack, keep it and run it through OtherModHack_BuildGameState.
static function KeepOtherModRule(name TemplateName)
{
	local X2AbilityTemplate Template;
	local UR_NetSpike Spike;
	local UR_HackRuleHolder Holder;
	local delegate<X2AbilityTemplate.BuildNewGameStateDelegate> OurFn, WrapperFn;
	local int Idx;

	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(TemplateName);
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	OurFn = class'UR_AbilityRules'.static.FinalizeHackAbility_BuildGameState;
	WrapperFn = class'UR_AbilityRules'.static.OtherModHack_BuildGameState;
	if (Template == none || Spike == none || Template.BuildNewGameStateFn == none || Template.BuildNewGameStateFn == OurFn || Template.BuildNewGameStateFn == WrapperFn)
		return;
	Idx = Spike.HackRuleNames.Find(TemplateName);
	if (Idx == INDEX_NONE)
	{
		Idx = Spike.HackRuleNames.Length;
		Spike.HackRuleNames.AddItem(TemplateName);
		Holder = new class'UR_HackRuleHolder';
		Spike.HackRuleHolders.AddItem(Holder);
	}
	Spike.HackRuleHolders[Idx].OriginalFn = Template.BuildNewGameStateFn;
	Template.BuildNewGameStateFn = class'UR_AbilityRules'.static.OtherModHack_BuildGameState;
	class'UR_Log'.static.Add("HackingScreen: " $ TemplateName $ " ends with another mod's rule, run with the values of our screen");
}

/// The other mod's rule, then our additions to a hack (the debrief, #95, and its progress, #111).
static simulated function XComGameState OtherModHack_BuildGameState(XComGameStateContext Context)
{
	local UR_NetSpike Spike;
	local XComGameStateContext_Ability AbilityContext;
	local XComGameState NewGameState;
	local XComGameState_Unit UnitState;
	local XComGameState_BaseObject TargetState;
	local UIHackingScreen Shown, Found;
	local UIScreenStack Stack;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	AbilityContext = XComGameStateContext_Ability(Context);
	Idx = Spike != none ? Spike.HackRuleNames.Find(AbilityContext.InputContext.AbilityTemplateName) : INDEX_NONE;
	if (Idx == INDEX_NONE)
		return FinalizeHackAbility_BuildGameState(Context);

	// The game's own screen object, never shown (its class's default object: a spawned one would be ours, by the class
	// override), last in the stack for the time of the rule.
	Stack = `SCREENSTACK;
	Shown = UIHackingScreen(Stack.GetFirstInstanceOf(class'UIHackingScreen'));
	if (Shown != none && Stack.GetScreen(class'UIHackingScreen') == none)
		Found = UIHackingScreen(class'XComEngine'.static.GetClassDefaultObject(class'UIHackingScreen'));
	if (Found != none)
	{
		SetHackValues(Found, Shown);
		Stack.Screens.AddItem(Found);
		if (Stack.GetScreen(class'UIHackingScreen') != Found)
			class'UR_Log'.static.Add("HackingScreen: ERROR, the other mod's rule will not find the screen (" $ Found.Class $ ")");
	}
	NewGameState = Spike.HackRuleHolders[Idx].CallOriginal(Context);
	if (Found != none)
	{
		Stack.Screens.RemoveItem(Found);
		SetHackValues(Found, none);
	}
	if (NewGameState == none)
		return none;

	UnitState = XComGameState_Unit(NewGameState.GetGameStateForObjectID(AbilityContext.InputContext.SourceObject.ObjectID));
	TargetState = NewGameState.GetGameStateForObjectID(AbilityContext.InputContext.PrimaryTarget.ObjectID);
	if (UnitState != none && ((XComGameState_InteractiveObject(TargetState) != none && XComGameState_InteractiveObject(TargetState).bHasBeenHacked)
		|| (XComGameState_Unit(TargetState) != none && XComGameState_Unit(TargetState).bHasBeenHacked)))
		class'UR_DebriefStats'.static.AddHack(UnitState);
	class'UR_HackAssist'.static.OnHackDone(NewGameState, UnitState, TargetState);
	class'UR_Log'.static.Add("HackingScreen: the other mod's rule done, reward asked " $ (Shown != none ? Shown.SelectedHackRewardOption : -1)
		$ " at " $ (Shown != none ? Shown.GetHackChance(Shown.SelectedHackRewardOption) : -1.0) $ "%, roll " $ AbilityContext.ResultContext.StatContestResult
		$ ", reward given " $ GetHackReward(TargetState));
	return NewGameState;
}

/// The reward a hack gave (0: the lowest).
static function int GetHackReward(XComGameState_BaseObject TargetState)
{
	if (XComGameState_InteractiveObject(TargetState) != none)
		return XComGameState_InteractiveObject(TargetState).UserSelectedHackReward;
	return XComGameState_Unit(TargetState) != none ? XComGameState_Unit(TargetState).UserSelectedHackReward : -1;
}

/// What a hack rule reads on the screen (UIHackingScreen.GetHackChance). From none: cleared, nothing kept alive.
static function SetHackValues(UIHackingScreen To, UIHackingScreen From)
{
	local array<X2HackRewardTemplate> NoRewards;
	local array<int> NoMods;

	To.OriginalContext = From != none ? From.OriginalContext : none;
	To.UnitState = From != none ? From.UnitState : none;
	To.TargetUnit = From != none ? From.TargetUnit : none;
	To.ObjectState = From != none ? From.ObjectState : none;
	To.HackTargetObject = From != none ? From.HackTargetObject : none;
	To.HackOffense = From != none ? From.HackOffense : 0.0;
	To.HackDefense = From != none ? From.HackDefense : 0.0;
	To.SelectedHackRewardOption = From != none ? From.SelectedHackRewardOption : 0;
	To.HackRewards = NoRewards;
	To.HackRollMods = NoMods;
	if (From == none)
		return;
	To.HackRewards = From.HackRewards;
	To.HackRollMods = From.HackRollMods;
}
