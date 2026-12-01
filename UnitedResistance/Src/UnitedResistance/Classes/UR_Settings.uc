//---------------------------------------------------------------------------------------
//  FILE:    UR_Settings.uc
//  PURPOSE: Settings kept between game sessions (user config: XComUnitedResistance.ini in the user's
//           Documents\My Games\...\Config folder, written by SaveConfig).
//---------------------------------------------------------------------------------------

class UR_Settings extends Object config(UnitedResistance);

var config string LastJoinAddress; // last address typed in the "Join (co-op)" box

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
