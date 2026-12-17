//---------------------------------------------------------------------------------------
//  FILE:    X2EventListener_UnitedResistance.uc
//  PURPOSE: The mod's event listeners, registered by the game like its own (X2EventListenerTemplate): in a mission,
//           the achievements of a co-op session (UR_Achievements, audit S5), the shared kills (UR_SharedKills, #113), the
//           mind-controlled units' groups on the host (UR_MindControl, #127).
//---------------------------------------------------------------------------------------

class X2EventListener_UnitedResistance extends X2EventListener;

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;

	Templates.AddItem(CreateCoopAchievements());
	Templates.AddItem(CreateSharedKills());
	Templates.AddItem(CreateMindControl());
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

/// #127: a mind-controlled unit moved to its controller's group, in the effect's own game state (UR_MindControl).
static function X2EventListenerTemplate CreateMindControl()
{
	local UR_ImmediateEventListenerTemplate Template;

	`CREATE_X2TEMPLATE(class'UR_ImmediateEventListenerTemplate', Template, 'UR_MindControl');
	Template.RegisterInTactical = true;
	Template.AddEvent('MindControlled', class'UR_MindControl'.static.OnMindControlled);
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
