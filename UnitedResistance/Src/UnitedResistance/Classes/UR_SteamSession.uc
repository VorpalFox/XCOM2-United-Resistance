//---------------------------------------------------------------------------------------
//  FILE:    UR_SteamSession.uc
//  PURPOSE: #108, the Steam join. Measured (2026-12-15, two networks): a server created with "steamsockets" listens on
//           the game's Steam game server, which has its own Steam id (changing at each game launch), not on the
//           host's account: joining the account opened a Steam session the game never saw, joining the game server's
//           id (read in the host's Launch.log) worked. That game server only runs once the host has an online session
//           (CreateOnlineGame, as the game's multiplayer). So:
//           - host (UR_NetSpike.Host): an online session, then, once its game server runs, the game's own
//             PublishSteamServer (as its multiplayer does), which should show it to the friends on Steam;
//           - client given the host's account id: asks Steam which game server that friend is in (GetFriendJoinURL),
//             at each connection until known, and connects there (ServerFor, UR_NetSpike.Join); a game server's id
//             typed directly is joined as typed.
//           Measured, not used: the game server's id is nowhere a mod can read it on the host (GetServerUniqueId is a
//           placeholder, CurrentGameServerId and the session address empty); following a friend's session
//           (JoinFriendGame) could not start; a lobby search crashed the game when it found the lobby.
//---------------------------------------------------------------------------------------

class UR_SteamSession extends Object;

const SESSION_NAME = 'Game';
const MAX_PLAYERS = 4;
const PUBLISH_ROUND = 2; // host: the UR_SteamP2P round publishing the game server (it runs a second or two after hosting)

var int HostRounds;       // host: UR_SteamP2P rounds this hosting
var string LookedUpHost;  // client: the account id looked up ("" none)
var string FoundServer;   // client: the game server found for LookedUpHost ("" not yet)

//#region Host

/// Host, hosting with Steam sockets: the online session that runs the Steam game server.
function HostAdvertise()
{
	local OnlineGameInterface Games;
	local OnlineGameSettings Settings;

	HostRounds = 0;
	Games = GameInterface();
	if (Games == none)
		return;
	if (Games.GetGameSettings(SESSION_NAME) != none)
	{
		class'UR_Log'.static.Add("SteamSession: the online session is already there");
		return;
	}
	Settings = new class'OnlineGameSettings';
	Settings.bIsLanMatch = false;
	Settings.bUsesStats = false;
	Settings.bUsesArbitration = false;
	Settings.bShouldAdvertise = true;
	Settings.bAllowJoinInProgress = true;
	Settings.bAllowInvites = true;
	Settings.bUsesPresence = true;
	Settings.bAllowJoinViaPresence = true;
	Settings.NumPublicConnections = MAX_PLAYERS;
	Settings.NumPrivateConnections = MAX_PLAYERS;
	Games.AddCreateOnlineGameCompleteDelegate(OnCreateComplete);
	if (!Games.CreateOnlineGame(0, SESSION_NAME, Settings))
	{
		Games.ClearCreateOnlineGameCompleteDelegate(OnCreateComplete);
		class'UR_Log'.static.Add("SteamSession: CreateOnlineGame could not start");
		return;
	}
	class'UR_Log'.static.Add("SteamSession: creating the online session");
}

function OnCreateComplete(name SessionName, bool bWasSuccessful)
{
	GameInterface().ClearCreateOnlineGameCompleteDelegate(OnCreateComplete);
	class'UR_Log'.static.Add("SteamSession: online session " $ SessionName $ " created -> " $ (bWasSuccessful ? "OK" : "FAILED"));
}

/// Host, each UR_SteamP2P round: the game server published once it runs.
function HostRound()
{
	local OnlineGameInterfaceXCom Games;

	if (++HostRounds != PUBLISH_ROUND)
		return;
	Games = class'UR_SteamP2P'.static.GameInterface();
	if (Games != none && Games.GetGameSettings(SESSION_NAME) != none)
		class'UR_Log'.static.Add("SteamSession: game server published -> " $ Games.PublishSteamServer());
}

/// Host, the co-op session over: its online session goes too.
function HostStop()
{
	local OnlineGameInterface Games;

	Games = GameInterface();
	if (Games == none || Games.GetGameSettings(SESSION_NAME) == none)
		return;
	Games.DestroyOnlineGame(SESSION_NAME);
	class'UR_Log'.static.Add("SteamSession: online session closed");
}

//#endregion

//#region Client

/// Client, joining a Steam id: the game server to connect to (the friend's, once Steam tells it; as typed until then).
function string ServerFor(string SteamId)
{
	local OnlineSubsystemSteamworks Steam;
	local UniqueNetId HostId;
	local string ServerURL, ServerUID;

	if (SteamId != LookedUpHost)
	{
		LookedUpHost = SteamId;
		FoundServer = "";
	}
	if (FoundServer != "")
		return FoundServer;
	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	if (Steam == none || !Steam.Int64ToUniqueNetId(SteamId, HostId))
		return SteamId;
	if (!Steam.GetFriendJoinURL(HostId, ServerURL, ServerUID))
	{
		class'UR_Log'.static.Add("SteamSession: Steam knows no game server of " $ SteamId $ " (a game server's id, or not a friend: joined as typed)");
		return SteamId;
	}
	class'UR_Log'.static.Add("SteamSession: " $ SteamId $ " is in the game server '" $ ServerUID $ "' (URL '" $ ServerURL $ "')");
	if (class'UR_NetSpike'.static.IsSteamId(ServerUID))
		FoundServer = ServerUID;
	return FoundServer != "" ? FoundServer : SteamId;
}

//#endregion

//#region Statics

static function OnlineGameInterface GameInterface()
{
	local OnlineSubsystem OnlineSub;

	OnlineSub = class'GameEngine'.static.GetOnlineSubsystem();
	if (OnlineSub == none)
		return none;
	return OnlineSub.GameInterface;
}

//#endregion
