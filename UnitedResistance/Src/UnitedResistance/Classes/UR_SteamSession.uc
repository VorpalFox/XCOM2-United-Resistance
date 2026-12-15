//---------------------------------------------------------------------------------------
//  FILE:    UR_SteamSession.uc
//  PURPOSE: #108, the Steam join the game's own way. Measured (2026-12-15, two networks): the joiner reached the host's
//           Steam account and the Steam session between them opened (UR_SteamP2P), yet the host's game never saw a
//           connection: a server created with "steamsockets" listens on the game's Steam game server (its own Steam
//           id), not on the host's account. The game's multiplayer never connects to an account: the host creates an
//           online session (CreateOnlineGame, which runs the Steam game server), the joiner follows it
//           (JoinFriendGame, Steam's "join game" of a friend) and connects to the address the session gives
//           (GetResolvedConnectString). Same here:
//           - host (UR_NetSpike.Host): an online session "Game", friends may join it;
//           - client (UR_NetSpike.Join, a Steam id typed): follows the host's session; the address it gives replaces
//             "steam.<the host's account>" at the next connection (UR_NetSpike.SteamResolvedURL).
//           Every step is logged (both reports).
//---------------------------------------------------------------------------------------

class UR_SteamSession extends Object;

const SESSION_NAME = 'Game';
const MAX_PLAYERS = 4;

var string FollowedId;   // client: the host's Steam id being followed ("" if none, or the last try failed: tried again)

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
	class'UR_Log'.static.Add("SteamSession: online session closed");
}

//#endregion

//#region Client

/// Client, joining a Steam id: follows that friend's online session (at each connection until it works: measured,
/// right after leaving our own hosted session JoinFriendGame could not start).
function Follow(string SteamId)
{
	local OnlineSubsystemSteamworks Steam;
	local UniqueNetId HostId;

	if (SteamId == FollowedId)
		return;
	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	if (Steam == none || !Steam.Int64ToUniqueNetId(SteamId, HostId))
		return;
	// the game server the friend is in, straight from Steam (measured: JoinFriendGame could not start)
	if (ReadFriendServer(Steam, HostId))
		return;
	FollowedId = SteamId;
	// a session left from an earlier join would make the new one fail
	if (GameInterface().GetGameSettings(SESSION_NAME) != none)
		GameInterface().DestroyOnlineGame(SESSION_NAME);
	Steam.AddJoinFriendGameCompleteDelegate(OnFollowComplete);
	GameInterface().AddJoinOnlineGameCompleteDelegate(OnJoinSessionComplete);
	if (Steam.JoinFriendGame(0, HostId))
	{
		class'UR_Log'.static.Add("SteamSession: following the host's online session (" $ SteamId $ ")");
		return;
	}
	FollowedId = "";
	Steam.ClearJoinFriendGameCompleteDelegate(OnFollowComplete);
	GameInterface().ClearJoinOnlineGameCompleteDelegate(OnJoinSessionComplete);
	class'UR_Log'.static.Add("SteamSession: following the host's online session (" $ SteamId $ ") could not start (is the host in a Steam session? tried again at the next connection)");
}

function OnFollowComplete(bool bWasSuccessful)
{
	OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem()).ClearJoinFriendGameCompleteDelegate(OnFollowComplete);
	class'UR_Log'.static.Add("SteamSession: the host's online session " $ (bWasSuccessful ? "found" : "NOT found (not hosting through Steam, or not a friend)"));
	if (bWasSuccessful)
		ReadAddress();
	else
		FollowedId = ""; // tried again at the next connection
}

function OnJoinSessionComplete(name SessionName, bool bWasSuccessful)
{
	GameInterface().ClearJoinOnlineGameCompleteDelegate(OnJoinSessionComplete);
	class'UR_Log'.static.Add("SteamSession: online session " $ SessionName $ " joined -> " $ (bWasSuccessful ? "OK" : "FAILED"));
	if (bWasSuccessful)
		ReadAddress();
}

/// The game server the friend is in, as Steam's friends list knows it (its Steam id: joined through Steam sockets).
/// True if found: the connection being made uses it (UR_NetSpike.Join).
function bool ReadFriendServer(OnlineSubsystemSteamworks Steam, UniqueNetId HostId)
{
	local string ServerURL, ServerUID;

	if (!Steam.GetFriendJoinURL(HostId, ServerURL, ServerUID))
	{
		class'UR_Log'.static.Add("SteamSession: Steam knows no game server of the host");
		return false;
	}
	class'UR_Log'.static.Add("SteamSession: the host's game server: URL '" $ ServerURL $ "', Steam id '" $ ServerUID $ "'");
	if (ServerUID != "" && ServerUID != "0")
		return UseAddress("steam." $ ServerUID, false);
	if (ServerURL != "")
		return UseAddress(ServerURL, false);
	return false;
}

/// The address the session gives ("host:port"): the next connection goes there (UR_NetSpike.Join).
function ReadAddress()
{
	local string Address;

	if (!GameInterface().GetResolvedConnectString(SESSION_NAME, Address) || Address == "")
	{
		class'UR_Log'.static.Add("SteamSession: no address in the session");
		return;
	}
	UseAddress(Address, true);
}

/// The client connects to Address; bReconnect: now (the connection being made goes elsewhere).
function bool UseAddress(string Address, bool bReconnect)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || Spike.SteamResolvedURL == Address)
		return false;
	Spike.SteamResolvedURL = Address;
	class'UR_Log'.static.Add("SteamSession: the host's address through Steam: " $ Address $ ", connecting there");
	if (bReconnect && Spike.bJoining)
	{
		Spike.Leave();
		Spike.Join(Spike.JoinAddress, Spike.JoinPort);
	}
	return true;
}

/// Client, a new join: the session followed before is forgotten.
function Forget()
{
	FollowedId = "";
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
