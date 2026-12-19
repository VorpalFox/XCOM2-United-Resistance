//---------------------------------------------------------------------------------------
//  FILE:    UR_CrossPlayerBonds.uc
//  PURPOSE: #112, a co-op incentive: bonds grow faster between soldiers of different players.
//           Bonus: the game adds a pair's cohesion in a static function (ModifySoldierCohesion, after a mission or a
//           covert action), which cannot be replaced. So the host looks at the Avenger every SCAN_INTERVAL: a pair of
//           two players' soldiers whose cohesion moved since the last look, with a gain recorded by the game
//           (MostRecentCohesionGain), gets CrossPlayerCohesionScale - 1 of that gain more. The cohesion last seen is
//           kept on the pair's first soldier (a unit value: saved with the campaign), so a gain is scaled once. A pair
//           seen for the first time is only recorded. The gain shown on the mission's walkup is the scaled one.
//           Counterweight (Give, before the soldier changes player): the given soldier's cohesion with the receiving
//           player's soldiers is lost (bonded with one of them: the level kept, the progress toward the next one
//           back to the level's start). Its cohesion with the giver's soldiers is kept.
//           Host of a co-op session only; soldiers not given to anyone are the host's. On the Avenger only (a
//           soldier given during a mission keeps its cohesion).
//---------------------------------------------------------------------------------------

class UR_CrossPlayerBonds extends Object config(Game);

const SCAN_INTERVAL = 2.0;
const SEEN_PREFIX = "UR_Cohesion"; // unit value on the pair's soldier of smaller id: "UR_Cohesion<other id>"

var config float CrossPlayerCohesionScale; // 1.2: the cohesion gained by two players' soldiers, times this; 1: off

var localized string m_strGiveWarning;     // the give screen: "%SOLDIER will lose their bond progress..."

//---------------------------------------------------------------------------------------
// Bonus
//---------------------------------------------------------------------------------------

/// Host, on the Avenger (UR_StrategyMarker.Tick).
static function Tick(float DeltaTime)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || default.CrossPlayerCohesionScale <= 1.0 || !class'UR_AutosaveMgr'.static.IsHostingSession()
		|| !class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_CROSS_BONDS))
		return;
	Spike.CohesionScanWait -= DeltaTime;
	if (Spike.CohesionScanWait > 0)
		return;
	Spike.CohesionScanWait = SCAN_INTERVAL;
	Scan();
}

/// Every pair of two players' soldiers: its new gain scaled, or its cohesion recorded. One game state for all.
static function Scan()
{
	local XComGameState NewGameState;
	local array<XComGameState_Unit> Soldiers;
	local array<int> Owners;
	local XComGameState_Unit UnitA, UnitB;
	local SoldierBond Bond;
	local UnitValue Seen;
	local int Idx, Other, Extra;

	GetSoldiers(Soldiers, Owners);
	for (Idx = 0; Idx < Soldiers.Length; ++Idx)
	{
		foreach Soldiers[Idx].AllSoldierBonds(Bond)
		{
			Other = FindSoldier(Soldiers, Bond.Bondmate.ObjectID);
			if (Bond.Bondmate.ObjectID < Soldiers[Idx].ObjectID || Other == INDEX_NONE || Owners[Other] == Owners[Idx])
				continue; // (each pair once, from its soldier of smaller id; one player's pair: no bonus)
			if (Soldiers[Idx].GetUnitValue(SeenName(Bond.Bondmate.ObjectID), Seen) && int(Seen.fValue) == Bond.Cohesion)
				continue; // nothing new
			if (NewGameState == none)
				NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR: cross-player bond cohesion");
			UnitA = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Soldiers[Idx].ObjectID));
			UnitB = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Bond.Bondmate.ObjectID));
			// recorded before: the cohesion moved, scale the game's gain (first look: only recorded)
			Extra = 0;
			if (Soldiers[Idx].GetUnitValue(SeenName(Bond.Bondmate.ObjectID), Seen) && Bond.MostRecentCohesionGain > 0)
				Extra = AddExtra(UnitA, UnitB, Bond.MostRecentCohesionGain);
			UnitA.SetUnitFloatValue(SeenName(Bond.Bondmate.ObjectID), CohesionOf(UnitA, UnitB.ObjectID), eCleanup_Never);
			if (Extra > 0)
				class'UR_Log'.static.Add("CrossPlayerBonds: " $ UnitA.GetFullName() $ " and " $ UnitB.GetFullName() $ " (two players): cohesion +"
					$ Bond.MostRecentCohesionGain $ ", +" $ Extra $ " more (x" $ default.CrossPlayerCohesionScale $ ")");
		}
	}
	if (NewGameState != none)
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
}

/// The extra cohesion (the game's own function: clamped to the next level's threshold, the level-up flagged), and
/// the walkup's gain shown as the scaled total. Returns what was added.
static function int AddExtra(XComGameState_Unit UnitA, XComGameState_Unit UnitB, int Gain)
{
	local int Before, Extra;

	Before = CohesionOf(UnitA, UnitB.ObjectID);
	Extra = Round(float(Gain) * (default.CrossPlayerCohesionScale - 1.0));
	if (Extra <= 0)
		return 0;
	class'X2StrategyGameRulesetDataStructures'.static.ModifySoldierCohesion(UnitA, UnitB, Extra, true);
	Extra = CohesionOf(UnitA, UnitB.ObjectID) - Before;
	SetShownGain(UnitA, UnitB.ObjectID, Gain + Extra);
	SetShownGain(UnitB, UnitA.ObjectID, Gain + Extra);
	return Extra;
}

static function SetShownGain(XComGameState_Unit Unit, int BondmateID, int Gain)
{
	local int Idx;

	Idx = FindBond(Unit, BondmateID);
	if (Idx != INDEX_NONE)
		Unit.AllSoldierBonds[Idx].MostRecentCohesionGain = Gain;
}

//---------------------------------------------------------------------------------------
// Counterweight
//---------------------------------------------------------------------------------------

/// Host, UR_UIGiveSoldier.Give, before the soldier changes player: its cohesion with the receiver's soldiers lost
/// (a bond with one of them: its level kept, back to the level's start).
static function OnGiven(int UnitID, int TargetSlot)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit, Mate;
	local SoldierBond Bond;
	local int NumReset;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	if (Unit == none || !class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_CROSS_BONDS) || !HasProgressWith(Unit, TargetSlot))
		return;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR: soldier given, bond progress reset");
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', UnitID));
	foreach Unit.AllSoldierBonds(Bond)
	{
		if (Bond.Cohesion <= LevelStart(Bond.BondLevel) || class'UR_Ownership'.static.OwnerSlotOf(Bond.Bondmate.ObjectID) != TargetSlot)
			continue;
		Mate = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Bond.Bondmate.ObjectID));
		ResetProgress(Unit, Mate.ObjectID);
		ResetProgress(Mate, UnitID);
		// (now one player's pair: no longer scanned, its record dropped)
		Unit.ClearUnitValue(SeenName(Mate.ObjectID));
		Mate.ClearUnitValue(SeenName(UnitID));
		++NumReset;
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'UR_Log'.static.Add("CrossPlayerBonds: " $ Unit.GetFullName() $ " given to the " $ class'UR_Players'.static.SlotName(TargetSlot)
		$ ", bond progress reset with " $ NumReset $ " of their soldiers");
}

/// Any cohesion beyond its level's start with a soldier of this player (the give screen's warning).
static function bool HasProgressWith(XComGameState_Unit Unit, int Slot)
{
	local SoldierBond Bond;

	foreach Unit.AllSoldierBonds(Bond)
	{
		if (Bond.Cohesion > LevelStart(Bond.BondLevel) && class'UR_Ownership'.static.OwnerSlotOf(Bond.Bondmate.ObjectID) == Slot)
			return true;
	}
	return false;
}

/// Any cohesion beyond its level's start with a soldier of another player than the given one's (the warning shown
/// before choosing to whom).
static function bool HasProgressWithOthers(XComGameState_Unit Unit)
{
	local SoldierBond Bond;
	local int Owner;

	if (!class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_CROSS_BONDS))
		return false;
	Owner = class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID);
	foreach Unit.AllSoldierBonds(Bond)
	{
		if (Bond.Cohesion > LevelStart(Bond.BondLevel) && class'UR_Ownership'.static.OwnerSlotOf(Bond.Bondmate.ObjectID) != Owner)
			return true;
	}
	return false;
}

static function ResetProgress(XComGameState_Unit Unit, int BondmateID)
{
	local int Idx;

	Idx = FindBond(Unit, BondmateID);
	if (Idx == INDEX_NONE)
		return;
	Unit.AllSoldierBonds[Idx].Cohesion = LevelStart(Unit.AllSoldierBonds[Idx].BondLevel);
	Unit.AllSoldierBonds[Idx].MostRecentCohesionGain = 0;
	Unit.AllSoldierBonds[Idx].bSoldierBondLevelUpAvailable = false;
	Unit.AllSoldierBonds[Idx].bBondJustBecameAvailable = false;
}

/// The cohesion a bond level starts from: 0 without a bond, else the level's threshold.
static function int LevelStart(int BondLevel)
{
	local array<int> Thresholds;

	Thresholds = class'X2StrategyGameRulesetDataStructures'.default.CohesionThresholds;
	return (BondLevel > 0 && BondLevel < Thresholds.Length) ? Thresholds[BondLevel] : 0;
}

//---------------------------------------------------------------------------------------
// Lookups
//---------------------------------------------------------------------------------------

/// XCOM's soldiers on the Avenger and their players.
static function GetSoldiers(out array<XComGameState_Unit> Soldiers, out array<int> Owners)
{
	local int Idx;

	Soldiers = class'UIUtilities_Strategy'.static.GetXComHQ().GetSoldiers();
	Owners.Length = 0;
	for (Idx = 0; Idx < Soldiers.Length; ++Idx)
		Owners.AddItem(class'UR_Ownership'.static.OwnerSlotOf(Soldiers[Idx].ObjectID));
}

static function int FindSoldier(array<XComGameState_Unit> Soldiers, int UnitID)
{
	local int Idx;

	for (Idx = 0; Idx < Soldiers.Length; ++Idx)
	{
		if (Soldiers[Idx].ObjectID == UnitID)
			return Idx;
	}
	return INDEX_NONE;
}

static function int FindBond(XComGameState_Unit Unit, int BondmateID)
{
	local int Idx;

	for (Idx = 0; Idx < Unit.AllSoldierBonds.Length; ++Idx)
	{
		if (Unit.AllSoldierBonds[Idx].Bondmate.ObjectID == BondmateID)
			return Idx;
	}
	return INDEX_NONE;
}

static function int CohesionOf(XComGameState_Unit Unit, int BondmateID)
{
	local int Idx;

	Idx = FindBond(Unit, BondmateID);
	return Idx != INDEX_NONE ? Unit.AllSoldierBonds[Idx].Cohesion : 0;
}

static function name SeenName(int BondmateID)
{
	return name(SEEN_PREFIX $ BondmateID);
}
