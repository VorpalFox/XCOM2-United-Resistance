//---------------------------------------------------------------------------------------
//  FILE:    UR_SharedKills.uc
//  PURPOSE: Co-op extra (#113): an enemy damaged this turn by the soldiers of several players. The soldier who kills
//           it keeps the kill (the game's); the soldiers of the other players who damaged it this turn share
//           AssistKillShare of a kill toward their promotion (as a game's assists: half a kill split between them).
//           The game rounds KillCount (half a kill would already count as one): the fractions are kept on the soldier
//           (unit value SHARED_KILLS_VALUE, never cleaned up) and KillCount gets each whole kill they reach.
//           The game itself already gives every other soldier a kill assist, whatever it did (all the players'
//           soldiers are under the same XCOM player): this comes on top.
//           Host only, from the 'UnitDied' event (X2EventListener_UnitedResistance): the new values reach the players
//           with the history, no command of our own.
//           XP, the whole co-op campaign, the host alone too (#96, not in a plain solo game): each kill credits KillCreditScale of a kill to its killer, through
//           the same fractions (the game's whole kill taken back from KillCount). Part of the bigger missions tweak.
//---------------------------------------------------------------------------------------

class UR_SharedKills extends Object config(Game);

const SHARED_KILLS_VALUE = 'UR_SharedKills'; // a soldier's shared kills so far, fractions included

var config float AssistKillShare; // the part of a kill split between the soldiers of the other players who damaged the enemy this turn (0: off)
var config float KillCreditScale; // the part of a kill its killer is credited with, campaign missions (1: the game's whole kill)

/// Host: an enemy died (the state submitted: its damage this turn, the killer's kill, are in the history).
static function EventListenerReturn OnUnitDied(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_Unit Dead, Killer;
	local array<int> AssistIDs;

	Dead = XComGameState_Unit(EventData);
	if (Dead == none || (Dead.GetTeam() != eTeam_Alien && Dead.GetTeam() != eTeam_TheLost))
		return ELR_NoInterrupt; // (as the game: only these give kills)
	Killer = FindKiller(Dead, GameState);
	if (Killer == none)
		return ELR_NoInterrupt; // nobody got the kill (environment, a unit that earns none): nothing to share
	if (default.KillCreditScale > 0 && default.KillCreditScale < 1 && IsCampaignHost() && class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS))
		ScaleKillCredit(Dead, Killer);
	if (default.AssistKillShare <= 0 || !class'UR_Session'.static.IsCoopHostActive())
		return ELR_NoInterrupt;
	AssistIDs = FindAssists(Dead, Killer);
	if (AssistIDs.Length > 0)
		GiveAssists(Dead, Killer, AssistIDs);
	return ELR_NoInterrupt;
}

/// A campaign mission on the host of a hosted game, alone or not (the rules run there; a client gets the history).
static function bool IsCampaignHost()
{
	local X2TacticalGameRuleset Rules;

	Rules = `TACTICALRULES;
	return Rules != none && X2TacticalMPGameRuleset(Rules) == none && !class'X2TacticalGameRulesetDataStructures'.static.TacticalOnlyGameMode()
		&& class'UR_Session'.static.IsHosted();
}

/// #96: the killer gets KillCreditScale of the kill instead of the game's whole kill, through the fractions as the
/// shared kills (the game rounds KillCount).
static function ScaleKillCredit(XComGameState_Unit Dead, XComGameState_Unit Killer)
{
	local XComGameState NewGameState;
	local UnitValue SharedValue;
	local float Credit, Before, After;

	if (Killer.GetTeam() != eTeam_XCom || !Killer.IsSoldier())
		return;
	Credit = Dead.GetMyTemplate().KillContribution;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR_SharedKills.ScaleKillCredit");
	Killer = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Killer.ObjectID));
	Killer.GetUnitValue(SHARED_KILLS_VALUE, SharedValue);
	Before = SharedValue.fValue;
	After = Before + Credit * default.KillCreditScale;
	Killer.SetUnitFloatValue(SHARED_KILLS_VALUE, After, eCleanup_Never);
	Killer.KillCount += FFloor(After + 0.001) - FFloor(Before + 0.001) - Credit;
	class'UR_Log'.static.Add("SharedKills: " $ Killer.GetFullName() $ "'s kill of " $ Dead.GetMyTemplate().CharacterGroupName $ " credits "
		$ (Credit * default.KillCreditScale) $ ", shared kills " $ After $ ", kills now " $ Killer.KillCount);
	`TACTICALRULES.SubmitGameState(NewGameState);
}

/// The unit the game gave the kill to (its KilledUnits, in the same state; a Templar's ghost: already its Templar).
static function XComGameState_Unit FindKiller(XComGameState_Unit Dead, XComGameState GameState)
{
	local XComGameState_Unit Unit;
	local array<StateObjectReference> Kills;

	foreach GameState.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Kills = Unit.GetKills(); // (KilledUnits is protected)
		if (Kills.Find('ObjectID', Dead.ObjectID) != INDEX_NONE)
			return Unit;
	}
	return none;
}

/// The soldiers of the other players (not the killer's) who damaged the enemy since the XCOM turn began, each once.
static function array<int> FindAssists(XComGameState_Unit Dead, XComGameState_Unit Killer)
{
	local XComGameStateHistory History;
	local XComGameState_Unit Source;
	local DamageResult Result;
	local array<int> AssistIDs;
	local int TurnBegin, KillerOwner;

	History = `XCOMHISTORY;
	TurnBegin = class'UR_TurnSync'.static.FindTurnBegin(-1, true);
	KillerOwner = class'UR_Ownership'.static.GetOwner(Killer.ObjectID);
	foreach Dead.DamageResults(Result)
	{
		if (Result.DamageAmount <= 0 || Result.Context == none || Result.Context.AssociatedState == none
			|| Result.Context.AssociatedState.HistoryIndex < TurnBegin)
			continue; // no damage, or before this turn
		Source = XComGameState_Unit(History.GetGameStateForObjectID(Result.SourceEffect.SourceStateObjectRef.ObjectID));
		if (Source != none && Source.GhostSourceUnit.ObjectID > 0)
			Source = XComGameState_Unit(History.GetGameStateForObjectID(Source.GhostSourceUnit.ObjectID)); // (as the game: the ghost's Templar)
		if (Source == none || Source.ObjectID == Killer.ObjectID || AssistIDs.Find(Source.ObjectID) != INDEX_NONE)
			continue;
		if (Source.GetTeam() != eTeam_XCom || !Source.CanEarnXp() || !Source.IsAlive())
			continue;
		if (class'UR_Ownership'.static.GetOwner(Source.ObjectID) == KillerOwner)
			continue; // the same player: the game's own assist is enough
		AssistIDs.AddItem(Source.ObjectID);
	}
	return AssistIDs;
}

static function GiveAssists(XComGameState_Unit Dead, XComGameState_Unit Killer, array<int> AssistIDs)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Assist;
	local UnitValue RankUpValue, SharedValue;
	local float Share, Before, After;
	local int UnitID;

	Share = default.AssistKillShare * Dead.GetMyTemplate().KillContribution / AssistIDs.Length;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR_SharedKills.GiveAssists");
	foreach AssistIDs(UnitID)
	{
		Assist = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', UnitID));
		// 1) The fractions on the soldier, 2) KillCount gets the whole kills reached (never rounded up by the game)
		Assist.GetUnitValue(SHARED_KILLS_VALUE, SharedValue);
		Before = SharedValue.fValue;
		After = Before + Share;
		Assist.SetUnitFloatValue(SHARED_KILLS_VALUE, After, eCleanup_Never);
		Assist.KillCount += FFloor(After + 0.001) - FFloor(Before + 0.001); // (0.001: three thirds make a whole kill)
		class'UR_DebriefStats'.static.AddKillShare(UnitID, Share); // #95: the debrief's kills
		class'UR_Log'.static.Add("SharedKills: " $ Assist.GetFullName() $ " (" $ class'UR_Ownership'.static.OwnerName(class'UR_Ownership'.static.GetOwner(UnitID))
			$ ") shares " $ Killer.GetFullName() $ "'s kill of " $ Dead.GetMyTemplate().CharacterGroupName $ " with " $ (AssistIDs.Length - 1)
			$ " other(s): +" $ Share $ ", shared kills " $ After $ ", kills now " $ Assist.KillCount);
		// As the game for the killer: the promotion message, once per mission
		if (Assist.IsSoldier() && Assist.CanRankUpSoldier() && !class'X2TacticalGameRulesetDataStructures'.static.TacticalOnlyGameMode())
		{
			Assist.GetUnitValue('RankUpMessage', RankUpValue);
			if (RankUpValue.fValue == 0)
			{
				`XEVENTMGR.TriggerEvent('RankUpMessage', Assist, Assist, NewGameState);
				Assist.SetUnitFloatValue('RankUpMessage', 1, eCleanup_BeginTactical);
			}
		}
	}
	`TACTICALRULES.SubmitGameState(NewGameState);
}
