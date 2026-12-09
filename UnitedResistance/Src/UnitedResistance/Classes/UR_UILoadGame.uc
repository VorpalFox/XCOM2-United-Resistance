//---------------------------------------------------------------------------------------
//  FILE:    UR_UILoadGame.uc
//  PURPOSE: Replaces UILoadGame (ModClassOverrides in XComEngine.ini). Exactly the original, except that once the host
//           of a co-op session has read the save, the players are told its map: they open it in advance, as the host
//           does (UR_NetSpike.OnHostLoadingSave), instead of after the host's whole load (playtest).
//---------------------------------------------------------------------------------------

class UR_UILoadGame extends UILoadGame;

simulated function ReadSaveGameComplete(bool bWasSuccessful)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (bWasSuccessful && Spike != none)
		Spike.OnHostLoadingSave(GetSaveID(m_iCurrentSelection));
	super.ReadSaveGameComplete(bWasSuccessful);
}
