//---------------------------------------------------------------------------------------
//  FILE:    UR_HostSync.uc
//  PURPOSE: Spike step 2b. Host side, in a shared tactical mission: whenever the history has
//           grown and the ruleset is idle, send the new frames to the client (partial history).
//           The client's MP replay manager visualizes them as they arrive.
//
//           Flow control: we only send once a client said it is ready (replay started), never while
//           another one is loading, and we wait for the acknowledgements (the MP ruleset answers
//           "HistoryReceived" by itself, one per synchronized client) before sending again.
//           Several players: see UR_Players.
//---------------------------------------------------------------------------------------

class UR_HostSync extends Actor;

const SETTLE_DELAY = 0.25;   // seconds the history must stay unchanged before we send (groups a chain of states)
const ACK_TIMEOUT = 10.0;    // seconds before we stop waiting for the acknowledgements and allow a new send

var bool bAwaitingAck;       // a partial history is on its way
var int AcksExpected;        // acknowledgements still expected (one per synchronized client; they carry no sender)
var int LastSentNumStates;   // history size at the last send
var int LastSeenNumStates;   // history size at the last tick
var float SettleTime;        // time since the history last changed
var float AckWaitTime;       // time spent waiting for the acknowledgements
var int NumSends;
var bool bLoggedHold;
var bool bSummarySent;       // the host's mission summary announced to the clients (CMD_SUMMARY_SHOWN), once per mission

/// The host's mission summary just came on screen (after the end's cinematic): the clients show theirs now
/// (UR_ClientRuleset.CheckMissionEnd; measured before: shown on a fixed delay, a second before the cinematic).
function CheckSummaryShown()
{
	local array<byte> Params;

	if (bSummarySent || `PRES == none)
		return;
	if (`PRES.ScreenStack.GetFirstInstanceOf(class'UIMissionSummary') == none && `PRES.ScreenStack.GetFirstInstanceOf(class'UIChosenMissionSummary') == none)
		return;
	bSummarySent = true;
	SkipAutomaticPhoto();
	Params.Length = 0; // no parameter
	if (!`XCOMNETMANAGER.HasConnections())
		return;
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, class'UR_Players'.const.CMD_SUMMARY_SHOWN, Params);
	class'UR_Log'.static.Add("HostSync: our mission summary is shown, told the players");
}

/// The summary's automatic squad poster, taken at Continue, delayed the players' notice that we leave for the Avenger
/// (#93: measured 0.6 s): skipped, as the game does once the player made one. The summary's own poster button stays
/// (the host's photo by hand); UR_Settings.bAutoMissionPhoto brings the automatic one back.
function SkipAutomaticPhoto()
{
	local UIMissionSummary Summary;

	Summary = UIMissionSummary(`PRES.ScreenStack.GetFirstInstanceOf(class'UIMissionSummary'));
	if (Summary == none || class'UR_Settings'.default.bAutoMissionPhoto)
		return;
	Summary.bUserPhotoTaken = true;
	class'UR_Log'.static.Add("HostSync: the summary's automatic photo skipped (bAutoMissionPhoto off)");
}

/// Called when the full history has just been sent.
function OnFullHistorySent()
{
	LastSentNumStates = `XCOMHISTORY.GetNumGameStates();
	LastSeenNumStates = LastSentNumStates;
	class'UR_Log'.static.Add("HostSync: full history sent (" $ LastSentNumStates $ " frames), waiting for the players to be ready");
}

/// UR_ClientReady: the player loaded the mission and started its replay.
function OnClientReady(int Slot)
{
	class'UR_Players'.static.SetState(Slot, class'UR_Players'.const.STATE_SYNCED);
	class'UR_Players'.static.SendRoster();
	// The soldiers may have been given while it loaded (Co-op screen): a command arriving during a map load is lost.
	class'UR_Ownership'.static.SendTable();
	class'UR_UIUnitFlag'.static.RefreshAll();
	class'UR_Log'.static.Add("HostSync: " $ class'UR_Players'.static.SlotName(Slot) $ " ready, live sync (history=" $ `XCOMHISTORY.GetNumGameStates() $ " frames, "
		$ class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) $ " player(s) synchronized)");
}

function OnClientLost(int Slot)
{
	class'UR_Log'.static.Add("HostSync: " $ class'UR_Players'.static.SlotName(Slot) $ " lost after" @ NumSends @ "sends, the mission goes on");
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) == 0)
	{
		bAwaitingAck = false;
		AcksExpected = 0;
	}
}

function OnHistoryAcknowledged()
{
	if (AcksExpected > 0)
		--AcksExpected;
	if (bAwaitingAck && AcksExpected == 0)
	{
		bAwaitingAck = false;
		class'UR_Log'.static.Add("HostSync: send #" $ NumSends $ " acknowledged after" @ int(AckWaitTime * 1000.0) @ "ms");
	}
}

/// More connections than connected players (#116: two for one player after a mission, the frames sent then were
/// lost): logged with each connection's state, once per change, to find where the extra one comes from.
function CheckConnections()
{
	local UR_NetSpike Spike;
	local int Slot, NumPlayers, NumExtra;

	Spike = class'UR_Players'.static.GetSpike();
	for (Slot = class'UR_Players'.const.HOST_SLOT + 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (class'UR_Latency'.static.IsConnected(Slot))
			++NumPlayers;
	}
	NumExtra = Max(0, `XCOMNETMANAGER.Connections.Length - NumPlayers);
	if (NumExtra == Spike.ExtraConnectionsLogged)
		return;
	Spike.ExtraConnectionsLogged = NumExtra;
	class'UR_Log'.static.Add("HostSync: " $ `XCOMNETMANAGER.Connections.Length $ " connection(s) for " $ NumPlayers $ " connected player(s)"
		$ (NumExtra > 0 ? ", " $ NumExtra $ " extra" : ", none extra any more"));
	if (NumExtra > 0)
		Spike.LogStatus();
}

event Tick(float DeltaTime)
{
	local int NumStates, QueuedBefore;

	super.Tick(DeltaTime);

	CheckSummaryShown();
	class'UR_Effect_Suppression'.static.SyncDescriptionValue(); // (audit S3: the description's suppression penalty)
	class'UR_Players'.static.UpdatePresence();
	CheckConnections();
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) == 0 || !`XCOMNETMANAGER.HasConnections())
		return;
	// A player is loading the mission: hold the frames (its map is built from the full history it received; the
	// frames sent from now on are visualized once its replay runs). The others see them when it is ready.
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING) > 0)
	{
		if (!bLoggedHold)
			class'UR_Log'.static.Add("HostSync: a player is loading the mission, live sync on hold");
		bLoggedHold = true;
		return;
	}
	bLoggedHold = false;

	if (bAwaitingAck)
	{
		AckWaitTime += DeltaTime;
		if (AckWaitTime < ACK_TIMEOUT)
			return;
		class'UR_Log'.static.Add("HostSync: " $ AcksExpected $ " acknowledgement(s) missing after" @ int(ACK_TIMEOUT) $ "s, allowing a new send"
			$ " (the player behind joins again by itself: UR_Latency.CheckStall)");
		class'UR_Players'.static.GetSpike().LogStatus(); // (#116: which connection stopped answering)
		bAwaitingAck = false;
		AcksExpected = 0;
	}

	NumStates = `XCOMHISTORY.GetNumGameStates();
	if (NumStates != LastSeenNumStates)
	{
		LastSeenNumStates = NumStates;
		SettleTime = 0.0;
		return;
	}
	SettleTime += DeltaTime;

	if (NumStates <= LastSentNumStates || SettleTime < SETTLE_DELAY)
		return;
	if (`TACTICALRULES == none || `TACTICALRULES.BuildingLatentGameState)
		return; // a game state is being built on another thread

	// Work item 2: units that joined the squad get an owner; the table goes before the frames that show them.
	if (class'UR_Ownership'.static.AssignNewUnits())
	{
		class'UR_Ownership'.static.SendTable();
		class'UR_UIUnitFlag'.static.RefreshAll();
	}

	++NumSends;
	class'UR_Log'.static.Add("HostSync: send #" $ NumSends $ ": frames" @ LastSentNumStates @ "->" @ NumStates
		@ "(" $ (NumStates - LastSentNumStates) $ " new), ruleset state=" $ `TACTICALRULES.GetStateName()
		$ ", network manager: " $ `XCOMNETMANAGER.ContextHistory.Length $ " contexts, " $ `XCOMNETMANAGER.InGameData.Length $ " in, "
		$ `XCOMNETMANAGER.OutGameData.Length $ " out");
	QueuedBefore = `XCOMNETMANAGER.OutGameData.Length;
	`XCOMNETMANAGER.SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
	// A big partial history (campaign) is paced like the full one (UR_HistorySender); a small one goes at once.
	if (`XCOMNETMANAGER.OutGameData.Length - QueuedBefore > class'UR_HistorySender'.const.MAX_QUEUED || class'UR_NetSpike'.static.GetOrSpawnHistorySender().IsSending())
		class'UR_NetSpike'.static.GetOrSpawnHistorySender().TakeOver(QueuedBefore);
	else
		class'UR_NetSpike'.static.GetOrSpawnHistorySender().Keep(QueuedBefore);
	class'UR_Players'.static.GetSpike().OnHistorySent(false);
	LastSentNumStates = NumStates;
	bAwaitingAck = true;
	AcksExpected = class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED);
	AckWaitTime = 0.0;
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // keep syncing even while the game is paused (menus)
}
