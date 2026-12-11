//---------------------------------------------------------------------------------------
//  FILE:    UR_Latency.uc
//  PURPOSE: Each player's latency (round trip to the host), shown in the players' lists (UR_Players.RosterLines) and
//           sent with a bug report (UR_BugReport.Summary).
//           The host measures it: every INTERVAL it sends CMD_LATENCY to everybody, each client answers at once
//           (CMD_LATENCY_ANSWER, the same id), the time between the two is that player's latency. The same command
//           carries the latest values, so every client knows everyone's. A player who stops answering for
//           STALE_DELAY has no value any more (shown as none). Measured on the game's frames (both sides): what the
//           players feel, not a network tool's ping.
//---------------------------------------------------------------------------------------

class UR_Latency extends Object;

const INTERVAL = 2.0;      // seconds between two measures
const STALE_DELAY = 8.0;   // seconds without an answer before a player's value is dropped
const KEPT_SENDS = 16;     // the last measures' send times kept (a late answer still counts)
const UNKNOWN = -1;

const CMD_LATENCY = "UR_Latency";              // H -> C (all): int measure id, int count, then int ms per slot (UNKNOWN: none)
const CMD_LATENCY_ANSWER = "UR_LatencyAnswer"; // C -> H: int measure id

var localized string m_strMs; // "%N ms"

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host, called regularly (UR_Players.UpdatePresence, UR_NetSpike.HostStrategyTick): a new measure every INTERVAL.
static function HostTick()
{
	local UR_NetSpike Spike;
	local array<byte> Params;
	local float Now;
	local int Slot;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || class'UR_NetSpike'.static.GetRole() != "host")
		return;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (Now - Spike.LatencySendTime < INTERVAL && Now >= Spike.LatencySendTime)
		return;
	if (!HasClients(Spike) || !`XCOMNETMANAGER.HasConnections())
		return;
	// 1) Drop the values of the players gone or silent.
	for (Slot = class'UR_Players'.const.HOST_SLOT + 1; Slot < Spike.PlayerPings.Length; ++Slot)
	{
		if (!IsConnected(Slot) || Slot >= Spike.PlayerPingTimes.Length
			|| Now - Spike.PlayerPingTimes[Slot] > STALE_DELAY || Now < Spike.PlayerPingTimes[Slot]) // (a new map: its clock restarts)
			Spike.PlayerPings[Slot] = UNKNOWN;
	}
	// 2) A new measure, with the values known so far.
	++Spike.LatencyId;
	Spike.LatencySendTime = Now;
	Spike.LatencySendTimes[Spike.LatencyId % KEPT_SENDS] = Now;
	class'UR_Players'.static.AddInt(Spike.LatencyId, Params);
	class'UR_Players'.static.AddInt(Spike.PlayerStates.Length, Params);
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
		class'UR_Players'.static.AddInt(GetPing(Slot), Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_LATENCY, Params);
}

/// Host: a client answered a measure.
static function OnAnswer(int Slot, array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Id;
	local float Now;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Id = class'UR_Players'.static.GetInt(Params);
	if (Id <= 0 || Id > Spike.LatencyId || Spike.LatencyId - Id >= KEPT_SENDS)
		return; // (too old: its send time is gone)
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	while (Spike.PlayerPings.Length <= Slot)
	{
		Spike.PlayerPings.AddItem(UNKNOWN);
		Spike.PlayerPingTimes.AddItem(0);
	}
	Spike.PlayerPings[Slot] = Max(0, int((Now - Spike.LatencySendTimes[Id % KEPT_SENDS]) * 1000.0));
	Spike.PlayerPingTimes[Slot] = Now;
}

static function bool HasClients(UR_NetSpike Spike)
{
	local int Slot;

	for (Slot = class'UR_Players'.const.HOST_SLOT + 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (IsConnected(Slot))
			return true;
	}
	return false;
}

/// A client still connected (main menu, mission, Avenger), unlike UR_Players.IsPresent (playing the mission).
static function bool IsConnected(int Slot)
{
	local int PlayerState;

	PlayerState = class'UR_Players'.static.GetState(Slot);
	return PlayerState != class'UR_Players'.const.STATE_EMPTY && PlayerState != class'UR_Players'.const.STATE_AWAY;
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client: a measure (its slot already read): answer it, keep everyone's values.
static function OnMeasure(array<byte> Params)
{
	local UR_NetSpike Spike;
	local array<byte> Answer;
	local int Count, Slot;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	class'UR_Players'.static.AddInt(class'UR_Players'.static.GetInt(Params), Answer);
	if (Spike.LocalSlot > class'UR_Players'.const.HOST_SLOT)
		class'UR_Players'.static.SendToHost(CMD_LATENCY_ANSWER, Answer);
	Count = class'UR_Players'.static.GetInt(Params);
	Spike.PlayerPings.Length = Count;
	for (Slot = 0; Slot < Count; ++Slot)
		Spike.PlayerPings[Slot] = class'UR_Players'.static.GetInt(Params);
}

//---------------------------------------------------------------------------------------
// Values
//---------------------------------------------------------------------------------------

/// A player's latency in ms, UNKNOWN if none (the host itself: none).
static function int GetPing(int Slot)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || Slot <= class'UR_Players'.const.HOST_SLOT || Slot >= Spike.PlayerPings.Length)
		return UNKNOWN;
	return Spike.PlayerPings[Slot];
}

/// "45 ms", "" if none.
static function string PingText(int Slot)
{
	local int Ping;

	Ping = GetPing(Slot);
	return Ping == UNKNOWN ? "" : Repl(default.m_strMs, "%N", string(Ping));
}

/// For a bug report: a client's own latency ("45 ms", "unknown"); on the host, every client's ("player 2: 45 ms, ...",
/// "no player").
static function string ReportText()
{
	local UR_NetSpike Spike;
	local string Text;
	local int Slot;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (class'UR_NetSpike'.static.GetRole() != "host")
		return GetPing(Spike.LocalSlot) == UNKNOWN ? "unknown" : GetPing(Spike.LocalSlot) $ " ms";
	for (Slot = class'UR_Players'.const.HOST_SLOT + 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] == class'UR_Players'.const.STATE_EMPTY)
			continue;
		Text $= (Text == "" ? "" : ", ") $ class'UR_Players'.static.SlotName(Slot) $ ": "
			$ (GetPing(Slot) == UNKNOWN ? "unknown" : GetPing(Slot) $ " ms");
	}
	return Text == "" ? "no player" : Text;
}

/// A new session (host or client): no values yet.
static function Reset()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Spike.PlayerPings.Length = 0;
	Spike.PlayerPingTimes.Length = 0;
}
