//---------------------------------------------------------------------------------------
//  FILE:    UR_MindControl.uc
//  PURPOSE: #127: a mind-controlled soldier on the co-op host. With the Community Highlander, the game moves the
//           unit to its controller's group (X2Effect_MindControl.UpdateAIData) only in a single player game (its issue
//           188), and the host is a multiplayer game while a connection exists. The soldier stayed in the XCOM group:
//           each XCOM turn, the game gave its actions to the aliens' AI, which ended the XCOM turn at once, for every
//           player; at the end of the control, the game took it out of the XCOM group for good (never an action
//           again). Here, on the 'MindControlled' event (immediate: in the effect's own game state, after the game's
//           own update), the host does what the game does in solo when the unit is not in its controller's group yet.
//           Without the Highlander the game already did it: nothing done (done twice, the release would send the unit
//           back to its controller's group). The release is left to the game (it runs in multiplayer too).
//           Registered by X2EventListener_UnitedResistance (UR_ImmediateEventListenerTemplate). Autotest: -MindControl.
//---------------------------------------------------------------------------------------

class UR_MindControl extends Object;

/// Host: a unit was just mind-controlled (EventData: the unit in the effect's game state, not submitted yet).
static function EventListenerReturn OnMindControlled(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_Unit Unit, Instigator;
	local XComGameState_AIPlayerData AIData;

	Unit = XComGameState_Unit(EventData);
	if (Unit == none || GameState == none || !class'UR_Session'.static.IsCoopHostActive())
		return ELR_NoInterrupt;
	Instigator = FindInstigator(Unit, GameState);
	// (the Highlander's test: any team but the neutral one)
	if (Instigator == none || Instigator.ObjectID == Unit.ObjectID || Instigator.GetTeam() == eTeam_Neutral)
		return ELR_NoInterrupt;
	if (IsInGroupOf(Unit, Instigator, GameState))
	{
		class'UR_Log'.static.Add("MindControl: " $ Unit.GetFullName() $ " mind-controlled by " $ Instigator.GetMyTemplateName()
			$ ", already in its group (the game did it)");
		return ELR_NoInterrupt;
	}
	// Same as X2Effect_MindControl.UpdateAIData
	AIData = XComGameState_AIPlayerData(GameState.ModifyStateObject(class'XComGameState_AIPlayerData', Instigator.GetAIPlayerDataID(true)));
	AIData.UpdateForMindControlledUnit(GameState, Unit, Instigator.GetReference());
	class'UR_Log'.static.Add("MindControl: " $ Unit.GetFullName() $ " mind-controlled by " $ Instigator.GetMyTemplateName()
		$ ", moved to its group (the game skipped it in multiplayer)");
	return ELR_NoInterrupt;
}

/// The unit whose ability applied the effect (the game's choice), else the unit itself.
static function XComGameState_Unit FindInstigator(XComGameState_Unit Unit, XComGameState GameState)
{
	local XComGameStateContext_Ability AbilityContext;

	AbilityContext = XComGameStateContext_Ability(GameState.GetContext());
	if (AbilityContext == none)
		return Unit;
	return XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(AbilityContext.InputContext.SourceObject.ObjectID));
}

/// Both units in the same group, as GameState leaves the groups (if given), else as the history has them.
static function bool IsInGroupOf(XComGameState_Unit Unit, XComGameState_Unit Other, optional XComGameState GameState)
{
	local XComGameState_AIGroup Group;

	Group = FindGroup(Unit.ObjectID, GameState);
	return Group != none && Group.m_arrMembers.Find('ObjectID', Other.ObjectID) != INDEX_NONE;
}

/// The group holding the unit, each group as GameState leaves it (if given), else as the history has it.
static function XComGameState_AIGroup FindGroup(int UnitID, optional XComGameState GameState)
{
	local XComGameState_AIGroup Group, NewGroup;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_AIGroup', Group)
	{
		if (GameState != none)
		{
			NewGroup = XComGameState_AIGroup(GameState.GetGameStateForObjectID(Group.ObjectID));
			if (NewGroup != none)
				Group = NewGroup;
		}
		if (Group.m_arrMembers.Find('ObjectID', UnitID) != INDEX_NONE)
			return Group;
	}
	return none;
}
