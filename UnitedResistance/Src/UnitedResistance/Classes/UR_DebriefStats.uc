//---------------------------------------------------------------------------------------
//  FILE:    UR_DebriefStats.uc
//  PURPOSE: #95, the mission debrief's numbers: the host counts them itself during a co-op mission, from the game's
//           events (X2EventListener_UnitedResistance), with the debrief's own definitions (the game's analytics miss or
//           blur several: no dodge, no friendly damage, no damage absorbed, the infirmary's hours as healing...):
//           - kills: the game's kill (1) and our shared kills' fractions (#92/#113, UR_SharedKills.GiveAssists);
//           - shots: an aimed ability (standard aim, not indirect fire: no grenade) on a unit; a hit is any hit result
//             the game counts as one (a graze included); a miss's hit chance kept (the likeliest missed, the
//             "stormtrooper" misses at STORMTROOPER_CHANCE or more);
//           - on the soldier: enemy shots (targeted), missed or grazed (dodges);
//           - damage, from each damage result once (UnitTakeEffectDamage, the results already read kept per unit): to
//             enemies (dealt, the biggest), taken (HP lost), absorbed (armour and shields), to allies (XCOM, Resistance);
//           - healed: HP a soldier's ability gave back to XCOM units (the state before and after);
//           - objectives: a successful hack (UR_AbilityRules), an interaction with an objective, a unit carried to the
//             evac;
//           - tiles moved (each move's path, once: not its interrupted part), overwatch kills (reaction fire), the HP
//             left at the end (and at full health), dead or not.
//           The values are kept in UR_NetSpike (flat arrays: a soldier's NUM_STATS values in a row), fixed at the end
//           of the mission (names, players), then sent to each player on its after-action screen (UR_Debrief: the
//           client says it is there, CMD_DEBRIEF_HERE). Host of a co-op mission only; the clients receive.
//           With them, the campaign records they beat (UR_CampaignRecords).
//---------------------------------------------------------------------------------------

class UR_DebriefStats extends Object;

const CMD_DEBRIEF_HERE = "UR_DebriefHere";       // C -> H: we are on the after-action screen
const CMD_DEBRIEF_SOLDIER = "UR_DebriefSoldier"; // H -> C: int index, int unit, int player's slot, the name (UR_Chat.AddText), NUM_STATS ints
const CMD_DEBRIEF_END = "UR_DebriefEnd";         // H -> C: int soldiers sent

const STAT_KILLS = 0;          // in hundredths (shared kills' fractions)
const STAT_SHOTS = 1;
const STAT_HITS = 2;
const STAT_MISSES = 3;
const STAT_BAD_MISSES = 4;     // missed at STORMTROOPER_CHANCE or more
const STAT_WORST_MISS = 5;     // the highest hit chance missed (0: none)
const STAT_DODGES = 6;
const STAT_TARGETED = 7;
const STAT_DEALT = 8;
const STAT_BIGGEST_HIT = 9;
const STAT_TAKEN = 10;
const STAT_ABSORBED = 11;
const STAT_FRIENDLY = 12;
const STAT_HEALED = 13;
const STAT_OBJECTIVES = 14;
const STAT_TILES = 15;
const STAT_OVERWATCH_KILLS = 16;
const STAT_FINAL_HP = 17;
const STAT_DEAD = 18;
const STAT_MAX_HP = 19;      // the HP at full health (the survivor needs half of them lost)
const NUM_STATS = 20;

const STORMTROOPER_CHANCE = 80;

//---------------------------------------------------------------------------------------
// The soldiers' rows
//---------------------------------------------------------------------------------------

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}

static function bool IsCounting()
{
	return class'UR_Session'.static.IsCoopHostActive();
}

/// A soldier of the squad (not a VIP, not a mind-controlled enemy).
static function bool IsSoldier(XComGameState_Unit Unit)
{
	return Unit != none && Unit.IsSoldier() && Unit.GetTeam() == eTeam_XCom;
}

static function bool IsEnemy(XComGameState_Unit Unit)
{
	return Unit != none && (Unit.GetTeam() == eTeam_Alien || Unit.GetTeam() == eTeam_TheLost);
}

static function bool IsAlly(XComGameState_Unit Unit)
{
	return Unit != none && (Unit.GetTeam() == eTeam_XCom || Unit.GetTeam() == eTeam_Resistance);
}

/// The soldier's row (added the first time), INDEX_NONE for any other unit.
static function int RowOf(UR_NetSpike Spike, XComGameState_Unit Unit)
{
	local int Row, Idx;

	if (!IsSoldier(Unit))
		return INDEX_NONE;
	Row = Spike.DebriefIDs.Find(Unit.ObjectID);
	if (Row != INDEX_NONE)
		return Row;
	Row = Spike.DebriefIDs.Length;
	Spike.DebriefIDs.AddItem(Unit.ObjectID);
	Spike.DebriefSlots.AddItem(class'UR_Players'.const.HOST_SLOT);
	Spike.DebriefNames.AddItem(Unit.GetFullName());
	for (Idx = 0; Idx < NUM_STATS; ++Idx)
		Spike.DebriefValues.AddItem(0);
	return Row;
}

static function int StatOf(UR_NetSpike Spike, int Row, int Stat)
{
	return Spike.DebriefValues[Row * NUM_STATS + Stat];
}

static function AddStat(UR_NetSpike Spike, XComGameState_Unit Unit, int Stat, int Amount)
{
	local int Row;

	Row = RowOf(Spike, Unit);
	if (Row != INDEX_NONE)
		Spike.DebriefValues[Row * NUM_STATS + Stat] += Amount;
}

static function KeepMax(UR_NetSpike Spike, XComGameState_Unit Unit, int Stat, int Value)
{
	local int Row;

	Row = RowOf(Spike, Unit);
	if (Row != INDEX_NONE && Value > Spike.DebriefValues[Row * NUM_STATS + Stat])
		Spike.DebriefValues[Row * NUM_STATS + Stat] = Value;
}

static function XComGameState_Unit GetUnit(int ObjectID)
{
	return XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(ObjectID));
}

//---------------------------------------------------------------------------------------
// The mission's events (host)
//---------------------------------------------------------------------------------------

/// A new mission: the last one's numbers go (both sides: a client never shows an old debrief).
static function EventListenerReturn OnTacticalBeginPlay(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike == none)
		return ELR_NoInterrupt;
	ClearDebrief(Spike);
	return ELR_NoInterrupt;
}

static function ClearDebrief(UR_NetSpike Spike)
{
	Spike.DebriefIDs.Length = 0;
	Spike.DebriefSlots.Length = 0;
	Spike.DebriefNames.Length = 0;
	Spike.DebriefValues.Length = 0;
	Spike.DebriefDamageIDs.Length = 0;
	Spike.DebriefDamageSeen.Length = 0;
	Spike.DebriefArrived.Length = 0;
	Spike.bDebriefReady = false;
	Spike.DebriefRecordSlots.Length = 0;
	Spike.DebriefRecordKeys.Length = 0;
	Spike.DebriefRecordValues.Length = 0;
	Spike.RecordMetrics.Length = 0; // (a mission left without its after-action screen: not written)
	Spike.RecordValues.Length = 0;
}

/// Shots, moves, heals, objective interactions.
static function EventListenerReturn OnAbilityActivated(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameStateContext_Ability Context;
	local XComGameState_Unit Source;
	local UR_NetSpike Spike;
	local int Idx;

	Context = XComGameStateContext_Ability(GameState.GetContext());
	Spike = GetSpike();
	if (Context == none || Spike == none || !IsCounting() || Context.InterruptionStatus == eInterruptionStatus_Interrupt)
		return ELR_NoInterrupt; // (an interrupted move or shot: counted with its resumed part)
	Source = GetUnit(Context.InputContext.SourceObject.ObjectID);
	CountShot(Spike, Context, Source);
	for (Idx = 0; Idx < Context.InputContext.MovementPaths.Length; ++Idx)
		AddStat(Spike, GetUnit(Context.InputContext.MovementPaths[Idx].MovingUnitRef.ObjectID), STAT_TILES, Max(0, Context.InputContext.MovementPaths[Idx].MovementTiles.Length - 1));
	if (IsSoldier(Source))
	{
		CountHeal(Spike, GameState, Source, Context.InputContext.PrimaryTarget.ObjectID);
		for (Idx = 0; Idx < Context.InputContext.MultiTargets.Length; ++Idx)
			CountHeal(Spike, GameState, Source, Context.InputContext.MultiTargets[Idx].ObjectID);
		if (XComGameState_InteractiveObject(`XCOMHISTORY.GetGameStateForObjectID(Context.InputContext.PrimaryTarget.ObjectID)) != none
			&& Left(string(Context.InputContext.AbilityTemplateName), 8) == "Interact"
			&& class'Helpers'.static.IsObjectiveTarget(Context.InputContext.PrimaryTarget.ObjectID))
			AddStat(Spike, Source, STAT_OBJECTIVES, 1);
	}
	return ELR_NoInterrupt;
}

/// An aimed shot (standard aim, not indirect fire) at a unit: the shooter's accuracy, the target's dodges.
static function CountShot(UR_NetSpike Spike, XComGameStateContext_Ability Context, XComGameState_Unit Source)
{
	local X2AbilityTemplate Template;
	local X2AbilityToHitCalc_StandardAim Aim;
	local XComGameState_Unit Target;
	local EAbilityHitResult Result;
	local bool bHit;

	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(Context.InputContext.AbilityTemplateName);
	Aim = Template != none ? X2AbilityToHitCalc_StandardAim(Template.AbilityToHitCalc) : none;
	Target = GetUnit(Context.InputContext.PrimaryTarget.ObjectID);
	if (Aim == none || Aim.bIndirectFire || Template.Hostility != eHostility_Offensive || Target == none || Source == none)
		return;
	Result = Context.ResultContext.HitResult;
	bHit = class'XComGameStateContext_Ability'.static.IsHitResultHit(Result);
	if (IsSoldier(Source) && !IsAlly(Target))
	{
		AddStat(Spike, Source, STAT_SHOTS, 1);
		AddStat(Spike, Source, bHit ? STAT_HITS : STAT_MISSES, 1);
		if (!bHit)
		{
			KeepMax(Spike, Source, STAT_WORST_MISS, Context.ResultContext.CalculatedHitChance);
			if (Context.ResultContext.CalculatedHitChance >= STORMTROOPER_CHANCE)
				AddStat(Spike, Source, STAT_BAD_MISSES, 1);
		}
	}
	if (IsEnemy(Source) && IsSoldier(Target))
	{
		AddStat(Spike, Target, STAT_TARGETED, 1);
		if (!bHit || Result == eHit_Graze)
			AddStat(Spike, Target, STAT_DODGES, 1);
	}
}

/// HP given back to an XCOM unit by a soldier's ability (the state before and after).
static function CountHeal(UR_NetSpike Spike, XComGameState GameState, XComGameState_Unit Source, int TargetID)
{
	local XComGameState_Unit Before, After;

	if (TargetID <= 0)
		return;
	After = XComGameState_Unit(GameState.GetGameStateForObjectID(TargetID));
	Before = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(TargetID, eReturnType_Reference, GameState.HistoryIndex - 1));
	if (After == none || Before == none || !IsAlly(After) || After.IsDead())
		return;
	if (After.GetCurrentStat(eStat_HP) > Before.GetCurrentStat(eStat_HP))
		AddStat(Spike, Source, STAT_HEALED, int(After.GetCurrentStat(eStat_HP) - Before.GetCurrentStat(eStat_HP)));
}

/// A unit took damage: its damage results not read yet.
static function EventListenerReturn OnUnitTookDamage(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike != none && IsCounting() && XComGameState_Unit(EventData) != none)
		ReadDamage(Spike, XComGameState_Unit(EventData).ObjectID);
	return ELR_NoInterrupt;
}

static function ReadDamage(UR_NetSpike Spike, int UnitID)
{
	local XComGameState_Unit Target, Source;
	local DamageResult Result;
	local int Seen, Idx;

	Target = GetUnit(UnitID);
	if (Target == none)
		return;
	Idx = Spike.DebriefDamageIDs.Find(UnitID);
	if (Idx == INDEX_NONE)
	{
		Idx = Spike.DebriefDamageIDs.Length;
		Spike.DebriefDamageIDs.AddItem(UnitID);
		Spike.DebriefDamageSeen.AddItem(0);
	}
	for (Seen = Spike.DebriefDamageSeen[Idx]; Seen < Target.DamageResults.Length; ++Seen)
	{
		Result = Target.DamageResults[Seen];
		Source = GetUnit(Result.SourceEffect.SourceStateObjectRef.ObjectID);
		if (IsSoldier(Target))
		{
			AddStat(Spike, Target, STAT_TAKEN, Result.DamageAmount);
			AddStat(Spike, Target, STAT_ABSORBED, Result.MitigationAmount + Result.ShieldHP);
		}
		if (IsSoldier(Source) && IsEnemy(Target))
		{
			AddStat(Spike, Source, STAT_DEALT, Result.DamageAmount);
			KeepMax(Spike, Source, STAT_BIGGEST_HIT, Result.DamageAmount);
		}
		if (IsSoldier(Source) && IsAlly(Target))
			AddStat(Spike, Source, STAT_FRIENDLY, Result.DamageAmount);
	}
	Spike.DebriefDamageSeen[Idx] = Target.DamageResults.Length;
}

/// An enemy died: its killer's kill, an overwatch kill if by reaction fire.
static function EventListenerReturn OnUnitDied(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_Unit Dead, Killer;
	local XComGameStateContext_Ability Context;
	local X2AbilityTemplate Template;
	local UR_NetSpike Spike;

	Dead = XComGameState_Unit(EventData);
	Spike = GetSpike();
	if (Spike == none || !IsCounting() || !IsEnemy(Dead))
		return ELR_NoInterrupt;
	Killer = class'UR_SharedKills'.static.FindKiller(Dead, GameState);
	if (!IsSoldier(Killer))
		return ELR_NoInterrupt;
	AddStat(Spike, Killer, STAT_KILLS, 100);
	Context = XComGameStateContext_Ability(GameState.GetContext());
	Template = Context != none ? class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(Context.InputContext.AbilityTemplateName) : none;
	if (Template != none && X2AbilityToHitCalc_StandardAim(Template.AbilityToHitCalc) != none && X2AbilityToHitCalc_StandardAim(Template.AbilityToHitCalc).bReactionFire)
		AddStat(Spike, Killer, STAT_OVERWATCH_KILLS, 1);
	return ELR_NoInterrupt;
}

/// UR_SharedKills.GiveAssists: a soldier's share of another player's kill.
static function AddKillShare(int UnitID, float Share)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike != none && IsCounting())
		AddStat(Spike, GetUnit(UnitID), STAT_KILLS, Round(Share * 100));
}

/// UR_AbilityRules (the FinalizeHack rule): a successful hack.
static function AddHack(XComGameState_Unit Hacker)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike != none && IsCounting())
		AddStat(Spike, Hacker, STAT_OBJECTIVES, 1);
}

/// A unit evacuated: carrying someone (a VIP, a wounded soldier) is an objective.
static function EventListenerReturn OnUnitEvacuated(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_Unit Unit, Before;
	local UR_NetSpike Spike;

	Unit = XComGameState_Unit(EventData);
	Spike = GetSpike();
	if (Spike == none || !IsCounting() || !IsSoldier(Unit))
		return ELR_NoInterrupt;
	Before = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Unit.ObjectID, eReturnType_Reference, GameState.HistoryIndex - 1));
	if (Before != none && Before.GetUnitAffectedByEffectState(class'X2Ability_CarryUnit'.default.CarryUnitEffectName) != none)
		AddStat(Spike, Unit, STAT_OBJECTIVES, 1);
	return ELR_NoInterrupt;
}

/// The end of the mission: the damage left to read, each soldier's HP, death, name and player; ready to be sent.
static function EventListenerReturn OnTacticalGameEnd(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local UR_NetSpike Spike;
	local XComGameState_Unit Unit;
	local int Row;

	Spike = GetSpike();
	if (Spike == none || !IsCounting())
		return ELR_NoInterrupt;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.DamageResults.Length > 0)
			ReadDamage(Spike, Unit.ObjectID);
		if (IsSoldier(Unit) && !Unit.bRemovedFromPlay)
			RowOf(Spike, Unit); // (a soldier who did nothing has its row all the same)
	}
	for (Row = 0; Row < Spike.DebriefIDs.Length; ++Row)
	{
		Unit = GetUnit(Spike.DebriefIDs[Row]);
		if (Unit == none)
			continue;
		Spike.DebriefSlots[Row] = class'UR_Ownership'.static.GetOwner(Unit.ObjectID);
		Spike.DebriefNames[Row] = Unit.GetFullName();
		Spike.DebriefValues[Row * NUM_STATS + STAT_DEAD] = Unit.IsDead() ? 1 : 0;
		Spike.DebriefValues[Row * NUM_STATS + STAT_FINAL_HP] = Unit.IsDead() ? 0 : int(Unit.GetCurrentStat(eStat_HP));
		Spike.DebriefValues[Row * NUM_STATS + STAT_MAX_HP] = int(Unit.GetMaxStat(eStat_HP));
	}
	Spike.bDebriefReady = Spike.DebriefIDs.Length > 0;
	Spike.DebriefArrived.Length = 0;
	if (Spike.bDebriefReady)
		class'UR_CampaignRecords'.static.PrepareRecords(Spike);
	class'UR_Log'.static.Add("Debrief: " $ Spike.DebriefIDs.Length $ " soldier(s) counted");
	return ELR_NoInterrupt;
}

//---------------------------------------------------------------------------------------
// Network
//---------------------------------------------------------------------------------------

/// Client, on the after-action screen (UR_Debrief).
static function SendHere()
{
	local array<byte> Params;

	// the last mission's numbers dropped first: shown only once the host's arrive (playtest of 2026-12-18: a mission
	// played again from a save, its TacticalBeginPlay not seen here, the client showed the last mission's debrief)
	if (GetSpike() != none)
		ClearDebrief(GetSpike());
	Params.Length = 0;
	class'UR_Players'.static.SendToHost(CMD_DEBRIEF_HERE, Params);
	class'UR_Log'.static.Add("Debrief: on the after-action screen, told the host");
}

/// Host: a player is on its after-action screen: waited for no more (UR_Debrief), the numbers sent.
static function OnHere(int Slot)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike.DebriefArrived.Find(Slot) == INDEX_NONE)
		Spike.DebriefArrived.AddItem(Slot);
	class'UR_Log'.static.Add("Debrief: the " $ class'UR_Players'.static.SlotName(Slot) $ " is on its after-action screen");
	if (Spike.bDebriefReady)
		SendTo(Spike, Slot);
}

/// Host: every soldier's row (one command each: they stay small), the records beaten, then the count.
static function SendTo(UR_NetSpike Spike, int Slot)
{
	local array<byte> Params;
	local int Row, Stat;

	for (Row = 0; Row < Spike.DebriefIDs.Length; ++Row)
	{
		Params.Length = 0;
		class'UR_Players'.static.AddInt(Row, Params);
		class'UR_Players'.static.AddInt(Spike.DebriefIDs[Row], Params);
		class'UR_Players'.static.AddInt(Spike.DebriefSlots[Row], Params);
		class'UR_Chat'.static.AddText(Spike.DebriefNames[Row], Params);
		for (Stat = 0; Stat < NUM_STATS; ++Stat)
			class'UR_Players'.static.AddInt(StatOf(Spike, Row, Stat), Params);
		class'UR_Players'.static.SendToSlot(Slot, CMD_DEBRIEF_SOLDIER, Params);
	}
	class'UR_CampaignRecords'.static.SendFlags(Spike, Slot);
	Params.Length = 0;
	class'UR_Players'.static.AddInt(Spike.DebriefIDs.Length, Params);
	class'UR_Players'.static.SendToSlot(Slot, CMD_DEBRIEF_END, Params);
}

/// Client: a soldier's row (its slot already read); the first one starts a new debrief.
static function OnSoldier(array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Row, Stat;

	Spike = GetSpike();
	Row = class'UR_Players'.static.GetInt(Params);
	if (Row == 0)
		ClearDebrief(Spike);
	if (Row != Spike.DebriefIDs.Length)
		return; // (out of order: the count will not match, nothing shown)
	Spike.DebriefIDs.AddItem(class'UR_Players'.static.GetInt(Params));
	Spike.DebriefSlots.AddItem(class'UR_Players'.static.GetInt(Params));
	Spike.DebriefNames.AddItem(class'UR_Chat'.static.GetText(Params));
	for (Stat = 0; Stat < NUM_STATS; ++Stat)
		Spike.DebriefValues.AddItem(class'UR_Players'.static.GetInt(Params));
}

/// Client: all the rows sent.
static function OnEnd(array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Count;

	Spike = GetSpike();
	Count = class'UR_Players'.static.GetInt(Params);
	Spike.bDebriefReady = Count > 0 && Count == Spike.DebriefIDs.Length;
	class'UR_Log'.static.Add("Debrief: " $ Spike.DebriefIDs.Length $ " of " $ Count $ " soldier(s) received from the host");
}
