//---------------------------------------------------------------------------------------
//  FILE:    UR_HQGame.uc
//  PURPOSE: Replaces XComHeadquartersGame, the game class of the Avenger (ModClassOverrides in XComEngine.ini: the
//           map Avenger_Root always gets this class, the "game=" option is ignored, XComGameInfo.SetGameType).
//           Exactly the original, except for a client opening the host's Avenger (level 3, step 1,
//           docs/level3_plan.md; UR_NetSpike.TryLoadStrategy, bIsStrategyClient): like a loaded save without a save
//           file, the strategy layer is rebuilt from the host's history in memory (XGStrategy.OnLoadedGame, state
//           LoadingGame), and its ruleset blocks every change (UR_StrategyClientRuleset).
//---------------------------------------------------------------------------------------

class UR_HQGame extends XComHeadquartersGame;

static function bool IsStrategyClient()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return Spike != none && Spike.bIsStrategyClient;
}

function StartMatch()
{
	if (!IsStrategyClient())
	{
		super.StartMatch();
		return;
	}
	super(XComGameInfo).StartMatch();
	InitEarth();
	PlayerController.ClientSetOnlineStatus();
	// The connection to the host closes when it leaves the Avenger (it creates a mission: UR_NetSpike.SuspendServer):
	// the game must not take it for an error (title screen, "the active gamer profile changed", even shown later in
	// the mission: measured). UR_NetSpike.OnConnectionClosed takes the player back to the main menu.
	PlayerController.bIgnoreNetworkMessages = true;
	`log("HQGame: the host's Avenger, loaded from its history (" $ `XCOMHISTORY.GetNumGameStates() $ " frames)",, 'UnitedResistance');
	// (automated test client only) the DLCs' body parts cannot be loaded there: the soldiers' pawns crashed the game a
	// few seconds after the Avenger opened (see UR_DlcParts, same as UR_ClientRuleset for a mission).
	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest() != none)
		`log("HQGame: test client, " $ class'UR_DlcParts'.static.StripFromHistory(`XCOMHISTORY) $ " DLC body part(s) replaced",, 'UnitedResistance');
	m_kGameCore = Spawn(class'XGStrategy', self);
	m_kGameCore.OnLoadedGame();
	ModStartMatch();
}

simulated function class<X2GameRuleset> GetGameRulesetClass()
{
	return IsStrategyClient() ? class'UR_StrategyClientRuleset' : super.GetGameRulesetClass();
}
