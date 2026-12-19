//---------------------------------------------------------------------------------------
//  FILE:    UR_SteamSession.uc
//  PURPOSE: #108, the Steam join. Measured (2026-12-15, two networks): a server created with "steamsockets" listens on
//           the game's Steam game server, which has its own Steam id (changing at each game launch), not on the
//           host's account: joining the account opened a Steam session the game never saw, joining the game server's
//           id (read in the host's Launch.log) worked. That game server only runs once the host has an online session
//           (CreateOnlineGame, as the game's multiplayer). So:
//           - host (UR_NetSpike.Host): an online session, then, once its game server runs, the game's own
//             PublishSteamServer (as its multiplayer does), which should show it to the friends on Steam;
//           - client given the host's account id: the game's own search and join, as its multiplayer
//             (FindOnlineGames, the result whose owner is that account, JoinOnlineGame, GetResolvedConnectString:
//             "steam.<game server>"), at each connection until known; it connects there (ServerFor, UR_NetSpike.Join).
//             A game server's id typed directly is joined as typed.
//           - Steam invites (as the game's multiplayer and the old Dragonpunk co-op mod): the host invites a friend
//             (Invite, the Steam overlay); the friend's game, once accepted, joins the host's online session
//             (AcceptGameInvite) and connects to the address it resolves to (OnInviteJoined), its game server's.
//           Measured, not used: the game server's id is nowhere a mod can read it on the host (GetServerUniqueId is a
//           placeholder, CurrentGameServerId and the session address empty); following a friend's session
//           (JoinFriendGame) could not start; Steam knew no game server of the friend (GetFriendJoinURL); a bare lobby
//           search (FindLobbies) crashed the game when it found the lobby.
//---------------------------------------------------------------------------------------

class UR_SteamSession extends Object;

const SESSION_NAME = 'Game';
const MAX_PLAYERS = 4;
const SCRIPT_NAME = "SteamServerId.bat";
const DEFAULT_BINARIES = "C:\\Program Files (x86)\\Steam\\steamapps\\common\\XCOM 2\\XCom2-WarOfTheChosen\\Binaries\\Win64";
const PUBLISH_ROUND = 2; // host: the UR_SteamP2P round publishing the game server (it runs a second or two after hosting)
const ANNOUNCE_ROUNDS = 10; // host: rounds after the publication trying to put the game server in the lobby
const PROBE_BYTE = 85; // host: the byte of the packet its game server sends to its own account (ProbeOwnServer)
const MAX_PROBE_READS = 16; // host: packets read per round looking for it
const SERVER_KEY = "UR_Server"; // the lobby setting carrying the host's game server id
const EMPTY_STEAM_ID = "72057594037927936"; // 0x0100000000000000, measured (2026-12-19) from GetServerUniqueId: no server

var int HostRounds;       // host: UR_SteamP2P rounds this hosting
var string LookedUpHost;  // client: the account id looked up ("" none)
var string FoundServer;   // client: the game server found for LookedUpHost ("" not yet)
var OnlineGameSearch Search; // client: the search running (none if none)
var bool bJoiningSession; // client: JoinOnlineGame running
var bool bLobbyRejoined;  // client: the host's lobby left and joined again once (see RejoinLobby)
var bool bListeningInvites; // the accepted Steam invites come to us (ListenInvites)
var string InviteHost;    // client: the account whose invite was accepted ("" none)
var bool bServerAnnounced; // host: its game server's sources read (AnnounceServer) this hosting
var bool bServerInLobby;   // host: its game server put in its lobby this hosting
var bool bServerFromProbe; // host: the lobby's game server came from the probe (autotest -SteamProbe)
var bool bProbeLogged; // host: the first probe logged (ProbeOwnServer, the next ones only if they bring the id)
var string ClipboardAtHost; // host: the clipboard as hosting started (an id already there is an old one)
var bool bSessionStarted;  // host: its online session started (StartOnlineGame) this hosting
var bool bInviteLobbyWait; // client: an accepted invite's lobby awaited (OnInviteLobbyJoined)

//#region Host

/// Host, hosting with Steam sockets: the online session that runs the Steam game server.
function HostAdvertise()
{
	local OnlineGameInterface Games;
	local OnlineGameSettings Settings;

	ClearClient(); // measured: a join that gave up left its delegates, and the host's own lobby server joined it
	HostRounds = 0;
	bServerAnnounced = false;
	bServerInLobby = false;
	bProbeLogged = false;
	bServerFromProbe = false;
	bSessionStarted = false;
	ClipboardAtHost = Clipboard();
	Games = GameInterface();
	if (Games == none)
		return;
	// a session left from a join (measured: the host then had no lobby of its own): a new one once it is gone
	if (Games.GetGameSettings(SESSION_NAME) != none)
	{
		Games.AddDestroyOnlineGameCompleteDelegate(OnOldSessionDestroyed);
		if (Games.DestroyOnlineGame(SESSION_NAME))
		{
			class'UR_Log'.static.Add("SteamSession: an online session was left, closing it first");
			return;
		}
		Games.ClearDestroyOnlineGameCompleteDelegate(OnOldSessionDestroyed);
	}
	// the game's own settings class, as its multiplayer and Dragonpunk (a Steam invite carries it to the friend)
	Settings = new class'XComOnlineGameSettingsDeathmatchUnranked';
	Settings.bIsLanMatch = false;
	Settings.bUsesStats = false;
	Settings.bUsesArbitration = false;
	Settings.bShouldAdvertise = true;
	Settings.bAllowJoinInProgress = true;
	Settings.bAllowInvites = true;
	Settings.bUsesPresence = true;
	Settings.bAllowJoinViaPresence = true;
	Settings.NumPublicConnections = MAX_PLAYERS;
	Settings.NumPrivateConnections = 0;
	Games.AddCreateOnlineGameCompleteDelegate(OnCreateComplete);
	if (!Games.CreateOnlineGame(0, SESSION_NAME, Settings))
	{
		Games.ClearCreateOnlineGameCompleteDelegate(OnCreateComplete);
		class'UR_Log'.static.Add("SteamSession: CreateOnlineGame could not start");
		return;
	}
	class'UR_Log'.static.Add("SteamSession: creating the online session");
}

/// Host, its server restarted (UR_NetSpike.RestartServer): the online session, and with it the Steam game server the
/// players reach, is created again if it is gone (measured: a save loaded on the Avenger closed it, and the players
/// that lost the host could not reconnect until it hosted again).
function EnsureAdvertised()
{
	local OnlineGameInterface Games;

	Games = GameInterface();
	if (Games == none || Games.GetGameSettings(SESSION_NAME) != none)
		return;
	class'UR_Log'.static.Add("SteamSession: the online session is gone with the map change, created again");
	HostAdvertise();
}

function OnOldSessionDestroyed(name SessionName, bool bWasSuccessful)
{
	GameInterface().ClearDestroyOnlineGameCompleteDelegate(OnOldSessionDestroyed);
	if (GameInterface().GetGameSettings(SESSION_NAME) != none)
	{
		class'UR_Log'.static.Add("SteamSession: the old online session could not be closed");
		return;
	}
	HostAdvertise();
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

	++HostRounds;
	Games = class'UR_SteamP2P'.static.GameInterface();
	if (Games == none || Games.GetGameSettings(SESSION_NAME) == none)
		return;
	if (HostRounds == PUBLISH_ROUND)
	{
		class'UR_Log'.static.Add("SteamSession: game server published -> " $ Games.PublishSteamServer());
		StartSession(Games);
		MarkServerReady(Games);
	}
	else if (HostRounds > PUBLISH_ROUND && HostRounds <= PUBLISH_ROUND + ANNOUNCE_ROUNDS && !bServerAnnounced && !bServerInLobby)
		AnnounceServer(Games, HostRounds == PUBLISH_ROUND + ANNOUNCE_ROUNDS);
	if (HostRounds > PUBLISH_ROUND && !bServerInLobby)
		ProbeOwnServer(Games);
	if (HostRounds > PUBLISH_ROUND && !bServerInLobby)
		CheckClipboard();
}

/// Host: its game server sends a packet to its own account (the server's Steam sockets), the account reads it (the
/// user's): the packet's sender is the game server's id, which the game does not give otherwise (#108, instead of
/// SteamServerId.bat, still the fallback). Each round until the lobby has it.
function ProbeOwnServer(OnlineGameInterfaceXCom Games)
{
	local OnlineSubsystemSteamworks Steam;
	local UniqueNetId Sender, ZeroId;
	local array<byte> Data;
	local string Account, GameServer;
	local bool bSent;
	local int Reads;

	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	if (Steam == none)
		return;
	Account = Steam.UniqueNetIdToInt64(Steam.LoggedInPlayerId);
	// 1) Read what came to the account: the probe sent last round
	for (Reads = 0; Reads < MAX_PROBE_READS; ++Reads)
	{
		Data.Length = 0;
		Sender = ZeroId;
		if (!Games.ReadP2PData(Data, Sender, true))
			break;
		GameServer = Sender != ZeroId ? ValidServer(Steam.UniqueNetIdToInt64(Sender), Account) : "";
		if (!bProbeLogged || (Data.Length == 1 && Data[0] == PROBE_BYTE))
			class'UR_Log'.static.Add("SteamSession: probe, packet of " $ Data.Length $ " byte(s) from '" $ (Sender != ZeroId ? Steam.UniqueNetIdToInt64(Sender) : "") $ "'");
		if (Data.Length == 1 && Data[0] == PROBE_BYTE && GameServer != "")
		{
			class'UR_Log'.static.Add("SteamSession: game server id from its probe: " $ GameServer);
			bServerFromProbe = true;
			PutServerInLobby(GameServer);
			return;
		}
	}
	// 2) A new probe, from the game server to the account (the session accepted on both sides first)
	Games.AcceptP2PSessionWithUser(Steam.LoggedInPlayerId, false);
	Data.Length = 0;
	Data.AddItem(PROBE_BYTE);
	bSent = Games.SendP2PData(Steam.LoggedInPlayerId, Data, false);
	if (!bProbeLogged)
		class'UR_Log'.static.Add("SteamSession: probe sent from the game server to the account " $ Account $ " -> " $ bSent);
	bProbeLogged = true;
}

/// Host: the game server's id, which only the game's log gives (SteamServerId.bat copies it): taken from the clipboard
/// once it holds a new one (not what was there as hosting started), and put in the lobby for the invited friends.
function CheckClipboard()
{
	local OnlineSubsystemSteamworks Steam;
	local string Text, GameServer;

	Text = Clipboard();
	if (Text == ClipboardAtHost)
		return;
	ClipboardAtHost = Text; // looked at once
	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	GameServer = ValidServer(Text, Steam != none ? Steam.UniqueNetIdToInt64(Steam.LoggedInPlayerId) : "");
	if (GameServer == "")
		return;
	class'UR_Log'.static.Add("SteamSession: game server id taken from the clipboard: " $ GameServer);
	PutServerInLobby(GameServer);
}

/// Host: its online session started, as the game's multiplayer does when its match begins (measured 2026-12-19: the
/// search of the sessions only gives lobbies, and the game server's id is known only to the game: it may put it in the
/// lobby itself once the session starts, OnSteamLobbyGameCreated in the log).
function StartSession(OnlineGameInterfaceXCom Games)
{
	if (bSessionStarted)
		return;
	bSessionStarted = true;
	Games.AddStartOnlineGameCompleteDelegate(OnSessionStarted);
	if (!Games.StartOnlineGame(SESSION_NAME))
	{
		Games.ClearStartOnlineGameCompleteDelegate(OnSessionStarted);
		class'UR_Log'.static.Add("SteamSession: online session start could not start");
		return;
	}
	class'UR_Log'.static.Add("SteamSession: starting the online session");
}

/// Host: its session's settings marked as its server ready, as Dragonpunk did once its server ran (SetServerReady,
/// UpdateOnlineGame): what the game may wait for to give its server to the lobby's members.
function MarkServerReady(OnlineGameInterfaceXCom Games)
{
	local XComOnlineGameSettings Settings;

	Settings = XComOnlineGameSettings(Games.GetGameSettings(SESSION_NAME));
	if (Settings == none)
	{
		class'UR_Log'.static.Add("SteamSession: no XCOM settings in the online session to mark the server ready");
		return;
	}
	Settings.SetServerReady(true);
	class'UR_Log'.static.Add("SteamSession: online session marked as its server ready -> " $ Games.UpdateOnlineGame(SESSION_NAME, Settings, true));
}

function OnSessionStarted(name SessionName, bool bWasSuccessful)
{
	local OnlineGameInterfaceXCom Games;
	local OnlineSubsystemSteamworks Steam;
	local UniqueNetId ZeroId;

	Games = class'UR_SteamP2P'.static.GameInterface();
	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	Games.ClearStartOnlineGameCompleteDelegate(OnSessionStarted);
	class'UR_Log'.static.Add("SteamSession: online session " $ SessionName $ " started -> " $ (bWasSuccessful ? "OK" : "FAILED")
		$ ", game server id now '" $ (Games.CurrentGameServerId != ZeroId ? Steam.UniqueNetIdToInt64(Games.CurrentGameServerId) : "") $ "'");
}

/// Host: its game server's id put in its lobby, as the game's multiplayer does once everyone is ready (SetLobbyServer: the
/// members are told the game started there, OnLobbyJoinGame), and as a lobby setting (SERVER_KEY) a member reads when it
/// joins. The id from every place the game might give it, logged (2026-12-15: CurrentGameServerId read empty).
function AnnounceServer(OnlineGameInterfaceXCom Games, bool bLastTry)
{
	local OnlineSubsystemSteamworks Steam;
	local UniqueNetId ServerId, AuthId, ZeroId;
	local string FromVar, FromAuth, FromSession, Account, GameServer;
	local int ServerIP, ServerPort;

	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	if (Steam == none || Games.ActiveLobbies.Length == 0)
		return;
	Account = Steam.UniqueNetIdToInt64(Steam.LoggedInPlayerId);
	FromVar = Games.CurrentGameServerId != ZeroId ? Steam.UniqueNetIdToInt64(Games.CurrentGameServerId) : "";
	if (Steam.AuthInterface != none && Steam.AuthInterface.GetServerUniqueId(AuthId) && AuthId != ZeroId)
		FromAuth = Steam.UniqueNetIdToInt64(AuthId);
	if (Steam.AuthInterface != none)
		Steam.AuthInterface.GetServerAddr(ServerIP, ServerPort);
	Games.GetResolvedConnectString(SESSION_NAME, FromSession);
	FromSession = Repl(FromSession, "steam.", "");
	if (InStr(FromSession, ":") != INDEX_NONE)
		FromSession = Left(FromSession, InStr(FromSession, ":"));
	GameServer = ValidServer(FromVar, Account);
	if (GameServer == "")
		GameServer = ValidServer(FromAuth, Account);
	if (GameServer == "")
		GameServer = ValidServer(FromSession, Account);
	if (GameServer == "" && !bLastTry)
		return;
	class'UR_Log'.static.Add("SteamSession: host's game server id: variable '" $ FromVar $ "', auth '" $ FromAuth $ "' (IP " $ ServerIP $ ":" $ ServerPort
		$ "), session '" $ FromSession $ "', account " $ Account $ " -> " $ (GameServer != "" ? GameServer : "none found, the lobby gets no server"));
	if (GameServer == "")
	{
		bServerAnnounced = true;
		return;
	}
	PutServerInLobby(GameServer);
}

/// Host: its game server's id put in its lobby (a lobby setting, and the lobby's game server: OnLobbyJoinGame).
function PutServerInLobby(string GameServer)
{
	local OnlineGameInterfaceXCom Games;
	local OnlineSubsystemSteamworks Steam;
	local UniqueNetId ServerId;

	Games = class'UR_SteamP2P'.static.GameInterface();
	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	if (bServerInLobby || Games == none || Steam == none || Games.ActiveLobbies.Length == 0)
		return;
	bServerInLobby = true;
	Steam.Int64ToUniqueNetId(GameServer, ServerId);
	class'UR_Log'.static.Add("SteamSession: game server " $ GameServer $ " put in the lobby -> setting " $ Games.SetLobbySetting(Games.ActiveLobbies[0].LobbyUID, SERVER_KEY, GameServer)
		$ ", lobby server " $ Games.SetLobbyServer(Games.ActiveLobbies[0].LobbyUID, ServerId, ""));
}

/// Host: the Steam overlay to invite a friend into the online session.
function Invite()
{
	local OnlineSubsystem OnlineSub;

	OnlineSub = class'GameEngine'.static.GetOnlineSubsystem();
	if (OnlineSub == none || OnlineSub.PlayerInterfaceEx == none)
		return;
	class'UR_Log'.static.Add("SteamSession: invite overlay -> " $ OnlineSub.PlayerInterfaceEx.ShowInviteUI(0)
		$ ", online session " $ (GameInterface().GetGameSettings(SESSION_NAME) != none ? "there" : "MISSING"));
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

/// The accepted Steam invites come to us, not to the game's multiplayer (which would open its own lobby).
function ListenInvites()
{
	local OnlineGameInterface Games;

	Games = GameInterface();
	if (bListeningInvites || Games == none)
		return;
	bListeningInvites = true;
	Games.ClearGameInviteAcceptedDelegate(0, `ONLINEEVENTMGR.OnGameInviteAccepted);
	Games.AddGameInviteAcceptedDelegate(0, OnInviteAccepted);
}

/// A Steam invite accepted: the host's online session joined, then its address (OnInviteJoined).
function OnInviteAccepted(const out OnlineGameSearchResult InviteResult, bool bWasSuccessful)
{
	local OnlineGameInterface Games;
	local UR_NetSpike Spike;
	local bool bJoinedResult;

	Games = GameInterface();
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	InviteHost = InviteResult.GameSettings != none
		? OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem()).UniqueNetIdToInt64(InviteResult.GameSettings.OwningPlayerId) : "";
	class'UR_Log'.static.Add("SteamSession: Steam invite accepted -> " $ (bWasSuccessful ? "OK" : "FAILED") $ ", host " $ InviteHost);
	if (!bWasSuccessful || InviteHost == "" || Spike == none || Spike.bHostingServer)
		return;
	if (Spike.IsJoiningOrConnected())
		Spike.LeaveSession();
	if (Games.GetGameSettings(SESSION_NAME) != none)
		Games.DestroyOnlineGame(SESSION_NAME);
	Games.AddJoinOnlineGameCompleteDelegate(OnInviteJoined);
	class'UR_SteamP2P'.static.GameInterface().AddLobbyJoinGameDelegate(OnLobbyJoinGame);
	// measured (2026-12-19): the session's join only completes once the host starts the game in its lobby, which it
	// never did: the lobby's join is the step we go on from (OnInviteLobbyJoined)
	bInviteLobbyWait = true;
	class'UR_SteamP2P'.static.GameInterface().AddJoinLobbyCompleteDelegate(OnInviteLobbyJoined);
	class'UR_SteamP2P'.static.GameInterface().AddLobbySettingsUpdateDelegate(OnLobbySettingsChanged);
	// both, as Dragonpunk did (AcceptGameInvite joins the lobby; the invite's result joined is what may resolve to
	// the host's game server)
	bJoiningSession = Games.AcceptGameInvite(0, SESSION_NAME);
	bJoinedResult = Games.JoinOnlineGame(0, SESSION_NAME, InviteResult);
	class'UR_Log'.static.Add("SteamSession: joining the inviting host's online session -> accept " $ (bJoiningSession ? "started" : "could not start")
		$ ", invite's result " $ (bJoinedResult ? "started" : "could not start"));
	bJoiningSession = bJoiningSession || bJoinedResult;
	if (!bJoiningSession)
	{
		Games.ClearJoinOnlineGameCompleteDelegate(OnInviteJoined);
		bInviteLobbyWait = false;
		StartInviteJoin(""); // through the host's account: the search (ServerFor)
	}
}

/// Client: the inviting host's lobby joined. Its game server if the lobby carries it, else through the host's account
/// (the search); a server the host puts there later still comes (OnLobbySettingsChanged, OnLobbyJoinGame).
function OnInviteLobbyJoined(bool bWasSuccessful, const out array<OnlineGameInterfaceXCom_ActiveLobbyInfo> LobbyList, int LobbyIndex, UniqueNetId LobbyUID, string Error)
{
	local string GameServer;

	class'UR_SteamP2P'.static.GameInterface().ClearJoinLobbyCompleteDelegate(OnInviteLobbyJoined);
	if (!bInviteLobbyWait)
		return;
	bInviteLobbyWait = false;
	GameServer = (LobbyIndex >= 0 && LobbyIndex < LobbyList.Length) ? LobbyServer(LobbyList[LobbyIndex]) : "";
	class'UR_Log'.static.Add("SteamSession: inviting host's lobby joined -> " $ (bWasSuccessful ? "OK" : "FAILED " $ Error)
		$ ", settings: " $ ((LobbyIndex >= 0 && LobbyIndex < LobbyList.Length) ? DescribeLobby(LobbyList[LobbyIndex]) : "(no lobby)")
		$ " -> " $ (GameServer != "" ? "its game server " $ GameServer : "no game server in it"));
	bJoiningSession = false; // the session's join may never complete: the search may run
	StartInviteJoin(GameServer);
}

/// Client: the lobby's settings changed: the host's game server, once it puts it there.
function OnLobbySettingsChanged(const out array<OnlineGameInterfaceXCom_ActiveLobbyInfo> LobbyList, int LobbyIndex)
{
	local string GameServer;

	if (LobbyIndex < 0 || LobbyIndex >= LobbyList.Length || InviteHost == "")
		return;
	GameServer = LobbyServer(LobbyList[LobbyIndex]);
	if (GameServer == "" || GameServer == FoundServer)
		return;
	class'UR_Log'.static.Add("SteamSession: the host's lobby now gives its game server " $ GameServer);
	UseServer(GameServer);
}

function OnInviteJoined(name SessionName, bool bWasSuccessful)
{
	local string Address;

	bJoiningSession = false;
	GameInterface().ClearJoinOnlineGameCompleteDelegate(OnInviteJoined);
	GameInterface().GetResolvedConnectString(SESSION_NAME, Address);
	class'UR_Log'.static.Add("SteamSession: inviting host's online session joined -> " $ (bWasSuccessful ? "OK" : "FAILED") $ ", address '" $ Address $ "'");
	if (Left(Address, 6) ~= "steam.")
		Address = Mid(Address, 6);
	if (InStr(Address, ":") != INDEX_NONE)
		Address = Left(Address, InStr(Address, ":"));
	StartInviteJoin(Address);
}

/// The co-op join of the inviting host: to its game server if known, else through its account (ServerFor's search).
function StartInviteJoin(string Server)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || InviteHost == "")
		return;
	LookedUpHost = InviteHost;
	FoundServer = (class'UR_NetSpike'.static.IsSteamId(Server) && Server != InviteHost) ? Server : "";
	class'UR_Log'.static.Add("SteamSession: joining the inviting host " $ InviteHost $ " -> " $ (FoundServer != "" ? "its game server " $ FoundServer : "game server unknown, through its account"));
	Spike.StartJoin(InviteHost);
}

/// Client, the co-op session left: the host's online session joined is left too.
function ClientStop()
{
	local OnlineGameInterface Games;

	ClearClient();
	Games = GameInterface();
	if (Games == none || Games.GetGameSettings(SESSION_NAME) == none)
		return;
	Games.DestroyOnlineGame(SESSION_NAME);
	class'UR_Log'.static.Add("SteamSession: left the host's online session");
}

/// No join left behind: the invite's host forgotten and every client delegate cleared (a later lobby server, even
/// the player's own once hosting, then joins nothing).
function ClearClient()
{
	local OnlineGameInterfaceXCom Lobbies;
	local OnlineGameInterface Games;

	InviteHost = "";
	LookedUpHost = "";
	FoundServer = "";
	bInviteLobbyWait = false;
	bJoiningSession = false;
	Lobbies = class'UR_SteamP2P'.static.GameInterface();
	if (Lobbies != none)
	{
		Lobbies.ClearLobbySettingsUpdateDelegate(OnLobbySettingsChanged);
		Lobbies.ClearJoinLobbyCompleteDelegate(OnInviteLobbyJoined);
		Lobbies.ClearLobbyJoinGameDelegate(OnLobbyJoinGame);
	}
	Games = GameInterface();
	if (Games == none)
		return;
	Games.ClearJoinOnlineGameCompleteDelegate(OnInviteJoined);
	Games.ClearJoinOnlineGameCompleteDelegate(OnSessionJoined);
}

/// Client, joining a Steam id: the game server to connect to (the host's, once found; as typed until then).
function string ServerFor(string SteamId)
{
	if (SteamId != LookedUpHost)
	{
		LookedUpHost = SteamId;
		FoundServer = "";
	}
	if (FoundServer != "")
		return FoundServer;
	if (bJoiningSession)
		RejoinLobby();
	StartSearch();
	return SteamId;
}

/// The game's own search of the online sessions (FindOnlineGames, its lobbies), as its multiplayer.
function StartSearch()
{
	local OnlineGameInterface Games;

	Games = GameInterface();
	if (Games == none || Search != none || bJoiningSession)
		return;
	Search = new class'OnlineGameSearch';
	Search.GameSettingsClass = class'OnlineGameSettings';
	Search.MaxSearchResults = 50;
	Search.bIsLanQuery = false;
	Games.AddFindOnlineGamesCompleteDelegate(OnSearchComplete);
	if (!Games.FindOnlineGames(0, Search))
	{
		Games.ClearFindOnlineGamesCompleteDelegate(OnSearchComplete);
		Search = none;
		class'UR_Log'.static.Add("SteamSession: search of the online sessions could not start");
		return;
	}
	class'UR_Log'.static.Add("SteamSession: searching the online sessions for the host " $ LookedUpHost);
}

function OnSearchComplete(bool bWasSuccessful)
{
	local OnlineSubsystemSteamworks Steam;
	local OnlineGameInterface Games;
	local OnlineGameSearch Done;
	local string Owners, OwnerId;
	local int Idx, Found;

	Games = GameInterface();
	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	Games.ClearFindOnlineGamesCompleteDelegate(OnSearchComplete);
	Done = Search;
	Search = none;
	if (Done == none || Steam == none)
		return;
	Found = INDEX_NONE;
	for (Idx = 0; Idx < Done.Results.Length; Idx++)
	{
		OwnerId = Done.Results[Idx].GameSettings != none ? Steam.UniqueNetIdToInt64(Done.Results[Idx].GameSettings.OwningPlayerId) : "?";
		Owners $= " " $ OwnerId;
		if (OwnerId == LookedUpHost && Found == INDEX_NONE)
			Found = Idx;
	}
	class'UR_Log'.static.Add("SteamSession: " $ Done.Results.Length $ " online sessions found" $ (bWasSuccessful ? "" : " (search failed)")
		$ ", owners:" $ Owners $ (Found == INDEX_NONE ? ", none of the host (searched again at the next connection)" : ""));
	if (Found == INDEX_NONE)
		return;
	if (Games.GetGameSettings(SESSION_NAME) != none)
		Games.DestroyOnlineGame(SESSION_NAME);
	Games.AddJoinOnlineGameCompleteDelegate(OnSessionJoined);
	class'UR_SteamP2P'.static.GameInterface().AddLobbyJoinGameDelegate(OnLobbyJoinGame);
	bLobbyRejoined = false;
	bJoiningSession = Games.JoinOnlineGame(0, SESSION_NAME, Done.Results[Found]);
	if (!bJoiningSession)
		Games.ClearJoinOnlineGameCompleteDelegate(OnSessionJoined);
	class'UR_Log'.static.Add("SteamSession: joining the host's online session -> " $ (bJoiningSession ? "started" : "could not start"));
}

/// Measured: in the host's lobby, the host never started the game there (its game "kicks off" when all players
/// have joined, which tells every member its game server; its log said the joiner was "already in lobby"). The
/// joiner leaves the lobby and joins it again, once.
function RejoinLobby()
{
	local OnlineGameInterfaceXCom Games;
	local UniqueNetId LobbyId;

	Games = class'UR_SteamP2P'.static.GameInterface();
	if (bLobbyRejoined || Games == none || Games.ActiveLobbies.Length == 0)
		return;
	bLobbyRejoined = true;
	LobbyId = Games.ActiveLobbies[0].LobbyUID;
	Games.LeaveLobby(LobbyId);
	class'UR_Log'.static.Add("SteamSession: host's lobby left, joining it again -> " $ Games.JoinLobby(LobbyId));
}

/// The host's game started in its lobby: its game server, the one to connect to.
function OnLobbyJoinGame(const out array<OnlineGameInterfaceXCom_ActiveLobbyInfo> LobbyList, int LobbyIndex, UniqueNetId ServerId, string ServerIP)
{
	local string SteamId;

	SteamId = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem()).UniqueNetIdToInt64(ServerId);
	class'UR_Log'.static.Add("SteamSession: the host started the game in its lobby: server " $ SteamId $ ", IP '" $ ServerIP $ "'");
	UseServer(SteamId);
}

function OnSessionJoined(name SessionName, bool bWasSuccessful)
{
	local string Address;

	bJoiningSession = false;
	GameInterface().ClearJoinOnlineGameCompleteDelegate(OnSessionJoined);
	GameInterface().GetResolvedConnectString(SESSION_NAME, Address);
	class'UR_Log'.static.Add("SteamSession: host's online session joined -> " $ (bWasSuccessful ? "OK" : "FAILED") $ ", address '" $ Address $ "'");
	if (Left(Address, 6) ~= "steam.")
		Address = Mid(Address, 6);
	if (InStr(Address, ":") != INDEX_NONE)
		Address = Left(Address, InStr(Address, ":"));
	UseServer(Address);
}

/// The host's game server found: the connection goes there from now on.
function UseServer(string Address)
{
	local UR_NetSpike Spike;

	if (!class'UR_NetSpike'.static.IsSteamId(Address) || Address == FoundServer)
		return;
	FoundServer = Address;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none && Spike.bJoining && Spike.JoinAddress == LookedUpHost)
	{
		class'UR_Log'.static.Add("SteamSession: connecting to the host's game server " $ FoundServer);
		Spike.Leave();
		Spike.Join(Spike.JoinAddress, Spike.JoinPort);
	}
}

//#endregion

//#region Statics

/// The clipboard's text, trimmed ("" if no local player).
static function string Clipboard()
{
	local PlayerController PC;

	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	return PC != none ? Repl(Repl(Repl(PC.PasteFromClipboard(), " ", ""), Chr(13), ""), Chr(10), "") : "";
}

/// A game server id as read ("" if none, or the host's own account: not a game server).
static function string ValidServer(string Id, string Account)
{
	return (class'UR_NetSpike'.static.IsSteamId(Id) && Id != Account && Id != "0" && Id != EMPTY_STEAM_ID) ? Id : "";
}

/// The game server a lobby carries (SERVER_KEY), "" if none.
static function string LobbyServer(const out OnlineGameInterfaceXCom_ActiveLobbyInfo Lobby)
{
	local int Idx;

	for (Idx = 0; Idx < Lobby.LobbySettings.Length; Idx++)
	{
		if (Lobby.LobbySettings[Idx].Key == SERVER_KEY && ValidServer(Lobby.LobbySettings[Idx].Value, "") != "")
			return Lobby.LobbySettings[Idx].Value;
	}
	return "";
}

/// A lobby's settings, for the log.
static function string DescribeLobby(const out OnlineGameInterfaceXCom_ActiveLobbyInfo Lobby)
{
	local string Text;
	local int Idx;

	for (Idx = 0; Idx < Lobby.LobbySettings.Length; Idx++)
		Text $= (Idx > 0 ? ", " : "") $ Lobby.LobbySettings[Idx].Key $ "=" $ Lobby.LobbySettings[Idx].Value;
	return Text != "" ? Text : "(none)";
}

/// The path of SteamServerId.bat in the mod's folder (Workshop or local Mods), "" if not found.
static function string GetScriptPath()
{
	local DownloadableContentEnumerator Mods;
	local OnlineContent Content;

	Mods = class'GameEngine'.static.GetDLCEnumerator();
	if (Mods == none)
		return "";
	foreach Mods.DLCBundles(Content)
	{
		if (InStr(Content.Filename, "UnitedResistance") != INDEX_NONE || Content.FriendlyName == "UnitedResistance")
			return Absolute(Repl(Content.ContentPath, "/", "\\") $ (Right(Content.ContentPath, 1) == "\\" ? "" : "\\") $ SCRIPT_NAME);
	}
	return "";
}

/// A path relative to the game's executable (measured: a local mod's folder, "..\..\XComGame\Mods\..."), made absolute
/// from the default Steam install (no way to read the real one); an absolute path as it is.
static function string Absolute(string Path)
{
	local string Base;

	if (Left(Path, 2) != "..")
		return Path;
	Base = DEFAULT_BINARIES;
	while (Left(Path, 3) == "..\\")
	{
		Path = Mid(Path, 3);
		Base = Left(Base, InStr(Base, "\\", true));
	}
	return Base $ "\\" $ Path;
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
