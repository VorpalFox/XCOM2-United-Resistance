//---------------------------------------------------------------------------------------
//  FILE:    UR_HistorySender.uc
//  PURPOSE: Host: paces a full history send (UR_NetSpike.SendHistoryThrottled). The game's SendHistory puts every
//           piece of the history (608 bytes each, eGDT_History) in the network manager's OutGameData queue at once
//           and the native code hands them to the network without flow control: 12 000 pieces (a campaign's history)
//           were lost but for 51 (measured). TakeOver moves the history pieces out of the queue; Tick gives them back
//           little by little. The partial histories (eGDT_HistoryDelta, UR_HostSync) go the same way when they are
//           big: in a campaign the one after a victory was 929 KB (1 500 pieces) and overflowed too. One per map, dies
//           with it.
//
//           How fast (2.0, issue #6). Version 1 gave the pieces at a fixed 300 KB/s: a campaign's history (7 300
//           pieces, 4.4 MB) took 14 s (measured), whatever the link. Now the clients acknowledge what they received
//           (UR_HistoryReceiver counts the pieces in its InGameData and answers UR_XferAck) and the host keeps at most
//           AckWindow pieces given but not acknowledged. The losses most likely came from too much data in flight at
//           once (not measured: Unreal 3 keeps at most 256 reliable bunches in flight per channel, and version 1 never
//           lost anything with 64 pieces queued). A window well under that does not overflow, at any speed: the
//           transfer goes as fast as the link and the two games' frames allow. Version 1's pace comes on top of the window, so that slow
//           acknowledgements never make it slower than version 1 (GivePieces).
//
//           A transfer is one series of pieces (BunchOffset 0 to TotalBunches - 1). They go one at a time: the next one
//           starts once every client has the previous one, so that the windows of two transfers never add up. Before
//           giving a transfer, the host tells the clients its size (UR_XferStart): they know which pieces to count.
//
//           When the acknowledgements do not come (a client loading a map loses the commands, a client of an older
//           version, an unknown case), the transfer goes on at 300 KB/s, the pace of version 1: never worse than before.
//           Small transfers (AckWindow pieces or fewer) go at once, without waiting: the window holds them.
//
//           Settings: XComGame.ini, [UnitedResistance.UR_HistorySender] (a change needs no build, only a restart).
//---------------------------------------------------------------------------------------

class UR_HistorySender extends Actor config(Game);

const CMD_XFER_START = "UR_XferStart"; // H -> C (all): int transfer id, int pieces, int kind (0 full history, 1 partial)
const CMD_XFER_ACK = "UR_XferAck";     // C -> H: int transfer id, int pieces received, int 1 once the whole transfer is in

const BYTES_PER_SECOND = 300000.0; // the pace without acknowledgements (version 1): about 14 s for a campaign's history
const MAX_QUEUED = 64;            // pieces in the game's queue at most, at that pace (also: "big" partial history for UR_HostSync)
const DEFAULT_ACK_WINDOW = 128;   // pieces given and not yet acknowledged, at most (78 KB): see AckWindow
const MAX_IN_FLIGHT = 240;        // with version 1's pace on top of the window: never more unacknowledged (under 256)
const FIRST_ACK_TIMEOUT = 2.0;    // seconds without any acknowledgement at the start of a transfer: go on at BYTES_PER_SECOND
const STALL_TIMEOUT = 3.0;        // seconds without progress, the window full or everything given: go on without the acknowledgements
const MISSING_GRACE = 1.0;        // seconds a connected client may stay silent before the window stops waiting for it
const COMPACT_EVERY = 512;        // pieces given before the given ones are removed from Pending (see PendingHead)

var config int AckWindow;          // 0: DEFAULT_ACK_WINDOW; -1: no acknowledgements, version 1's fixed pace
var config int MaxBytesPerSecond;  // a ceiling with the acknowledgements, 0: none

var array<XComGameStateNetworkManager.PendingGameData> Pending; // pieces taken out of the queue, in order
var array<byte> PendingShared;      // per piece: 1 if its transfer goes to every connection (one series for all), 0 one per connection
var int PendingHead;                // the next piece to give in Pending: the given ones are removed every COMPACT_EVERY
                                    // pieces, not one by one (each removal shifts the rest: 12 000 pieces for a campaign)
var float Budget;                   // bytes allowed now at BYTES_PER_SECOND (beyond the window, or without acknowledgements)
var float CeilingBudget;            // bytes allowed now under MaxBytesPerSecond
var float StartTime, LastLogTime;
var int TotalPieces, GivenPieces;

// The transfer being given
var bool bInTransfer;
var int XferId;                     // its id (UR_XferStart, UR_XferAck), counts up
var int XferTotal, XferGiven, XferAcked, XferBytes;
var bool bXferShared;               // every connection gets these pieces (else: one connection, one series each)
var bool bXferPaced;                // no acknowledgements for it: BYTES_PER_SECOND
var bool bXferTracked;              // bigger than the window: wait for the clients' acknowledgements
var float XferStartTime, XferProgressTime;
var int XferExpected;               // clients expected to acknowledge (connections when it started)

// The clients' acknowledgements, by slot
var array<int> AckXfer, AckCount;
var array<byte> AckDone;

var int NumTransfers, NumPacedTransfers; // (automated test)
var float LastTransferSeconds;      // (automated test) the last tracked transfer, from its start to every client having it

/// Right after SendHistory (or a big SendPartialHistory): take the history pieces out of the game's queue (the others
/// stay). QueuedBefore: the queue's length before that send; those pieces (given back already, in order) stay too.
function TakeOver(int QueuedBefore)
{
	local XComGameStateNetworkManager NetMgr;
	local array<XComGameStateNetworkManager.PendingGameData> Kept;
	local int Idx, Start, Taken, Series, FirstNew;
	local byte Shared;

	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	FirstNew = Pending.Length;
	Start = Min(QueuedBefore, NetMgr.OutGameData.Length);
	// The pieces after Start are moved out, the others kept in order; then one removal instead of one per piece
	// (2.0 #72: about 12 000 removals for a campaign's history, each one shifting the rest of the queue).
	for (Idx = Start; Idx < NetMgr.OutGameData.Length; ++Idx)
	{
		if ((NetMgr.OutGameData[Idx].GameDataType == eGDT_History || NetMgr.OutGameData[Idx].GameDataType == eGDT_HistoryDelta)
			&& NetMgr.OutGameData[Idx].PendingState == ePDS_NotHandled)
		{
			if (NetMgr.OutGameData[Idx].BunchOffset == 0)
				++Series;
			Pending.AddItem(NetMgr.OutGameData[Idx]);
			++Taken;
		}
		else
		{
			Kept.AddItem(NetMgr.OutGameData[Idx]);
		}
	}
	if (Taken > 0)
	{
		NetMgr.OutGameData.Remove(Start, NetMgr.OutGameData.Length - Start);
		for (Idx = 0; Idx < Kept.Length; ++Idx)
			NetMgr.OutGameData.AddItem(Kept[Idx]);
	}
	// One send makes one series for every connection, or one series per connection: the native code is not readable.
	// Several series from one send mean one per connection; the clients' acknowledgements are read accordingly.
	Shared = Series <= 1 ? 1 : 0;
	for (Idx = FirstNew; Idx < Pending.Length; ++Idx)
		PendingShared.AddItem(Shared);
	if (TotalPieces == GivenPieces && !bInTransfer)
	{
		StartTime = WorldInfo.RealTimeSeconds;
		Budget = 0;
	}
	TotalPieces += Taken;
	if (Taken > 0 && class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike() != none)
		class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bHistorySenderBusy = true; // (HostStrategyTick, #86)
	class'UR_Log'.static.Add("HistorySender: " $ Taken $ " history pieces taken over in " $ Series $ " series (" $ NumWaiting() $ " waiting), "
		$ (UseAcks() ? "acknowledged window of " $ GetWindow() $ " pieces" : "sending at " $ int(BYTES_PER_SECOND / 1000) $ " KB/s"));
}

/// Pieces taken over and not given yet.
function int NumWaiting()
{
	return Pending.Length - PendingHead;
}

function bool UseAcks()
{
	return AckWindow >= 0;
}

function int GetWindow()
{
	return AckWindow > 0 ? AckWindow : DEFAULT_ACK_WINDOW;
}

event Tick(float DeltaTime)
{
	local XComGameStateNetworkManager NetMgr;

	super.Tick(DeltaTime);
	if (NumWaiting() == 0 && !bInTransfer)
		return;
	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	if (!NetMgr.HasConnections())
	{
		class'UR_Log'.static.Add("HistorySender: no connection any more, " $ NumWaiting() $ " pieces dropped");
		Pending.Length = 0;
		PendingShared.Length = 0;
		PendingHead = 0;
		bInTransfer = false;
		GivenPieces = TotalPieces;
		return;
	}
	if (bInTransfer)
		UpdateTransfer();
	if (!bInTransfer && NumWaiting() > 0)
		StartTransfer();
	if (bInTransfer)
		GivePieces(DeltaTime);

	if (NumWaiting() > 0 && WorldInfo.RealTimeSeconds - LastLogTime > 5)
	{
		LastLogTime = WorldInfo.RealTimeSeconds;
		class'UR_Log'.static.Add("HistorySender: " $ GivenPieces $ "/" $ TotalPieces $ " pieces given (transfer #" $ XferId $ ": " $ XferGiven $ " given, "
			$ XferAcked $ " acknowledged" $ (bXferPaced ? ", fixed pace" : "") $ ")");
	}
}

/// The next series of pieces becomes the transfer: the clients are told what to count.
function StartTransfer()
{
	local array<byte> Params;
	local int Idx;

	++XferId;
	++NumTransfers;
	bInTransfer = true;
	// The series runs up to the next piece that starts one (BunchOffset 0).
	XferTotal = 1;
	while (XferTotal < NumWaiting() && Pending[PendingHead + XferTotal].BunchOffset != 0)
		++XferTotal;
	XferGiven = 0;
	XferAcked = 0;
	XferBytes = 0;
	bXferShared = PendingShared[PendingHead] == 1;
	// A series cut in the middle (should not happen: TakeOver takes whole sends) is not counted: fixed pace.
	bXferPaced = !UseAcks() || Pending[PendingHead].BunchOffset != 0 || XferTotal != Pending[PendingHead].TotalBunches;
	bXferTracked = !bXferPaced && XferTotal > GetWindow();
	XferStartTime = WorldInfo.RealTimeSeconds;
	XferProgressTime = XferStartTime;
	XferExpected = class'UR_NetSpike'.static.GetNetMgr().Connections.Length;
	Budget = 0;
	CeilingBudget = 0;
	AckXfer.Length = class'UR_Players'.const.MAX_PLAYERS;
	AckCount.Length = class'UR_Players'.const.MAX_PLAYERS;
	AckDone.Length = class'UR_Players'.const.MAX_PLAYERS;
	for (Idx = 0; Idx < AckXfer.Length; ++Idx)
	{
		AckXfer[Idx] = 0;
		AckCount[Idx] = 0;
		AckDone[Idx] = 0;
	}
	if (bXferTracked)
	{
		class'UR_Players'.static.AddInt(XferId, Params);
		class'UR_Players'.static.AddInt(XferTotal, Params);
		class'UR_Players'.static.AddInt(Pending[PendingHead].GameDataType == eGDT_History ? 0 : 1, Params);
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_XFER_START, Params);
	}
	else if (bXferPaced)
	{
		++NumPacedTransfers;
	}
	if (XferTotal > MAX_QUEUED)
		class'UR_Log'.static.Add("HistorySender: transfer #" $ XferId $ ": " $ XferTotal $ " pieces, " $ (bXferShared ? "one series for every connection" : "one series per connection")
			$ ", " $ XferExpected $ " connection(s), " $ (bXferTracked ? "acknowledged" : (bXferPaced ? "fixed pace" : "at once")));
}

/// Host: a client's UR_XferAck (UR_NetSpike.OnRemoteCommand), its slot already read.
function OnAckParams(int Slot, array<byte> Params)
{
	local int Id, Count, Done;

	Id = class'UR_Players'.static.GetInt(Params);
	Count = class'UR_Players'.static.GetInt(Params);
	Done = class'UR_Players'.static.GetInt(Params);
	OnAck(Slot, Id, Count, Done == 1);
}

function OnAck(int Slot, int Id, int Count, bool bDone)
{
	if (Slot <= 0 || Slot >= class'UR_Players'.const.MAX_PLAYERS || AckXfer.Length <= Slot)
		return;
	if (Id != XferId || !bInTransfer)
		return; // a late one, of a transfer already over
	AckXfer[Slot] = Id;
	AckCount[Slot] = Min(Count, XferTotal);
	AckDone[Slot] = bDone ? 1 : 0;
}

/// What the clients acknowledged of the transfer; ends it once every client has it.
function UpdateTransfer()
{
	local int Slot, Reporting, DoneCount, MinCount, MaxCount, Acked;
	local float Now;
	local bool bAllIn;

	Now = WorldInfo.RealTimeSeconds;
	if (!bXferTracked)
	{
		// Small, or without acknowledgements: over once everything is given (as in version 1).
		if (XferGiven >= XferTotal)
			EndTransfer(false);
		return;
	}
	MinCount = XferTotal;
	for (Slot = 1; Slot < AckXfer.Length; ++Slot)
	{
		if (AckXfer[Slot] != XferId)
			continue;
		++Reporting;
		if (AckDone[Slot] == 1)
		{
			++DoneCount;
			MaxCount = XferTotal;
			continue;
		}
		MinCount = Min(MinCount, AckCount[Slot]);
		MaxCount = Max(MaxCount, AckCount[Slot]);
	}
	if (Reporting == 0)
	{
		Acked = 0;
		bAllIn = false;
	}
	else if (bXferShared)
	{
		// Every client gets these pieces: follow the slowest. A connected client that has not answered yet may be
		// receiving them too: wait for it a little (MISSING_GRACE), then not any more (no slot yet, older version).
		Acked = MinCount;
		if (Reporting < XferExpected && Now - XferStartTime < MISSING_GRACE)
			Acked = 0;
		bAllIn = DoneCount == Reporting && (Reporting >= XferExpected || Now - XferStartTime >= MISSING_GRACE);
	}
	else
	{
		// One series per connection: only the client of this one counts pieces.
		Acked = MaxCount;
		bAllIn = DoneCount > 0;
	}
	if (Acked > XferAcked)
	{
		XferAcked = Acked;
		XferProgressTime = Now;
	}
	if (bAllIn && XferGiven >= XferTotal)
	{
		EndTransfer(true);
		return;
	}
	if (bXferPaced)
	{
		if (XferGiven >= XferTotal)
			EndTransfer(false);
		return;
	}
	if (Reporting == 0 && XferGiven > 0 && Now - XferStartTime > FIRST_ACK_TIMEOUT)
	{
		class'UR_Log'.static.Add("HistorySender: transfer #" $ XferId $ ": no acknowledgement after " $ int(FIRST_ACK_TIMEOUT) $ " s, going on at " $ int(BYTES_PER_SECOND / 1000) $ " KB/s");
		SwitchToPaced();
	}
	else if (Now - XferProgressTime > STALL_TIMEOUT && (XferGiven >= XferTotal || XferGiven - XferAcked >= GetWindow()))
	{
		class'UR_Log'.static.Add("HistorySender: transfer #" $ XferId $ ": no progress for " $ int(STALL_TIMEOUT) $ " s (" $ XferAcked $ "/" $ XferTotal
			$ " acknowledged, " $ Reporting $ " client(s) answering, " $ DoneCount $ " done), going on without the acknowledgements");
		if (XferGiven >= XferTotal)
			EndTransfer(false);
		else
			SwitchToPaced();
	}
}

function SwitchToPaced()
{
	bXferPaced = true;
	++NumPacedTransfers;
	Budget = 0;
}

function EndTransfer(bool bAcknowledged)
{
	local float Seconds;
	local string Summary;
	local UR_AutoTest AutoTest;

	bInTransfer = false;
	Seconds = WorldInfo.RealTimeSeconds - XferStartTime;
	if (bXferTracked)
		LastTransferSeconds = Seconds;
	if (XferTotal > MAX_QUEUED)
	{
		Summary = "transfer #" $ XferId $ " (" $ XferTotal $ " pieces, " $ XferBytes / 1024 $ " KB) "
			$ (bAcknowledged ? "received by every client" : "given to the network") $ " in " $ Left(string(Seconds), InStr(string(Seconds), ".") + 3) $ " s"
			$ (Seconds > 0.01 ? " (" $ int(XferBytes / 1024 / Seconds) $ " KB/s)" : "") $ (bXferPaced ? ", fixed pace" : "");
		class'UR_Log'.static.Add("HistorySender: " $ Summary);
		// (automated test) the time of each big transfer in the results, to compare the settings (2.0, issue #6)
		AutoTest = class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest();
		if (AutoTest != none)
			AutoTest.Info("history " $ Summary);
	}
	if (NumWaiting() == 0)
		class'UR_Log'.static.Add("HistorySender: all " $ TotalPieces $ " pieces given to the network in " $ int(WorldInfo.RealTimeSeconds - StartTime) $ " s");
}

/// Gives the transfer's next pieces to the game's queue, as far as the window (or the fixed pace) allows.
function GivePieces(float DeltaTime)
{
	local XComGameStateNetworkManager NetMgr;
	local int WindowSize, InFlightCap;

	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	if (bXferPaced)
	{
		Budget = FMin(Budget + DeltaTime * BYTES_PER_SECOND, BYTES_PER_SECOND * 0.25);
		while (XferGiven < XferTotal && NumWaiting() > 0 && Budget > 0 && NetMgr.OutGameData.Length < MAX_QUEUED)
		{
			Budget -= Pending[PendingHead].GameStateRaw.Length;
			GiveOne(NetMgr);
		}
		return;
	}
	// The window, plus version 1's pace on top of it: with slow acknowledgements (a client at a low frame rate, a long
	// round trip) the window alone was slower than version 1 (measured: 17 s instead of 14.8 for a campaign's history,
	// the same with a window of 250). The pieces beyond the window go at BYTES_PER_SECOND, never more than
	// MAX_IN_FLIGHT unacknowledged.
	WindowSize = GetWindow();
	InFlightCap = Max(WindowSize, MAX_IN_FLIGHT);
	Budget = FMin(Budget + DeltaTime * BYTES_PER_SECOND, BYTES_PER_SECOND * 0.25);
	if (MaxBytesPerSecond > 0)
		CeilingBudget = FMin(CeilingBudget + DeltaTime * MaxBytesPerSecond, MaxBytesPerSecond * 0.25);
	while (XferGiven < XferTotal && NumWaiting() > 0 && XferGiven - XferAcked < InFlightCap && NetMgr.OutGameData.Length < InFlightCap
		&& (MaxBytesPerSecond <= 0 || CeilingBudget > 0))
	{
		if (XferGiven - XferAcked >= WindowSize)
		{
			if (Budget <= 0)
				break;
			Budget -= Pending[PendingHead].GameStateRaw.Length;
		}
		if (MaxBytesPerSecond > 0)
			CeilingBudget -= Pending[PendingHead].GameStateRaw.Length;
		GiveOne(NetMgr);
	}
}

function GiveOne(XComGameStateNetworkManager NetMgr)
{
	XferBytes += Pending[PendingHead].GameStateRaw.Length;
	NetMgr.OutGameData.AddItem(Pending[PendingHead]);
	++PendingHead;
	if (PendingHead == Pending.Length || PendingHead >= COMPACT_EVERY)
	{
		Pending.Remove(0, PendingHead);
		PendingShared.Remove(0, PendingHead);
		PendingHead = 0;
	}
	++GivenPieces;
	++XferGiven;
}

/// (automated test, UR_NetSpike) Pieces still waiting, or a transfer not yet received by every client.
function bool IsSending()
{
	return NumWaiting() > 0 || bInTransfer;
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // keep sending while the game is paused (menus)
}
