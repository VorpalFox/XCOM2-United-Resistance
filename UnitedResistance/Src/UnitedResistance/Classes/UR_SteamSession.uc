//---------------------------------------------------------------------------------------
//  FILE:    UR_SteamSession.uc
//  PURPOSE: #108, the Steam join. Measured (2026-12-15, two networks): a server created with "steamsockets" listens on
//           the game's Steam game server, which has its own Steam id, not on the host's account: joining the account
//           opened a Steam session the game never saw, joining the game server's id worked. That game server only runs
//           once the host has an online session (CreateOnlineGame, as the game's multiplayer): the host creates one
//           (UR_NetSpike.Host). The game server's id changes at each hosting, so the players still give the host's
//           account id: the host writes both ids in the session's Steam lobby (PublishServer, a public lobby), and
//           the joiner looks the lobby up by the account id (LookUp) and connects to the game server found
//           (ServerFor, UR_NetSpike.Join). The game server's id typed directly works too (no lobby found: as typed).
//           Following a friend's session from its account (JoinFriendGame, GetFriendJoinURL) could not start: not
//           used.
//---------------------------------------------------------------------------------------

class UR_SteamSession extends Object;

const SESSION_NAME = 'Game';
const MAX_PLAYERS = 4;
const KEY_HOST = "URHost";     // lobby setting: the host's Steam account id
const KEY_SERVER = "URServer"; // lobby setting: its game server's Steam id

var string PublishedServer;    // host: the game server id written in the lobby ("" not yet)
var string LookedUpHost;       // client: the account id looked up ("" none)
var string FoundServer;        // client: the game server found for LookedUpHost ("" not yet)
var bool bSearching;           // client: a lobby search running

//#region Host

/// Host, hosting with Steam sockets: the online session that runs the Steam game server.
function HostAdvertise()
{
	local OnlineGameInterface Games;
	local OnlineGameSettings Settings;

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

/// Host, polled (UR_SteamP2P): once the game server runs, both ids written in the session's lobby.
function PublishServer()
{
	local OnlineGameInterfaceXCom Games;
	local UniqueNetId NoId;
	local string ServerId;

	Games = class'UR_SteamP2P'.static.GameInterface();
	ServerId = GetServerSteamId();
	if (Games == none || ServerId == "" || ServerId == PublishedServer || Games.CurrentLobbyId == NoId)
		return;
	if (!Games.SetLobbySetting(Games.CurrentLobbyId, KEY_HOST, class'UR_NetSpike'.static.GetLocalSteamId())
		|| !Games.SetLobbySetting(Games.CurrentLobbyId, KEY_SERVER, ServerId))
	{
		class'UR_Log'.static.Add("SteamSession: the lobby refused the ids");
		return;
	}
	PublishedServer = ServerId;
	class'UR_Log'.static.Add("SteamSession: game server " $ ServerId $ " published in the lobby");
}

function OnCreateComplete(name SessionName, bool bWasSuccessful)
{
	GameInterface().ClearCreateOnlineGameCompleteDelegate(OnCreateComplete);
	class'UR_Log'.static.Add("SteamSession: online session " $ SessionName $ " created -> " $ (bWasSuccessful ? "OK" : "FAILED"));
}

/// Host, the co-op session over: its online session goes too.
function HostStop()
{
	local OnlineGameInterface Games;

	Games = GameInterface();
	if (Games == none || Games.GetGameSettings(SESSION_NAME) == none)
		return;
	Games.DestroyOnlineGame(SESSION_NAME);
	PublishedServer = "";
	class'UR_Log'.static.Add("SteamSession: online session closed");
}

//#endregion

//#region Client

/// Client, joining a Steam id: the game server to connect to (the account's, once found; as typed until then).
function string ServerFor(string SteamId)
{
	if (SteamId != LookedUpHost)
	{
		LookedUpHost = SteamId;
		FoundServer = "";
	}
	if (FoundServer != "")
		return FoundServer;
	LookUp();
	return SteamId;
}

/// The lobby of the host's session, by its account id (all regions: the friend may be far).
function LookUp()
{
	local OnlineGameInterfaceXCom Games;
	local array<OnlineGameInterfaceXCom_LobbyFilter> Filters;

	Games = class'UR_SteamP2P'.static.GameInterface();
	if (Games == none || bSearching)
		return;
	Filters.Add(1);
	Filters[0].Key = KEY_HOST;
	Filters[0].Value = LookedUpHost;
	Filters[0].Operator = OGSCT_Equals;
	Games.AddFindLobbiesCompleteDelegate(OnLobbiesFound);
	bSearching = Games.FindLobbies(10, Filters, , 0, XLD_Any);
	if (!bSearching)
		Games.ClearFindLobbiesCompleteDelegate(OnLobbiesFound);
	class'UR_Log'.static.Add("SteamSession: looking for the lobby of " $ LookedUpHost $ (bSearching ? "" : " -> could not start"));
}

function OnLobbiesFound(bool bWasSuccessful, const out array<OnlineGameInterfaceXCom_BasicLobbyInfo> LobbyList)
{
	local UR_NetSpike Spike;
	local OnlineGameInterfaceXCom_BasicLobbyInfo Lobby;
	local string Host, FoundId;
	local int Idx;

	bSearching = false;
	class'UR_SteamP2P'.static.GameInterface().ClearFindLobbiesCompleteDelegate(OnLobbiesFound);
	foreach LobbyList(Lobby)
	{
		Host = "";
		FoundId = "";
		for (Idx = 0; Idx < Lobby.LobbySettings.Length; Idx++)
		{
			if (Lobby.LobbySettings[Idx].Key ~= KEY_HOST)
				Host = Lobby.LobbySettings[Idx].Value;
			else if (Lobby.LobbySettings[Idx].Key ~= KEY_SERVER)
				FoundId = Lobby.LobbySettings[Idx].Value;
		}
		if (Host == LookedUpHost && class'UR_NetSpike'.static.IsSteamId(FoundId))
			break;
		FoundId = "";
	}
	class'UR_Log'.static.Add("SteamSession: " $ LobbyList.Length $ " lobbies found" $ (bWasSuccessful ? "" : " (search failed)")
		$ (FoundId != "" ? ", the host's game server: " $ FoundId : ", none of the host (tried again at the next connection)"));
	if (FoundId == "")
		return;
	FoundServer = FoundId;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none && Spike.bJoining && Spike.JoinAddress == LookedUpHost)
	{
		Spike.Leave();
		Spike.Join(Spike.JoinAddress, Spike.JoinPort);
	}
}

//#endregion

//#region Statics

/// Host: the 64-bit Steam id of the game's Steam game server, the one to join ("" until it runs, a second or two
/// after hosting).
static function string GetServerSteamId()
{
	local OnlineSubsystemSteamworks Steam;
	local UniqueNetId ServerId;
	local string SteamId;

	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	if (Steam == none || Steam.CachedAuthInt == none || !Steam.CachedAuthInt.GetServerUniqueId(ServerId))
		return "";
	SteamId = Steam.UniqueNetIdToInt64(ServerId);
	return class'UR_NetSpike'.static.IsSteamId(SteamId) ? SteamId : "";
}

static function OnlineGameInterface GameInterface()
{
	local OnlineSubsystem OnlineSub;

	OnlineSub = class'GameEngine'.static.GetOnlineSubsystem();
	if (OnlineSub == none)
		return none;
	return OnlineSub.GameInterface;
}

//#endregion
