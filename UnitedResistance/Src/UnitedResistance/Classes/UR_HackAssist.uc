//---------------------------------------------------------------------------------------
//  FILE:    UR_HackAssist.uc
//  PURPOSE: #111, a co-op incentive: Specialists help the hacks of the soldiers next to them.
//           Bonus, once Pair Programming is bought in the GTS (PairProgrammingUnlock, UR_AcademyUnlocks): every
//           Specialist on one of the 8 tiles around the hacker or around the hacked target (its main tile) adds
//           HackAssistShare of their own hacking to the hack; the shares add up. The base game reads the hacker's
//           hacking once, when the hacking screen opens (UIHackingScreen.HackOffense, read back by the FinalizeHack
//           rule through GetHackChance): UR_UIHackingScreen adds the bonus there, so the chance shown is the one
//           rolled. The positions are the same on every machine: the clients' screens show the same bonus.
//           Progress (UR_AbilityRules.FinalizeHackAbility_BuildGameState, the hack done, success or not; not a
//           canceled one): the hacker +1 hacking for good, from the start of the campaign; with Pair Programming,
//           each Specialist who helped too.
//           Any player's soldiers and Specialists: no rule on who owns whom. Solo too (the host's rule).
//---------------------------------------------------------------------------------------

class UR_HackAssist extends Object config(Game);

const PAIR_PROGRAMMING = 'PairProgrammingUnlock';
const SPECIALIST_CLASS = 'Specialist';
const HACK_PROGRESS = 1;

var config float HackAssistShare; // 0.2: the part of each helping Specialist's hacking added to the hack; 0: off

/// Pair Programming bought in the GTS (this campaign).
static function bool HasPairProgramming()
{
	local XComGameState_HeadquartersXCom XComHQ;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	return XComHQ != none && XComHQ.HasSoldierUnlockTemplate(PAIR_PROGRAMMING);
}

/// The Specialists who help this hack (none before Pair Programming): XCOM, alive, on the map, next to the hacker or
/// the target. The hacker is never its own helper; a Specialist next to both counts once.
static function GetHelpers(XComGameState_Unit Hacker, XComGameState_BaseObject Target, out array<XComGameState_Unit> Assistants)
{
	local XComGameState_Unit Unit;
	local TTile TargetTile;
	local bool bHasTargetTile;

	Assistants.Length = 0;
	if (Hacker == none || default.HackAssistShare <= 0 || !HasPairProgramming() || !class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_PAIR_PROGRAMMING))
		return;
	bHasTargetTile = GetTargetTile(Target, TargetTile);
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.ObjectID == Hacker.ObjectID || Unit.GetSoldierClassTemplateName() != SPECIALIST_CLASS || Unit.GetTeam() != eTeam_XCom
			|| !Unit.IsAlive() || Unit.bRemovedFromPlay || Unit.IsIncapacitated())
			continue;
		if (class'UR_Pings'.static.IsNear(Unit.TileLocation, Hacker.TileLocation) || (bHasTargetTile && class'UR_Pings'.static.IsNear(Unit.TileLocation, TargetTile)))
			Assistants.AddItem(Unit);
	}
}

/// The hacked target's tile: a unit's (a big robot: its main tile), an interactive object's.
static function bool GetTargetTile(XComGameState_BaseObject Target, out TTile Tile)
{
	if (XComGameState_Unit(Target) != none)
	{
		Tile = XComGameState_Unit(Target).TileLocation;
		return true;
	}
	if (XComGameState_InteractiveObject(Target) != none)
	{
		Tile = XComGameState_InteractiveObject(Target).TileLocation;
		return true;
	}
	return false;
}

/// The hacking added to this hack by the Specialists around (UR_UIHackingScreen.InitScreen), rounded.
static function int AssistBonus(XComGameState_Unit Hacker, XComGameState_BaseObject Target)
{
	local array<XComGameState_Unit> Assistants;
	local XComGameState_Unit Helper;
	local float Bonus;

	GetHelpers(Hacker, Target, Assistants);
	foreach Assistants(Helper)
		Bonus += Helper.GetCurrentStat(eStat_Hacking) * default.HackAssistShare;
	if (Assistants.Length > 0)
		class'UR_Log'.static.Add("HackAssist: " $ Hacker.GetFullName() $ " helped by " $ Assistants.Length $ " Specialist(s): +" $ Round(Bonus) $ " hacking");
	return Round(Bonus);
}

/// Host or solo, the FinalizeHack rule: the hacker (already in NewGameState) and the Specialists who helped learn from
/// the hack. Before the rule's own changes: the helpers are those of the screen (nobody moved since).
static function OnHackDone(XComGameState NewGameState, XComGameState_Unit Hacker, XComGameState_BaseObject Target)
{
	local array<XComGameState_Unit> Assistants;
	local XComGameState_Unit Helper;

	if (Hacker == none || !Hacker.IsSoldier() || !class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_PAIR_PROGRAMMING))
		return;
	GetHelpers(Hacker, Target, Assistants);
	AddHacking(Hacker);
	foreach Assistants(Helper)
		AddHacking(XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Helper.ObjectID)));
	class'UR_Log'.static.Add("HackAssist: " $ Hacker.GetFullName() $ " +" $ HACK_PROGRESS $ " hacking after the hack"
		$ (Assistants.Length > 0 ? ", and " $ Assistants.Length $ " helping Specialist(s)" : ""));
}

/// +HACK_PROGRESS hacking for good (the base stat, kept after the mission), and for the rest of this mission.
static function AddHacking(XComGameState_Unit Unit)
{
	local float Current;

	Current = Unit.GetCurrentStat(eStat_Hacking);
	Unit.SetBaseMaxStat(eStat_Hacking, Unit.GetBaseStat(eStat_Hacking) + HACK_PROGRESS);
	Unit.SetCurrentStat(eStat_Hacking, Current + HACK_PROGRESS);
}
