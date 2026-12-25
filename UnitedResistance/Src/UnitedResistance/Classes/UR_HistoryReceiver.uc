//---------------------------------------------------------------------------------------
//  FILE:    UR_HistoryReceiver.uc
//  PURPOSE: Client: acknowledges a big history transfer as its pieces arrive (2.0, issue #6), so that the host's
//           UR_HistorySender gives the next ones as soon as there is room, instead of a fixed 300 KB/s.
//
//           The host announces each big transfer (UR_XferStart: id, number of pieces, full or partial). The native
//           code keeps the pieces received so far in the network manager's InGameData, readable from script, until
//           the last one is in (measured in the automated test: "in 127", pieces "n/130"). Every frame the count of
//           that transfer's pieces goes back to the host when it changed (UR_XferAck).
//
//           The end of a transfer: the game then reassembles the history, takes its pieces out of InGameData and calls
//           the delegates of UR_NetSpike. A full history: done at once (OnHistoryArrived), because the client may open a
//           map from that delegate and this actor would not tick again; two full histories never overlap (the host
//           gives them one after the other). A partial history: a small one sent right before may end first, so it is
//           done only once none of this transfer's pieces is left in InGameData, checked at the next tick.
//
//           Lost pieces (#144): the game reassembles the partial histories in order, and drops every piece after a missing
//           one. The incomplete one then stays first in InGameData, and all the next ones wait behind it for good, whole.
//           So a partial history that stops growing (GAP_SECONDS), or that another one follows, has a gap: its missing pieces
//           are asked to the host (UR_PiecesAsk, PIECES_PER_ASK at a time, each answer asks for the next), put where they
//           belong in InGameData, and the game goes on by itself. If the host has them no more, we join it again.
//
//           One per map, spawned by the first UR_XferStart, dies with the map: the host then goes on without the
//           acknowledgements (UR_HistorySender.STALL_TIMEOUT).
//---------------------------------------------------------------------------------------

class UR_HistoryReceiver extends Actor;

const GIVE_UP_SECONDS = 60.0; // a transfer that stopped moving: the host went on without us, stop counting
const REJOIN_SECONDS = 30.0;  // the mission's history stopped moving while we wait for it: lost, join again

const GAP_SECONDS = 3.0;      // a partial history first in line, incomplete, not growing: pieces were lost
const GAP_CHECK = 0.5;        // seconds between two looks
const PIECES_PER_ASK = 32;    // lost pieces asked for at once (20 KB)
const ASK_SECONDS = 3.0;      // no answer: ask again
const MAX_ASKS = 5;           // asked this many times for nothing: join again
const APPLY_SECONDS = 15.0;   // whole again, the game must have taken it by then

var int HeadHistory, HeadTotal, HeadCount; // the partial history first in line, its pieces at the last look
var float HeadTime, NextGapCheck;     // RealTimeSeconds since it is so
var bool bRepairing;                  // its lost pieces are asked for
var array<XComGameStateNetworkManager.PendingGameData> LostPieces; // those received, in order
var int NumAsks;
var float AskTime;
var int RepairedHistory, FailedHistory; // the last one repaired, given up

var bool bTracking;
var int XferId, XferTotal, XferKind;  // XferKind: 0 full history, 1 partial
var int Count, LastSentCount;
var int Scanned;                      // InGameData entries already counted in Count (2.0 #73: only the new ones each frame)
var int LastOffset, LastBunches;      // the last counted entry: if it changed, InGameData changed before it, count again
var bool bSeenPieces;                 // some of its pieces were in InGameData
var bool bArrivedSeen;                // a history of the same kind arrived since the last tick
var float StartTime, ChangeTime;
var int NumAcks, NumTransfers;        // (automated test)

static function UR_HistoryReceiver Find()
{
	local UR_HistoryReceiver Receiver;

	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'UR_HistoryReceiver', Receiver)
		return Receiver;
	return none;
}

/// Client, at each of the host's measures (UR_Latency): there on every map, small partial histories come unannounced.
static function UR_HistoryReceiver Ensure()
{
	local UR_HistoryReceiver Receiver;

	Receiver = Find();
	return Receiver != none ? Receiver : class'WorldInfo'.static.GetWorldInfo().Spawn(class'UR_HistoryReceiver');
}

/// Client: UR_XferStart (UR_NetSpike.OnRemoteCommand).
static function OnTransferStart(array<byte> Params)
{
	local UR_HistoryReceiver Receiver;
	local int Id, Total, Kind;

	Id = class'UR_Players'.static.GetInt(Params);
	Total = class'UR_Players'.static.GetInt(Params);
	Kind = class'UR_Players'.static.GetInt(Params);
	Receiver = Ensure();
	if (Receiver != none)
		Receiver.StartTracking(Id, Total, Kind);
}

/// Client: a full (bFull) or partial history was just received (UR_NetSpike's delegates).
static function OnHistoryArrived(bool bFull)
{
	local UR_HistoryReceiver Receiver;

	Receiver = Find();
	if (Receiver == none || !Receiver.bTracking || bFull != (Receiver.XferKind == 0))
		return;
	if (bFull)
		Receiver.Finish();
	else
		Receiver.bArrivedSeen = true;
}

function StartTracking(int Id, int Total, int Kind)
{
	if (bTracking)
		class'UR_Log'.static.Add("HistoryReceiver: transfer #" $ XferId $ " left at " $ Count $ "/" $ XferTotal $ " pieces, #" $ Id $ " starts");
	bTracking = true;
	XferId = Id;
	XferTotal = Total;
	XferKind = Kind;
	Count = 0;
	Scanned = 0;
	LastSentCount = 0;
	bSeenPieces = false;
	bArrivedSeen = false;
	StartTime = WorldInfo.RealTimeSeconds;
	ChangeTime = StartTime;
	++NumTransfers;
	class'UR_Log'.static.Add("HistoryReceiver: transfer #" $ Id $ " announced, " $ Total $ " pieces of " $ (Kind == 0 ? "the full history" : "a partial history"));
	CountPieces();
}

/// This transfer's pieces now in the network manager's InGameData: only the entries added since the last count (up to
/// 12 000 for a campaign's history, every frame: it slowed the client and its acknowledgements). Everything again if
/// entries were taken out (bAll, the array shorter, or its last counted entry changed: a history reassembled).
function CountPieces(optional bool bAll)
{
	local XComGameStateNetworkManager NetMgr;
	local int Idx, Found;
	local bool bFull;

	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	bFull = XferKind == 0;
	if (bAll || Scanned > NetMgr.InGameData.Length || (Scanned > 0
		&& (NetMgr.InGameData[Scanned - 1].BunchOffset != LastOffset || NetMgr.InGameData[Scanned - 1].TotalBunches != LastBunches)))
		Scanned = 0;
	Found = Scanned > 0 ? Count : 0;
	for (Idx = Scanned; Idx < NetMgr.InGameData.Length; ++Idx)
	{
		if (NetMgr.InGameData[Idx].TotalBunches != XferTotal)
			continue;
		if (bFull ? NetMgr.InGameData[Idx].GameDataType == eGDT_History : NetMgr.InGameData[Idx].GameDataType == eGDT_HistoryDelta)
			++Found;
	}
	Scanned = NetMgr.InGameData.Length;
	if (Scanned > 0)
	{
		LastOffset = NetMgr.InGameData[Scanned - 1].BunchOffset;
		LastBunches = NetMgr.InGameData[Scanned - 1].TotalBunches;
	}
	if (Found > 0)
		bSeenPieces = true;
	if (Found != Count)
		ChangeTime = WorldInfo.RealTimeSeconds;
	Count = Found;
}

event Tick(float DeltaTime)
{
	super.Tick(DeltaTime);
	CheckGap();
	if (!bTracking)
		return;
	CountPieces(bArrivedSeen);
	if (bArrivedSeen)
	{
		bArrivedSeen = false;
		if (Count == 0 && bSeenPieces)
		{
			Finish();
			return;
		}
	}
	if (Count != LastSentCount && Count > 0)
	{
		LastSentCount = Count;
		SendAck(false);
	}
	if (WorldInfo.RealTimeSeconds - ChangeTime > REJOIN_SECONDS && IsWaitedMission())
	{
		class'UR_Log'.static.Add("HistoryReceiver: transfer #" $ XferId $ " stopped at " $ Count $ "/" $ XferTotal $ " pieces for " $ int(REJOIN_SECONDS) $ " s, the mission is lost");
		bTracking = false;
		class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().RejoinLostHistory();
		return;
	}
	if (WorldInfo.RealTimeSeconds - ChangeTime > GIVE_UP_SECONDS)
	{
		class'UR_Log'.static.Add("HistoryReceiver: transfer #" $ XferId $ " stopped at " $ Count $ "/" $ XferTotal $ " pieces for " $ int(GIVE_UP_SECONDS) $ " s, no longer counted");
		bTracking = false;
	}
}

/// The partial history first in line: does it miss pieces?
function CheckGap()
{
	local XComGameStateNetworkManager NetMgr;
	local int NumHere;
	local float Now;
	local bool bFollowed;

	Now = WorldInfo.RealTimeSeconds;
	if (Now < NextGapCheck)
		return;
	NextGapCheck = Now + GAP_CHECK;
	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	if (NetMgr.InGameData.Length == 0 || NetMgr.InGameData[0].GameDataType != eGDT_HistoryDelta || class'UR_NetSpike'.static.GetRole() == "host")
	{
		HeadCount = 0;
		bRepairing = false;
		return;
	}
	NumHere = CountHead(NetMgr);
	if (NetMgr.InGameData[0].HistoryIndex != HeadHistory || NetMgr.InGameData[0].TotalBunches != HeadTotal || NumHere != HeadCount)
	{
		HeadHistory = NetMgr.InGameData[0].HistoryIndex;
		HeadTotal = NetMgr.InGameData[0].TotalBunches;
		HeadCount = NumHere;
		HeadTime = Now;
		bRepairing = false; // (it grows by itself)
		return;
	}
	if (HeadHistory == FailedHistory)
		return;
	if (NumHere >= HeadTotal)
	{
		if (HeadHistory == RepairedHistory && Now - HeadTime > APPLY_SECONDS)
			GiveUpGap("whole again, but the game does not take it");
		return;
	}
	if (bRepairing)
	{
		if (Now - AskTime > ASK_SECONDS)
			AskPieces();
		return;
	}
	bFollowed = NumHere < NetMgr.InGameData.Length && NetMgr.InGameData[NumHere].GameDataType == eGDT_HistoryDelta;
	if (!bFollowed && Now - HeadTime < GAP_SECONDS)
		return;
	class'UR_Log'.static.Add("HistoryReceiver: the changes from frame " $ HeadHistory $ " stop at " $ NumHere $ "/" $ HeadTotal $ " pieces ("
		$ (bFollowed ? "the next ones came" : "nothing more for " $ int(Now - HeadTime) $ " s") $ ", " $ NetMgr.InGameData.Length $ " waiting in all): asking the host for the lost ones");
	bRepairing = true;
	LostPieces.Length = 0;
	NumAsks = 0;
	AskPieces();
}

/// The pieces of the first history in line.
static function int CountHead(XComGameStateNetworkManager NetMgr)
{
	local int NumHere;

	while (NumHere < NetMgr.InGameData.Length && NetMgr.InGameData[NumHere].GameDataType == eGDT_HistoryDelta
		&& NetMgr.InGameData[NumHere].HistoryIndex == NetMgr.InGameData[0].HistoryIndex && NetMgr.InGameData[NumHere].TotalBunches == NetMgr.InGameData[0].TotalBunches)
	{
		++NumHere;
	}
	return NumHere;
}

function AskPieces()
{
	local array<byte> Params;

	if (NumAsks >= MAX_ASKS)
	{
		GiveUpGap("no answer from the host");
		return;
	}
	++NumAsks;
	AskTime = WorldInfo.RealTimeSeconds;
	class'UR_Players'.static.AddInt(HeadHistory, Params);
	class'UR_Players'.static.AddInt(HeadTotal, Params);
	class'UR_Players'.static.AddInt(HeadCount + LostPieces.Length, Params);
	class'UR_Players'.static.AddInt(PIECES_PER_ASK, Params);
	class'UR_Players'.static.SendToHost(class'UR_HistorySender'.const.CMD_PIECES_ASK, Params);
}

/// Client: a lost piece (CMD_PIECE), or why it does not come.
function OnPiece(array<byte> Params)
{
	local XComGameStateNetworkManager.PendingGameData Piece;
	local int Idx, Answer;

	Piece.HistoryIndex = class'UR_Players'.static.GetInt(Params);
	Piece.TotalBunches = class'UR_Players'.static.GetInt(Params);
	Idx = class'UR_Players'.static.GetInt(Params);
	Answer = class'UR_Players'.static.GetInt(Params);
	if (!bRepairing || Piece.HistoryIndex != HeadHistory || Piece.TotalBunches != HeadTotal || Idx != HeadCount + LostPieces.Length)
		return;
	NumAsks = 0;
	if (Answer == class'UR_HistorySender'.const.PIECE_UNKNOWN)
	{
		GiveUpGap("the host does not have them any more");
		return;
	}
	AskTime = WorldInfo.RealTimeSeconds;
	if (Answer != class'UR_HistorySender'.const.PIECE_HERE)
		return; // (not given yet: asked again in ASK_SECONDS)
	if (LostPieces.Length == 0)
		++class'UR_Players'.static.GetSpike().NumHistoryGaps; // (the host only waits for another player: no gap)
	Piece.GameDataType = eGDT_HistoryDelta;
	Piece.PendingState = ePDS_NotHandled;
	Piece.BunchOffset = class'UR_Players'.static.GetInt(Params);
	Piece.OrderIndex = class'UR_Players'.static.GetInt(Params);
	Piece.GameStateRaw = Params;
	LostPieces.AddItem(Piece);
	if (HeadCount + LostPieces.Length >= HeadTotal)
		FillGap();
	else if (LostPieces.Length % PIECES_PER_ASK == 0)
		AskPieces();
}

/// Every lost piece is here: put after the ones we have, the game reassembles that history then the next ones.
function FillGap()
{
	local XComGameStateNetworkManager NetMgr;
	local int Idx;

	bRepairing = false;
	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	if (NetMgr.InGameData.Length == 0 || NetMgr.InGameData[0].HistoryIndex != HeadHistory || CountHead(NetMgr) != HeadCount)
		return; // (it changed meanwhile: looked at again)
	for (Idx = 0; Idx < LostPieces.Length; ++Idx)
	{
		LostPieces[Idx].ConnectionIndex = NetMgr.InGameData[0].ConnectionIndex;
		LostPieces[Idx].LastUpdateTick = NetMgr.InGameData[0].LastUpdateTick;
		NetMgr.InGameData.InsertItem(HeadCount + Idx, LostPieces[Idx]);
	}
	RepairedHistory = HeadHistory;
	++class'UR_Players'.static.GetSpike().NumHistoryRepairs;
	class'UR_Log'.static.Add("HistoryReceiver: the changes from frame " $ HeadHistory $ " are whole again, " $ LostPieces.Length $ " lost piece(s) from the host");
	LostPieces.Length = 0;
}

function GiveUpGap(string Reason)
{
	class'UR_Log'.static.Add("HistoryReceiver: the lost pieces of the changes from frame " $ HeadHistory $ " do not come: " $ Reason);
	bRepairing = false;
	FailedHistory = HeadHistory;
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().RejoinAfterGap();
}

/// The history we wait for to load the mission (on the main menu, asked to load it, not arrived yet).
function bool IsWaitedMission()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return Spike != none && Spike.bLoadMissionRequested && !Spike.bHistoryReceived && !Spike.bIsSharedMissionClient;
}

function Finish()
{
	local float Seconds;

	bTracking = false;
	Count = XferTotal;
	SendAck(true);
	Seconds = WorldInfo.RealTimeSeconds - StartTime;
	class'UR_Log'.static.Add("HistoryReceiver: transfer #" $ XferId $ " in (" $ XferTotal $ " pieces) " $ Left(string(Seconds), InStr(string(Seconds), ".") + 3)
		$ " s after its announcement, " $ NumAcks $ " acknowledgements sent");
}

function SendAck(bool bDone)
{
	local array<byte> Params;

	if (class'UR_Players'.static.GetSpike().LocalSlot <= 0)
		return; // no slot yet: the host goes on without us
	class'UR_Players'.static.AddInt(XferId, Params);
	class'UR_Players'.static.AddInt(Count, Params);
	class'UR_Players'.static.AddInt(bDone ? 1 : 0, Params);
	class'UR_Players'.static.SendToHost(class'UR_HistorySender'.const.CMD_XFER_ACK, Params);
	++NumAcks;
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // the main menu and the loading screens pause the game: keep counting
}
