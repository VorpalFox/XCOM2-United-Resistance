//---------------------------------------------------------------------------------------
//  FILE:    UR_SteamP2P.uc
//  PURPOSE: #108, the Steam connection (host "steam.<id>" join, UR_NetSpike.AddSteamSockets). Measured on two
//           networks (2026-12-14/15): the joiner's request reached the host's Steam ("OnP2PSessionRequest_Client" in
//           its Launch.log) and nothing followed; the joiner timed out (Steam's P2PSessionConnectFail, error 4,
//           without relay). The game accepts a Steam session only inside its own multiplayer lobby, which the mod
//           does not use. So, while a Steam session is hosted or joined:
//           - Steam's relay allowed on both sides (its servers carry the traffic when no direct path exists);
//           - the host accepts the sessions of its Steam friends in XCOM 2 (the joiner is one; all the friends
//             online opened a session to each of them, measured), the client the host's;
//           - each session that opens or closes is logged (both reports).
//           One per map (actors go with the map): UR_SteamP2PListener spawns it again on every screen.
//---------------------------------------------------------------------------------------

class UR_SteamP2P extends Actor;

const POLL_INTERVAL = 2.0;     // seconds between two rounds of accepting (each asks Steam: not more often)
const FRIENDS_REREAD = 30.0;   // seconds between two reads of the friends list (friends coming online)

var float SinceRound;
var float SinceFriendsRead;
var bool bFriendsRequested;
var bool bRelayAllowed;
var array<string> OpenSessions; // Steam ids with a session open, as last seen (logged on change)

event Tick(float DeltaTime)
{
	local UR_NetSpike Spike;

	super.Tick(DeltaTime);
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (!IsSteamSession(Spike))
		return;
	SinceRound += DeltaTime;
	SinceFriendsRead += DeltaTime;
	if (SinceRound < POLL_INTERVAL)
		return;
	SinceRound = 0;
	AllowRelay();
	if (Spike.bHostingServer)
	{
		AcceptFriends();
		Spike.GetSteamSession().PublishServer();
	}
	else
		AcceptPeer(Spike.JoinAddress);
}

/// Steam's relay, for the user's (client) and the server's sockets: once per map.
function AllowRelay()
{
	local OnlineGameInterfaceXCom Games;

	Games = GameInterface();
	if (bRelayAllowed || Games == none)
		return;
	Games.AllowP2PPacketRelay(true, true);
	Games.AllowP2PPacketRelay(true, false);
	bRelayAllowed = true;
	class'UR_Log'.static.Add("Steam: relay allowed (" $ (class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bHostingServer ? "host" : "joining") $ ")");
}

/// Host: every friend online may be joining.
function AcceptFriends()
{
	local OnlineSubsystem OnlineSub;
	local array<OnlineFriend> Friends;
	local OnlineFriend Friend;

	OnlineSub = class'GameEngine'.static.GetOnlineSubsystem();
	if (OnlineSub == none || OnlineSub.PlayerInterface == none)
		return;
	if (!bFriendsRequested || SinceFriendsRead >= FRIENDS_REREAD)
	{
		bFriendsRequested = true;
		SinceFriendsRead = 0;
		OnlineSub.PlayerInterface.ReadFriendsList(0);
	}
	OnlineSub.PlayerInterface.GetFriendsList(0, Friends);
	foreach Friends(Friend)
	{
		if (Friend.bIsOnline && Friend.bIsPlayingThisGame)
			Accept(Friend.UniqueId, Friend.NickName);
	}
}

/// Client: the host's Steam id ("steam.<id>" join).
function AcceptPeer(string SteamId)
{
	local OnlineSubsystemSteamworks Steam;
	local UniqueNetId PeerId;

	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	if (Steam == none || !Steam.Int64ToUniqueNetId(SteamId, PeerId))
		return;
	Accept(PeerId, "host");
}

/// The session with this user accepted (user's and server's sockets); its opening or closing logged.
function Accept(UniqueNetId PeerId, string Label)
{
	local OnlineGameInterfaceXCom Games;
	local OnlineSubsystemSteamworks Steam;
	local string SteamId;
	local bool bOpen;
	local int Idx;

	Games = GameInterface();
	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	if (Games == none || Steam == none)
		return;
	Games.AcceptP2PSessionWithUser(PeerId, true);
	Games.AcceptP2PSessionWithUser(PeerId, false);
	SteamId = Steam.UniqueNetIdToInt64(PeerId);
	bOpen = Games.GetP2PSessionState(PeerId, true) || Games.GetP2PSessionState(PeerId, false);
	Idx = OpenSessions.Find(SteamId);
	if (bOpen && Idx == INDEX_NONE)
	{
		OpenSessions.AddItem(SteamId);
		class'UR_Log'.static.Add("Steam: session open with " $ Label $ " (" $ SteamId $ ")");
	}
	else if (!bOpen && Idx != INDEX_NONE)
	{
		OpenSessions.Remove(Idx, 1);
		class'UR_Log'.static.Add("Steam: session closed with " $ Label $ " (" $ SteamId $ ")");
	}
}

//#region Statics

/// Hosting with Steam sockets, or joining a host by its Steam id.
static function bool IsSteamSession(UR_NetSpike Spike)
{
	if (Spike == none || class'UR_NetSpike'.static.GetLocalSteamId() == "")
		return false;
	if (Spike.bHostingServer)
		return class'UR_Settings'.default.bUseSteamSockets;
	return class'UR_NetSpike'.static.IsSteamId(Spike.JoinAddress) && (Spike.bJoining || Spike.LocalSlot >= 0);
}

static function OnlineGameInterfaceXCom GameInterface()
{
	local OnlineSubsystem OnlineSub;

	OnlineSub = class'GameEngine'.static.GetOnlineSubsystem();
	return OnlineSub != none ? OnlineGameInterfaceXCom(OnlineSub.GameInterface) : none;
}

/// One on the current map while a Steam session is hosted or joined (UR_SteamP2PListener, UR_NetSpike).
static function Ensure()
{
	local WorldInfo World;
	local UR_SteamP2P Existing;

	if (!IsSteamSession(class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike()))
		return;
	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.DynamicActors(class'UR_SteamP2P', Existing)
	{
		return;
	}
	World.Spawn(class'UR_SteamP2P');
}

//#endregion
