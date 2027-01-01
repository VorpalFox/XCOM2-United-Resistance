//---------------------------------------------------------------------------------------
//  FILE:    UR_BiggerMissions.uc
//  PURPOSE: Bigger missions (#96). Squad Size 0 and III in solo campaigns too; the tougher enemies (and the XP,
//           UR_SharedKills) only in a hosted game, the host alone too (UR_Session.IsHosted). All of it, and the
//           Resistance militia (UR_Militia), under the host's tweak UR_Tweaks.TWEAK_BIGGER_MISSIONS.
//           - GTS: the game's Squad Size I and II untouched; 0 (Corporal) and III (Major) (UR_AcademyUnlocks) +1
//             soldier each. The game's GetMaxSoldiersAllowedOnMission only knows I and II by
//             name: the host (or the solo player) adds a sitrep of ours (UR_SitReps, +1 or +2 soldiers, hidden, never
//             drawn at random) to the mission as its squad screen opens ('EnterSquadSelect', before the screen counts
//             its slots). None on a mission with a fixed squad (MaxSoldiers) or a sitrep that limits the squad
//             (Fireteam...). A client gets the sitrep with the mission; the slots' split between the players follows
//             the slot count (UR_Ownership.SquadSlotOwner).
//           - The squad screen with 8 slots (more in a hosted game when a mission or a mod allows more), host's and
//             client's alike (the host's is the game's own class, so this is done from outside it): 8 slots displayed, the slots' order for 8 pawns (6 between 4 and 1, 7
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
const SCREEN_SLOTS = 8;      // the slots shown on every squad screen, the game's and ours; more in a hosted game if the mission allows more
const SLOT_WIDTH = 288;      // a slot of the squad screen with its padding (UISquadSelect_ListItem: 282 + 6)
const SLOT_WIDTH_MARGIN = 8; // the slot list a little wider than its slots: they fit for sure (no scroll bar)
const EXTRA_PAWN_BACK = 48;  // pawns 7 and 8 stand this far behind their neighbours (unreal units)
const PAWN_LOCATIONS = 6;    // the scene's own pawn locations
const ARRIVAL_TILES = 9;     // the tiles of a mission's arrival zone: the game puts a tenth soldier in the map's corner
const BIG_ARRIVAL_SIZE = 4;  // the zone's size for more (SquadSpawnSizeOverride, what the game's own two-squad mission has)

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

/// Squad Size 0 and III in this game: the tweak on, and no other mod that manages the squad size (the two would add up).
static function bool AddsSquadSizes()
{
	return class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS) && !IsSquadSizeModded();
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
		ApplySquadSizeSitRep(Screen, GameState);
	ShowEverySlot(Screen);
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

/// Hosted game: every soldier the mission allows has its slot, however many (a mod's squad size, #28; the game's own
/// missions with more). The game shows MaxDisplayedSlots and fills the rest with hidden soldiers at the launch, which
/// no player would have chosen. A solo game keeps that.
static function ShowEverySlot(UISquadSelect Screen)
{
	if (!class'UR_Session'.static.IsHosted() && !class'UR_HQGame'.static.IsStrategyClient())
		return;
	if (Screen.SoldierSlotCount <= SCREEN_SLOTS)
		return;
	Screen.MaxDisplayedSlots = Screen.SoldierSlotCount;
	AddSlots(Screen, Screen.SoldierSlotCount);
	class'UR_Log'.static.Add("BiggerMissions: squad screen, " $ Screen.SoldierSlotCount $ " slots shown");
}

static function UISquadSelect FindSquadScreen()
{
	if (`HQPRES == none)
		return none;
	return UISquadSelect(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect'));
}

/// 8 slots shown, their order and pawn locations (more: ShowEverySlot, once the slot count is known).
static function PrepareSlots(UISquadSelect Screen)
{
	Screen.MaxDisplayedSlots = SCREEN_SLOTS;
	AddSlots(Screen, SCREEN_SLOTS);
}

/// The slots after the game's 6, up to NumSlots: each one between two of the others, in the screen's order (a slot not in
/// it is never drawn) and in the scene (its pawn).
static function AddSlots(UISquadSelect Screen, int NumSlots)
{
	local int Slot, LeftSlot, RightSlot;

	for (Slot = PAWN_LOCATIONS; Slot < NumSlots; ++Slot)
	{
		if (Screen.SlotListOrder.Find(Slot) == INDEX_NONE)
			InsertSlot(Slot, Screen.SlotListOrder);
		GetNeighbours(Slot, LeftSlot, RightSlot);
		AddPawnLocation(Screen, Slot, LeftSlot, RightSlot);
	}
}

/// A slot of ours in an order from the left to the right, just before its right neighbour.
static function InsertSlot(int Slot, out array<int> Order)
{
	local int LeftSlot, RightSlot, Idx;

	GetNeighbours(Slot, LeftSlot, RightSlot);
	Idx = Order.Find(RightSlot);
	Order.InsertItem(Idx != INDEX_NONE ? Idx : Order.Length, Slot);
}

/// The two slots a slot of ours stands between. The game's order, left to right: 4 1 0 2 3 5; its gaps are filled from
/// the sides to the middle.
static function GetNeighbours(int Slot, out int LeftSlot, out int RightSlot)
{
	switch (Slot)
	{
	case 6: LeftSlot = 4; RightSlot = 1; return;
	case 7: LeftSlot = 3; RightSlot = 5; return;
	case 8: LeftSlot = 1; RightSlot = 0; return;
	case 9: LeftSlot = 2; RightSlot = 3; return;
	case 10: LeftSlot = 0; RightSlot = 2; return;
	}
	// (every gap taken: against the left end, no mission known has so many)
	LeftSlot = 4;
	RightSlot = Slot == 11 ? 6 : Slot - 1;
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
		$ (CanGrowSquad(Mission) ? "" : " (squad sizes left out, fixed or limited squad)") $ ", " $ Screen.SoldierSlotCount $ " slots");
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

/// No bonus with the squad sizes left out (AddsSquadSizes), on a mission with a fixed squad, or with a sitrep that limits the squad (Fireteam...).
static function bool CanGrowSquad(XComGameState_MissionSite Mission)
{
	local X2SitRepEffect_SquadSize Effect;

	if (Mission.GeneratedMission.Mission.MaxSoldiers > 0 || !AddsSquadSizes())
		return false;
	foreach class'X2SitRepTemplateManager'.static.IterateEffects(class'X2SitRepEffect_SquadSize', Effect, Mission.GeneratedMission.SitReps)
	{
		if (Effect.MaxSquadSize > 0 || Effect.SquadSizeAdjustment < 0)
			return false;
	}
	return true;
}

/// The slots from the left to the right on the game's screen with ours, for NumSlots.
static function GetSlotOrder(int NumSlots, out array<int> Order)
{
	local int Idx;

	Order.Length = 0;
	Order.AddItem(4); Order.AddItem(1); Order.AddItem(0); Order.AddItem(2); Order.AddItem(3); Order.AddItem(5);
	for (Idx = PAWN_LOCATIONS; Idx < NumSlots; ++Idx)
		InsertSlot(Idx, Order);
	for (Idx = Order.Length - 1; Idx >= 0; --Idx)
	{
		if (Order[Idx] >= NumSlots)
			Order.Remove(Idx, 1);
	}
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
	if (default.HPBonusPercent > 0 && class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_BIGGER_MISSIONS)
		&& AddHiddenSitRep(StartGameState, MissionState, TOUGHER_ENEMIES_SITREP))
		class'UR_Log'.static.Add("BiggerMissions: mission " $ MissionState.GeneratedMission.Mission.MissionName $ ", enemies +" $ default.HPBonusPercent $ "% HP");
	AddHiddenSitRep(StartGameState, MissionState, class'UR_Pincer'.const.PINCER_SITREP);
}

/// A mission leaves the Avenger: its arrival zone made larger for a squad it has not enough tiles for (the game's own
/// setting of a mission: the definition the game is about to play, read when the arrival point is chosen).
static function WidenArrival()
{
	local XComTacticalMissionManager Manager;

	Manager = `TACTICALMISSIONMGR;
	if (NumInSquad() <= ARRIVAL_TILES || Manager.ForceMission.SquadSpawnSizeOverride >= BIG_ARRIVAL_SIZE)
		return;
	Manager.ForceMission.SquadSpawnSizeOverride = BIG_ARRIVAL_SIZE;
	class'UR_Log'.static.Add("BiggerMissions: arrival zone made larger for " $ NumInSquad() $ " soldiers");
}

/// The soldiers are about to be placed (UR_HostRuleset): the same, for the next part of a mission too, which does not
/// come from the Avenger.
static function WidenArrivalAtStart(XComGameState StartState)
{
	local XComGameState_BattleData BattleData;

	if (StartState == none || NumInSquad() <= ARRIVAL_TILES)
		return;
	foreach StartState.IterateByClassType(class'XComGameState_BattleData', BattleData)
	{
		BattleData.MapData.ActiveMission.SquadSpawnSizeOverride = Max(BattleData.MapData.ActiveMission.SquadSpawnSizeOverride, BIG_ARRIVAL_SIZE);
	}
}

static function int NumInSquad()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local StateObjectReference UnitRef;
	local int NumSoldiers;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
		return 0;
	foreach XComHQ.Squad(UnitRef)
	{
		if (UnitRef.ObjectID > 0)
			++NumSoldiers;
	}
	return NumSoldiers;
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
