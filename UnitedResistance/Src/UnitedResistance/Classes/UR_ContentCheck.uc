//---------------------------------------------------------------------------------------
//  FILE:    UR_ContentCheck.uc
//  PURPOSE: The installed DLCs and mods of the host and of each client, compared when the client joins: one popup,
//           once per player, on both games, a paragraph per level:
//           - blocking: the host refused the player (different gameplay DLCs or mod version, UR_Players.OnHello);
//           - mods: a gameplay mod present on one side only may desync the game (the game cannot tell a gameplay mod
//             from a visual one);
//           - cosmetic DLCs: no effect on the game (a body part the game does not know is shown as a basic one).
//           The lists go with the hello (client, CMD_CONTENT_CLIENT, before UR_Hello) and before the answer (host,
//           CMD_CONTENT_HOST, before UR_Welcome / UR_Refused): the same connection keeps the order.
//---------------------------------------------------------------------------------------

class UR_ContentCheck extends Object;

const CMD_CONTENT_CLIENT = "UR_ContentC"; // client -> host: player id, DLCs, mods (not prefixed with a slot)
const CMD_CONTENT_HOST = "UR_ContentH";   // host -> client: player id it is for, DLCs, mods

var localized string m_strTitle;
var localized string m_strHostTitle;      // "%PLAYER"
var localized string m_strBlocking;       // "%REASON"
var localized string m_strMods;
var localized string m_strDlcs;
var localized string m_strOnlyHost;       // "%LIST"
var localized string m_strOnlyYou;        // "%LIST"
var localized string m_strOnlyPlayer;     // "%PLAYER", "%LIST"
var localized string m_strMissingMap;     // the host's mission is on a map we do not have (UR_NetSpike.LeaveForMissingMap): the popup's title
var localized string m_strMissingMapText; // "%MAP"

var array<string> CosmeticDlcIds;         // display names of the DLCs that are not in UR_Players.GameplayDlcIds
var array<string> CosmeticDlcNames;

//---------------------------------------------------------------------------------------
// Lists
//---------------------------------------------------------------------------------------

/// The installed DLCs, "|" between them, without those that add gameplay (compared, and blocking, in UR_Players.OnHello).
static function string LocalDlcs()
{
	local array<string> Names;
	local string Text, Entry;

	Names = class'Helpers'.static.GetInstalledDLCNames();
	foreach Names(Entry)
	{
		if (class'UR_Players'.default.GameplayDlcIds.Find(Entry) != INDEX_NONE)
			continue;
		Text $= (Text == "" ? "" : "|") $ Entry;
	}
	if (IsFakeDiff())
		Text = Repl(Text, "DLC_1", "UR_FakeTestDlc"); // (automated test) a difference on each side
	return Text;
}

/// The active mods, "|" between them.
static function string LocalMods()
{
	local array<string> Names;
	local string Text, Entry;

	Names = class'Helpers'.static.GetInstalledModNames();
	foreach Names(Entry)
		Text $= (Text == "" ? "" : "|") $ Entry;
	if (IsFakeDiff())
		Text $= (Text == "" ? "" : "|") $ "UR_FakeTestMod";
	return Text;
}

/// (automated test, -ContentDiff) the client pretends to have a mod and a DLC the host does not have, and to miss one.
static function bool IsFakeDiff()
{
	local UR_AutoTest Test;

	Test = class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest();
	return Test != none && Test.FakeContentDiff && Test.Role != "host";
}

/// Sends our lists (client: to the host, before the hello; host: to the client PlayerId, before the answer).
static function SendLocal(string Command, string PlayerId)
{
	local array<byte> Params;

	class'UR_Players'.static.AddString(PlayerId, Params);
	class'UR_Players'.static.AddString(LocalDlcs(), Params);
	class'UR_Players'.static.AddString(LocalMods(), Params);
	class'UR_NetSpike'.static.GetNetMgr().SendRemoteCommand(Command, Params);
}

/// Host: a client's lists (kept until its hello is answered); client: the host's lists, if they are for us.
static function OnReceive(string Command, array<byte> Params)
{
	local UR_NetSpike Spike;
	local string PlayerId, Dlcs, Mods;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	PlayerId = class'UR_Players'.static.GetString(Params);
	Dlcs = class'UR_Players'.static.GetString(Params);
	Mods = class'UR_Players'.static.GetString(Params);
	if (Command == CMD_CONTENT_CLIENT)
	{
		if (Spike.GetRole() != "host")
			return;
		Idx = Spike.ContentPlayerIds.Find(PlayerId);
		if (Idx == INDEX_NONE)
		{
			Idx = Spike.ContentPlayerIds.Length;
			Spike.ContentPlayerIds.AddItem(PlayerId);
			Spike.ContentDlcs.AddItem("");
			Spike.ContentMods.AddItem("");
		}
		Spike.ContentDlcs[Idx] = Dlcs;
		Spike.ContentMods[Idx] = Mods;
	}
	else if (PlayerId == class'UR_Settings'.static.GetPlayerId())
	{
		Spike.HostContentDlcs = Dlcs;
		Spike.HostContentMods = Mods;
		Spike.bHostContentReceived = true;
	}
}

//---------------------------------------------------------------------------------------
// Popups
//---------------------------------------------------------------------------------------

/// Host, the hello of PlayerId answered (Refusal: the reason, "" if welcomed): the popup, once per player.
static function HostCheck(string PlayerId, string PlayerName, string Refusal)
{
	local UR_NetSpike Spike;
	local string Text, Who;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Idx = Spike.ContentPlayerIds.Find(PlayerId);
	if (Idx == INDEX_NONE || Spike.ContentWarnedIds.Find(PlayerId) != INDEX_NONE)
		return; // lists not received (should not happen: they come before the hello), or already shown
	Spike.ContentWarnedIds.AddItem(PlayerId);
	Who = PlayerName != "" ? PlayerName : PlayerId;
	Text = BuildText(Refusal, LocalDlcs(), Spike.ContentDlcs[Idx], LocalMods(), Spike.ContentMods[Idx],
		default.m_strOnlyHost, Repl(default.m_strOnlyPlayer, "%PLAYER", Who));
	if (Text == "")
		return;
	class'UR_Log'.static.Add("ContentCheck: differences with " $ Who $ (Refusal != "" ? " (refused)" : "") $ ": " $ Text);
	Show(Repl(default.m_strHostTitle, "%PLAYER", Who), Text, Refusal != "", HasModDiff(LocalMods(), Spike.ContentMods[Idx]));
}

/// Client, welcomed or refused by the host (Refusal: the reason, "" if welcomed): the popup, once per session.
static function ClientCheck(string Refusal)
{
	local UR_NetSpike Spike;
	local string Text, HostKey;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	// Once per host (not again when coming back from a mission: the client joins the same host again).
	HostKey = Spike.JoinAddress $ ":" $ Spike.JoinPort;
	if (Spike.ContentCheckedHost == HostKey)
		return;
	Spike.ContentCheckedHost = HostKey;
	if (!Spike.bHostContentReceived)
	{
		class'UR_Log'.static.Add("ContentCheck: the host's lists did not arrive, nothing to compare");
		return;
	}
	Text = BuildText(Refusal, LocalDlcs(), Spike.HostContentDlcs, LocalMods(), Spike.HostContentMods, default.m_strOnlyYou, default.m_strOnlyHost);
	if (Text == "")
	{
		class'UR_Log'.static.Add("ContentCheck: same DLCs and mods as the host");
		return;
	}
	class'UR_Log'.static.Add("ContentCheck: differences with the host" $ (Refusal != "" ? " (refused)" : "") $ ": " $ Text);
	++Spike.NumContentPopups;
	Show(default.m_strTitle, Text, Refusal != "", HasModDiff(LocalMods(), Spike.HostContentMods));
}

/// The popup's text: blocking, then mods, then cosmetic DLCs; "" if nothing to say. Ours: the local lists, Theirs: the
/// other side's. OnlyOursLabel / OnlyTheirsLabel: the line of the entries found only on our / their side ("%LIST").
static function string BuildText(string Refusal, string OurDlcs, string TheirDlcs, string OurMods, string TheirMods,
	string OnlyOursLabel, string OnlyTheirsLabel)
{
	local string Text, Lists;

	if (Refusal != "")
		Text = Repl(default.m_strBlocking, "%REASON", Refusal);
	Lists = DiffLines(OurMods, TheirMods, OnlyOursLabel, OnlyTheirsLabel, false);
	if (Lists != "")
		Text $= (Text == "" ? "" : "\n\n") $ default.m_strMods $ Lists;
	Lists = DiffLines(OurDlcs, TheirDlcs, OnlyOursLabel, OnlyTheirsLabel, true);
	if (Lists != "")
		Text $= (Text == "" ? "" : "\n\n") $ default.m_strDlcs $ Lists;
	return Text;
}

/// One line per side that has entries the other lacks ("\n" before each), "" if the lists are the same.
static function string DiffLines(string Ours, string Theirs, string OnlyOursLabel, string OnlyTheirsLabel, bool bDlcNames)
{
	local string OnlyOurs, OnlyTheirs, Text;

	OnlyOurs = Missing(Ours, Theirs, bDlcNames);
	OnlyTheirs = Missing(Theirs, Ours, bDlcNames);
	if (OnlyOurs != "")
		Text $= "\n" $ Repl(OnlyOursLabel, "%LIST", OnlyOurs);
	if (OnlyTheirs != "")
		Text $= "\n" $ Repl(OnlyTheirsLabel, "%LIST", OnlyTheirs);
	return Text;
}
/// The entries of A that B lacks, ", " between them ("" if none).
static function string Missing(string A, string B, bool bDlcNames)
{
	local array<string> ListA, ListB;
	local string Entry, Text;

	ListA = SplitString(A, "|", true);
	ListB = SplitString(B, "|", true);
	foreach ListA(Entry)
	{
		if (ListB.Find(Entry) == INDEX_NONE)
			Text $= (Text == "" ? "" : ", ") $ (bDlcNames ? DlcName(Entry) : Entry);
	}
	return Text;
}

static function bool HasModDiff(string A, string B)
{
	return Missing(A, B, false) != "" || Missing(B, A, false) != "";
}

static function string DlcName(string Id)
{
	local int Idx;

	Idx = default.CosmeticDlcIds.Find(Id);
	return Idx != INDEX_NONE ? default.CosmeticDlcNames[Idx] : Id;
}

/// Client, out of the session: the host's mission is on a map only it has.
static function ShowMissingMap(string MapName)
{
	Show(default.m_strMissingMap, Repl(default.m_strMissingMapText, "%MAP", MapName), true, false);
}

/// The popup: red if blocking, yellow if mods differ, else normal.
static function Show(string Title, string Text, bool bBlocking, bool bMods)
{
	local XComPlayerController PC;
	local TDialogueBoxData Data;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none || PC.Pres == none)
		return;
	if (bBlocking)
		Data.eType = eDialog_Warning;
	else if (bMods)
		Data.eType = eDialog_Alert;
	else
		Data.eType = eDialog_Normal;
	Data.strTitle = Title;
	Data.strText = Text;
	Data.strAccept = class'UIUtilities_Text'.default.m_strGenericOK;
	PC.Pres.UIRaiseDialog(Data);
}

defaultproperties
{
	CosmeticDlcIds(0) = "XCom_DLC_Day0"
	CosmeticDlcNames(0) = "Resistance Warrior Pack"
	CosmeticDlcIds(1) = "DLC_1"
	CosmeticDlcNames(1) = "Anarchy's Children"
	CosmeticDlcIds(2) = "UR_FakeTestDlc"
	CosmeticDlcNames(2) = "UR_FakeTestDlc (test)"
}
