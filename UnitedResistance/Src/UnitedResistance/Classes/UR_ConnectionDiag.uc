//---------------------------------------------------------------------------------------
//  FILE:    UR_ConnectionDiag.uc
//  PURPOSE: #108: what a bug report needs to tell where a connection fails (the engine's Launch.log, which has the
//           Steam and network errors, is out of a mod's reach). Logged:
//           - client: each join attempt as it ends (how long, whether a connection was seen, the hellos left
//             unanswered, the Steam session with the host when joining by Steam id);
//           - host: each connection the game accepts (the request reached us), and "no connection received for N min"
//             while hosting alone.
//           The report's summary gets a "connection" line (mode, Steam id, relay, game server id, attempts) and the
//           path of Launch.log to attach for a connection issue. One per session (UR_NetSpike.GetConnectionDiag).
//---------------------------------------------------------------------------------------

class UR_ConnectionDiag extends Object;

//#region Constants

const IDLE_LOG_INTERVAL = 300.0; // host: seconds between two "no connection received" lines
const MAX_TICK_DELTA = 10.0;     // a longer gap between two host ticks is a map change (its clock restarts): not counted

//#endregion

// Client: the join attempt running
var int NumAttempts;
var float AttemptStart;
var bool bAttemptRunning;
var bool bAttemptConnected;  // the game had a connection to the host during it
var int AttemptHellos;       // hellos sent during it (none answered while it runs)
var string LastAttempt;      // the last ended attempt, for the report

// Host
var int NumAccepted;         // connections accepted this hosting
var int NumClosed;
var float IdleSeconds;       // since hosting or the last accepted connection, while nobody is connected
var float IdleLogged;        // IdleSeconds at the last "no connection received" line
var float LastHostTick;

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// A join attempt starts (UR_NetSpike.Join): the previous one, if any, ends as "retried".
function OnJoinAttempt(string Address)
{
	EndAttempt("retried");
	++NumAttempts;
	AttemptStart = Now();
	bAttemptRunning = true;
	bAttemptConnected = false;
	AttemptHellos = 0;
}

/// UR_NetSpike.PollJoin: a hello sent on the attempt's connection.
function OnHelloSent()
{
	bAttemptConnected = true;
	++AttemptHellos;
}

/// The attempt ends: "welcomed", "refused", "timed out", "retried".
function EndAttempt(string Outcome)
{
	local UR_NetSpike Spike;
	local float Seconds;

	if (!bAttemptRunning)
		return;
	bAttemptRunning = false;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Seconds = Now() - AttemptStart;
	LastAttempt = "attempt " $ NumAttempts $ " " $ Outcome $ " after " $ (Seconds >= 0 ? int(Seconds) $ " s" : "a map change")
		$ ", connection " $ (bAttemptConnected ? "seen" : "never seen")
		$ ((Outcome != "welcomed" && AttemptHellos > 0) ? ", " $ AttemptHellos $ " hello(s) unanswered" : "")
		$ ((Spike != none && class'UR_NetSpike'.static.IsSteamId(Spike.JoinAddress)) ? ", Steam session with the host " $ HostSessionState(Spike.JoinAddress) : "");
	class'UR_Log'.static.Add("Join: " $ LastAttempt);
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Hosting starts (UR_NetSpike.Host).
function OnHosting()
{
	NumAccepted = 0;
	NumClosed = 0;
	IdleSeconds = 0;
	IdleLogged = 0;
	LastHostTick = Now();
}

/// The game accepted a connection (a join request reached us).
function OnAccepted(int ConnectionIdx)
{
	++NumAccepted;
	IdleSeconds = 0;
	IdleLogged = 0;
	class'UR_Log'.static.Add("Host: connection accepted (index " $ ConnectionIdx $ ", " $ NumAccepted $ " this hosting, "
		$ class'UR_NetSpike'.static.GetNetMgr().Connections.Length $ " open)");
}

function OnClosed()
{
	++NumClosed;
}

/// Host, called regularly (UR_Players.UpdatePresence): "no connection received for N min" while nobody is there.
function HostTick()
{
	local UR_NetSpike Spike;
	local float Delta, TickTime;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	TickTime = Now();
	Delta = TickTime - LastHostTick;
	LastHostTick = TickTime;
	if (Spike == none || !Spike.bHostingServer || Spike.bServerSuspended || class'UR_NetSpike'.static.GetNetMgr().Connections.Length > 0)
		return;
	if (Delta > 0 && Delta < MAX_TICK_DELTA)
		IdleSeconds += Delta;
	if (IdleSeconds - IdleLogged < IDLE_LOG_INTERVAL)
		return;
	IdleLogged = IdleSeconds;
	class'UR_Log'.static.Add("Host: no connection received for " $ int(IdleSeconds / 60) $ " min ("
		$ (NumAccepted > 0 ? NumAccepted $ " accepted earlier" : "none this hosting") $ ", " $ Mode() $ ")");
}

//---------------------------------------------------------------------------------------
// Report
//---------------------------------------------------------------------------------------

/// The report's "connection" line.
function string ReportText()
{
	local UR_NetSpike Spike;
	local string Out;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	// (no Steam id: the report's summary is published as an issue, the log keeps it for the maintainer)
	Out = Mode() $ ", Steam " $ (class'UR_NetSpike'.static.GetLocalSteamId() != "" ? "logged on" : "not logged on") $ ", relay " $ RelayState();
	if (Spike == none)
		return Out;
	if (Spike.bHostingServer)
	{
		Out $= ", hosting: " $ NumAccepted $ " connection(s) accepted, " $ NumClosed $ " closed";
		if (IdleSeconds >= 60)
			Out $= ", none for " $ int(IdleSeconds / 60) $ " min";
		if (class'UR_Settings'.default.bUseSteamSockets)
			Out $= ", game server id " $ (Spike.GetSteamSession().bServerInLobby ? "in the lobby (SteamServerIdWatch)" : "not received yet");
		return Out;
	}
	if (NumAttempts == 0)
		return Out $ ", no join attempt";
	Out $= ", " $ NumAttempts $ " join attempt(s)";
	if (bAttemptRunning)
		Out $= ", attempt " $ NumAttempts $ " running for " $ int(Now() - AttemptStart) $ " s";
	if (LastAttempt != "")
		Out $= ", last: " $ LastAttempt;
	if (class'UR_NetSpike'.static.IsSteamId(Spike.JoinAddress))
		Out $= ", host's game server " $ (Spike.GetSteamSession().IsServerUnknown(Spike.JoinAddress) ? "not found" : "known");
	return Out;
}

//#region Statics

static function float Now()
{
	return class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
}

/// How we play together: a client's by the address it joins (HOST's mode button is not about it), else HOST's mode.
static function string Mode()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike != none && !Spike.bHostingServer && Spike.JoinAddress != "")
		return class'UR_NetSpike'.static.IsSteamId(Spike.JoinAddress) ? "Steam mode" : "direct IP mode";
	return class'UR_Settings'.default.bUseSteamSockets ? "Steam mode" : "direct IP mode";
}

/// Steam's relay, as UR_SteamP2P allowed it on this map.
static function string RelayState()
{
	local UR_SteamP2P P2P;

	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'UR_SteamP2P', P2P)
		return P2P.bRelayAllowed ? "allowed" : "not allowed yet";
	return "not used";
}

/// Client joining by Steam id: whether Steam has a session open with the host's account.
static function string HostSessionState(string HostSteamId)
{
	local OnlineSubsystemSteamworks Steam;
	local OnlineGameInterfaceXCom Games;
	local UniqueNetId PeerId;

	Steam = OnlineSubsystemSteamworks(class'GameEngine'.static.GetOnlineSubsystem());
	Games = class'UR_SteamP2P'.static.GameInterface();
	if (Steam == none || Games == none || !Steam.Int64ToUniqueNetId(HostSteamId, PeerId))
		return "unknown";
	return (Games.GetP2PSessionState(PeerId, true) || Games.GetP2PSessionState(PeerId, false)) ? "open" : "not open";
}

/// Where the game's own log is, for a connection issue.
static function string LaunchLogHint()
{
	return "for a connection issue, also attach Documents\\My Games\\XCOM2 War of the Chosen\\XComGame\\Logs\\Launch.log (close the game first)";
}

//#endregion
