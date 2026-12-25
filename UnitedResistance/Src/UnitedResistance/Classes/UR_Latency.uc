//---------------------------------------------------------------------------------------
//  FILE:    UR_Latency.uc
//  PURPOSE: Each player's latency (round trip to the host), shown in the players' lists (UR_Players.RosterLines) and
//           sent with a bug report (UR_BugReport.Summary).
//           The host measures it: every INTERVAL it sends CMD_LATENCY to everybody, each client answers at once
//           (CMD_LATENCY_ANSWER, the same id), the time between the two is that player's latency. The same command
//           carries the latest values, so every client knows everyone's. A player who stops answering for
//           STALE_DELAY has no value any more (shown as none). Measured on the game's frames (both sides): what the
//           players feel, not a network tool's ping.
//           The measure also carries the frames the host sent in the shared mission (UR_HostSync): a synchronized
//           client that stays behind them for STALL_DELAY joins the host again (#116, #118: the frames sent to it
//           were lost, its replay waits for them forever while the host goes on).
//           A synchronized client that gets no measure for SILENCE_DELAY joins again too: the host closed its
//           connection (an overflow while it loaded the map, playtest 3.3) and the game did not tell this side.
//           On the host's Avenger, AVENGER_SILENCE_DELAY: back to the main menu to join again (playtest of 2026-12-19:
//           the connection died silently while a movie held both games, the client noticed only 8 minutes later); once the
//           mission left, DEPARTURE_SILENCE_DELAY (the final mission's movie holds only the host's game).
//---------------------------------------------------------------------------------------

class UR_Latency extends Object;

const INTERVAL = 2.0;      // seconds between two measures
const STALE_DELAY = 8.0;   // seconds without an answer before a player's value is dropped
const KEPT_SENDS = 16;     // the last measures' send times kept (a late answer still counts)
const UNKNOWN = -1;
const STALL_DELAY = 20.0;  // seconds a synchronized client may stay behind the frames sent before it joins again
const SILENCE_DELAY = 30.0; // seconds a synchronized client may go without a measure before it joins again
const AVENGER_SILENCE_DELAY = 30.0; // the same on the host's Avenger (measures every INTERVAL there too)
const DEPARTURE_SILENCE_DELAY = 180.0; // there once the mission left (UR_PostMission.STAGE_DEPARTURE): the final mission's
                                       // movie holds the host's game 100 s (measured), the client is not held
const OWN_FREEZE = 5.0;    // seconds between two of our frames: our own game was held (a movie), not the host silent

const CMD_LATENCY = "UR_Latency";              // H -> C (all): int measure id, int count, then int ms per slot (UNKNOWN: none),
                                               //   int frames sent in the shared mission (0: none)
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
	class'UR_Players'.static.AddInt(FramesSent(), Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_LATENCY, Params);
}

/// Host: the frames sent to the synchronized players of the shared mission (UR_HostSync), or to those on the Avenger.
/// Also 0 while a player loads the mission (live sync on hold) or a history is still on its way (paced): the
/// players may be behind for a while then, not lost.
static function int FramesSent()
{
	local UR_HostSync HostSync;
	local UR_HistorySender Sender;

	HostSync = class'UR_NetSpike'.static.FindHostSync();
	Sender = class'UR_NetSpike'.static.FindHistorySender();
	if (HostSync == none && `TACTICALRULES == none && (Sender == none || !Sender.IsSending()))
		return class'UR_Players'.static.GetSpike().StrategySentStates;
	if (HostSync == none || class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING) > 0
		|| (Sender != none && Sender.IsSending()))
		return 0;
	return HostSync.LastSentNumStates;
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
	Spike.OnLatencyAnswer(Slot);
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
	Spike.LastMeasureTime = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	Spike.PlayerPings.Length = Count;
	for (Slot = 0; Slot < Count; ++Slot)
		Spike.PlayerPings[Slot] = class'UR_Players'.static.GetInt(Params);
	class'UR_HistoryReceiver'.static.Ensure();
	CheckStall(Spike, class'UR_Players'.static.GetInt(Params));
}

/// Client, at each measure: still behind the frames the host had sent STALL_DELAY ago? They were lost: join again
/// (UR_NetSpike.RejoinStalled; the host shares the mission again with the full history).
/// The goal is kept until reached (the host goes on sending meanwhile: a moving goal would never be reached).
static function CheckStall(UR_NetSpike Spike, int HostFrames)
{
	local int OurFrames;
	local float Now;

	if ((!IsSynchronized(Spike) && !IsOnOpenAvenger(Spike)) || HostFrames <= 0)
	{
		Spike.StallGoalFrames = 0;
		return;
	}
	OurFrames = `XCOMHISTORY.GetNumGameStates();
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (Spike.StallGoalFrames > 0 && OurFrames >= Spike.StallGoalFrames)
		Spike.StallGoalFrames = 0; // reached
	if (Spike.StallGoalFrames == 0 || Now < Spike.StallSince) // (a new map: its clock restarts)
	{
		Spike.StallGoalFrames = 0;
		if (OurFrames >= HostFrames)
			return;
		Spike.StallGoalFrames = HostFrames;
		Spike.StallSince = Now;
		return;
	}
	if (Now - Spike.StallSince < STALL_DELAY)
		return;
	class'UR_Log'.static.Add("Latency: still " $ OurFrames $ " frames, the host had sent " $ Spike.StallGoalFrames
		$ " " $ int(Now - Spike.StallSince) $ " s ago (now " $ HostFrames $ "): frames lost, joining again");
	Spike.StallGoalFrames = 0;
	Spike.RejoinAfterGap();
}

/// Client, regularly in a mission (UR_TurnStatusListener): no measure from the host for SILENCE_DELAY while synchronized?
/// Its side of the connection is gone: join again (UR_NetSpike.RejoinStalled). The wait starts once synchronized.
static function CheckHostSilence()
{
	local UR_NetSpike Spike;
	local float Now;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || class'UR_NetSpike'.static.GetRole() != "client")
		return;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (!IsSynchronized(Spike) || Now < Spike.LastMeasureTime) // (a new map: its clock restarts)
	{
		Spike.LastMeasureTime = Now;
		return;
	}
	if (Now - Spike.LastMeasureTime < SILENCE_DELAY)
		return;
	class'UR_Log'.static.Add("Latency: no measure from the host for " $ int(Now - Spike.LastMeasureTime) $ " s: connection lost, joining again");
	Spike.LastMeasureTime = Now;
	Spike.RejoinStalled();
}

/// Client on the host's Avenger, at each of its frames (UR_StrategyMarker): no measure from the host for
/// AVENGER_SILENCE_DELAY? The connection is dead though the game did not say so: back to the main menu, join again
/// (UR_NetSpike.OnHostSilentOnAvenger). The wait starts on the Avenger (its map's clock).
static function CheckHostSilenceOnAvenger()
{
	local UR_NetSpike Spike;
	local float Now;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || !Spike.bIsStrategyClient || class'UR_NetSpike'.static.GetRole() != "client")
		return;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	if (Spike.bRejoinPending || Now < Spike.LastMeasureTime || Spike.LastMeasureTime <= 0
		|| Now - Spike.LastSilenceCheckTime > OWN_FREEZE || Now < Spike.LastSilenceCheckTime)
	{
		Spike.LastSilenceCheckTime = Now;
		Spike.LastMeasureTime = Now; // (a new map: its clock restarts)
		return;
	}
	Spike.LastSilenceCheckTime = Now;
	if (Now - Spike.LastMeasureTime < (Spike.ClientPostMissionTarget == class'UR_PostMission'.const.STAGE_DEPARTURE ? DEPARTURE_SILENCE_DELAY : AVENGER_SILENCE_DELAY))
		return;
	class'UR_Log'.static.Add("Latency: no measure from the host on its Avenger for " $ int(Now - Spike.LastMeasureTime) $ " s: connection lost");
	Spike.LastMeasureTime = Now;
	Spike.OnHostSilentOnAvenger();
}

/// Client: on the host's Avenger, its changes coming (not once the mission left: the host's history is the mission's then).
static function bool IsOnOpenAvenger(UR_NetSpike Spike)
{
	return Spike.bIsStrategyClient && !Spike.bRejoinPending && `TACTICALRULES == none && UR_StrategyClientRuleset(`XCOMGAME.GameRuleset) != none
		&& Spike.ClientPostMissionTarget != class'UR_PostMission'.const.STAGE_DEPARTURE;
}

/// Client: in the shared mission, replay running (UR_NetSpike.StartClientReplay), mission not over.
static function bool IsSynchronized(UR_NetSpike Spike)
{
	local UR_ClientRuleset Ruleset;

	Ruleset = UR_ClientRuleset(`TACTICALRULES);
	return Ruleset != none && Ruleset.bInteractive && !Ruleset.bMissionEndSeen
		&& Spike.bIsSharedMissionClient && !Spike.bMissionEnded && !Spike.bRejoinPending;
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
