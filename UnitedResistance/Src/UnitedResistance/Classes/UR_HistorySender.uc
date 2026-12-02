//---------------------------------------------------------------------------------------
//  FILE:    UR_HistorySender.uc
//  PURPOSE: Host: paces a full history send (UR_NetSpike.SendHistoryThrottled). The game's SendHistory puts every
//           piece of the history (608 bytes each, eGDT_History) in the network manager's OutGameData queue at once
//           and the native code hands them to the network without flow control: 12 000 pieces (a campaign's history)
//           were lost but for 51 (measured). TakeOver moves the history pieces out of the queue; Tick gives them back
//           at BYTES_PER_SECOND, never more than MAX_QUEUED at a time. The partial histories (eGDT_HistoryDelta,
//           UR_HostSync) go the same way when they are big: in a campaign the one after a victory was 929 KB
//           (1 500 pieces) and overflowed too. One per map, dies with it.
//---------------------------------------------------------------------------------------

class UR_HistorySender extends Actor;

const BYTES_PER_SECOND = 300000.0; // about 25 s for a campaign's history (7 MB), about 1 s for a skirmish's
const MAX_QUEUED = 64;            // pieces in the game's queue at most

var array<XComGameStateNetworkManager.PendingGameData> Pending; // pieces taken out of the queue, in order
var float Budget;                   // bytes allowed now
var float StartTime, LastLogTime;
var int TotalPieces, GivenPieces;

/// Right after SendHistory (or a big SendPartialHistory): take the history pieces out of the game's queue (the others
/// stay). QueuedBefore: the queue's length before that send; those pieces (given back already, in order) stay too.
function TakeOver(int QueuedBefore)
{
	local XComGameStateNetworkManager NetMgr;
	local int Idx, Taken;

	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	Idx = Min(QueuedBefore, NetMgr.OutGameData.Length);
	while (Idx < NetMgr.OutGameData.Length)
	{
		if ((NetMgr.OutGameData[Idx].GameDataType == eGDT_History || NetMgr.OutGameData[Idx].GameDataType == eGDT_HistoryDelta)
			&& NetMgr.OutGameData[Idx].PendingState == ePDS_NotHandled)
		{
			Pending.AddItem(NetMgr.OutGameData[Idx]);
			NetMgr.OutGameData.Remove(Idx, 1);
			++Taken;
		}
		else
		{
			++Idx;
		}
	}
	if (TotalPieces == GivenPieces)
	{
		StartTime = WorldInfo.RealTimeSeconds;
		Budget = 0;
	}
	TotalPieces += Taken;
	`log("HistorySender: " $ Taken $ " history pieces taken over (" $ Pending.Length $ " waiting, "
		$ (Pending.Length > 0 ? Pending[Pending.Length - 1].GameStateRaw.Length : 0) $ " bytes each), sending at " $ int(BYTES_PER_SECOND / 1000) $ " KB/s",, 'UnitedResistance');
}

event Tick(float DeltaTime)
{
	local XComGameStateNetworkManager NetMgr;

	super.Tick(DeltaTime);
	if (Pending.Length == 0)
		return;
	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	if (!NetMgr.HasConnections())
	{
		`log("HistorySender: no connection any more, " $ Pending.Length $ " pieces dropped",, 'UnitedResistance');
		Pending.Length = 0;
		GivenPieces = TotalPieces;
		return;
	}
	Budget = FMin(Budget + DeltaTime * BYTES_PER_SECOND, BYTES_PER_SECOND * 0.25);
	while (Pending.Length > 0 && Budget > 0 && NetMgr.OutGameData.Length < MAX_QUEUED)
	{
		Budget -= Pending[0].GameStateRaw.Length;
		NetMgr.OutGameData.AddItem(Pending[0]);
		Pending.Remove(0, 1);
		++GivenPieces;
	}
	if (Pending.Length == 0)
	{
		`log("HistorySender: all " $ TotalPieces $ " pieces given to the network in " $ int(WorldInfo.RealTimeSeconds - StartTime) $ " s",, 'UnitedResistance');
	}
	else if (WorldInfo.RealTimeSeconds - LastLogTime > 5)
	{
		LastLogTime = WorldInfo.RealTimeSeconds;
		`log("HistorySender: " $ GivenPieces $ "/" $ TotalPieces $ " pieces given",, 'UnitedResistance');
	}
}

/// (automated test) Pieces still waiting.
function bool IsSending()
{
	return Pending.Length > 0;
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // keep sending while the game is paused (menus)
}
