//---------------------------------------------------------------------------------------
//  FILE:    UR_Pings.uc
//  PURPOSE: #25: Alt (or the key chosen in the Co-op screen: UR_Settings.PingKey) + left click in a mission marks the tile under the cursor (or the unit on it) for
//           every player, a few seconds, with the sender's name in its colour and a short sound. Without voice chat:
//           "flank here", "shoot this one".
//           The click comes from the controllers (UR_TacticalController on the host, UR_MPTacticalController on a
//           client: Left_Mouse_Button_Press, the press and its release swallowed). A client asks the host
//           (CMD_PING_REQUEST), the host sends it to everybody (CMD_PING_SHOW) and shows it itself; at most one ping
//           per player every COOLDOWN seconds. The marker is the game's world message (as its flyovers): it follows a
//           unit, else stays on the tile. A steady world message ignores its display time: each player's marker has its
//           own id (a new ping moves it) and a timer removes it after DISPLAY_TIME.
//           #126: the marker says what it points at (KindOf, decided by the host from the game state on the tile: attack,
//           objective, breach...); a second ping on the same tile within DOUBLE_WINDOW says Danger.
//---------------------------------------------------------------------------------------

class UR_Pings extends Object;

const CMD_PING_REQUEST = "UR_PingRequest"; // C -> H: int unit id (0: none), int x, int y, int z (world location)
const CMD_PING_SHOW = "UR_PingShow";       // H -> C (all): int sender's slot, int kind, int unit id, int x, int y, int z

const COOLDOWN = 2.0;       // seconds between two pings of a player
const DISPLAY_TIME = 10.0;  // seconds a ping stays on screen
const PING_SOUND = "TacticalUI_Tutorial_Popup";
const KEY_OFF = "Off";
const DEFAULT_KEY = "Alt";
const MARKER_ID = "UR_Ping";  // + the slot: the world message's id
const DOUBLE_WINDOW = 1.0;   // seconds: a second ping on the same tile says Danger

// What a ping points at: the word shown (m_strPingWords, same order)
const KIND_TILE = 0;
const KIND_ENEMY = 1;
const KIND_ALLY = 2;
const KIND_CIVILIAN = 3;
const KIND_OBJECTIVE = 4;
const KIND_HACK = 5;
const KIND_BREACH = 6;      // a door or a window (an interactive object that is neither an objective nor hackable)
const KIND_EXPLOSIVE = 7;
const KIND_LOOT = 8;
const KIND_EVAC = 9;
const KIND_DANGER = 10;

var array<string> SIDED_KEYS;        // the keys saved without their side (LeftAlt, RightAlt: Alt)

var localized string m_strPing;      // the marker's text, %NAME the player's, %WORD what it points at
var localized array<string> m_strPingWords; // by KIND_...
var localized string m_strPingKey;   // the Co-op screen's button, %KEY: Alt, Ctrl, Shift, G...
var localized string m_strPingOff;   // the same, pings off
var localized string m_strPingPress; // the same, waiting for a key

//---------------------------------------------------------------------------------------
// The click (both sides)
//---------------------------------------------------------------------------------------

/// The controllers' left button press: Alt held in a co-op mission? Ping under the cursor, and the click is ours
/// (true: the press and its release are swallowed).
static function bool TryPingAtCursor(XComTacticalController PC)
{
	local UR_NetSpike Spike;
	local XComHUD HUD;
	local XComUnitPawn Pawn;
	local array<byte> Params;
	local TTile Tile;
	local int UnitID;
	local float Now;
	local bool bDouble;

	if (!IsPingKeyDown(PC) || !class'UR_Session'.static.IsCoopSessionActive() || XComPresentationLayer(PC.Pres) == none)
		return false;
	HUD = XComHUD(PC.myHUD);
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (HUD == none || Spike == none || HUD.CachedMouseInteractionInterface == none)
		return true; // (nothing under the cursor: the click stays ours all the same, no move by mistake)
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	Tile = `XWORLD.GetTileCoordinatesFromPosition(HUD.CachedHitLocation);
	// a second ping on the same tile soon after (Danger) goes through the cooldown, once
	bDouble = Now >= Spike.LastPingTime && Now - Spike.LastPingTime < DOUBLE_WINDOW && IsSameTile(Spike.LastPingTile, Tile) && !Spike.bLastPingDouble;
	if (!bDouble && Now - Spike.LastPingTime < COOLDOWN && Now >= Spike.LastPingTime)
		return true;
	Spike.LastPingTime = Now;
	Spike.LastPingTile = Tile;
	Spike.bLastPingDouble = bDouble;
	Pawn = XComUnitPawn(HUD.CachedMouseInteractionInterface);
	UnitID = (Pawn != none && Pawn.GetGameUnit() != none) ? Pawn.GetGameUnit().ObjectID : 0;
	if (class'UR_NetSpike'.static.GetRole() == "host")
	{
		HostPing(class'UR_Players'.const.HOST_SLOT, UnitID, HUD.CachedHitLocation);
		return true;
	}
	AddPlace(UnitID, HUD.CachedHitLocation, Params);
	class'UR_Players'.static.SendToHost(CMD_PING_REQUEST, Params);
	return true;
}

/// The ping's key (UR_Settings.PingKey) held: Alt, Ctrl, Shift the left or right one, else the engine's key name
/// (G, SpaceBar...); never with Off.
static function bool IsPingKeyDown(XComTacticalController PC)
{
	local string Key;

	Key = GetPingKey();
	if (PC.PlayerInput == none || Key == KEY_OFF)
		return false;
	if (default.SIDED_KEYS.Find(Key) == INDEX_NONE)
		return PC.PlayerInput.PressedKeys.Find(name(Key)) != INDEX_NONE;
	if (Key == "Ctrl")
		Key = "Control"; // (the engine's names: LeftControl, RightControl)
	return PC.PlayerInput.PressedKeys.Find(name("Left" $ Key)) != INDEX_NONE || PC.PlayerInput.PressedKeys.Find(name("Right" $ Key)) != INDEX_NONE;
}

/// The saved key, Alt by default (nothing saved yet).
static function string GetPingKey()
{
	return class'UR_Settings'.default.PingKey != "" ? class'UR_Settings'.default.PingKey : DEFAULT_KEY;
}

/// The Co-op screen's capture: the first key released after a click on its button becomes the ping's key (true);
/// Backspace or Delete turn the pings off. Refused (false): Escape (the caller cancels, IsCancelKey), the mouse, a gamepad.
static function bool TrySetPingKey(name EngineKey)
{
	local string Key;

	if (!IsBindable(EngineKey))
		return false;
	Key = string(EngineKey);
	if (Key == "BackSpace" || Key == "Delete")
		Key = KEY_OFF;
	else if (Key == "LeftAlt" || Key == "RightAlt")
		Key = "Alt";
	else if (Key == "LeftControl" || Key == "RightControl")
		Key = "Ctrl";
	else if (Key == "LeftShift" || Key == "RightShift")
		Key = "Shift";
	class'UR_Settings'.static.SetPingKey(Key);
	class'UR_Log'.static.Add("Pings: key now " $ Key);
	return true;
}

static function bool IsCancelKey(name EngineKey)
{
	return EngineKey == 'Escape';
}

/// Not the mouse (the click itself, the wheel, the camera), not a gamepad, not F11/F12 (as the game's key bindings).
static function bool IsBindable(name EngineKey)
{
	local string Key;

	Key = string(EngineKey);
	return !IsCancelKey(EngineKey) && InStr(Key, "Mouse") == INDEX_NONE && Left(Key, 4) != "Xbox" && Key != "F11" && Key != "F12";
}

/// The Co-op screen's button: "Ping: Alt + left click", "Ping: off".
static function string KeyLabel()
{
	return GetPingKey() == KEY_OFF ? default.m_strPingOff : Repl(default.m_strPingKey, "%KEY", GetPingKey());
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host: a player's ping (CMD_PING_REQUEST).
static function OnRequest(int Slot, array<byte> Params)
{
	local vector Location;
	local int UnitID;

	UnitID = ReadPlace(Params, Location);
	HostPing(Slot, UnitID, Location);
}

/// Host: a player's ping (ours or a client's), at most one every COOLDOWN but the Danger one; what it points at decided
/// here (KindOf), then shown to everybody.
static function HostPing(int Slot, int UnitID, vector Location)
{
	local UR_NetSpike Spike;
	local TTile Tile, NoTile;
	local float Now;
	local int Kind;
	local bool bDouble;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	Tile = `XWORLD.GetTileCoordinatesFromPosition(Location);
	while (Spike.PlayerPingSent.Length <= Slot)
	{
		Spike.PlayerPingSent.AddItem(-COOLDOWN);
		Spike.PlayerPingTiles.AddItem(NoTile);
		Spike.PlayerPingKinds.AddItem(KIND_TILE);
	}
	// (the network may bring two pings closer or further: half the cooldown, half again the double's window)
	bDouble = Now >= Spike.PlayerPingSent[Slot] && Now - Spike.PlayerPingSent[Slot] < DOUBLE_WINDOW * 1.5
		&& IsSameTile(Spike.PlayerPingTiles[Slot], Tile) && Spike.PlayerPingKinds[Slot] != KIND_DANGER;
	if (!bDouble && Now - Spike.PlayerPingSent[Slot] < COOLDOWN * 0.5 && Now >= Spike.PlayerPingSent[Slot])
		return;
	Kind = bDouble ? KIND_DANGER : KindOf(UnitID, Tile);
	Spike.PlayerPingSent[Slot] = Now;
	Spike.PlayerPingTiles[Slot] = Tile;
	Spike.PlayerPingKinds[Slot] = Kind;
	Broadcast(Slot, UnitID, Location, Kind);
}

/// Host: shown here, sent to everybody.
static function Broadcast(int Slot, int UnitID, vector Location, int Kind)
{
	local array<byte> Params;

	class'UR_Players'.static.AddInt(Slot, Params);
	class'UR_Players'.static.AddInt(Kind, Params);
	AddPlace(UnitID, Location, Params);
	if (`XCOMNETMANAGER.HasConnections())
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_PING_SHOW, Params);
	Show(Slot, UnitID, Location, Kind);
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client: a ping from the host (its slot already read).
static function OnShow(array<byte> Params)
{
	local vector Location;
	local int Slot, Kind, UnitID;

	Slot = class'UR_Players'.static.GetInt(Params);
	Kind = class'UR_Players'.static.GetInt(Params);
	UnitID = ReadPlace(Params, Location);
	Show(Slot, UnitID, Location, Kind);
}

//---------------------------------------------------------------------------------------
// Both sides
//---------------------------------------------------------------------------------------

/// The marker: the player's name in its colour and what the ping points at, on the unit (follows it) or on the tile, and
/// the sound.
static function Show(int Slot, int UnitID, vector Location, int Kind)
{
	local UIWorldMessageMgr Messenger;
	local StateObjectReference UnitRef;
	local string Text;
	local int MessageIdx;

	Messenger = GetMessenger();
	if (Messenger == none)
		return; // (not in a mission any more)
	if (UnitID > 0 && `XCOMHISTORY.GetVisualizer(UnitID) != none)
		UnitRef.ObjectID = UnitID;
	Text = Repl(default.m_strPing, "%NAME", class'UR_Players'.static.ColorForSlot(class'UR_Players'.static.SlotLabel(Slot), Slot));
	Text = Repl(Text, "%WORD", WordOf(Kind));
	// The marker moved by its id kept following the unit of the last ping (Message keeps the follow object it had):
	// cleared first (playtest of 2026-12-18: pings on a door, fire, nothing, shown on the soldier pinged before)
	MessageIdx = Messenger.m_arrMsgs.Find('m_sId', MARKER_ID $ Slot);
	if (MessageIdx != INDEX_NONE)
		Messenger.m_arrMsgs[MessageIdx].m_kFollowObject.ObjectID = 0;
	Messenger.Message(Text, Location, UnitRef, ColorOf(Slot), class'UIWorldMessageMgr'.const.FXS_MSG_BEHAVIOR_STEADY,
		MARKER_ID $ Slot, eTeam_None, false, , DISPLAY_TIME);
	ArmExpiry(Messenger, Slot);
	NotePingedUnit(Slot, UnitRef.ObjectID);
	`SOUNDMGR.PlaySoundEvent(PING_SOUND);
	class'UR_Log'.static.Add("Pings: " $ class'UR_Players'.static.SlotName(Slot) $ " pinged " $ (UnitRef.ObjectID > 0 ? "unit " $ UnitID : "a tile") $ ", kind " $ Kind
		$ " (" $ int(Location.X) $ "," $ int(Location.Y) $ "," $ int(Location.Z) $ ")");
}

/// The unit under each player's marker (#126).
static function NotePingedUnit(int Slot, int UnitID)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return;
	while (Spike.PingedUnits.Length <= Slot)
		Spike.PingedUnits.AddItem(0);
	Spike.PingedUnits[Slot] = UnitID;
}

/// #126: the unit is under the shown marker of a player other than this one.
static function bool IsPingedByOther(int UnitID, int Slot)
{
	local UR_NetSpike Spike;
	local float Now;
	local int Other;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || UnitID <= 0)
		return false;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	for (Other = 0; Other < Spike.PingedUnits.Length && Other < Spike.PingMarkerEnds.Length; Other++)
	{
		if (Other != Slot && Spike.PingedUnits[Other] == UnitID && Spike.PingMarkerEnds[Other] > Now)
			return true;
	}
	return false;
}

/// The marker goes away after DISPLAY_TIME (ExpireMarkers), a new ping of the same player postponing it.
static function ArmExpiry(UIWorldMessageMgr Messenger, int Slot)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return;
	while (Spike.PingMarkerEnds.Length <= Slot)
		Spike.PingMarkerEnds.AddItem(0);
	Spike.PingMarkerEnds[Slot] = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds + DISPLAY_TIME;
	ArmNextExpiry(Messenger, Spike);
}

/// Timer (UR_NetSpike.ExpirePingMarkers): the markers whose time is up are removed, the timer set for the next one.
static function ExpireMarkers()
{
	local UR_NetSpike Spike;
	local UIWorldMessageMgr Messenger;
	local float Now;
	local int Slot;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Messenger = GetMessenger();
	if (Spike == none)
		return;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	for (Slot = 0; Slot < Spike.PingMarkerEnds.Length; Slot++)
	{
		if (Spike.PingMarkerEnds[Slot] <= 0 || Spike.PingMarkerEnds[Slot] > Now)
			continue;
		Spike.PingMarkerEnds[Slot] = 0;
		if (Messenger != none)
			Messenger.RemoveMessage(MARKER_ID $ Slot);
	}
	if (Messenger != none)
		ArmNextExpiry(Messenger, Spike);
}

/// The timer on the world messenger (gone with the mission, as its markers), for the nearest marker's end.
static function ArmNextExpiry(UIWorldMessageMgr Messenger, UR_NetSpike Spike)
{
	local float Now, Next;
	local int Slot;

	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	Next = 0;
	for (Slot = 0; Slot < Spike.PingMarkerEnds.Length; Slot++)
	{
		if (Spike.PingMarkerEnds[Slot] > 0 && (Next == 0 || Spike.PingMarkerEnds[Slot] < Next))
			Next = Spike.PingMarkerEnds[Slot];
	}
	if (Next == 0)
		return;
	Messenger.SetTimer(FMax(Next - Now, 0.1), false, 'ExpirePingMarkers', Spike);
}

//---------------------------------------------------------------------------------------
// What a ping points at (#126, host)
//---------------------------------------------------------------------------------------

/// The unit under the cursor, else the best thing on the tile or next to it (the cursor may land beside a door or a
/// barrel): objective, hackable, loot, explosive, door or window, evac zone, else the tile.
static function int KindOf(int UnitID, TTile Tile)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	if (Unit != none)
		return UnitKind(Unit);
	return PlaceKind(Tile);
}

static function int UnitKind(XComGameState_Unit Unit)
{
	local array<StateObjectReference> Loot;

	if (class'Helpers'.static.IsObjectiveTarget(Unit.ObjectID))
		return KIND_OBJECTIVE;
	if (Unit.IsDead())
	{
		Loot = Unit.GetAvailableLoot();
		return Loot.Length > 0 ? KIND_LOOT : KIND_TILE;
	}
	switch (Unit.GetTeam())
	{
	case eTeam_XCom:
	case eTeam_Resistance:
		return KIND_ALLY;
	case eTeam_Neutral:
		return KIND_CIVILIAN;
	default:
		return KIND_ENEMY;
	}
}

static function int PlaceKind(TTile Tile)
{
	local XComGameStateHistory History;
	local XComGameState_InteractiveObject Object;
	local XComGameState_LootDrop LootDrop;
	local XComGameState_Destructible Destructible;
	local XComDestructibleActor DestructibleActor;
	local array<StateObjectReference> Loot;
	local int Best;

	History = `XCOMHISTORY;
	Best = KIND_TILE;
	foreach History.IterateByClassType(class'XComGameState_InteractiveObject', Object)
	{
		if (!IsNear(Object.TileLocation, Tile))
			continue;
		if (class'Helpers'.static.IsObjectiveTarget(Object.ObjectID))
			return KIND_OBJECTIVE;
		Best = Better(Best, (Object.MustBeHacked() && !Object.HasBeenHacked()) ? KIND_HACK : KIND_BREACH);
	}
	foreach History.IterateByClassType(class'XComGameState_LootDrop', LootDrop)
	{
		if (!IsNear(LootDrop.TileLocation, Tile))
			continue;
		Loot = LootDrop.GetAvailableLoot();
		if (Loot.Length > 0)
			Best = Better(Best, KIND_LOOT);
	}
	foreach History.IterateByClassType(class'XComGameState_Destructible', Destructible)
	{
		if (!IsNear(Destructible.TileLocation, Tile))
			continue;
		DestructibleActor = XComDestructibleActor(Destructible.GetVisualizer());
		if (DestructibleActor != none && DestructibleActor.IsTargetable())
			Best = Better(Best, KIND_EXPLOSIVE);
	}
	if (IsInEvacZone(Tile))
		Best = Better(Best, KIND_EVAC);
	return Best;
}

/// The kind that wins on a tile (objective first, the plain tile last).
static function int Better(int Kind, int Other)
{
	return Rank(Other) < Rank(Kind) ? Other : Kind;
}

static function int Rank(int Kind)
{
	switch (Kind)
	{
	case KIND_OBJECTIVE: return 0;
	case KIND_HACK: return 1;
	case KIND_LOOT: return 2;
	case KIND_EXPLOSIVE: return 3;
	case KIND_BREACH: return 4;
	case KIND_EVAC: return 5;
	default: return 6;
	}
}

static function bool IsInEvacZone(TTile Tile)
{
	local XComGameState_EvacZone Evac;
	local TTile Min, Max;

	Evac = class'XComGameState_EvacZone'.static.GetEvacZone();
	if (Evac == none)
		return false;
	class'XComGameState_EvacZone'.static.GetEvacMinMax2D(Evac.CenterLocation, Min, Max);
	return Tile.X >= Min.X && Tile.X <= Max.X && Tile.Y >= Min.Y && Tile.Y <= Max.Y && Abs(Tile.Z - Evac.CenterLocation.Z) <= 1;
}

/// The same tile, or one of the 8 around it (one floor up or down at most).
static function bool IsNear(TTile A, TTile B)
{
	return Abs(A.X - B.X) <= 1 && Abs(A.Y - B.Y) <= 1 && Abs(A.Z - B.Z) <= 1;
}

static function bool IsSameTile(TTile A, TTile B)
{
	return A.X == B.X && A.Y == B.Y && A.Z == B.Z;
}

/// The word shown for a kind ("Attack!"...), "here" if the localization lacks it.
static function string WordOf(int Kind)
{
	if (Kind >= 0 && Kind < default.m_strPingWords.Length && default.m_strPingWords[Kind] != "")
		return default.m_strPingWords[Kind];
	return default.m_strPingWords.Length > 0 ? default.m_strPingWords[KIND_TILE] : "!";
}

static function UIWorldMessageMgr GetMessenger()
{
	local XComPlayerController PC;
	local XComPresentationLayer Pres;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Pres = PC != none ? XComPresentationLayer(PC.Pres) : none;
	return Pres != none ? Pres.GetWorldMessenger() : none;
}

/// The game's world message colour nearest each player's (UR_Players.SlotHtmlColor: blue, orange yellow, green, violet).
static function int ColorOf(int Slot)
{
	switch (Slot)
	{
	case 0: return eColor_Xcom;
	case 1: return eColor_Orange;
	case 2: return eColor_Green;
	default: return eColor_Purple;
	}
}

static function AddPlace(int UnitID, vector Location, out array<byte> Params)
{
	class'UR_Players'.static.AddInt(UnitID, Params);
	class'UR_Players'.static.AddInt(int(Location.X), Params);
	class'UR_Players'.static.AddInt(int(Location.Y), Params);
	class'UR_Players'.static.AddInt(int(Location.Z), Params);
}

/// The unit id (0: none), the location in Location.
static function int ReadPlace(out array<byte> Params, out vector Location)
{
	local int UnitID;

	UnitID = class'UR_Players'.static.GetInt(Params);
	Location.X = class'UR_Players'.static.GetInt(Params);
	Location.Y = class'UR_Players'.static.GetInt(Params);
	Location.Z = class'UR_Players'.static.GetInt(Params);
	return UnitID;
}

defaultproperties
{
	SIDED_KEYS(0) = "Alt"
	SIDED_KEYS(1) = "Ctrl"
	SIDED_KEYS(2) = "Shift"
}
