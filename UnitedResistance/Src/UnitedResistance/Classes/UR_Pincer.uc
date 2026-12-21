//---------------------------------------------------------------------------------------
//  FILE:    UR_Pincer.uc
//  PURPOSE: #123, a co-op incentive: an enemy caught between two players' soldiers is Pincered, and XCOM's attacks on
//           it deal more base damage (after Jagged Alliance 3's "Flanked").
//           Pincered: two XCOM soldiers of different players (UR_Ownership.GetOwner) count against the enemy, and the
//           angle between them, measured from the enemy, exceeds PincerAngle. Cover does not matter. A soldier counts
//           when it sees the enemy (a Squadsight soldier: a clear line of sight) and has it in its primary weapon's
//           range: a melee primary weapon's range is the soldier's dash; not when unconscious, bleeding out,
//           panicked, suppressed or mind-controlled.
//           Bought in the GTS (PincerUnlock, UR_AcademyUnlocks), and a session tweak (UR_Tweaks.TWEAK_PINCER): off,
//           the unlock is hidden and a purchase does nothing.
//           Every enemy carries the rule (ability UR_Pincer, from the hidden sitrep UR_PincerRule each campaign
//           mission gets, UR_BiggerMissions.AddHiddenSitRep): its effect (UR_Effect_Pincer) checks the rule when an
//           attack hits, from the units' positions then (the clients replay the host's damage), and shows a debuff
//           on the enemy while the rule holds (refreshed by UR_UIUnitFlag).
//           Solo: one player, never Pincered.
//---------------------------------------------------------------------------------------

class UR_Pincer extends Object config(Game);

//#region Constants

const PINCER_UNLOCK = 'PincerUnlock';
const PINCER_SITREP = 'UR_PincerRule';
const PINCER_ABILITY = 'UR_Pincer';
const SQUADSIGHT = 'Squadsight';
const PINCER_ICON = "img:///UILibrary_PerkIcons.UIPerk_killzone";

//#endregion

var config float PincerAngle;       // 120: the smallest angle (degrees) between two players' soldiers, seen from the enemy
var config float PincerDamageBonus; // 0.2: the part of the base damage added to XCOM's attacks on a Pincered enemy

var localized string m_strPincered;
var localized string m_strPincerHelp;

/// Bought in the GTS (this campaign) and the tweak on.
static function bool IsActive()
{
	local XComGameState_HeadquartersXCom XComHQ;

	if (default.PincerDamageBonus <= 0 || !class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_PINCER))
		return false;
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	return XComHQ != none && XComHQ.HasSoldierUnlockTemplate(PINCER_UNLOCK);
}

/// The enemy is caught between two players' soldiers (the history's positions and sight, the same on every machine).
static function bool IsPincered(XComGameState_Unit Enemy)
{
	local XComGameState_Unit Soldier;
	local array<vector> Directions;
	local array<int> Owners;
	local vector EnemyAt, Direction;
	local int Idx, Other;

	if (Enemy == none || !Enemy.IsAlive() || Enemy.bRemovedFromPlay || (Enemy.GetTeam() != eTeam_Alien && Enemy.GetTeam() != eTeam_TheLost) || !IsActive())
		return false;
	EnemyAt = `XWORLD.GetPositionFromTileCoordinates(Enemy.TileLocation);
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Soldier)
	{
		if (!Counts(Soldier, Enemy))
			continue;
		Direction = `XWORLD.GetPositionFromTileCoordinates(Soldier.TileLocation) - EnemyAt;
		Direction.Z = 0;
		Directions.AddItem(Normal(Direction));
		Owners.AddItem(class'UR_Ownership'.static.GetOwner(Soldier.ObjectID));
	}
	for (Idx = 0; Idx < Directions.Length; ++Idx)
	{
		for (Other = Idx + 1; Other < Directions.Length; ++Other)
		{
			if (Owners[Idx] != Owners[Other] && AngleBetween(Directions[Idx], Directions[Other]) > default.PincerAngle)
				return true;
		}
	}
	return false;
}

/// An XCOM soldier able to fight, seeing the enemy and having it in range.
static function bool Counts(XComGameState_Unit Soldier, XComGameState_Unit Enemy)
{
	local GameRulesCache_VisibilityInfo Sight;

	if (Soldier.GetTeam() != eTeam_XCom || !Soldier.IsSoldier() || !Soldier.IsAlive() || Soldier.bRemovedFromPlay || Soldier.IsIncapacitated()
		|| Soldier.IsPanicked() || Soldier.IsMindControlled() || Soldier.IsUnitAffectedByEffectName(class'X2Effect_Suppression'.default.EffectName))
		return false;
	if (!`TACTICALRULES.VisibilityMgr.GetVisibilityInfo(Soldier.ObjectID, Enemy.ObjectID, Sight))
		return false;
	if (!Sight.bVisibleGameplay && !(Sight.bClearLOS && Soldier.HasSoldierAbility(SQUADSIGHT)))
		return false;
	return InRange(Soldier, Enemy);
}

/// The primary weapon's range: a melee weapon reaches as far as the soldier dashes (a sword slice's move).
static function bool InRange(XComGameState_Unit Soldier, XComGameState_Unit Enemy)
{
	local X2WeaponTemplate Weapon;
	local XComGameState_Item Item;

	Item = Soldier.GetItemInSlot(eInvSlot_PrimaryWeapon);
	Weapon = Item != none ? X2WeaponTemplate(Item.GetMyTemplate()) : none;
	if (Weapon == none || Weapon.iRange < 0)
		return true;
	if (Weapon.iRange == 0)
		return Soldier.TileDistanceBetween(Enemy) <= `METERSTOTILES(Soldier.GetCurrentStat(eStat_Mobility) * 2) + 1;
	return Soldier.TileDistanceBetween(Enemy) <= Weapon.iRange;
}

/// The damage XCOM's attack adds on a Pincered enemy: PincerDamageBonus of the base damage, the fraction rolled with the
/// game's synced random when the attack hits (the host's, replayed by the clients), rounded in the preview.
static function int DamageBonus(int BaseDamage, bool bPreview)
{
	local float Exact;
	local int Bonus;

	Exact = BaseDamage * default.PincerDamageBonus;
	if (bPreview)
		return Round(Exact);
	Bonus = FFloor(Exact);
	if (`SYNC_FRAND_STATIC() < Exact - Bonus)
		++Bonus;
	return Bonus;
}

//#region Statics

/// Degrees between two directions (normalized).
static function float AngleBetween(vector A, vector B)
{
	return Acos(FClamp(A dot B, -1, 1)) * 180 / Pi;
}

//#endregion
