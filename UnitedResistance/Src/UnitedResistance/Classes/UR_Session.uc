//---------------------------------------------------------------------------------------
//  FILE:    UR_Session.uc
//  PURPOSE: Static helpers: is a United Resistance co-op session running, and on which side.
//
//           Why: the native XComEngine.IsMultiPlayerGame() becomes true as soon as a network
//           connection exists (CreateServer on the host, CreateClient on the client), so while
//           hosting, the host's solo game applies some MP rules and visuals. Our class overrides
//           restore the solo behaviour when IsCoopSessionActive() is true.
//           A real MP (PvP) game is never a co-op session: its ruleset is X2TacticalMPGameRuleset
//           (UR_ClientRuleset, not interactive) and the mod does not touch it.
//---------------------------------------------------------------------------------------

class UR_Session extends Object;

/// Host: in a solo tactical game (not the MP ruleset) with our network layer up.
static function bool IsCoopHostActive()
{
	local X2TacticalGameRuleset Rules;

	Rules = `TACTICALRULES;
	return Rules != none && X2TacticalMPGameRuleset(Rules) == none
		&& class'UR_NetSpike'.static.GetNetMgr().HasServerConnection();
}

/// Client: synchronized with the host (UR_ClientRuleset interactive).
static function bool IsCoopClientActive()
{
	return class'UR_ClientRuleset'.static.IsCoopClientActive();
}

/// Either side: restore the solo behaviour where the game would apply MP rules.
static function bool IsCoopSessionActive()
{
	return IsCoopClientActive() || IsCoopHostActive();
}

/// A game hosted or joined through the mod, anywhere (main menu, Avenger, mission), the host alone too: the co-op
/// campaign rules (#96 tougher enemies and XP, #123 Pincer) apply; a plain solo game stays the game's. The host's flag,
/// not the connection: the server closes while a mission is created (UR_NetSpike.SuspendServer).
static function bool IsHosted()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return (Spike != none && Spike.bHostingServer) || class'UR_NetSpike'.static.GetRole() == "client";
}

/// Like IsCoopSessionActive, but also true while the client loads the shared mission (before its
/// ruleset becomes interactive). Only for the visualizations rebuilt when a game is loaded
/// ("sync" visualizations, UR_Visualizations): the client joins a mission exactly like loading a save.
static function bool IsCoopSessionOrLoading()
{
	local UR_NetSpike Spike;

	if (IsCoopSessionActive())
		return true;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return Spike != none && Spike.bIsSharedMissionClient && UR_ClientRuleset(`TACTICALRULES) != none;
}
