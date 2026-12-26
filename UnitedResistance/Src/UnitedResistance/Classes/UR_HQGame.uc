//---------------------------------------------------------------------------------------
//  FILE:    UR_HQGame.uc
//  PURPOSE: Replaces XComHeadquartersGame, the game class of the Avenger (ModClassOverrides in XComEngine.ini: the
//           map Avenger_Root always gets this class, the "game=" option is ignored, XComGameInfo.SetGameType).
//           The original with our strategy layer (UR_Strategy: the launch of a mission), except for a client opening the host's Avenger (level 3, step 1,
//           UR_NetSpike.TryLoadStrategy, bIsStrategyClient): like a loaded save without a save
//           file, the strategy layer is rebuilt from the host's history in memory (XGStrategy.OnLoadedGame, state
//           LoadingGame), and its ruleset blocks every change (UR_StrategyClientRuleset).
//---------------------------------------------------------------------------------------

class UR_HQGame extends XComHeadquartersGame;

var bool bStartDeferred; // the Avenger opened in advance after a mission (2.0 #8): the strategy layer waits for the host's history

static function bool IsStrategyClient()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return Spike != none && (Spike.bIsStrategyClient || Spike.bAvengerPreload);
}

function StartMatch()
{
	if (!IsStrategyClient())
	{
		StartHostMatch();
		return;
	}
	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bAvengerPreload)
	{
		// Opened in advance at the end of a mission (2.0 #8): the history here is still the mission's. The strategy layer
		// starts once the host's comes (UR_NetSpike.TryLoadStrategy, ReleaseStart); UR_PreloadWaiter joins the host again.
		bStartDeferred = true;
		PlayerController.bIgnoreNetworkMessages = true;
		class'UR_Log'.static.Add("Preload: the Avenger loaded, waiting for the host's history");
		Spawn(class'UR_PreloadWaiter');
		return;
	}
	super(XComGameInfo).StartMatch();
	InitEarth();
	PlayerController.ClientSetOnlineStatus();
	// The connection to the host closes when it leaves the Avenger (it creates a mission: UR_NetSpike.SuspendServer):
	// the game must not take it for an error (title screen, "the active gamer profile changed", even shown later in
	// the mission: measured). UR_NetSpike.OnConnectionClosed takes the player back to the main menu.
	PlayerController.bIgnoreNetworkMessages = true;
	class'UR_Log'.static.Add("HQGame: the host's Avenger, loaded from its history (" $ `XCOMHISTORY.GetNumGameStates() $ " frames)");
	// (automated test client only) the DLCs' body parts cannot be loaded there: the soldiers' pawns crashed the game a
	// few seconds after the Avenger opened (see UR_DlcParts, same as UR_ClientRuleset for a mission).
	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest() != none)
		class'UR_Log'.static.Add("HQGame: test client, " $ class'UR_DlcParts'.static.StripFromHistory(`XCOMHISTORY) $ " DLC body part(s) replaced");
	class'X2DownloadableContentInfo_UnitedResistance'.static.ClearMissionContent(); // (#91: the game's OnPostMission is the host's)
	m_kGameCore = Spawn(class'XGStrategy', self);
	m_kGameCore.OnLoadedGame();
	ModStartMatch();
}

/// XComHeadquartersGame.StartMatch, with our strategy layer (UR_Strategy).
function StartHostMatch()
{
	super(XComGameInfo).StartMatch();
	InitEarth();
	PlayerController.ClientSetOnlineStatus();
	if (`ONLINEEVENTMGR.bPerformingStandardLoad)
	{
		`ONLINEEVENTMGR.FinishLoadGame();
		m_kGameCore = Spawn(class'UR_Strategy', self);
		m_kGameCore.OnLoadedGame();
	}
	else
	{
		if (`XCOMHISTORY.GetNumGameStates() < 1)
			class'XComGameStateContext_StrategyGameRule'.static.CreateStrategyGameStart();
		m_kGameCore = Spawn(class'UR_Strategy', self);
		m_kGameCore.Init();
	}
	ModStartMatch();
}

/// UR_NetSpike.TryLoadStrategy: the host's history is in, the strategy layer starts from it.
function ReleaseStart()
{
	if (!bStartDeferred)
		return;
	bStartDeferred = false;
	StartMatch();
}

simulated function class<X2GameRuleset> GetGameRulesetClass()
{
	return IsStrategyClient() ? class'UR_StrategyClientRuleset' : super.GetGameRulesetClass();
}
