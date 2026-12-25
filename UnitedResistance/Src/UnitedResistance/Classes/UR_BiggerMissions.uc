//---------------------------------------------------------------------------------------
//  FILE:    UR_BiggerMissions.uc
//  PURPOSE: Bigger missions (#96). Squad Size 0 and III in solo campaigns too; the tougher enemies (and the XP,//           UR_SharedKills) only in a hosted game, the host alone too (UR_Session.IsHosted).
//           - GTS: the game's Squad Size I and II untouched; 0 (Corporal) and III (Major) (UR_AcademyUnlocks) +1
//             soldier each. The game's GetMaxSoldiersAllowedOnMission only knows I and II by
//             name: the host (or the solo player) adds a sitrep of ours (UR_SitReps, +1 or +2 soldiers, hidden, never
//             drawn at random) to the mission as its squad screen opens ('EnterSquadSelect', before the screen counts
//             its slots). None on a mission with a fixed squad (MaxSoldiers) or a sitrep that limits the squad
//             (Fireteam...). A client gets the sitrep with the mission; the slots' split between the players follows
//             the slot count (UR_Ownership.SquadSlotOwner).
//           - The squad screen with up to 8 slots, host's and client's alike (the host's is the game's own class, so
//             this is done from outside it): 8 slots displayed, the slots' order for 8 pawns (6 between 4 and 1, 7
//             between 3 and 5), the scene's two missing pawn locations added by code, a step behind the line between
//             their neighbours; the slot list scaled down to fit the screen (UR_BigSquadListener).
//           - Tougher enemies, the whole co-op campaign: every mission launched from the Avenger gets the sitrep
//             UR_TougherEnemies (OnPreMission), whose ability gives the enemies HPBonusPercent more HP
//             (UR_Effect_HPBonus, random rounding). The XP side (each kill credits 0.9 kill) is UR_SharedKills.
//---------------------------------------------------------------------------------------

class UR_BiggerMissions extends Object config(Game);

const SQUAD_SIZE_I_UNLOCK = 'SquadSizeIUnlock';
const SQUAD_SIZE_II_UNLOCK = 'SquadSizeIIUnlock';
const SQUAD_SIZE_0_UNLOCK = 'UR_SquadSizeIVUnlock';   // the former Squad Size IV's name: the campaigns that bought it keep their soldier
const SQUAD_SIZE_III_UNLOCK = 'UR_SquadSizeIIIUnlock';
const ACADEMY = 'OfficerTrainingSchool';

const SQUAD_PLUS_1_SITREP = 'UR_SquadSizePlus1';
const SQUAD_PLUS_2_SITREP = 'UR_SquadSizePlus2';
const TOUGHER_ENEMIES_SITREP = 'UR_TougherEnemies';
const HP_BONUS_ABILITY = 'UR_EnemyHPBonus';
const BIG_SQUAD_LISTENER = 'UR_BigSquad';

const GAME_SQUAD_SIZE = 4;   // the game's squad before Squad Size I and II (XComGameData.ini, m_iMaxSoldiersOnMission)
const MAX_SQUAD_SLOTS = 8;
const SLOT_WIDTH = 288;      // a slot of the squad screen with its padding (UISquadSelect_ListItem: 282 + 6)
const SLOT_WIDTH_MARGIN = 8; // the slot list a little wider than its slots: they fit for sure (no scroll bar)
const EXTRA_PAWN_BACK = 48;  // pawns 7 and 8 stand this far behind their neighbours (unreal units)
const PAWN_LOCATIONS = 6;    // the scene's own pawn locations

var config int HPBonusPercent; // the enemies' extra HP, in percent of their HP (0: off)

//#region Startup

/// Squad Size 0 in the GTS's list before I, III after II, or neither (UR_Tweaks.ApplyAcademy, per difficulty's template).
static function ListSquadSizes(X2FacilityTemplate Facility, bool bListed)
{
	local int Idx;

	Facility.SoldierUnlockTemplates.RemoveItem(SQUAD_SIZE_III_UNLOCK);
	Facility.SoldierUnlockTemplates.RemoveItem(SQUAD_SIZE_0_UNLOCK);
	if (!bListed)
		return;
	Idx = Facility.SoldierUnlockTemplates.Find(SQUAD_SIZE_II_UNLOCK);
	Facility.SoldierUnlockTemplates.InsertItem((Idx == INDEX_NONE) ? Facility.SoldierUnlockTemplates.Length : Idx + 1, SQUAD_SIZE_III_UNLOCK);
	Idx = Facility.SoldierUnlockTemplates.Find(SQUAD_SIZE_I_UNLOCK);
	Facility.SoldierUnlockTemplates.InsertItem((Idx == INDEX_NONE) ? Facility.SoldierUnlockTemplates.Length : Idx, SQUAD_SIZE_0_UNLOCK);
}

/// Another mod manages the squad size (#28; no mod known by name): the squad a campaign starts with is not the game's
/// any more, or the game's Squad Size I or II is out of the GTS. Read each time: a mod may change either after us.
static function bool IsSquadSizeModded()
{
	local X2FacilityTemplate Facility;

	if (class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission != GAME_SQUAD_SIZE)
		return true;
	Facility = X2FacilityTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(ACADEMY));
	return Facility != none && (Facility.SoldierUnlockTemplates.Find(SQUAD_SIZE_I_UNLOCK) == INDEX_NONE
		|| Facility.SoldierUnlockTemplates.Find(SQUAD_SIZE_II_UNLOCK) == INDEX_NONE);
}

//#endregion

//#region Squad size

/// A save loaded on the Avenger: our squad screen listener registered (X2EventListener_UnitedResistance.CreateBigSquad),
/// which the game does only on the way back from a mission.
static function RegisterSquadListener()
{
	local X2DataTemplate Template;

	foreach class'X2EventListenerTemplateManager'.static.GetEventListenerTemplateManager().IterateTemplates(Template)
	{
		if (Template.DataName != BIG_SQUAD_LISTENER || X2EventListenerTemplate(Template) == none)
			continue;
		X2EventListenerTemplate(Template).UnRegisterFromEvents();
		X2EventListenerTemplate(Template).RegisterForEvents();
		class'UR_Log'.static.Add("BiggerMissions: squad screen listener registered (save loaded on the Avenger)");
	}
}

/// 'EnterSquadSelect' (ELD_Immediate, in UISquadSelect.InitScreen before it caps its slots and builds its list and
/// pawns): the screen gets ready for 8 slots; host or solo, the mission gets its squad size sitrep and the screen the
/// slot count with it. A client's screen has the host's slot count.
static function EventListenerReturn OnEnterSquadSelect(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local UISquadSelect Screen;

	Screen = FindSquadScreen();
	if (Screen == none)
		return ELR_NoInterrupt;
	PrepareSlots(Screen);
	if (class'UR_HQGame'.static.IsStrategyClient())
		FollowHostSlots(Screen);
	else
	{
		ApplySquadSizeSitRep(Screen, GameState);
		CapCoopSlots(Screen);
	}
	return ELR_NoInterrupt;
}

/// Client: as many slots as the host's screen, whatever this game's own settings (a mod's squad size, #28).
static function FollowHostSlots(UISquadSelect Screen)
{
	local int NumSlots;

	NumSlots = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ClientSquadSlots;
	if (NumSlots <= 0)
		return;
	if (Screen.SoldierSlotCount != NumSlots)
		class'UR_Log'.static.Add("BiggerMissions: squad screen, " $ NumSlots $ " slots as the host's (" $ Screen.SoldierSlotCount $ " with our settings)");
	Screen.SoldierSlotCount = NumSlots;
}

/// Hosted game: 8 slots at most, also when a mod allows more (#28). No hidden soldiers above them at the launch either
/// (UISquadSelect.OnLaunchMission adds those beyond MaxDisplayedSlots). A solo game keeps the mod's size.
static function CapCoopSlots(UISquadSelect Screen)
{
	if (!class'UR_Session'.static.IsHosted() || Screen.SoldierSlotCount <= MAX_SQUAD_SLOTS)
		return;
	class'UR_Log'.static.Add("BiggerMissions: squad screen, " $ Screen.SoldierSlotCount $ " slots allowed, " $ MAX_SQUAD_SLOTS $ " in a co-op game");
	Screen.MaxDisplayedSlots = Screen.SoldierSlotCount;
	Screen.SoldierSlotCount = MAX_SQUAD_SLOTS;
}

static function UISquadSelect FindSquadScreen()
{
	if (`HQPRES == none)
		return none;
	return UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
}

/// Up to 8 slots shown (beyond, the game adds hidden soldiers at the launch), their order for 8 pawns, the pawns'
/// two extra locations.
static function PrepareSlots(UISquadSelect Screen)
{
	Screen.MaxDisplayedSlots = MAX_SQUAD_SLOTS;
	if (Screen.SlotListOrder.Length == PAWN_LOCATIONS)
	{
		// The game's order, left to right: 4 1 0 2 3 5. 6 goes between 4 and 1, 7 between 3 and 5.
		Screen.SlotListOrder.InsertItem(1, 6);
		Screen.SlotListOrder.InsertItem(6, 7);
	}
	AddPawnLocation(Screen, 6, 4, 1);
	AddPawnLocation(Screen, 7, 3, 5);
}

/// The scene has 6 pawn locations (PointInSpace actors tagged PreM_UIPawnLocation_SquadSelect_0..5, found by tag by
/// UISquadSelect.CreatePawn): one more, a step behind the line between two of them. Kept with the Avenger's map.
static function AddPawnLocation(UISquadSelect Screen, int Index, int LeftIndex, int RightIndex)
{
	local PointInSpace Left, Right;
	local vector Spot;

	if (FindPawnLocation(Screen, Index) != none)
		return;
	Left = FindPawnLocation(Screen, LeftIndex);
	Right = FindPawnLocation(Screen, RightIndex);
	if (Left == none || Right == none)
	{
		class'UR_Log'.static.Add("BiggerMissions: no pawn location " $ LeftIndex $ " or " $ RightIndex $ " in the scene, pawn " $ (Index + 1) $ " not placed");
		return;
	}
	Spot = (Left.Location + Right.Location) / 2 - vector(Left.Rotation) * EXTRA_PAWN_BACK;
	Screen.Spawn(class'UR_PawnLocation', none, name(Screen.m_strPawnLocationIdentifier $ Index), Spot, Left.Rotation,, true);
	class'UR_Log'.static.Add("BiggerMissions: pawn location " $ Index $ " added between " $ LeftIndex $ " and " $ RightIndex);
}

static function PointInSpace FindPawnLocation(UISquadSelect Screen, int Index)
{
	local PointInSpace Point;
	local name Tag;

	Tag = name(Screen.m_strPawnLocationIdentifier $ Index);
	foreach Screen.WorldInfo.AllActors(class'PointInSpace', Point)
	{
		if (Point.Tag == Tag)
			return Point;
	}
	return none;
}

/// Host or solo: the mission's squad size sitrep as the unlocks bought and the mission allow (in the state that
/// triggered the event), and the screen's slot count with it.
static function ApplySquadSizeSitRep(UISquadSelect Screen, XComGameState NewGameState)
{
	local XComGameState_MissionSite Mission;
	local name Wanted;

	Mission = Screen.GetMissionState();
	if (Mission == none)
		return;
	Wanted = WantedSitRep(Mission);
	if (!HasOnlySitRep(Mission, Wanted))
	{
		Mission = XComGameState_MissionSite(NewGameState.ModifyStateObject(class'XComGameState_MissionSite', Mission.ObjectID));
		Mission.GeneratedMission.SitReps.RemoveItem(SQUAD_PLUS_1_SITREP);
		Mission.GeneratedMission.SitReps.RemoveItem(SQUAD_PLUS_2_SITREP);
		if (Wanted != '')
			Mission.GeneratedMission.SitReps.AddItem(Wanted);
	}
	Screen.SoldierSlotCount = class'X2StrategyGameRulesetDataStructures'.static.GetMaxSoldiersAllowedOnMission(Mission);
	class'UR_Log'.static.Add("BiggerMissions: squad screen, Squad Size 0/III bonus " $ SquadSizeBonus() $ ", sitrep " $ (Wanted != '' ? string(Wanted) : "none")
		$ (CanGrowSquad(Mission) ? "" : " (tweak off, fixed or limited squad)") $ ", " $ Screen.SoldierSlotCount $ " slots");
}

/// The squad size sitrep the mission should have ('' for none).
static function name WantedSitRep(XComGameState_MissionSite Mission)
{
	switch (CanGrowSquad(Mission) ? SquadSizeBonus() : 0)
	{
	case 0: return '';
	case 1: return SQUAD_PLUS_1_SITREP;
	}
	return SQUAD_PLUS_2_SITREP;
}

/// The mission has this one of our squad size sitreps and no other ('': none of them).
static function bool HasOnlySitRep(XComGameState_MissionSite Mission, name Wanted)
{
	local array<name> SitReps;

	SitReps = Mission.GeneratedMission.SitReps;
	if (Wanted != '' && SitReps.Find(Wanted) == INDEX_NONE)
		return false;
	if (Wanted != SQUAD_PLUS_1_SITREP && SitReps.Find(SQUAD_PLUS_1_SITREP) != INDEX_NONE)
		return false;
	return Wanted == SQUAD_PLUS_2_SITREP || SitReps.Find(SQUAD_PLUS_2_SITREP) == INDEX_NONE;
}

/// Squad Size 0 and III bought: the soldiers they add.
static function int SquadSizeBonus()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local int Bonus;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ(true);
	if (XComHQ == none)
		return 0;
	if (XComHQ.SoldierUnlockTemplates.Find(SQUAD_SIZE_III_UNLOCK) != INDEX_NONE)
		++Bonus;
	if (XComHQ.SoldierUnlockTemplates.Find(SQUAD_SIZE_0_UNLOCK) != INDEX_NONE)
		++Bonus;
	return Bonus;
}

/// No bonus with the tweak off (another mod's squad size: UR_Tweaks.IsBlocked), on a mission with a fixed squad, or with a sitrep that limits the squad (Fireteam...).
static function bool CanGrowSquad(XComGameState_MissionSite Mission)
{
	local X2SitRepEffect_SquadSize Effect;

	if (Mission.GeneratedMission.Mission.MaxSoldiers > 0 || !class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_SQUAD_SIZE))
		return false;
	foreach class'X2SitRepTemplateManager'.static.IterateEffects(class'X2SitRepEffect_SquadSize', Effect, Mission.GeneratedMission.SitReps)
	{
		if (Effect.MaxSquadSize > 0 || Effect.SquadSizeAdjustment < 0)
			return false;
	}
	return true;
}

/// The slot list scaled down to fit the screen when it has more slots than the game's 6 (UR_BigSquadListener, once
/// the list is ready): scaled from its top left corner, its top kept, so its bottom rises clear of the READY button
/// (UR_SquadReady, bottom right; moved down to keep the bottom, the last slot's info went under it).
/// Centered on the screen. bBeforeInitPosition: called from the list's init delegates, before the game's
/// UIList_SquadEditor.InitPosition, which then moves it left by half its width (a client's screen: its list was not
/// ready at the screen's init, playtest of 2026-12-22: shifted left there, centered on the host).
static function FitSlotList(UISquadSelect Screen, optional bool bBeforeInitPosition)
{
	local float Scale, ListWidth, CenteredX;
	local int NumSlots;

	if (Screen == none || Screen.m_kSlotList == none)
		return;
	NumSlots = Screen.GetTotalSlots();
	if (NumSlots * SLOT_WIDTH <= Screen.Movie.UI_RES_X - 20)
		return;
	ListWidth = NumSlots * SLOT_WIDTH + Screen.m_kSlotList.ItemWidthBuffer + SLOT_WIDTH_MARGIN;
	Scale = float(Screen.Movie.UI_RES_X - 20) / ListWidth;
	// The list as wide as its slots (the game: the screen's width, before our scale): no scroll bar, nothing cut off on
	// the right once scaled (playtest of 2026-12-20: the scaled mask ended before the screen's edge, a scroll bar to reach
	// the last slots).
	// (UIList: its slots fit, the mask and scroll bar are removed, the slots back at the start)
	Screen.m_kSlotList.SetWidth(ListWidth);
	Screen.m_kSlotList.SetPanelScale(Scale);
	// (anchored bottom center by the game: its X is from the screen's middle; the game's OnReceiveFocus sets the same)
	CenteredX = -ListWidth * Scale / 2.0;
	Screen.m_kSlotList.SetX(bBeforeInitPosition ? CenteredX + ListWidth / 2.0 : CenteredX);
	class'UR_Log'.static.Add("BiggerMissions: squad screen, " $ NumSlots $ " slots, list scaled to " $ Scale $ ", centered (x " $ int(CenteredX) $ ")");
}

//#endregion

//#region Tougher enemies

/// A mission leaves the Avenger (XGStrategy, the tactical start state being built): the enemies' HP bonus sitrep, and the
/// Pincer rule's (#123, checked when an attack hits: on every mission, bought or not yet). A hosted game only.
static function AddMissionSitReps(XComGameState StartGameState, XComGameState_MissionSite MissionState)
{
	if (!class'UR_Session'.static.IsHosted())
		return; // (co-op only: a plain solo game keeps the game's enemies)
	if (default.HPBonusPercent > 0 && AddHiddenSitRep(StartGameState, MissionState, TOUGHER_ENEMIES_SITREP))
		class'UR_Log'.static.Add("BiggerMissions: mission " $ MissionState.GeneratedMission.Mission.MissionName $ ", enemies +" $ default.HPBonusPercent $ "% HP");
	AddHiddenSitRep(StartGameState, MissionState, class'UR_Pincer'.const.PINCER_SITREP);
}

/// In the mission site's sitreps (if not there yet): the battle data takes them again when the mission starts
/// (XComTacticalMissionManager).
static function bool AddHiddenSitRep(XComGameState StartGameState, XComGameState_MissionSite MissionState, name SitRep)
{
	local XComGameState_MissionSite Mission;

	if (MissionState == none)
		return false;
	Mission = XComGameState_MissionSite(StartGameState.GetGameStateForObjectID(MissionState.ObjectID));
	if (Mission == none)
		Mission = MissionState;
	if (Mission.GeneratedMission.SitReps.Find(SitRep) != INDEX_NONE)
		return false;
	Mission = XComGameState_MissionSite(StartGameState.ModifyStateObject(class'XComGameState_MissionSite', MissionState.ObjectID));
	Mission.GeneratedMission.SitReps.AddItem(SitRep);
	return true;
}

//#endregion
