//---------------------------------------------------------------------------------------
//  FILE:    UR_Settings.uc
//  PURPOSE: Settings kept between game sessions (user config: XComUnitedResistance.ini in the user's
//           Documents\My Games\...\Config folder, written by SaveConfig).
//---------------------------------------------------------------------------------------

class UR_Settings extends Object config(UnitedResistance);

var config string LastJoinAddress; // last address typed in the "Join (co-op)" box
var config string CoopPlayerId;        // this game's player id (UR_Players), drawn once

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
	`log("Settings: new player id " $ NewId,, 'UnitedResistance');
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
