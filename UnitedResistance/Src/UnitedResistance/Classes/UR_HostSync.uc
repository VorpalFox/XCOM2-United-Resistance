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
const RESHARE_DELAY = 3.0;   // seconds after a player came back before the mission is shared again

var bool bAwaitingAck;       // a partial history is on its way
var int AcksExpected;        // acknowledgements still expected (one per synchronized client; they carry no sender)
var int LastSentNumStates;   // history size at the last send
var int LastSeenNumStates;   // history size at the last tick
var float SettleTime;        // time since the history last changed
var float AckWaitTime;       // time spent waiting for the acknowledgements
var int NumSends;
var float ReturningTime;     // a player came back (UR_Players.STATE_RETURNING) since that long
var bool bLoggedHold;

/// Called when the full history has just been sent.
function OnFullHistorySent()
{
	LastSentNumStates = `XCOMHISTORY.GetNumGameStates();
	LastSeenNumStates = LastSentNumStates;
	`log("HostSync: full history sent (" $ LastSentNumStates $ " frames), waiting for the players to be ready",, 'UnitedResistance');
}

/// UR_ClientReady: the player loaded the mission and started its replay.
function OnClientReady(int Slot)
{
	class'UR_Players'.static.SetState(Slot, class'UR_Players'.const.STATE_SYNCED);
	class'UR_Players'.static.SendRoster();
	class'UR_UIUnitFlag'.static.RefreshAll();
	`log("HostSync: " $ class'UR_Players'.static.SlotName(Slot) $ " ready, live sync (history=" $ `XCOMHISTORY.GetNumGameStates() $ " frames, "
		$ class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) $ " player(s) synchronized)",, 'UnitedResistance');
}

function OnClientLost(int Slot)
{
	`log("HostSync: " $ class'UR_Players'.static.SlotName(Slot) $ " lost after" @ NumSends @ "sends, the mission goes on",, 'UnitedResistance');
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
		`log("HostSync: send #" $ NumSends $ " acknowledged after" @ int(AckWaitTime * 1000.0) @ "ms",, 'UnitedResistance');
	}
}

event Tick(float DeltaTime)
{
	local int NumStates;

	super.Tick(DeltaTime);

	class'UR_Players'.static.UpdatePresence();
	if (CheckReconnection(DeltaTime))
		return;
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) == 0 || !`XCOMNETMANAGER.HasConnections())
		return;
	// A player is loading the mission: hold the frames (its map is built from the full history it received; the
	// frames sent from now on are visualized once its replay runs). The others see them when it is ready.
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOADING) > 0)
	{
		if (!bLoggedHold)
			`log("HostSync: a player is loading the mission, live sync on hold",, 'UnitedResistance');
		bLoggedHold = true;
		return;
	}
	bLoggedHold = false;

	if (bAwaitingAck)
	{
		AckWaitTime += DeltaTime;
		if (AckWaitTime < ACK_TIMEOUT)
			return;
		`log("HostSync: " $ AcksExpected $ " acknowledgement(s) missing after" @ int(ACK_TIMEOUT) $ "s, allowing a new send",, 'UnitedResistance');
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
	`log("HostSync: send #" $ NumSends $ ": frames" @ LastSentNumStates @ "->" @ NumStates
		@ "(" $ (NumStates - LastSentNumStates) $ " new), ruleset state=" $ `TACTICALRULES.GetStateName(),, 'UnitedResistance');
	`XCOMNETMANAGER.SendPartialHistory(`XCOMHISTORY, `XEVENTMGR);
	LastSentNumStates = NumStates;
	bAwaitingAck = true;
	AcksExpected = class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED);
	AckWaitTime = 0.0;
}

/// Reconnection: a known player said hello again (UR_Players.OnHello, STATE_RETURNING): share the mission
/// again during the XCOM turn, keeping the soldiers' split. Returns true if it shared now.
function bool CheckReconnection(float DeltaTime)
{
	if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_RETURNING) == 0)
	{
		ReturningTime = 0;
		return false;
	}
	ReturningTime += DeltaTime;
	if (ReturningTime < RESHARE_DELAY || `TACTICALRULES == none || `TACTICALRULES.BuildingLatentGameState
		|| `TACTICALRULES.GetStateName() != 'TurnPhase_UnitActions')
		return false;
	`log("HostSync: player(s) back, sharing the mission again",, 'UnitedResistance');
	ReturningTime = 0;
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ShareMission(true);
	return true;
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // keep syncing even while the game is paused (menus)
}
