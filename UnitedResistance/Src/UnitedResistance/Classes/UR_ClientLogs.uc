//---------------------------------------------------------------------------------------
//  FILE:    UR_ClientLogs.uc
//  PURPOSE: #63: a bug report carries the other players' last mod log lines too (a problem seen by one player often
//           happened in another's game: #139, only the host's log came). The host asks each player (CMD_LOG_REQUEST);
//           each player sends its UR_Log lines in parts of PART_CHARS characters, PARTS_PER_FRAME a frame
//           (UR_LogUploader). A player's report (3.8): the player asks the host (CMD_LOG_ASK), which sends its own log
//           and asks the others, forwarding every part to it (CMD_LOG_RELAY: the players are only connected to the
//           host). The reporter keeps the parts here and waits WAIT_SECONDS at most (UR_ReportSender).
//---------------------------------------------------------------------------------------

class UR_ClientLogs extends Object;

//#region Constants

const CMD_LOG_REQUEST = "UR_LogReq";  // H -> C (all): int request id
const CMD_LOG_PART = "UR_LogPart";    // C -> H: int request id, int part, int parts, string text
const CMD_LOG_ASK = "UR_LogAsk";      // C -> H: int request id: a player's report wants everyone's log
const CMD_LOG_RELAY = "UR_LogRelay";  // H -> C (the reporter): int source slot, int request id, int part, int parts, string text
const PART_CHARS = 1000;
const PARTS_PER_FRAME = 4;
const WAIT_SECONDS = 8.0;

//#endregion

struct ClientLog
{
	var int Slot;
	var int Total;     // parts announced (0: no answer yet)
	var int Received;
	var array<string> Parts;
};

var int RequestId;
var array<ClientLog> Logs;

/// Asks every other player of the session for its log (a player: through the host); false when nobody is there to ask.
function bool Request()
{
	local UR_NetSpike Spike;
	local array<byte> Params;
	local ClientLog Entry;
	local int Slot;
	local string Role;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Role = class'UR_NetSpike'.static.GetRole();
	if (Spike == none || (Role != "host" && (Role != "client" || Spike.LocalSlot <= 0)))
		return false;
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Slot == Spike.LocalSlot || (Role == "host" && Slot == class'UR_Players'.const.HOST_SLOT) || !IsAskable(Spike, Slot))
			continue;
		Entry.Slot = Slot;
		Logs.AddItem(Entry);
	}
	if (Logs.Length == 0)
		return false;
	RequestId = Rand(1000000) + 1;
	class'UR_Players'.static.AddInt(RequestId, Params);
	if (Role == "host")
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_LOG_REQUEST, Params);
	else
		class'UR_Players'.static.SendToHost(CMD_LOG_ASK, Params);
	class'UR_Log'.static.Add("ClientLogs: " $ Logs.Length $ " player(s) asked for their log" $ (Role == "host" ? "" : " through the host") $ " (request " $ RequestId $ ")");
	return true;
}

/// Host: a part of a player's log (CMD_LOG_PART).
function OnPart(int Slot, int InRequestId, int Part, int Total, string Text)
{
	local int Idx;

	Idx = Logs.Find('Slot', Slot);
	if (InRequestId != RequestId || Idx == INDEX_NONE || Part < 0 || Part >= Total)
		return;
	if (Logs[Idx].Total == 0)
	{
		Logs[Idx].Total = Total;
		Logs[Idx].Parts.Length = Total;
	}
	if (Part >= Logs[Idx].Parts.Length || Logs[Idx].Parts[Part] != "")
		return;
	Logs[Idx].Parts[Part] = Text;
	++Logs[Idx].Received;
}

/// Host: every asked player sent its whole log.
function bool IsComplete()
{
	local ClientLog Entry;

	foreach Logs(Entry)
	{
		if (Entry.Total == 0 || Entry.Received < Entry.Total)
			return false;
	}
	return true;
}

/// Host, for the report's summary: "player 2: 312 lines, player 3: no answer".
function string Describe()
{
	local ClientLog Entry;
	local string Out;

	foreach Logs(Entry)
	{
		Out $= (Out != "" ? ", " : "") $ class'UR_Players'.static.SlotName(Entry.Slot) $ ": ";
		if (Entry.Total == 0)
			Out $= "no answer";
		else
			Out $= CountLines(LogText(Entry)) $ " lines" $ (Entry.Received < Entry.Total ? " (" $ Entry.Received $ " of " $ Entry.Total $ " parts)" : "");
	}
	return Out != "" ? Out : "none";
}

/// Host: the report's 5th section ("URC1", count, then per player: slot, name and log as length-prefixed UTF-8).
function AddSection(UR_ReportSender Sender)
{
	local array<byte> Section, Text;
	local ClientLog Entry;

	if (Logs.Length == 0)
	{
		Sender.AddInt32(0);
		return;
	}
	AddInt32To(Section, 0x31435255); // "URC1"
	AddInt32To(Section, Logs.Length);
	foreach Logs(Entry)
	{
		AddInt32To(Section, Entry.Slot);
		Text.Length = 0;
		class'UR_BugReport'.static.AddUtf8(Text, class'UR_Players'.static.SlotName(Entry.Slot));
		AddBytesTo(Section, Text);
		Text.Length = 0;
		class'UR_BugReport'.static.AddUtf8(Text, LogText(Entry));
		AddBytesTo(Section, Text);
	}
	Sender.AddSection(Section);
}

function string LogText(const out ClientLog Entry)
{
	local string Out;
	local int Idx;

	for (Idx = 0; Idx < Entry.Parts.Length; ++Idx)
		Out $= Entry.Parts[Idx];
	return Out;
}

//#region Statics

/// A player of the session whose log can be asked for (the host always: slot 0's state is not kept on a player).
static function bool IsAskable(UR_NetSpike Spike, int Slot)
{
	if (Slot == class'UR_Players'.const.HOST_SLOT)
		return true;
	return Spike.PlayerStates[Slot] != class'UR_Players'.const.STATE_EMPTY && Spike.PlayerStates[Slot] != class'UR_Players'.const.STATE_AWAY;
}

/// Client: the host asks for our log (CMD_LOG_REQUEST): sent over a few frames.
static function OnRequest(int InRequestId)
{
	local UR_LogUploader Uploader;

	Uploader = class'WorldInfo'.static.GetWorldInfo().Spawn(class'UR_LogUploader');
	Uploader.Start(InRequestId);
}

/// Host: a player's report asks for everyone's log (CMD_LOG_ASK): ours sent to it, the others asked, their parts
/// forwarded to it (OnPartForRelay).
static function OnAsk(int ReporterSlot, int InRequestId)
{
	local UR_NetSpike Spike;
	local UR_LogUploader Uploader;
	local array<byte> Params;
	local int Slot, NumAsked;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Spike.LogRelayIds.AddItem(InRequestId);
	Spike.LogRelaySlots.AddItem(ReporterSlot);
	class'UR_Players'.static.AddInt(InRequestId, Params);
	for (Slot = 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Slot == ReporterSlot || !IsAskable(Spike, Slot))
			continue;
		class'UR_Players'.static.SendToSlot(Slot, CMD_LOG_REQUEST, Params);
		++NumAsked;
	}
	class'UR_Log'.static.Add("ClientLogs: " $ class'UR_Players'.static.SlotName(ReporterSlot) $ "'s report wants everyone's log (request " $ InRequestId
		$ "): ours sent, " $ NumAsked $ " other player(s) asked");
	Uploader = class'WorldInfo'.static.GetWorldInfo().Spawn(class'UR_LogUploader');
	Uploader.TargetSlot = ReporterSlot;
	Uploader.Start(InRequestId);
}

/// Host: a part of a player's log for another player's report (CMD_LOG_PART of a CMD_LOG_ASK): forwarded to it.
/// False when the part is for no such report.
static function bool OnPartForRelay(int Slot, int InRequestId, int Part, int Total, string Text)
{
	local UR_NetSpike Spike;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Idx = Spike.LogRelayIds.Find(InRequestId);
	if (Idx == INDEX_NONE)
		return false;
	SendRelayPart(Spike.LogRelaySlots[Idx], Slot, InRequestId, Part, Total, Text);
	return true;
}

/// Host: a part of a log (ours: slot 0) sent to the player whose report asked for it.
static function SendRelayPart(int ReporterSlot, int SourceSlot, int InRequestId, int Part, int Total, string Text)
{
	local array<byte> Params;

	class'UR_Players'.static.AddInt(SourceSlot, Params);
	class'UR_Players'.static.AddInt(InRequestId, Params);
	class'UR_Players'.static.AddInt(Part, Params);
	class'UR_Players'.static.AddInt(Total, Params);
	class'UR_Players'.static.AddString(Text, Params);
	class'UR_Players'.static.SendToSlot(ReporterSlot, CMD_LOG_RELAY, Params);
}

static function int CountLines(string Text)
{
	local array<string> Lines;

	ParseStringIntoArray(Text, Lines, Chr(10), true);
	return Lines.Length;
}

static function AddInt32To(out array<byte> Bytes, int Value)
{
	Bytes.AddItem(Value & 255);
	Bytes.AddItem((Value >>> 8) & 255);
	Bytes.AddItem((Value >>> 16) & 255);
	Bytes.AddItem((Value >>> 24) & 255);
}

static function AddBytesTo(out array<byte> Bytes, const out array<byte> Value)
{
	local int Idx;

	AddInt32To(Bytes, Value.Length);
	for (Idx = 0; Idx < Value.Length; ++Idx)
		Bytes.AddItem(Value[Idx]);
}

//#endregion
