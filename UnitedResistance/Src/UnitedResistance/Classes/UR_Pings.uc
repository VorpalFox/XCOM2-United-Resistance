//---------------------------------------------------------------------------------------
//  FILE:    UR_Pings.uc
//  PURPOSE: #25: Alt (or the key chosen in the Co-op screen: UR_Settings.PingKey) + left click in a mission marks the tile under the cursor (or the unit on it) for
//           every player, a few seconds, with the sender's name in its colour and a short sound. Without voice chat:
//           "flank here", "shoot this one".
//           The click comes from the controllers (UR_TacticalController on the host, UR_MPTacticalController on a
//           client: Left_Mouse_Button_Press, the press and its release swallowed). A client asks the host
//           (CMD_PING_REQUEST), the host sends it to everybody (CMD_PING_SHOW) and shows it itself; at most one ping
//           per player every COOLDOWN seconds. The marker is the game's world message (as its flyovers): it follows a
//           unit, else stays on the tile.
//---------------------------------------------------------------------------------------

class UR_Pings extends Object;

const CMD_PING_REQUEST = "UR_PingRequest"; // C -> H: int unit id (0: none), int x, int y, int z (world location)
const CMD_PING_SHOW = "UR_PingShow";       // H -> C (all): int sender's slot, int unit id, int x, int y, int z

const COOLDOWN = 2.0;       // seconds between two pings of a player
const DISPLAY_TIME = 5.0;   // seconds a ping stays on screen
const PING_SOUND = "TacticalUI_Tutorial_Popup";
const KEY_OFF = "Off";

var array<string> KEYS;            // the keys one may hold to ping (the first: the default), and Off

var localized string m_strPing;    // the marker's text, %NAME the player's
var localized string m_strPingKey; // the Co-op screen's button, %KEY: Alt, Ctrl, Shift
var localized string m_strPingOff; // the same, pings off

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
	local int UnitID;
	local float Now;

	if (!IsPingKeyDown(PC) || !class'UR_Session'.static.IsCoopSessionActive() || XComPresentationLayer(PC.Pres) == none)
		return false;
	HUD = XComHUD(PC.myHUD);
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (HUD == none || Spike == none || HUD.CachedMouseInteractionInterface == none)
		return true; // (nothing under the cursor: the click stays ours all the same, no move by mistake)
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (Now - Spike.LastPingTime < COOLDOWN && Now >= Spike.LastPingTime)
		return true;
	Spike.LastPingTime = Now;
	Pawn = XComUnitPawn(HUD.CachedMouseInteractionInterface);
	UnitID = (Pawn != none && Pawn.GetGameUnit() != none) ? Pawn.GetGameUnit().ObjectID : 0;
	if (class'UR_NetSpike'.static.GetRole() == "host")
	{
		Broadcast(class'UR_Players'.const.HOST_SLOT, UnitID, HUD.CachedHitLocation);
		return true;
	}
	AddPlace(UnitID, HUD.CachedHitLocation, Params);
	class'UR_Players'.static.SendToHost(CMD_PING_REQUEST, Params);
	return true;
}

/// The ping's key (UR_Settings.PingKey) held, left or right one; never with Off.
static function bool IsPingKeyDown(XComTacticalController PC)
{
	local string Key;

	Key = GetPingKey();
	if (PC.PlayerInput == none || Key == KEY_OFF)
		return false;
	if (Key == "Ctrl")
		Key = "Control"; // (the engine's names: LeftControl, RightControl)
	return PC.PlayerInput.PressedKeys.Find(name("Left" $ Key)) != INDEX_NONE || PC.PlayerInput.PressedKeys.Find(name("Right" $ Key)) != INDEX_NONE;
}

/// Alt, Ctrl, Shift or Off (KEYS), Alt by default.
static function string GetPingKey()
{
	return default.KEYS.Find(class'UR_Settings'.default.PingKey) != INDEX_NONE ? class'UR_Settings'.default.PingKey : default.KEYS[0];
}

/// The next choice, saved (the Co-op screen's button).
static function string CyclePingKey()
{
	local string Key;

	Key = default.KEYS[(default.KEYS.Find(GetPingKey()) + 1) % default.KEYS.Length];
	class'UR_Settings'.static.SetPingKey(Key);
	class'UR_Log'.static.Add("Pings: key now " $ Key);
	return Key;
}

/// The Co-op screen's button: "Ping: Alt + left click", "Ping: off".
static function string KeyLabel()
{
	return GetPingKey() == KEY_OFF ? default.m_strPingOff : Repl(default.m_strPingKey, "%KEY", GetPingKey());
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host: a player's ping (CMD_PING_REQUEST), at most one every COOLDOWN.
static function OnRequest(int Slot, array<byte> Params)
{
	local UR_NetSpike Spike;
	local vector Location;
	local int UnitID;
	local float Now;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	while (Spike.PlayerPingSent.Length <= Slot)
		Spike.PlayerPingSent.AddItem(-COOLDOWN);
	if (Now - Spike.PlayerPingSent[Slot] < COOLDOWN * 0.5 && Now >= Spike.PlayerPingSent[Slot])
		return; // (half: the network may bring two of them closer)
	Spike.PlayerPingSent[Slot] = Now;
	UnitID = ReadPlace(Params, Location);
	Broadcast(Slot, UnitID, Location);
}

/// Host: shown here, sent to everybody.
static function Broadcast(int Slot, int UnitID, vector Location)
{
	local array<byte> Params;

	class'UR_Players'.static.AddInt(Slot, Params);
	AddPlace(UnitID, Location, Params);
	if (`XCOMNETMANAGER.HasConnections())
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_PING_SHOW, Params);
	Show(Slot, UnitID, Location);
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client: a ping from the host (its slot already read).
static function OnShow(array<byte> Params)
{
	local vector Location;
	local int Slot, UnitID;

	Slot = class'UR_Players'.static.GetInt(Params);
	UnitID = ReadPlace(Params, Location);
	Show(Slot, UnitID, Location);
}

//---------------------------------------------------------------------------------------
// Both sides
//---------------------------------------------------------------------------------------

/// The marker: the player's name in its colour, on the unit (follows it) or on the tile, and the sound.
static function Show(int Slot, int UnitID, vector Location)
{
	local XComPresentationLayer Pres;
	local StateObjectReference UnitRef;
	local string Text;

	Pres = XComPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres);
	if (Pres == none || Pres.GetWorldMessenger() == none)
		return; // (not in a mission any more)
	if (UnitID > 0 && `XCOMHISTORY.GetVisualizer(UnitID) != none)
		UnitRef.ObjectID = UnitID;
	Text = Repl(default.m_strPing, "%NAME", class'UR_Players'.static.ColorForSlot(class'UR_Players'.static.SlotLabel(Slot), Slot));
	Pres.GetWorldMessenger().Message(Text, Location, UnitRef, ColorOf(Slot), class'UIWorldMessageMgr'.const.FXS_MSG_BEHAVIOR_STEADY,
		"", eTeam_None, false, , DISPLAY_TIME);
	`SOUNDMGR.PlaySoundEvent(PING_SOUND);
	class'UR_Log'.static.Add("Pings: " $ class'UR_Players'.static.SlotName(Slot) $ " pinged " $ (UnitRef.ObjectID > 0 ? "unit " $ UnitID : "a tile")
		$ " (" $ int(Location.X) $ "," $ int(Location.Y) $ "," $ int(Location.Z) $ ")");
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
	KEYS(0) = "Alt"
	KEYS(1) = "Ctrl"
	KEYS(2) = "Shift"
	KEYS(3) = "Off"
}
