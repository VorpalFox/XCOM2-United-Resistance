//---------------------------------------------------------------------------------------
//  FILE:    X2EventListener_UnitedResistance.uc
//  PURPOSE: The mod's event listeners, registered by the game like its own (X2EventListenerTemplate): in a mission,
//           the achievements of a co-op session (UR_Achievements, audit S5), the shared kills (UR_SharedKills, #113), the
//           mind-controlled units' groups on the host (UR_MindControl, #127), the mission debrief's numbers (UR_DebriefStats, #95), the Resistance militia (UR_Militia, #124);
//           on the Avenger, the squad screen's 8 slots and squad size sitrep (UR_BiggerMissions, #96).
//---------------------------------------------------------------------------------------

class X2EventListener_UnitedResistance extends X2EventListener;

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;

	Templates.AddItem(CreateCoopAchievements());
	Templates.AddItem(CreateSharedKills());
	Templates.AddItem(CreateMindControl());
	Templates.AddItem(CreateDebriefStats());
	Templates.AddItem(CreateBigSquad());
	Templates.AddItem(CreateMilitia());
	return Templates;
}

/// #113: a kill shared with the soldiers of the other players who damaged the enemy this turn (UR_SharedKills).
static function X2EventListenerTemplate CreateSharedKills()
{
	local X2EventListenerTemplate Template;

	`CREATE_X2TEMPLATE(class'X2EventListenerTemplate', Template, 'UR_SharedKills');
	Template.RegisterInTactical = true;
	Template.AddEvent('UnitDied', class'UR_SharedKills'.static.OnUnitDied);
	return Template;
}

/// #95: the mission debrief's numbers, counted by the host (UR_DebriefStats).
static function X2EventListenerTemplate CreateDebriefStats()
{
	local X2EventListenerTemplate Template;

	`CREATE_X2TEMPLATE(class'X2EventListenerTemplate', Template, 'UR_DebriefStats');
	Template.RegisterInTactical = true;
	Template.AddEvent('OnTacticalBeginPlay', class'UR_DebriefStats'.static.OnTacticalBeginPlay);
	Template.AddEvent('AbilityActivated', class'UR_DebriefStats'.static.OnAbilityActivated);
	Template.AddEvent('UnitTakeEffectDamage', class'UR_DebriefStats'.static.OnUnitTookDamage);
	Template.AddEvent('UnitDied', class'UR_DebriefStats'.static.OnUnitDied);
	Template.AddEvent('UnitEvacuated', class'UR_DebriefStats'.static.OnUnitEvacuated);
	Template.AddEvent('TacticalGameEnd', class'UR_DebriefStats'.static.OnTacticalGameEnd);
	return Template;
}

/// #127: a mind-controlled unit moved to its controller's group, in the effect's own game state (UR_MindControl).
static function X2EventListenerTemplate CreateMindControl()
{
	local UR_ImmediateEventListenerTemplate Template;

	`CREATE_X2TEMPLATE(class'UR_ImmediateEventListenerTemplate', Template, 'UR_MindControl');
	Template.RegisterInTactical = true;
	Template.AddEvent('MindControlled', class'UR_MindControl'.static.OnMindControlled);
	return Template;
}

/// #124: a Resistance militia for a player whose soldiers are all out, at the start of an XCOM turn (UR_Militia, host).
static function X2EventListenerTemplate CreateMilitia()
{
	local X2EventListenerTemplate Template;

	`CREATE_X2TEMPLATE(class'X2EventListenerTemplate', Template, 'UR_Militia');
	Template.RegisterInTactical = true;
	Template.AddEvent('PlayerTurnBegun', class'UR_Militia'.static.OnPlayerTurnBegun);
	return Template;
}

/// #96: the squad screen's slots and the mission's squad size sitrep, inside the screen's opening (UR_BiggerMissions).
static function X2EventListenerTemplate CreateBigSquad()
{
	local UR_ImmediateEventListenerTemplate Template;

	`CREATE_X2TEMPLATE(class'UR_ImmediateEventListenerTemplate', Template, class'UR_BiggerMissions'.const.BIG_SQUAD_LISTENER);
	Template.RegisterInStrategy = true; // (on a save loaded on the Avenger: UR_BiggerMissions.RegisterSquadListener)
	Template.AddEvent('EnterSquadSelect', class'UR_BiggerMissions'.static.OnEnterSquadSelect);
	return Template;
}

static function X2EventListenerTemplate CreateCoopAchievements()
{
	local X2EventListenerTemplate Template;

	`CREATE_X2TEMPLATE(class'X2EventListenerTemplate', Template, 'UR_CoopAchievements');
	Template.RegisterInTactical = true;
	Template.AddEvent('OnTacticalBeginPlay', class'UR_Achievements'.static.OnTacticalBeginPlay);
	Template.AddEvent('TacticalGameEnd', class'UR_Achievements'.static.OnTacticalGameEnd);
	Template.AddEvent('UnitDied', class'UR_Achievements'.static.OnUnitDied);
	Template.AddEvent('KillMail', class'UR_Achievements'.static.OnKillMail);
	Template.AddEvent('WeaponKillType', class'UR_Achievements'.static.OnWeaponKillType);
	Template.AddEvent('OnMissionObjectiveComplete', class'UR_Achievements'.static.OnMissionObjectiveComplete);
	Template.AddEvent('FocusLevelChanged', class'UR_Achievements'.static.OnFocusLevelChanged);
	Template.AddEvent('AbilityActivated', class'UR_Achievements'.static.OnAbilityActivated);
	return Template;
}
