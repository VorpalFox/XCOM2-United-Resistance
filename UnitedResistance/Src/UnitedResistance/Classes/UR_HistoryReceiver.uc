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
//           One per map, spawned by the first UR_XferStart, dies with the map: the host then goes on without the
//           acknowledgements (UR_HistorySender.STALL_TIMEOUT).
//---------------------------------------------------------------------------------------

class UR_HistoryReceiver extends Actor;

const GIVE_UP_SECONDS = 60.0; // a transfer that stopped moving: the host went on without us, stop counting
const REJOIN_SECONDS = 30.0;  // the mission's history stopped moving while we wait for it: lost, join again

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

/// Client: UR_XferStart (UR_NetSpike.OnRemoteCommand).
static function OnTransferStart(array<byte> Params)
{
	local UR_HistoryReceiver Receiver;
	local int Id, Total, Kind;

	Id = class'UR_Players'.static.GetInt(Params);
	Total = class'UR_Players'.static.GetInt(Params);
	Kind = class'UR_Players'.static.GetInt(Params);
	Receiver = Find();
	if (Receiver == none)
		Receiver = class'WorldInfo'.static.GetWorldInfo().Spawn(class'UR_HistoryReceiver');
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
