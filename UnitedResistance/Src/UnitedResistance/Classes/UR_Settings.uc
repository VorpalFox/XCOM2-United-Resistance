//---------------------------------------------------------------------------------------
//  FILE:    UR_Settings.uc
//  PURPOSE: Settings kept between game sessions (user config: XComUnitedResistanceUser.ini in the user's
//           Documents\My Games\...\Config folder, written by SaveConfig). No default file in the mod on purpose:
//           with one (XComUnitedResistance.ini, until 2026-12-04), once the mod's file was newer than the user's, the
//           game read none of the user's values and drew a new player id at each launch (the soldiers stored for a
//           client went back to the host).
//---------------------------------------------------------------------------------------

class UR_Settings extends Object config(UnitedResistanceUser);

var config string LastJoinAddress; // last address typed in the "Join (co-op)" box
var config string CoopPlayerId;        // this game's player id (UR_Players), drawn once
var config string DisplayName;        // the name shown to the other players ('': the game's, i.e. Steam's; UR_NetSpike.GetLocalPlayerName)
var config bool bUseSteamSockets;      // host: listen through Steam instead of the direct IP (UR_NetSpike.AddSteamSockets; one or the other)
var config bool bNoMapPreload;         // client: never open a mission's map in advance (2.0 #7, UR_MPTacticalGRI): as version 1, the main menu
var config bool bNoHistoryDelta;       // host: always send the whole history to a player opening a map (2.0 #9, UR_NetSpike.SendHistoryTo)
var config bool bAutoMissionPhoto;     // host: the mission summary's automatic squad poster (off: skipped, #93; UR_HostSync.SkipAutomaticPhoto)
var config bool bNoPlayerDiscs;        // no disc in the players' colours under the soldiers in a mission (#119, UR_PlayerDiscs)
var config string PingKey;             // the key held with a left click to ping (Alt, Ctrl, Shift either side, else an engine key name: G...; Off; "": Alt)
var config string ChatKey;             // the key that opens the chat's input (an engine key name: T, U...; Off; "": T; UR_Chat)
var config bool bReportConsent;      // the player accepted what a bug report sends (UR_BugReport)
var config string IntentRights;        // host: what the players may do on its Avenger, category:right, comma separated
                                       // (UR_Intents.RightOf; the co-op box's RIGHTS window); a category absent: everything
var config string DisabledTweaks;      // host (and solo): the optional tweaks switched off, their keys comma separated (UR_Tweaks;
                                       // the co-op box's TWEAKS window); "": every tweak on
var config string SharedGameRunning;   // "" or where a co-op game was going on (mission, avenger): set during it, cleared on a
                                       // normal way out; still set at launch = the game stopped in it (UR_BugReport)

/// This game's player id: drawn at random the first time, then kept in the config.
static function string GetPlayerId()
{
	local UR_Settings Settings;
	local string NewId;
	local int Idx;

	if (default.CoopPlayerId != "")
		return default.CoopPlayerId;
	for (Idx = 0; Idx < 4; ++Idx)
		NewId $= Right("0000" $ ToHex(Rand(65536)), 4);
	Settings = new class'UR_Settings';
	Settings.CoopPlayerId = NewId;
	Settings.SaveConfig();
	class'UR_Settings'.default.CoopPlayerId = NewId;
	class'UR_Log'.static.Add("Settings: new player id " $ NewId);
	return NewId;
}

/// Draws a new player id (the current one is used by another game, see UR_Players.REASON_DUPLICATE_ID).
static function string NewPlayerId()
{
	class'UR_Settings'.default.CoopPlayerId = "";
	return GetPlayerId();
}

static function string GetLastJoinAddress()
{
	return default.LastJoinAddress != "" ? default.LastJoinAddress : "127.0.0.1";
}

static function SetLastJoinAddress(string Address)
{
	local UR_Settings Settings;

	Settings = new class'UR_Settings';
	Settings.LastJoinAddress = Address;
	Settings.SaveConfig();
	class'UR_Settings'.default.LastJoinAddress = Address;
}

/// Host: listen through Steam instead of the direct IP (main menu box, mode button). A server created with Steam
/// sockets does not accept direct IP connections any more (measured by the automated test), so it is one or the other.
static function SetUseSteamSockets(bool bUseSteam)
{
	local UR_Settings Settings;

	Settings = new class'UR_Settings';
	Settings.bUseSteamSockets = bUseSteam;
	Settings.SaveConfig();
	class'UR_Settings'.default.bUseSteamSockets = bUseSteam;
}

static function SetDisplayName(string NewName)
{
	local UR_Settings Settings;

	Settings = new class'UR_Settings';
	Settings.DisplayName = NewName;
	Settings.SaveConfig();
	class'UR_Settings'.default.DisplayName = NewName;
}

static function SetIntentRights(string Rights)
{
	local UR_Settings Settings;

	Settings = new class'UR_Settings';
	Settings.IntentRights = Rights;
	Settings.SaveConfig();
	class'UR_Settings'.default.IntentRights = Rights;
}

static function SetDisabledTweaks(string Off)
{
	local UR_Settings Settings;

	Settings = new class'UR_Settings';
	Settings.DisabledTweaks = Off;
	Settings.SaveConfig();
	class'UR_Settings'.default.DisabledTweaks = Off;
}

static function SetReportConsent(bool bConsent)
{
	local UR_Settings Settings;

	Settings = new class'UR_Settings';
	Settings.bReportConsent = bConsent;
	Settings.SaveConfig();
	class'UR_Settings'.default.bReportConsent = bConsent;
}

/// The ping's key, chosen in the Co-op screen (UR_UICoopScreen).
static function SetPingKey(string Key)
{
	local UR_Settings Settings;

	Settings = new class'UR_Settings';
	Settings.PingKey = Key;
	Settings.SaveConfig();
	class'UR_Settings'.default.PingKey = Key;
}

/// The chat's key, chosen in the Co-op screen (UR_UICoopScreen).
static function SetChatKey(string Key)
{
	local UR_Settings Settings;

	Settings = new class'UR_Settings';
	Settings.ChatKey = Key;
	Settings.SaveConfig();
	class'UR_Settings'.default.ChatKey = Key;
}

/// Where a co-op game is going on ("" when none); written only when it changes.
static function SetSharedGameRunning(string Where)
{
	local UR_Settings Settings;

	if (default.SharedGameRunning == Where)
		return;
	Settings = new class'UR_Settings';
	Settings.SharedGameRunning = Where;
	Settings.SaveConfig();
	class'UR_Settings'.default.SharedGameRunning = Where;
}
