//---------------------------------------------------------------------------------------
//  FILE:    UR_ReportLink.uc
//  PURPOSE: Bug reports (issue #63): sends one report to the report server as an HTTP POST over a raw TCP connection
//           (the engine has TcpLink, no HTTPS: the server sits behind a tunnel that accepts plain HTTP). One actor per
//           report: Send, then Tick feeds the body to the connection (SendBinary takes 255 bytes at most per call)
//           until it is all sent, then waits for the server's answer. ReportState and Result tell the caller where it is.
//---------------------------------------------------------------------------------------

class UR_ReportLink extends TcpLink;

const PIECE_SIZE = 255;
const BYTES_PER_TICK = 65280;   // 256 chunks a frame at most
const ANSWER_TIMEOUT = 20.0;

enum EURReportState
{
	eURReport_Idle,
	eURReport_Resolving,
	eURReport_Connecting,
	eURReport_Sending,
	eURReport_WaitingAnswer,
	eURReport_Done,
	eURReport_Failed
};

var EURReportState ReportState;
var string Result;              // the server's status line, or why it failed
var string ServerHost, ServerPath;
var int ServerPort;
var string Header;               // the HTTP request line and headers
var array<byte> Body;
var int BodySent;
var float StartTime, SentTime;

/// Sends Body to http://InHost:InPort/InPath (POST, ContentType).
function Send(string InHost, int InPort, string InPath, string ContentType, const out array<byte> InBody)
{
	ServerHost = InHost;
	ServerPort = InPort;
	ServerPath = InPath;
	Body = InBody;
	BodySent = 0;
	Header = "POST " $ InPath $ " HTTP/1.1" $ Chr(13) $ Chr(10)
		$ "Host: " $ InHost $ Chr(13) $ Chr(10)
		$ "Content-Type: " $ ContentType $ Chr(13) $ Chr(10)
		$ "Content-Length: " $ Body.Length $ Chr(13) $ Chr(10)
		$ "Connection: close" $ Chr(13) $ Chr(10) $ Chr(13) $ Chr(10);
	LinkMode = MODE_Binary;
	ReceiveMode = RMODE_Event;
	StartTime = WorldInfo.RealTimeSeconds;
	ReportState = eURReport_Resolving;
	`log("ReportLink: sending " $ Body.Length $ " bytes to " $ InHost $ ":" $ InPort $ InPath,, 'UnitedResistance');
	Resolve(InHost);
}

event Resolved(IpAddr Addr)
{
	Addr.Port = ServerPort;
	if (BindPort() == 0)
	{
		Fail("no local port");
		return;
	}
	ReportState = eURReport_Connecting;
	if (!Open(Addr))
		Fail("cannot open a connection to " $ IpAddrToString(Addr));
}

event ResolveFailed()
{
	Fail("cannot resolve " $ ServerHost);
}

event Opened()
{
	local byte Chunk[255];
	local int Idx;

	// the header as bytes (SendText would also do, but one path for everything)
	for (Idx = 0; Idx < Len(Header); ++Idx)
	{
		Chunk[Idx % PIECE_SIZE] = Asc(Mid(Header, Idx, 1));
		if (Idx % PIECE_SIZE == PIECE_SIZE - 1)
			SendBinary(PIECE_SIZE, Chunk);
	}
	if (Len(Header) % PIECE_SIZE != 0)
		SendBinary(Len(Header) % PIECE_SIZE, Chunk);
	ReportState = eURReport_Sending;
}

event Tick(float DeltaTime)
{
	local byte Chunk[255];
	local int Count, Idx, Given;

	super.Tick(DeltaTime);
	if (ReportState == eURReport_Sending)
	{
		while (BodySent < Body.Length && Given < BYTES_PER_TICK)
		{
			Count = Min(PIECE_SIZE, Body.Length - BodySent);
			for (Idx = 0; Idx < Count; ++Idx)
				Chunk[Idx] = Body[BodySent + Idx];
			if (SendBinary(Count, Chunk) <= 0)
				break; // (the connection's buffer is full: next frame)
			BodySent += Count;
			Given += Count;
		}
		if (BodySent >= Body.Length)
		{
			ReportState = eURReport_WaitingAnswer;
			SentTime = WorldInfo.RealTimeSeconds;
			`log("ReportLink: " $ Body.Length $ " bytes sent in " $ int((SentTime - StartTime) * 1000) $ " ms, waiting for the answer",, 'UnitedResistance');
		}
	}
	else if (ReportState == eURReport_WaitingAnswer && WorldInfo.RealTimeSeconds - SentTime > ANSWER_TIMEOUT)
		Fail("no answer from the server");
}

event ReceivedBinary(int Count, byte B[255])
{
	local string Text;
	local int Idx;

	if (ReportState != eURReport_WaitingAnswer && ReportState != eURReport_Sending)
		return;
	for (Idx = 0; Idx < Count && B[Idx] != 13 && B[Idx] != 10; ++Idx)
		Text $= Chr(B[Idx]);
	Result = Text;
	if (InStr(Text, " 200") >= 0 || InStr(Text, " 201") >= 0)
		ReportState = eURReport_Done;
	else
		ReportState = eURReport_Failed;
	`log("ReportLink: the server answered '" $ Text $ "'",, 'UnitedResistance');
	Close();
}

event Closed()
{
	if (ReportState == eURReport_Sending || ReportState == eURReport_WaitingAnswer || ReportState == eURReport_Connecting)
		Fail("connection closed by the server");
}

function Fail(string Why)
{
	Result = Why;
	ReportState = eURReport_Failed;
	`log("ReportLink: failed: " $ Why,, 'UnitedResistance');
	if (IsConnected())
		Close();
}

defaultproperties
{
	bAlwaysTick = true
}
