//---------------------------------------------------------------------------------------
//  FILE:    UR_PlayerDiscs.uc
//  PURPOSE: Co-op extra (#119): a disc under every XCOM soldier, always, in its player's colour (UR_Players.SlotHtmlColor),
//           so everybody sees who plays which soldier. The game's own disc (XGUnit.RefreshUnitDisc) shows only under the
//           selected unit or a target, and the soldier's name (its owner's colour) only when selected or hovered.
//           Same mesh as the game's disc (UI_3D.Unit.Unit_Select), placed like it. Its material: a copy of the game's gold
//           disc (MInst_UnitSelect_Gold) whose colour parameters get the player's colour; when it has none, the game's
//           discs nearest each colour (blue, gold, green, orange).
//           Hidden under the unit selected here (the game's disc is there), the dead, the units not visible; the
//           component hides itself during the cinematics. Local and visual only: the ownership table is on every side.
//           Spawned in the mission's map by UR_TurnStatusListener (host and clients), it dies with the map.
//           UR_Settings.bNoPlayerDiscs turns it off for this player.
//---------------------------------------------------------------------------------------

class UR_PlayerDiscs extends Actor;

const UPDATE_INTERVAL = 0.25;  // seconds between two updates
const DISC_MESH = "UI_3D.Unit.Unit_Select";
const BASE_MATERIAL = "UnitCursor.Materials.MInst_UnitSelect_Gold";

struct UR_Disc
{
	var int UnitID;
	var XGUnit Unit;
	var StaticMeshComponent Mesh;
	var int Slot;               // the player whose material it has (-1: none yet)
};

var array<UR_Disc> Discs;
var array<MaterialInterface> SlotMaterials; // by slot
var StaticMesh DiscMesh;
var StaticMeshComponent DiscTemplate; // each disc is a copy (as XGUnit's UnitSelectComponent)

/// Spawned once per map (UR_TurnStatusListener.OnInit).
static function SpawnIfNeeded(Actor Spawner)
{
	local UR_PlayerDiscs PlayerDiscs;

	foreach Spawner.DynamicActors(class'UR_PlayerDiscs', PlayerDiscs)
		return;
	Spawner.Spawn(class'UR_PlayerDiscs');
}

event PostBeginPlay()
{
	super.PostBeginPlay();
	DiscMesh = StaticMesh(DynamicLoadObject(DISC_MESH, class'StaticMesh'));
	SetTimer(UPDATE_INTERVAL, true, nameof(UpdateDiscs));
}

function UpdateDiscs()
{
	local XComGameState_Unit UnitState;
	local XComTacticalController PC;
	local UR_Disc Disc;
	local bool bOn;
	local int Idx;

	bOn = DiscMesh != none && !class'UR_Settings'.default.bNoPlayerDiscs && class'UR_Session'.static.IsCoopSessionActive();
	PC = XComTacticalController(GetALocalPlayerController());
	// 1) Every XCOM soldier alive gets its disc
	if (bOn)
	{
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', UnitState)
		{
			if (UnitState.GetTeam() == eTeam_XCom && UnitState.IsSoldier() && UnitState.IsAlive() && Discs.Find('UnitID', UnitState.ObjectID) == INDEX_NONE
				&& XGUnit(UnitState.GetVisualizer()) != none)
				AddDisc(UnitState.ObjectID, XGUnit(UnitState.GetVisualizer()));
		}
	}
	// 2) Each disc: shown or not, its colour, its place
	for (Idx = 0; Idx < Discs.Length; ++Idx)
	{
		Disc = Discs[Idx]; // (a dynamic array's element can't be an out parameter)
		UpdateDisc(Disc, bOn, PC);
		Discs[Idx] = Disc;
	}
}

function AddDisc(int UnitID, XGUnit Unit)
{
	local UR_Disc Disc;

	Disc.UnitID = UnitID;
	Disc.Unit = Unit;
	Disc.Slot = -1;
	Disc.Mesh = new(Unit) class'StaticMeshComponent'(DiscTemplate); // (its const properties come from the template)
	Disc.Mesh.SetStaticMesh(DiscMesh);
	Unit.AttachComponent(Disc.Mesh); // (the unit follows its pawn: XGUnit.SetBase)
	Disc.Mesh.SetAbsolute(false, true, false); // don't rotate the mesh with the unit, keep it oriented to the grid (as the game's)
	Discs.AddItem(Disc);
}

function UpdateDisc(out UR_Disc Disc, bool bOn, XComTacticalController PC)
{
	local XComGameState_Unit UnitState;
	local XComUnitPawn Pawn;
	local vector Scale;
	local int Slot;

	if (Disc.Unit == none || Disc.Mesh == none)
		return;
	UnitState = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Disc.UnitID));
	Pawn = Disc.Unit.GetPawn();
	if (!bOn || UnitState == none || !UnitState.IsAlive() || UnitState.GetTeam() != eTeam_XCom || Pawn == none || !Disc.Unit.IsVisible()
		|| (PC != none && PC.ControllingUnit.ObjectID == Disc.UnitID)) // (the game's own disc under the selected unit)
	{
		Disc.Mesh.SetHidden(true);
		return;
	}
	Slot = class'UR_Ownership'.static.GetOwner(Disc.UnitID);
	if (Slot != Disc.Slot)
	{
		Disc.Slot = Slot;
		Disc.Mesh.SetMaterial(0, GetSlotMaterial(Slot));
	}
	// Placed as the game's (XGUnit.RefreshUnitDisc)
	if (Pawn.CollisionComponent != none)
		Disc.Mesh.SetTranslation(vect(0, 0, -1) * (Pawn.CollisionComponent.Bounds.BoxExtent.Z - class'XComPathingPawn'.default.PathHeightOffset + 1));
	Scale.X = UnitState.UnitSize;
	Scale.Y = UnitState.UnitSize;
	Scale.Z = 1.0;
	Disc.Mesh.SetScale3D(Scale);
	Disc.Mesh.SetHidden(false);
}

//---------------------------------------------------------------------------------------
// Materials
//---------------------------------------------------------------------------------------

function MaterialInterface GetSlotMaterial(int Slot)
{
	if (Slot < 0)
		Slot = class'UR_Players'.const.HOST_SLOT;
	while (SlotMaterials.Length <= Slot)
		SlotMaterials.AddItem(none);
	if (SlotMaterials[Slot] == none)
		SlotMaterials[Slot] = MakeSlotMaterial(Slot);
	return SlotMaterials[Slot];
}

/// A copy of the game's gold disc, its colour parameters set to the player's colour (their brightness kept: the disc
/// glows); else the game's disc nearest that colour.
function MaterialInterface MakeSlotMaterial(int Slot)
{
	local MaterialInstanceConstant Base, Copy;
	local LinearColor Color;
	local float Brightness;
	local int Idx, NumSet;

	Base = MaterialInstanceConstant(DynamicLoadObject(BASE_MATERIAL, class'MaterialInstanceConstant'));
	if (Base != none)
	{
		Copy = new(self) class'MaterialInstanceConstant';
		Copy.SetParent(Base);
		for (Idx = 0; Idx < Base.VectorParameterValues.Length; ++Idx)
		{
			if (!IsColorParameter(Base.VectorParameterValues[Idx].ParameterName))
				continue;
			Color = Base.VectorParameterValues[Idx].ParameterValue;
			Brightness = FMax(Color.R, FMax(Color.G, Color.B));
			Color = PlayerColor(Slot, Brightness > 0 ? Brightness : 1.0, Color.A);
			Copy.SetVectorParameterValue(Base.VectorParameterValues[Idx].ParameterName, Color);
			++NumSet;
		}
		class'UR_Log'.static.Add("PlayerDiscs: " $ class'UR_Players'.static.SlotName(Slot) $ ", " $ NumSet $ " colour parameter(s) set on a copy of "
			$ BASE_MATERIAL $ " (its vector parameters: " $ DescribeParameters(Base) $ ")");
		if (NumSet > 0)
			return Copy;
	}
	class'UR_Log'.static.Add("PlayerDiscs: " $ class'UR_Players'.static.SlotName(Slot) $ ", the game's disc nearest its colour");
	return MaterialInterface(DynamicLoadObject(NearestGameMaterial(Slot), class'MaterialInterface'));
}

static function bool IsColorParameter(name ParameterName)
{
	local string Text;

	Text = Caps(string(ParameterName));
	return InStr(Text, "COLOR") != INDEX_NONE || InStr(Text, "COLOUR") != INDEX_NONE || InStr(Text, "TINT") != INDEX_NONE
		|| InStr(Text, "EMISSIVE") != INDEX_NONE;
}

/// The player's colour (its HTML one), at the base colour's brightness.
static function LinearColor PlayerColor(int Slot, float Brightness, float Alpha)
{
	local LinearColor Color;
	local int Hex;

	Hex = class'UR_Ownership'.static.ParseHex(class'UR_Players'.static.SlotHtmlColor(Slot));
	Color.R = ((Hex >> 16) & 255) / 255.0 * Brightness;
	Color.G = ((Hex >> 8) & 255) / 255.0 * Brightness;
	Color.B = (Hex & 255) / 255.0 * Brightness;
	Color.A = Alpha;
	return Color;
}

static function string NearestGameMaterial(int Slot)
{
	switch (Slot)
	{
	case 0: return "UnitCursor.Materials.MInst_UnitSelect_DarkBlue";
	case 1: return "UnitCursor.Materials.MInst_UnitSelect_Gold";
	case 2: return "UnitCursor.Materials.MInst_UnitCursor02_Green";
	default: return "UnitCursor.Materials.MInst_UnitSelect_Orange";
	}
}

static function string DescribeParameters(MaterialInstanceConstant Material)
{
	local string Text;
	local int Idx;

	for (Idx = 0; Idx < Material.VectorParameterValues.Length; ++Idx)
		Text $= (Text == "" ? "" : ", ") $ Material.VectorParameterValues[Idx].ParameterName;
	return Text == "" ? "none" : Text;
}

defaultproperties
{
	bHidden = true

	// As the game's disc (XGUnit's UnitSelectComponent), hidden until placed
	Begin Object Class=StaticMeshComponent Name=DiscTemplateComponent
		StaticMesh = none
		bOwnerNoSee = FALSE
		CastShadow = FALSE
		CollideActors = FALSE
		BlockActors = FALSE
		BlockZeroExtent = FALSE
		BlockNonZeroExtent = FALSE
		BlockRigidBody = FALSE
		HiddenGame = TRUE
		HideDuringCinematicView = TRUE
	End Object
	DiscTemplate = DiscTemplateComponent
}
