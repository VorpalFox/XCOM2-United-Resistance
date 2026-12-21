//---------------------------------------------------------------------------------------
//  FILE:    UR_Militia.uc
//  PURPOSE: #124, Resistance militia: a player whose soldiers are all dead, unconscious or evacuated gets one
//           Resistance militia, once per mission, instead of watching the others for the rest of it.
//           Host, at the start of each XCOM turn (PlayerTurnBegun): a player in the mission whose squad soldiers are
//           all out, at least one of them lost (dead, unconscious, bleeding out: not a voluntary evacuation of the
//           whole squad), while another player still has a soldier standing (else the mission is over), and with no
//           militia yet: a militia of the Volunteer Army's model for XCOM's weapons (M1, M2 after Magnetized
//           Weapons, M3 after Plasma Rifle), with its actions for the turn, on the free tile nearest a point a few
//           tiles from the other players' soldier closest to the arrival point, towards it (the arrival point's
//           floor if none), concealed if XCOM's squad concealment still holds (never spotted). The player controls it (ownership table sent at once). A banner on every machine
//           ("Resistance reinforcements for <player>", the militia's name; the visualization of its game state).
//           Mission-provided and not in the squad: no XP, no loot, it leaves with the Resistance after the mission.
//           The unit carries unit value UR_MilitiaFor (the player's slot + 1): once per mission, the same on reload.
//---------------------------------------------------------------------------------------

class UR_Militia extends Object;

//#region Constants

const MILITIA_FOR = 'UR_MilitiaFor';
const MAGNETIC_WEAPONS = 'MagnetizedWeapons';
const PLASMA_RIFLE = 'PlasmaRifle';
const APPROACH_TILES = 3;   // how far from the other players' soldier, towards the arrival point
const SEARCH_RADIUS = 4;    // tiles searched around that point for a free one
const ACTION_POINTS = 2;

//#endregion

var localized string m_strArrival;   // "Resistance reinforcements for %PLAYER"

static function EventListenerReturn OnPlayerTurnBegun(Object EventData, Object EventSource, XComGameState GameState, Name Event, Object CallbackData)
{
	local XComGameState_Player Player;
	local array<int> Slots;
	local int Slot;

	Player = XComGameState_Player(EventData);
	if (Player == none || Player.GetTeam() != eTeam_XCom || !class'UR_Session'.static.IsCoopHostActive())
		return ELR_NoInterrupt;
	class'UR_Players'.static.GetPlayingSlots(Slots);
	foreach Slots(Slot)
	{
		if (NeedsMilitia(Slot))
			SpawnMilitia(Slot);
	}
	return ELR_NoInterrupt;
}

/// The player's squad soldiers all out, one of them lost, another player's soldier standing, no militia yet.
static function bool NeedsMilitia(int Slot)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference UnitRef;
	local bool bHasSoldier, bLost, bOthersStanding;

	if (HasMilitia(Slot))
		return false;
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
		return false;
	foreach XComHQ.Squad(UnitRef)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitRef.ObjectID));
		if (Unit == none || Unit.GetTeam() != eTeam_XCom)
			continue;
		if (class'UR_Ownership'.static.GetOwner(Unit.ObjectID) != Slot)
		{
			bOthersStanding = bOthersStanding || IsStanding(Unit);
			continue;
		}
		bHasSoldier = true;
		if (IsStanding(Unit))
			return false;
		bLost = bLost || !Unit.IsAlive() || Unit.IsIncapacitated();
	}
	return bHasSoldier && bLost && bOthersStanding;
}

/// On the map and able to act.
static function bool IsStanding(XComGameState_Unit Unit)
{
	return Unit.IsAlive() && !Unit.bRemovedFromPlay && !Unit.IsIncapacitated();
}

static function bool HasMilitia(int Slot)
{
	local XComGameState_Unit Unit;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (MilitiaSlot(Unit) == Slot)
			return true;
	}
	return false;
}

/// The player a militia came for, -1 if not one.
static function int MilitiaSlot(XComGameState_Unit Unit)
{
	local UnitValue Value;

	return (Unit != none && Unit.GetUnitValue(MILITIA_FOR, Value)) ? int(Value.fValue) - 1 : -1;
}

/// The Volunteer Army's model for XCOM's weapons.
static function name MilitiaTemplate()
{
	local XComGameState_HeadquartersXCom XComHQ;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ != none && XComHQ.IsTechResearched(PLASMA_RIFLE))
		return class'X2StrategyElement_XpackResistanceActions'.default.VolunteerArmyCharacterTemplateM3;
	if (XComHQ != none && XComHQ.IsTechResearched(MAGNETIC_WEAPONS))
		return class'X2StrategyElement_XpackResistanceActions'.default.VolunteerArmyCharacterTemplateM2;
	return class'X2StrategyElement_XpackResistanceActions'.default.VolunteerArmyCharacterTemplate;
}

/// As the game adds a unit during a mission (SeqAct_SpawnUnitFromAvenger.CreateDebugUnit), its look as Volunteer
/// Army's (XComTeamSoldierSpawnTacticalStartModifier); its banner in a second game state.
static function SpawnMilitia(int Slot)
{
	local X2CharacterTemplate Template;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local XComGameState_Player Player;
	local XGCharacterGenerator Generator;
	local TSoldier Soldier;
	local vector Spot;
	local int Point;

	Template = class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate(MilitiaTemplate());
	if (Template == none || !FindSpot(Slot, Spot))
	{
		class'UR_Log'.static.Add("Militia: none for " $ class'UR_Ownership'.static.OwnerName(Slot) $ " (" $ (Template == none ? "no template" : "no free tile") $ ")");
		return;
	}
	NewGameState = class'XComGameStateContext_TacticalGameRule'.static.BuildContextFromGameRule(eGameRule_UnitAdded).ContextBuildGameState();
	Unit = Template.CreateInstanceFromTemplate(NewGameState);
	Unit.bMissionProvided = true;
	if (Template.bAppearanceDefinesPawn)
	{
		Generator = `XCOMGRI.Spawn(Template.CharacterGeneratorClass);
		Soldier = Generator.CreateTSoldier();
		Unit.SetTAppearance(Soldier.kAppearance);
		Unit.SetCharacterName(Soldier.strFirstName, Soldier.strLastName, Soldier.strNickName);
		Unit.SetCountry(Soldier.nmCountry);
		Generator.Destroy();
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Player', Player)
	{
		if (Player.GetTeam() == eTeam_XCom)
		{
			Unit.SetControllingPlayer(Player.GetReference());
			break;
		}
	}
	Unit.ApplyInventoryLoadout(NewGameState);
	`TACTICALRULES.InitializeUnitAbilities(NewGameState, Unit);
	Unit.SetVisibilityLocationFromVector(Spot);
	// concealed if the squad was never spotted this mission (the squad's concealment still on)
	if (Player != none && Player.GetTeam() == eTeam_XCom && Player.bSquadIsConcealed)
		Unit.SetIndividualConcealment(true, NewGameState);
	Unit.SetUnitFloatValue(MILITIA_FOR, Slot + 1, eCleanup_BeginTactical);
	// (the turn's actions were handed out already)
	Unit.ActionPoints.Length = 0;
	for (Point = 0; Point < ACTION_POINTS; ++Point)
		Unit.ActionPoints.AddItem(class'X2CharacterTemplateManager'.default.StandardActionPoint);
	XComGameStateContext_TacticalGameRule(NewGameState.GetContext()).UnitRef = Unit.GetReference();
	// the player's before the history reaches the clients (UR_Ownership.AssignNewUnits would give it to the host)
	class'UR_Ownership'.static.SetOwner(Unit.ObjectID, Slot);
	`TACTICALRULES.SubmitGameState(NewGameState);
	class'UR_Ownership'.static.SendTable();
	class'UR_UIUnitFlag'.static.RefreshAll();
	AnnounceMilitia(Unit);
	class'UR_Log'.static.Add("Militia: " $ Unit.GetFullName() $ " (" $ Template.DataName $ ", unit " $ Unit.ObjectID $ ") for "
		$ class'UR_Ownership'.static.OwnerName(Slot) $ " at tile " $ Unit.TileLocation.X $ "," $ Unit.TileLocation.Y $ "," $ Unit.TileLocation.Z);
}

/// A free floor tile a few tiles from the other players' soldier closest to the arrival point, towards it.
static function bool FindSpot(int Slot, out vector Spot)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit, Anchor;
	local StateObjectReference UnitRef;
	local XComGroupSpawn Arrival;
	local array<vector> FloorPoints;
	local vector ArrivalAt, AnchorAt, Target;
	local float Distance, BestDistance;

	Arrival = `PARCELMGR.SoldierSpawn;
	ArrivalAt = Arrival != none ? Arrival.Location : vect(0, 0, 0);
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	foreach XComHQ.Squad(UnitRef)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitRef.ObjectID));
		if (Unit == none || class'UR_Ownership'.static.GetOwner(Unit.ObjectID) == Slot || !IsStanding(Unit))
			continue;
		Distance = VSize(`XWORLD.GetPositionFromTileCoordinates(Unit.TileLocation) - ArrivalAt);
		if (Anchor == none || Distance < BestDistance)
		{
			Anchor = Unit;
			BestDistance = Distance;
		}
	}
	if (Anchor != none)
	{
		AnchorAt = `XWORLD.GetPositionFromTileCoordinates(Anchor.TileLocation);
		Target = AnchorAt;
		if (Arrival != none)
			Target += Normal(ArrivalAt - AnchorAt) * FMin(APPROACH_TILES * class'XComWorldData'.const.WORLD_StepSize, BestDistance);
		if (FindFreeTileNear(Target, Spot))
			return true;
	}
	if (Arrival == none)
		return false;
	Arrival.GetValidFloorLocations(FloorPoints);
	foreach FloorPoints(Spot)
	{
		if (IsFree(Spot))
			return true;
	}
	return false;
}

/// The nearest free floor tile around the point (rings of tiles outwards).
static function bool FindFreeTileNear(vector Target, out vector Spot)
{
	local vector Offset;
	local int Radius, X, Y;

	for (Radius = 0; Radius <= SEARCH_RADIUS; ++Radius)
	{
		for (X = -Radius; X <= Radius; ++X)
		{
			for (Y = -Radius; Y <= Radius; ++Y)
			{
				if (Max(Abs(X), Abs(Y)) != Radius)
					continue;
				Offset.X = X * class'XComWorldData'.const.WORLD_StepSize;
				Offset.Y = Y * class'XComWorldData'.const.WORLD_StepSize;
				Spot = `XWORLD.FindClosestValidLocation(Target + Offset, false, false, true);
				if (VSize2D(Spot - (Target + Offset)) <= class'XComWorldData'.const.WORLD_StepSize && IsFree(Spot))
					return true;
			}
		}
	}
	return false;
}

static function bool IsFree(vector Spot)
{
	local TTile Tile;

	Tile = `XWORLD.GetTileCoordinatesFromPosition(Spot);
	return `XWORLD.IsFloorTileAndValidDestination(Tile) && !`XWORLD.IsTileOccupied(Tile);
}

/// The banner, in a game state of its own: every machine shows it as the history plays (the clients too).
static function AnnounceMilitia(XComGameState_Unit Unit)
{
	local XComGameState NewGameState;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR: militia arrived");
	XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = BuildArrivalVisualization;
	NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID);
	`TACTICALRULES.SubmitGameState(NewGameState);
}

static function BuildArrivalVisualization(XComGameState VisualizeGameState)
{
	local XComGameState_Unit Unit;
	local VisualizationActionMetadata ActionMetadata;
	local X2Action_PlayMessageBanner Banner;
	local int Slot;

	foreach VisualizeGameState.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Slot = MilitiaSlot(Unit);
		if (Slot < 0)
			continue;
		ActionMetadata.StateObject_OldState = Unit;
		ActionMetadata.StateObject_NewState = Unit;
		ActionMetadata.VisualizeActor = Unit.GetVisualizer();
		Banner = X2Action_PlayMessageBanner(class'X2Action_PlayMessageBanner'.static.AddToVisualizationTree(ActionMetadata, VisualizeGameState.GetContext()));
		Banner.AddMessageBanner(Repl(default.m_strArrival, "%PLAYER", class'UR_Players'.static.ColorForSlot(class'UR_Ownership'.static.OwnerName(Slot), Slot)),
			, Unit.GetFullName(),, eUIState_Good);
		return;
	}
}
