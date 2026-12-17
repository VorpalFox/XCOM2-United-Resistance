//---------------------------------------------------------------------------------------
//  FILE:    UR_MindControl.uc
//  PURPOSE: #127: a mind-controlled soldier on the co-op host. With the Community Highlander, the game moves the
//           unit to its controller's group (X2Effect_MindControl.UpdateAIData) only in a single player game (its issue
//           188), and the host is a multiplayer game while a connection exists. The soldier stayed in the XCOM group:
//           each XCOM turn, the game gave its actions to the aliens' AI, which ended the XCOM turn at once, for every
//           player; at the end of the control, the game took it out of the XCOM group for good (never an action
//           again). Here, on the 'MindControlled' event (immediate: in the effect's own game state), the host does what
//           the game does in solo. Without the Highlander the game does it itself: nothing done. The release is left to
//           the game (it runs in multiplayer too).
//           Registered by X2EventListener_UnitedResistance (UR_ImmediateEventListenerTemplate).
//---------------------------------------------------------------------------------------

class UR_MindControl extends Object;

/// Host: a unit was just mind-controlled (EventData: the unit in the effect's game state, not submitted yet).
static function EventListenerReturn OnMindControlled(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_Unit Unit, Instigator;
	local XComGameStateContext_Ability AbilityContext;
	local XComGameState_AIPlayerData AIData;

	Unit = XComGameState_Unit(EventData);
	if (Unit == none || GameState == none || !class'UR_Session'.static.IsCoopHostActive() || `XENGINE.IsSinglePlayerGame()
		|| !IsHighlanderLoaded())
	{
		return ELR_NoInterrupt;
	}
	// Same as X2Effect_MindControl.UpdateAIData (the Highlander's version: any team but the neutral one)
	AbilityContext = XComGameStateContext_Ability(GameState.GetContext());
	Instigator = Unit;
	if (AbilityContext != none)
		Instigator = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(AbilityContext.InputContext.SourceObject.ObjectID));
	if (Instigator == none || Instigator.GetTeam() == eTeam_Neutral)
		return ELR_NoInterrupt;
	AIData = XComGameState_AIPlayerData(GameState.ModifyStateObject(class'XComGameState_AIPlayerData', Instigator.GetAIPlayerDataID(true)));
	AIData.UpdateForMindControlledUnit(GameState, Unit, Instigator.GetReference());
	class'UR_Log'.static.Add("MindControl: " $ Unit.GetFullName() $ " mind-controlled by " $ Instigator.GetMyTemplateName()
		$ ", moved to its group (the Highlander skips it in multiplayer)");
	return ELR_NoInterrupt;
}

/// The Community Highlander's X2Effect_MindControl is the one in use.
static function bool IsHighlanderLoaded()
{
	return DynamicLoadObject("XComGame.CHHelpers", class'Class', true) != none;
}
