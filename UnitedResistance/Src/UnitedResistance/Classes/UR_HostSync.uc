//---------------------------------------------------------------------------------------
//  FILE:    UR_HostSync.uc
//  PURPOSE: Spike step 2b. Host side, in a shared tactical mission: whenever the history has
//           grown and the ruleset is idle, send the new frames to the client (partial history).
//           The client's MP replay manager visualizes them as they arrive.
//
//           Flow control: we only send once the client said it is ready (replay started), and
//           we wait for its acknowledgement (the MP ruleset answers "HistoryReceived" by itself)
//           before sending again.
//---------------------------------------------------------------------------------------

class UR_HostSync extends Actor;

const SETTLE_DELAY = 0.25;   // seconds the history must stay unchanged before we send (groups a chain of states)
const ACK_TIMEOUT = 10.0;    // seconds before we stop waiting for an acknowledgement and allow a new send
const RESHARE_DELAY = 3.0;   // seconds a client must be connected before the mission is shared again

var float ReconnectedTime;   // the partner left and a client is connected again since that long

var bool bClientReady;       // the client loaded the mission and started its replay
var bool bAwaitingAck;       // a partial history is on its way
var int LastSentNumStates;   // history size at the last send
var int LastSeenNumStates;   // history size at the last tick
var float SettleTime;        // time since the history last changed
var float AckWaitTime;       // time spent waiting for the acknowledgement
var int NumSends;

/// Called when the full history has just been sent to the client.
function OnFullHistorySent()
{
	LastSentNumStates = `XCOMHISTORY.GetNumGameStates();
	LastSeenNumStates = LastSentNumStates;
	bClientReady = false;
	bAwaitingAck = false;
	`log("HostSync: full history sent (" $ LastSentNumStates $ " frames), waiting for the client to be ready",, 'UnitedResistance');
}

function OnClientReady()
{
	bClientReady = true;
	`log("HostSync: client ready, live sync started (history=" $ `XCOMHISTORY.GetNumGameStates() $ " frames)",, 'UnitedResistance');
}

function OnClientLost()
{
	if (bClientReady)
		`log("HostSync: client lost after" @ NumSends @ "sends, live sync stopped, the mission goes on solo",, 'UnitedResistance');
	bClientReady = false;
	bAwaitingAck = false;
}

function OnHistoryAcknowledged()
{
	if (bAwaitingAck)
	{
		bAwaitingAck = false;
		`log("HostSync: client acknowledged send #" $ NumSends $ " after" @ int(AckWaitTime * 1000.0) @ "ms",, 'UnitedResistance');
	}
}

event Tick(float DeltaTime)
{
	local int NumStates;

	super.Tick(DeltaTime);

	if (CheckReconnection(DeltaTime))
		return;
	if (!bClientReady || !`XCOMNETMANAGER.HasConnections())
		return;

	if (bAwaitingAck)
	{
		AckWaitTime += DeltaTime;
		if (AckWaitTime < ACK_TIMEOUT)
			return;
		`log("HostSync: no acknowledgement after" @ int(ACK_TIMEOUT) $ "s, allowing a new send",, 'UnitedResistance');
		bAwaitingAck = false;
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
	`log("HostSync: send #" $ NumSends $ ": frames" @ LastSentNumStates @ "->" @ NumStates
		@ "(" $ (NumStates - LastSentNumStates) $ " new), ruleset state=" $ `TACTICALRULES.GetStateName(),, 'UnitedResistance');
	`XCOMNETMANAGER.SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
	LastSentNumStates = NumStates;
	bAwaitingAck = true;
	AckWaitTime = 0.0;
}

/// Disconnection: once the partner left (UR_NetSpike.bPartnerAway) and a client is connected again, share
/// the mission again during the XCOM turn, keeping the soldiers' split. Returns true if it shared now.
function bool CheckReconnection(float DeltaTime)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || !Spike.bPartnerAway || `XCOMNETMANAGER.Connections.Length == 0)
	{
		ReconnectedTime = 0;
		return false;
	}
	ReconnectedTime += DeltaTime;
	if (ReconnectedTime < RESHARE_DELAY || `TACTICALRULES == none || `TACTICALRULES.BuildingLatentGameState
		|| `TACTICALRULES.GetStateName() != 'TurnPhase_UnitActions')
		return false;
	`log("HostSync: a client is connected again (" $ `XCOMNETMANAGER.Connections.Length $ " connections), sharing the mission again",, 'UnitedResistance');
	ReconnectedTime = 0;
	Spike.ShareMission(true);
	return true;
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // keep syncing even while the game is paused (menus)
}
