//---------------------------------------------------------------------------------------
//  FILE:    UR_LogUploader.uc
//  PURPOSE: #63, client: our last mod log lines (UR_Log) sent to the host for a bug report (UR_ClientLogs), in parts
//           of UR_ClientLogs.PART_CHARS characters, PARTS_PER_FRAME a frame (a burst could overflow the connection).
//           Host, a player's report: ours sent to that player (TargetSlot). Goes when done (or with the map).
//---------------------------------------------------------------------------------------

class UR_LogUploader extends Actor;

var int RequestId;
var int TargetSlot;  // host: the player whose report asked (-1: a client sending to the host)
var array<string> Parts;
var int NextPart;

function Start(int InRequestId)
{
	local UR_NetSpike Spike;
	local string Text, Line;
	local int Idx;

	RequestId = InRequestId;
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	class'UR_Log'.static.Add("ClientLogs: " $ (TargetSlot >= 0 ? class'UR_Players'.static.SlotName(TargetSlot) : "the host") $ " asks for our log (request "
		$ RequestId $ ", " $ Spike.RecentLog.Length $ " lines)");
	for (Idx = 0; Idx < Spike.RecentLog.Length; ++Idx)
	{
		Line = Spike.RecentLog[Idx] $ Chr(10);
		// (a line longer than a part is cut)
		while (Len(Line) > class'UR_ClientLogs'.const.PART_CHARS)
		{
			AddPart(Text);
			Text = "";
			Parts.AddItem(Left(Line, class'UR_ClientLogs'.const.PART_CHARS));
			Line = Mid(Line, class'UR_ClientLogs'.const.PART_CHARS);
		}
		if (Len(Text) + Len(Line) > class'UR_ClientLogs'.const.PART_CHARS)
		{
			AddPart(Text);
			Text = "";
		}
		Text $= Line;
	}
	AddPart(Text);
	if (Parts.Length == 0)
		Parts.AddItem("(no log line)" $ Chr(10));
}

function AddPart(string Text)
{
	if (Text != "")
		Parts.AddItem(Text);
}

event Tick(float DeltaTime)
{
	local array<byte> Params;
	local int Count;

	super.Tick(DeltaTime);
	for (Count = 0; Count < class'UR_ClientLogs'.const.PARTS_PER_FRAME && NextPart < Parts.Length; ++Count)
	{
		if (TargetSlot >= 0)
		{
			class'UR_ClientLogs'.static.SendRelayPart(TargetSlot, class'UR_Players'.const.HOST_SLOT, RequestId, NextPart, Parts.Length, Parts[NextPart]);
			++NextPart;
			continue;
		}
		Params.Length = 0;
		class'UR_Players'.static.AddInt(RequestId, Params);
		class'UR_Players'.static.AddInt(NextPart, Params);
		class'UR_Players'.static.AddInt(Parts.Length, Params);
		class'UR_Players'.static.AddString(Parts[NextPart], Params);
		class'UR_Players'.static.SendToHost(class'UR_ClientLogs'.const.CMD_LOG_PART, Params);
		++NextPart;
	}
	if (NextPart >= Parts.Length)
		Destroy();
}

defaultproperties
{
	TargetSlot = -1
	bHidden = true
	bAlwaysTick = true
}
