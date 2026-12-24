//---------------------------------------------------------------------------------------
//  FILE:    UR_ReportSender.uc
//  PURPOSE: Builds a bug report's bytes (UR_BugReport: "URR1", summary, log, history, picture) and sends it
//           (UR_ReportLink). A campaign's history is about 7 MB and UnrealScript stops a loop after a million
//           iterations: the history and the picture are packed a slice per frame (BYTES_PER_FRAME). The report waits
//           for its picture first (UR_ScreenCapture, a few frames at most). One actor per report, it goes when done
//           (or with the map).
//           #63: a report waits for the other players' logs first (a player's: gathered by the host) (UR_ClientLogs, WAIT_SECONDS at most),
//           sent as a 5th section ("URC1", or empty).
//---------------------------------------------------------------------------------------

class UR_ReportSender extends Actor;

const BYTES_PER_FRAME = 200000;

var UR_BugReport Flow;
var array<byte> Body;
var array<XComGameStateNetworkManager.PendingGameData> Pieces;
var int PieceIdx, ByteIdx, PixelIdx;
var bool bWaitingPicture, bPacking, bPackingPicture;
var UR_ScreenCapture Picture;
var UR_ReportLink Link;
var string Title, Text, Host, Path;
var bool bWithHistory, bCrash;
var int Port;
var UR_ClientLogs ClientLogs;  // the other players' logs asked for this report
var bool bWaitingLogs;
var float LogWait;

function Start(UR_BugReport InFlow, string InTitle, string InText, bool bInWithHistory, bool bInCrash, string InHost, int InPort, string InPath)
{
	Flow = InFlow;
	Title = InTitle;
	Text = InText;
	bWithHistory = bInWithHistory;
	bCrash = bInCrash;
	Host = InHost;
	Port = InPort;
	Path = InPath != "" ? InPath : "/report";
	Picture = bWithHistory ? Flow.Picture : none;
	bWaitingPicture = Picture != none && Picture.IsPending();
	ClientLogs = new class'UR_ClientLogs';
	bWaitingLogs = ClientLogs.Request();
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ReportClientLogs = ClientLogs;
	if (!bWaitingPicture && !bWaitingLogs)
		Build();
}

function Build()
{
	local array<byte> Section;
	local string LogText;
	local int Idx, HistoryLength;
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Spike.LastReportPicture = Picture != none ? Picture.Describe() : "no";
	AddByte(85); AddByte(82); AddByte(82); AddByte(49); // "URR1"
	class'UR_BugReport'.static.AddUtf8(Section, class'UR_BugReport'.static.Summary(Title, Text, bWithHistory, bCrash, Picture, ClientLogs.Describe()));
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
		StartPicture();
	}
}

event Tick(float DeltaTime)
{
	super.Tick(DeltaTime);
	if (bWaitingPicture || bWaitingLogs)
	{
		if (bWaitingPicture && (Picture == none || !Picture.IsPending()))
			bWaitingPicture = false;
		LogWait += DeltaTime;
		if (bWaitingLogs && (ClientLogs.IsComplete() || LogWait >= class'UR_ClientLogs'.const.WAIT_SECONDS))
		{
			bWaitingLogs = false;
			class'UR_Log'.static.Add("ClientLogs: " $ ClientLogs.Describe() $ " after " $ int(LogWait * 1000) $ " ms");
		}
		if (!bWaitingPicture && !bWaitingLogs)
			Build();
		return;
	}
	if (bPacking)
	{
		PackHistory();
		return;
	}
	if (bPackingPicture)
	{
		PackPicture();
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

function PackHistory()
{
	local int Budget, Count;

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
	if (PieceIdx < Pieces.Length)
		return;
	bPacking = false;
	Pieces.Length = 0;
	StartPicture();
}

/// The 4th section: "URI1", width, height, then the pixels' RGB bytes, rows from the top (or empty).
function StartPicture()
{
	if (Picture == none || Picture.Pixels.Length == 0)
	{
		AddInt32(0);
		SendNow();
		return;
	}
	AddInt32(12 + Picture.Pixels.Length * 3);
	AddByte(85); AddByte(82); AddByte(73); AddByte(49); // "URI1"
	AddInt32(Picture.SizeX);
	AddInt32(Picture.SizeY);
	PixelIdx = 0;
	bPackingPicture = true;
}

function PackPicture()
{
	local int Last;

	Last = Min(PixelIdx + BYTES_PER_FRAME / 3, Picture.Pixels.Length);
	while (PixelIdx < Last)
	{
		Body.AddItem(Picture.Pixels[PixelIdx].R);
		Body.AddItem(Picture.Pixels[PixelIdx].G);
		Body.AddItem(Picture.Pixels[PixelIdx].B);
		++PixelIdx;
	}
	if (PixelIdx < Picture.Pixels.Length)
		return;
	bPackingPicture = false;
	Flow.DropPicture();
	Picture = none;
	SendNow();
}

function SendNow()
{
	ClientLogs.AddSection(self);
	class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().ReportClientLogs = none;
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
