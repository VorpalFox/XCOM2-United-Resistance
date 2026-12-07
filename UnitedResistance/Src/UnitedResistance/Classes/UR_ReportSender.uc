//---------------------------------------------------------------------------------------
//  FILE:    UR_ReportSender.uc
//  PURPOSE: Builds a bug report's bytes (UR_BugReport: "URR1", summary, log, history) and sends it (UR_ReportLink).
//           A campaign's history is about 7 MB and UnrealScript stops a loop after a million iterations: the history
//           is packed a slice per frame (BYTES_PER_FRAME). One actor per report, it goes when done (or with the map).
//---------------------------------------------------------------------------------------

class UR_ReportSender extends Actor;

const BYTES_PER_FRAME = 200000;

var UR_BugReport Flow;
var array<byte> Body;
var array<XComGameStateNetworkManager.PendingGameData> Pieces;
var int PieceIdx, ByteIdx;
var bool bPacking;
var UR_ReportLink Link;
var string Host, Path;
var int Port;

function Start(UR_BugReport InFlow, string Summary, bool bWithHistory, string InHost, int InPort, string InPath)
{
	local array<byte> Section;
	local string LogText;
	local int Idx, HistoryLength;
	local UR_NetSpike Spike;

	Flow = InFlow;
	Host = InHost;
	Port = InPort;
	Path = InPath != "" ? InPath : "/report";
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	AddByte(85); AddByte(82); AddByte(82); AddByte(49); // "URR1"
	class'UR_BugReport'.static.AddUtf8(Section, Summary);
	AddSection(Section);
	Section.Length = 0;
	for (Idx = 0; Idx < Spike.RecentLog.Length; ++Idx)
		LogText $= Spike.RecentLog[Idx] $ Chr(10);
	class'UR_BugReport'.static.AddUtf8(Section, LogText);
	AddSection(Section);
	if (bWithHistory)
	{
		class'UR_ReportHistory'.static.Capture(Pieces);
		// its length first ("URH1", count, then 20 bytes of header and the bytes per piece)
		HistoryLength = 8;
		for (Idx = 0; Idx < Pieces.Length; ++Idx)
			HistoryLength += 20 + Pieces[Idx].GameStateRaw.Length;
		AddInt32(HistoryLength);
		AddByte(85); AddByte(82); AddByte(72); AddByte(49); // "URH1"
		AddInt32(Pieces.Length);
		bPacking = true;
	}
	else
	{
		AddInt32(0);
		SendNow();
	}
}

event Tick(float DeltaTime)
{
	local int Budget, Count;

	super.Tick(DeltaTime);
	if (bPacking)
	{
		Budget = BYTES_PER_FRAME;
		while (Budget > 0 && PieceIdx < Pieces.Length)
		{
			if (ByteIdx == 0)
			{
				AddInt32(Pieces[PieceIdx].TotalBunches);
				AddInt32(Pieces[PieceIdx].BunchOffset);
				AddInt32(Pieces[PieceIdx].HistoryIndex);
				AddInt32(Pieces[PieceIdx].OrderIndex);
				AddInt32(Pieces[PieceIdx].GameStateRaw.Length);
			}
			Count = Min(Budget, Pieces[PieceIdx].GameStateRaw.Length - ByteIdx);
			Budget -= Count;
			while (Count-- > 0)
				Body.AddItem(Pieces[PieceIdx].GameStateRaw[ByteIdx++]);
			if (ByteIdx >= Pieces[PieceIdx].GameStateRaw.Length)
			{
				++PieceIdx;
				ByteIdx = 0;
			}
		}
		if (PieceIdx >= Pieces.Length)
		{
			bPacking = false;
			Pieces.Length = 0;
			SendNow();
		}
		return;
	}
	if (Link != none && (Link.ReportState == eURReport_Done || Link.ReportState == eURReport_Failed))
	{
		if (Flow != none)
			Flow.OnSendResult(Link.ReportState == eURReport_Done, Link.Result);
		Link.Destroy();
		Link = none;
		Destroy();
	}
}

function SendNow()
{
	class'UR_Log'.static.Add("ReportSender: report of " $ Body.Length $ " bytes ready");
	Link = Spawn(class'UR_ReportLink');
	Link.Send(Host, Port, Path, "application/octet-stream", Body);
	Body.Length = 0;
}

function AddSection(const out array<byte> Section)
{
	local int Idx;

	AddInt32(Section.Length);
	for (Idx = 0; Idx < Section.Length; ++Idx)
		Body.AddItem(Section[Idx]);
}

function AddByte(int Value)
{
	Body.AddItem(Value & 255);
}

function AddInt32(int Value)
{
	AddByte(Value);
	AddByte(Value >>> 8);
	AddByte(Value >>> 16);
	AddByte(Value >>> 24);
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true
}
