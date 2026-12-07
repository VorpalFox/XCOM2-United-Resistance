//---------------------------------------------------------------------------------------
//  FILE:    UR_Log.uc
//  PURPOSE: The mod's log lines: written to Launch.log (channel UnitedResistance) and kept in memory, the last
//           MAX_LINES, for the bug reports (UR_BugReport): the mod cannot read Launch.log itself.
//---------------------------------------------------------------------------------------

class UR_Log extends Object;

const MAX_LINES = 400;

static function Add(coerce string Text)
{
	local UR_NetSpike Spike;

	`log(Text,, 'UnitedResistance');
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return;
	if (Spike.RecentLog.Length >= MAX_LINES)
		Spike.RecentLog.Remove(0, Spike.RecentLog.Length - MAX_LINES + 1);
	Spike.RecentLog.AddItem("[" $ class'UR_BugReport'.static.Clock() $ "] " $ Text);
}
