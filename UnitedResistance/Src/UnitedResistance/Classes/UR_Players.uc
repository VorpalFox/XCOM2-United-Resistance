//---------------------------------------------------------------------------------------
//  FILE:    UR_Players.uc
//  PURPOSE: Several players (up to MAX_PLAYERS): who is in the game, and the addressing of our commands.
//
//           Each game has its own player id, drawn once and kept in its config (UR_Settings.CoopPlayerId): the
//           game gives no reliable one (a client without Steam is "SteamworksNotInitialized#user@PC").
//           The host gives each player a slot: 0 for the host, 1 to 3 for the clients.
//           The list (in UR_NetSpike: PlayerIds, PlayerNames, PlayerStates, indexed by slot) is the co-op session:
//           it lives from "Host" on the main menu until the host leaves. A player can join at any time (main menu
//           or during a mission: the host then shares the mission with it, UR_NetSpike.HostAutoShare); a player
//           who leaves a mission keeps its slot (and its soldiers) until the mission ends.
//
//           Addressing: the game's remote commands do not say which connection they come from, and every send
//           goes to every connection. So a client's command starts with its slot (SendToHost), and the host's
//           starts with the slot it is for (SendToSlot, ALL_SLOTS for everybody); a client ignores the others.
//
//           Who is still there: a closed connection only gives a connection index. The host then calls the
//           roll (UR_RollCall); the clients answer UR_Present; the in-mission players that do not answer within
//           ROLL_CALL_DELAY are away (their soldiers go to the host until they come back).
//---------------------------------------------------------------------------------------

class UR_Players extends Object;

const MAX_PLAYERS = 4;
const HOST_SLOT = 0;
const MAX_NAME_LENGTH = 24; // a player's name, at most (CleanName)
const ALL_SLOTS = -1;
const ROLL_CALL_DELAY = 3.0;
const LOADING_TIMEOUT = 150.0; // seconds a player may take to load the mission before being marked away
const ENDING_TIMEOUT = 120.0;  // seconds a player may take to come back to the main menu after a mission

const CMD_HELLO = "UR_Hello";       // C -> H: string player id, string name, string connection token, string build id, string gameplay DLCs (repeated until answered)
const CMD_WELCOME = "UR_Welcome";   // H -> C (all): string player id, int slot
const CMD_REFUSED = "UR_Refused";   // H -> C (all): string player id, string reason
const CMD_ROSTER = "UR_Roster";     // H -> C (all): int count, then (string name, int state) per slot
const CMD_ROLL_CALL = "UR_RollCall"; // H -> C (all)
const CMD_PRESENT = "UR_Present";   // C -> H
const CMD_HOST_PLACE = "UR_HostPlace"; // H -> C (all): int where the host is: 0 main menu, 1 mission, 2 Avenger (UR_UITransfer)
const CMD_SUMMARY_SHOWN = "UR_Summary"; // H -> C (all): the host's mission summary is on screen (UR_HostSync): the clients show theirs
const CMD_MISSION_END = "UR_MissionEnd"; // H -> C (all): int where the host is now (as CMD_HOST_PLACE): it left the mission (session kept)
const CMD_NO_MAP = "UR_NoMap";      // C -> H: string map: the mission's map is not in this player's game (another mod's, #28), it leaves
const CMD_IN_MENU = "UR_InMenu";    // C -> H: back on the main menu after a mission, ready for the next one
const CMD_SESSION_CLOSED = "UR_Closed"; // H -> C (all): the host ended the session (LEAVE): do not try to reconnect

// Names of the players on screen (lobby lists, soldiers panel): "Host", "Player 2"..., each in its colour.
var localized string m_strHost;
var localized string m_strPlayer;  // "%N"
var localized string m_strYou;     // after the local player's name
var localized string m_strAway;    // after an absent player's name
var localized string m_strLoadingTag; // after the name of a player loading the mission

var array<string> GameplayDlcIds;   // DLC directories (X2DownloadableContentInfo.DLCIdentifier) that add gameplay
var array<string> GameplayDlcNames; // their names, same order

// Refusal reason handled by the client itself: it draws a new id and says hello again. Happens when a game's
// config was copied from another player's (a Sandboxie box reads the host's Documents until it writes its own).
const REASON_DUPLICATE_ID = "player id already in use";

// Player states (UR_NetSpike.PlayerStates). Not STATE_READY: enum values are global and case-insensitive in
// UnrealScript, and TcpLink's STATE_Ready (= 1) won over our constant inside this class.
const STATE_EMPTY = 0;     // free slot
const STATE_LOBBY = 1;     // connected, not in the host's mission (main menu; in a mission, the host shares it soon)
const STATE_LOADING = 2;   // the mission was sent, waiting for UR_ClientReady
const STATE_SYNCED = 3;     // synchronized
const STATE_AWAY = 4;      // left during the mission (soldiers controlled by the host)
const STATE_RETURNING = 5; // came back, the host will share the mission again (UR_NetSpike.HostAutoShare)
const STATE_ENDING = 6;    // the host left the mission, this player goes back to the main menu (then UR_InMenu: LOBBY)
const STATE_AVENGER = 7;   // level 3: on the Avenger with the host (strategy layer, read only; UR_NetSpike.ShareStrategy)

//---------------------------------------------------------------------------------------
// Roster (host)
//---------------------------------------------------------------------------------------

/// Host: a new game (UR_NetSpike.Host): only the host in the list, unlocked.
static function ResetRoster()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	Spike.PlayerIds.Length = 0;
	Spike.PlayerTokens.Length = 0;
	Spike.PlayerNames.Length = 0;
	Spike.PlayerStates.Length = 0;
	Spike.PlayerStateTimes.Length = 0;
	Spike.EndTurnReadySlots.Length = 0;
	Spike.LocalSlot = HOST_SLOT;
	// a new game: no soldier given yet (the soldiers panel fills the table, UR_Ownership)
	Spike.OwnedUnitIDs.Length = 0;
	Spike.OwnedUnitOwners.Length = 0;
	Spike.bOwnershipSet = false;
	Spike.PendingPlanUnitIDs.Length = 0; // the plan itself stays in the campaign (UR_Ownership.GetStoredPlayerId)
	Spike.PendingPlanPlayerIds.Length = 0;
	class'UR_Latency'.static.Reset();
	SetPlayer(HOST_SLOT, class'UR_Settings'.static.GetPlayerId(), class'UR_NetSpike'.static.GetLocalPlayerName(), STATE_SYNCED);
}

static function SetPlayer(int Slot, string PlayerId, string PlayerName, int NewState)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike.PlayerStates.Length <= Slot)
	{
		Spike.PlayerIds.Length = Slot + 1;
		Spike.PlayerTokens.Length = Slot + 1;
		Spike.PlayerNames.Length = Slot + 1;
		Spike.PlayerStates.Length = Slot + 1;
		Spike.PlayerStateTimes.Length = Slot + 1;
	}
	Spike.PlayerIds[Slot] = PlayerId;
	Spike.PlayerNames[Slot] = PlayerName;
	SetState(Slot, NewState);
}

static function SetState(int Slot, int NewState)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Slot < 0 || Slot >= Spike.PlayerStates.Length)
		return;
	Spike.PlayerStates[Slot] = NewState;
	Spike.PlayerStateTimes[Slot] = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
}

static function int GetState(int Slot)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	return (Spike != none && Slot >= 0 && Slot < Spike.PlayerStates.Length) ? Spike.PlayerStates[Slot] : STATE_EMPTY;
}

/// Seconds since the slot's state last changed.
static function float GetStateAge(int Slot)
{
	return class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - GetSpike().PlayerStateTimes[Slot];
}

static function int CountClients(int InState)
{
	local UR_NetSpike Spike;
	local int Slot, Count;

	Spike = GetSpike();
	for (Slot = HOST_SLOT + 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] == InState)
			++Count;
	}
	return Count;
}

/// Slots of the players in the mission or about to be (host first): the ones soldiers are split between.
static function GetPlayingSlots(out array<int> Slots)
{
	local UR_NetSpike Spike;
	local int Slot;

	Spike = GetSpike();
	Slots.Length = 0;
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] != STATE_EMPTY)
			Slots.AddItem(Slot);
	}
}

/// (diagnosis) "0:3 1:3 ..." slot:state for every slot.
static function string DescribeStates()
{
	local UR_NetSpike Spike;
	local string Text;
	local int Slot;

	Spike = GetSpike();
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Slot > 0)
			Text $= " ";
		Text $= "slot " $ Slot $ " raw=" $ Spike.PlayerStates[Slot] $ " get=" $ GetState(Slot) $ " present=" $ IsPresent(Slot);
	}
	return Text;
}

/// True if the player of this slot plays now (host, or a client synchronized or loading).
static function bool IsPresent(int Slot)
{
	local int PlayerState;

	if (Slot == HOST_SLOT)
		return true;
	PlayerState = GetState(Slot);
	return PlayerState == STATE_SYNCED || PlayerState == STATE_LOADING;
}

/// Host: a client said hello. Accept it (new player, or known player coming back), or refuse it (game full,
/// id already in use).
static function OnHello(string PlayerId, string PlayerName, string Token, string BuildId, string Dlcs)
{
	// Our DLCs and mods first (the same connection keeps the order): the client compares them with its own when the
	// answer comes (UR_ContentCheck). Then our popup, once per player.
	class'UR_ContentCheck'.static.SendLocal(class'UR_ContentCheck'.const.CMD_CONTENT_HOST, PlayerId);
	GetSpike().LastRefusal = "";
	AnswerHello(PlayerId, PlayerName, Token, BuildId, Dlcs);
	if (GetSpike().LastRefusal == "")
		SendHostPlace();
	if (GetSpike().LastRefusal != REASON_DUPLICATE_ID)
		class'UR_ContentCheck'.static.HostCheck(PlayerId, PlayerName, GetSpike().LastRefusal);
}

/// Host: where we are, to the players (a player on the way with us hides its main menu until it gets there:
/// UR_UITransfer).
static function SendHostPlace()
{
	local array<byte> Params;

	AddInt(GetHostPlace(), Params);
	SendToSlot(ALL_SLOTS, CMD_HOST_PLACE, Params);
}

/// Host: 0 main menu, 1 mission, 2 Avenger.
static function int GetHostPlace()
{
	return `TACTICALRULES != none ? 1 : (`HQPRES != none ? 2 : 0);
}

static function AnswerHello(string PlayerId, string PlayerName, string Token, string BuildId, string Dlcs)
{
	local UR_NetSpike Spike;
	local int Slot, SlotState;

	Spike = GetSpike();
	// Both games must run the same build of the mod (copied from the host's game): anything else desyncs.
	if (BuildId != class'UR_BuildInfo'.const.BUILD_ID)
	{
		Refuse(PlayerId, "different version of the mod (host: " $ class'UR_BuildInfo'.const.BUILD_ID $ ", yours: " $ (BuildId == "" ? "unknown" : BuildId) $ ")");
		return;
	}
	// The DLCs that add gameplay (units, items, maps) must be the same: a unit or item the client's game does not
	// know breaks the mission. The cosmetic ones may differ: the game ignores a body part it does not know.
	if (Dlcs != GameplayDlcs())
	{
		Refuse(PlayerId, "different DLCs (host: " $ DlcDisplayNames(GameplayDlcs()) $ "; yours: " $ DlcDisplayNames(Dlcs) $ ")");
		return;
	}
	Slot = Spike.PlayerIds.Find(PlayerId);
	// The same connection saying hello again (the client repeats it until answered): answer again, nothing else.
	if (Slot > HOST_SLOT && Token != "" && Slot < Spike.PlayerTokens.Length && Spike.PlayerTokens[Slot] == Token && GetState(Slot) != STATE_EMPTY)
	{
		Welcome(Slot);
		return;
	}
	SlotState = GetState(Slot);
	// A player of the mission that just ended, back on the main menu (its connection closed with the host's
	// server, UR_NetSpike.RestartServer): the same player, in the session again.
	if (Slot > HOST_SLOT && SlotState == STATE_ENDING)
	{
		Spike.PlayerNames[Slot] = PlayerName;
		Spike.PlayerTokens[Slot] = Token;
		SetState(Slot, STATE_LOBBY);
		class'UR_Log'.static.Add("Players: player " $ (Slot + 1) $ " is back on the main menu after the mission");
		Welcome(Slot);
		return;
	}
	// Same id as the host: two games share an id (a Sandboxie box reads the host's config until it has its own copy).
	if (Slot == HOST_SLOT)
	{
		Refuse(PlayerId, REASON_DUPLICATE_ID);
		return;
	}
	// A player of the main menu on a new connection: it lost the old one and reconnected (UR_NetSpike.StartReconnect;
	// measured: during the host's campaign intro, before the roll call removed it). The same player, same slot (it was
	// refused as a duplicate and came back as a new player).
	if (Slot != INDEX_NONE && (SlotState == STATE_LOBBY || SlotState == STATE_AVENGER))
	{
		Spike.PlayerNames[Slot] = PlayerName;
		Spike.PlayerTokens[Slot] = Token;
		SetState(Slot, STATE_LOBBY); // changed since the roll call of its old connection: not counted absent
		class'UR_Log'.static.Add("Players: player " $ (Slot + 1) $ " reconnected");
		Welcome(Slot);
		return;
	}
	if (Slot != INDEX_NONE && SlotState != STATE_EMPTY)
	{
		// A player of the current mission (away, or whose connection closed just now) is back.
		Spike.PlayerNames[Slot] = PlayerName;
		Spike.PlayerTokens[Slot] = Token;
		SetState(Slot, STATE_RETURNING); // UR_NetSpike.HostAutoShare shares the mission again
		class'UR_NetSpike'.static.Say("Player " $ (Slot + 1) $ " (" $ PlayerName $ ") is back, the mission will be shared again");
		Welcome(Slot);
		return;
	}
	for (Slot = HOST_SLOT + 1; Slot < MAX_PLAYERS; ++Slot)
	{
		if (GetState(Slot) == STATE_EMPTY)
		{
			SetPlayer(Slot, PlayerId, PlayerName, STATE_LOBBY);
			Spike.PlayerTokens[Slot] = Token;
			class'UR_NetSpike'.static.Say("Player " $ (Slot + 1) $ " (" $ PlayerName $ ") joined");
			Welcome(Slot);
			return;
		}
	}
	Refuse(PlayerId, "the game is full (" $ MAX_PLAYERS $ " players)");
}

static function Welcome(int Slot)
{
	local array<byte> Params;

	AddString(GetSpike().PlayerIds[Slot], Params);
	AddInt(Slot, Params);
	SendToSlot(ALL_SLOTS, CMD_WELCOME, Params);
	SendRoster();
	class'UR_Ownership'.static.SendPlan(); // the soldiers planned for it (a player coming back to the session)
}

static function Refuse(string PlayerId, string Reason)
{
	local array<byte> Params;

	class'UR_NetSpike'.static.Say("Player refused (" $ Reason $ ")");
	GetSpike().LastRefusal = Reason;
	AddString(PlayerId, Params);
	AddString(Reason, Params);
	SendToSlot(ALL_SLOTS, CMD_REFUSED, Params);
	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest() != none)
		class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest().OnRefused(Reason);
}

/// Host: names and states of every slot, to every client (unit flags, messages).
static function SendRoster()
{
	local UR_NetSpike Spike;
	local array<byte> Params;
	local int Slot;

	Spike = GetSpike();
	AddInt(Spike.PlayerStates.Length, Params);
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		AddString(Spike.PlayerNames[Slot], Params);
		AddInt(Spike.PlayerStates[Slot], Params);
		AddString(Spike.PlayerIds[Slot], Params); // (the clients colour every player's soldiers, UR_Ownership.OwnerSlotOf)
	}
	SendToSlot(ALL_SLOTS, CMD_ROSTER, Params);
	class'UR_Intents'.static.SendRights(); // (3.0: what the players may do on the Avenger)
	class'UR_Tweaks'.static.SendTweaks(); // (the optional tweaks the host switched off)
}

/// Host: a connection closed: who is still there?
static function StartRollCall()
{
	local UR_NetSpike Spike;
	local array<byte> Params;

	Spike = GetSpike();
	Spike.RollCallAnswers.Length = 0;
	Spike.RollCallStart = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	Spike.RollCallDeadline = Spike.RollCallStart + ROLL_CALL_DELAY;
	Spike.RollCallWorld = PathName(class'WorldInfo'.static.GetWorldInfo());
	Params.Length = 0;
	SendToSlot(ALL_SLOTS, CMD_ROLL_CALL, Params);
	class'UR_Log'.static.Add("Players: connection closed, roll call");
}

/// Host, called regularly (UR_HostSync, UR_HostTacticalListener): end of the roll call, loading timeouts.
static function UpdatePresence()
{
	local UR_NetSpike Spike;
	local int Slot, PlayerState;
	local bool bChanged;

	Spike = GetSpike();
	if (Spike != none && Spike.bHostingServer)
		Spike.GetConnectionDiag().HostTick(); // #108: "no connection received for N min"
	if (Spike == none || class'UR_NetSpike'.static.GetRole() != "host")
		return;
	class'UR_Latency'.static.HostTick(); // the players' latency, measured again now and then
	for (Slot = HOST_SLOT + 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		PlayerState = Spike.PlayerStates[Slot];
		if (PlayerState == STATE_ENDING && GetStateAge(Slot) > ENDING_TIMEOUT)
		{
			class'UR_NetSpike'.static.Say("Player " $ (Slot + 1) $ " (" $ Spike.PlayerNames[Slot] $ ") did not come back after the mission");
			SetState(Slot, STATE_EMPTY);
			bChanged = true;
		}
		else if (PlayerState == STATE_LOADING && GetStateAge(Slot) > LOADING_TIMEOUT)
		{
			class'UR_Log'.static.Add("Players: player " $ (Slot + 1) $ " did not finish loading the mission");
			OnLoadFailed(Slot);
			bChanged = true;
		}
	}
	// A roll call of another map is void: its times are on that map's clock. Playtest of 2026-12-21: called as the host
	// left its Avenger for the final mission, it ended a minute into the mission, every player taken for gone.
	if (Spike.RollCallDeadline > 0 && (Spike.RollCallWorld != PathName(class'WorldInfo'.static.GetWorldInfo())
		|| class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds < Spike.RollCallStart))
	{
		class'UR_Log'.static.Add("Players: the roll call of the previous map dropped");
		Spike.RollCallDeadline = 0;
	}
	if (Spike.RollCallDeadline > 0 && class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds >= Spike.RollCallDeadline)
	{
		Spike.RollCallDeadline = 0;
		for (Slot = HOST_SLOT + 1; Slot < Spike.PlayerStates.Length; ++Slot)
		{
			PlayerState = Spike.PlayerStates[Slot];
			// a player loading the map or coming back from the mission is checked by its own delay; a player whose
			// state changed since the call (joined again meanwhile: the call went to its old connection, or reached
			// it before our welcome) is there. Same time included: the hello of a player back from the mission came
			// in the frame of the call, right after a map load (playtest 3.3: player 4 removed, stuck on its menu).
			if (Spike.RollCallAnswers.Find(Slot) != INDEX_NONE || PlayerState == STATE_LOADING || PlayerState == STATE_EMPTY || PlayerState == STATE_AWAY
				|| PlayerState == STATE_ENDING || PlayerState == STATE_AVENGER || Spike.PlayerStateTimes[Slot] >= Spike.RollCallStart)
				continue;
			if (PlayerState == STATE_LOBBY || `TACTICALRULES == none)
			{
				// not in a mission: no soldiers to keep for this player
				class'UR_NetSpike'.static.Say("Player " $ (Slot + 1) $ " (" $ Spike.PlayerNames[Slot] $ ") left");
				SetState(Slot, STATE_EMPTY);
			}
			else
			{
				OnPlayerLost(Slot);
			}
			bChanged = true;
		}
	}
	if (bChanged)
		SendRoster();
}

static function OnPresent(int Slot)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike.RollCallAnswers.Find(Slot) == INDEX_NONE)
		Spike.RollCallAnswers.AddItem(Slot);
}

/// Host: the shared mission is over (the host left it: main menu, another mission). The players still connected go
/// back to the main menu and stay in the session (STATE_ENDING until they say UR_InMenu); the absent ones are
/// removed; the soldiers and the turn flags are forgotten. Returns true if there was a shared mission.
static function bool EndSharedMission()
{
	local UR_NetSpike Spike;
	local array<byte> Params;
	local int Slot, PlayerState;

	Spike = GetSpike();
	if (Spike == none || !Spike.bOwnershipSet)
		return false;
	Spike.bOwnershipSet = false;
	Spike.OwnedUnitIDs.Length = 0;
	Spike.OwnedUnitOwners.Length = 0;
	Spike.EndTurnReadySlots.Length = 0;
	Spike.PendingRemoteHackUnitID = 0;
	Spike.bWaitForPlayers = false;
	for (Slot = HOST_SLOT + 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		PlayerState = Spike.PlayerStates[Slot];
		if (PlayerState == STATE_AWAY)
			SetState(Slot, STATE_EMPTY);
		else if (PlayerState == STATE_LOADING || PlayerState == STATE_SYNCED)
			SetState(Slot, STATE_ENDING);
		else if (PlayerState == STATE_RETURNING)
			SetState(Slot, STATE_LOBBY); // it is on the main menu, joining again
	}
	Params.Length = 0;
	AddInt(GetHostPlace(), Params); // where we are now: a player opens our Avenger in advance if we are there
	SendToSlot(ALL_SLOTS, CMD_MISSION_END, Params);
	SendRoster();
	class'UR_NetSpike'.static.Say("Co-op: the shared mission is over, the players go back to the main menu");
	return true;
}

/// Host: the server is about to close while the game creates a new mission (UR_NetSpike.SuspendServer). Every player
/// will come back by itself (UR_NetSpike.PollJoin reconnects): like after a mission, they are accepted back in their
/// slot (STATE_ENDING, see OnHello). Their delay starts when the server opens again (RefreshEnding).
static function SuspendPlayers()
{
	local UR_NetSpike Spike;
	local int Slot;

	Spike = GetSpike();
	EndSharedMission();
	for (Slot = HOST_SLOT + 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] == STATE_LOBBY || Spike.PlayerStates[Slot] == STATE_AVENGER)
			SetState(Slot, STATE_ENDING);
	}
}

/// Host: the server opened again: the players coming back get their full delay from now.
static function RefreshEnding()
{
	local int Slot;

	for (Slot = HOST_SLOT + 1; Slot < GetSpike().PlayerStates.Length; ++Slot)
	{
		if (GetState(Slot) == STATE_ENDING)
			SetState(Slot, STATE_ENDING);
	}
}

/// Host: UR_InMenu, a player is back on the main menu after the mission.
static function OnBackInMenu(int Slot)
{
	if (GetState(Slot) != STATE_ENDING)
		return;
	SetState(Slot, STATE_LOBBY);
	SendRoster();
	class'UR_Log'.static.Add("Players: player " $ (Slot + 1) $ " is back on the main menu");
}

/// Host: UR_NoMap, a player cannot load our mission: not waited for.
static function OnNoMap(int Slot, string MapName)
{
	class'UR_Log'.static.Add("Players: player " $ (Slot + 1) $ " does not have the mission's map '" $ MapName $ "'");
	if (GetState(Slot) == STATE_LOADING)
		OnLoadFailed(Slot);
}

/// Host: a player who does not come into the mission, told for a while on the host's HUD (UR_HostTacticalListener).
static function OnLoadFailed(int Slot)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	Spike.HostNoticeLabel = ColoredSlotLabel(Slot);
	Spike.HostNoticeTime = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	OnPlayerLost(Slot);
}

/// Host: a player of the mission left: the host controls its soldiers until it is back.
static function OnPlayerLost(int Slot)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	SetState(Slot, STATE_AWAY);
	if (Spike.EndTurnReadySlots.Find(Slot) != INDEX_NONE)
		Spike.EndTurnReadySlots.RemoveItem(Slot);
	if (Spike.PendingRemoteHackUnitID != 0 && class'UR_Ownership'.static.GetOwner(Spike.PendingRemoteHackUnitID) == Slot)
		class'UR_UIHackingScreen'.static.HostApplyClientCancel(Spike.PendingRemoteHackUnitID); // nobody will choose the reward
	class'UR_UIUnitFlag'.static.RefreshAll();
	SendRoster(); // the other players learn that this one is away
	class'UR_NetSpike'.static.Say("Player " $ (Slot + 1) $ " (" $ Spike.PlayerNames[Slot] $ ") left: you control their soldiers until they come back (they can join again)");
	if (class'UR_NetSpike'.static.FindHostSync() != none)
		class'UR_NetSpike'.static.FindHostSync().OnClientLost(Slot);
	class'UR_TurnSync'.static.OnPlayerLeft();
	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest() != none)
		class'X2DownloadableContentInfo_UnitedResistance'.static.FindAutoTest().OnPlayerLost(Slot);
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// The installed DLCs that add gameplay, in a fixed order ("DLC_2 DLC_3 TLE" with all of them). War of the Chosen is
/// not listed: the mod requires it. The cosmetic ones (XCom_DLC_Day0: Resistance Warrior Pack, DLC_1: Anarchy's
/// Children) are left out on purpose.
static function string GameplayDlcs()
{
	local array<X2DownloadableContentInfo> Infos;
	local X2DownloadableContentInfo Info;
	local string Text, Dlc;
	local int Idx;

	Infos = `ONLINEEVENTMGR.GetDLCInfos(false);
	for (Idx = 0; Idx < default.GameplayDlcIds.Length; ++Idx)
	{
		Dlc = default.GameplayDlcIds[Idx];
		foreach Infos(Info)
		{
			if (Info.DLCIdentifier == Dlc)
			{
				Text $= (Text == "" ? "" : " ") $ Dlc;
				break;
			}
		}
	}
	return Text;
}

/// "DLC_2 TLE" -> "Alien Hunters, Tactical Legacy Pack" (for the refusal message).
static function string DlcDisplayNames(string Dlcs)
{
	local array<string> Ids;
	local string Text, Id;
	local int Idx;

	Ids = SplitString(Dlcs, " ", true);
	foreach Ids(Id)
	{
		Idx = default.GameplayDlcIds.Find(Id);
		Text $= (Text == "" ? "" : ", ") $ (Idx != INDEX_NONE ? default.GameplayDlcNames[Idx] : Id);
	}
	return Text == "" ? "none" : Text;
}

static function SendHello()
{
	local array<byte> Params;

	class'UR_ContentCheck'.static.SendLocal(class'UR_ContentCheck'.const.CMD_CONTENT_CLIENT, class'UR_Settings'.static.GetPlayerId()); // before the hello
	AddString(class'UR_Settings'.static.GetPlayerId(), Params);
	AddString(class'UR_NetSpike'.static.GetLocalPlayerName(), Params);
	AddString(GetSpike().HelloToken, Params);
	AddString(class'UR_BuildInfo'.const.BUILD_ID, Params);
	AddString(GameplayDlcs(), Params);
	class'UR_NetSpike'.static.GetNetMgr().SendRemoteCommand(CMD_HELLO, Params);
	class'UR_Log'.static.Add("Players: hello sent (gameplay DLCs: " $ DlcDisplayNames(GameplayDlcs()) $ ")");
}

static function ReceiveRoster(array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Count, Slot, PlayerState;
	local string PlayerName, PlayerId;

	Spike = GetSpike();
	Count = GetInt(Params);
	for (Slot = 0; Slot < Count; ++Slot)
	{
		PlayerName = GetString(Params);
		PlayerState = GetInt(Params);
		PlayerId = GetString(Params);
		if (PlayerId == "" && Slot < Spike.PlayerStates.Length)
			PlayerId = Spike.PlayerIds[Slot];
		SetPlayer(Slot, PlayerId, PlayerName, PlayerState);
	}
	Spike.PlayerStates.Length = Count;
	class'UR_UIUnitFlag'.static.RefreshAll();
}

//---------------------------------------------------------------------------------------
// Addressing
//---------------------------------------------------------------------------------------

/// Client: a command to the host, prefixed with our slot.
static function SendToHost(string Command, array<byte> Params)
{
	local array<byte> Prefixed;

	AddInt(GetSpike().LocalSlot, Prefixed);
	Append(Prefixed, Params);
	class'UR_NetSpike'.static.GetNetMgr().SendRemoteCommand(Command, Prefixed);
}

/// Host: a command for one client (or ALL_SLOTS), prefixed with its slot.
static function SendToSlot(int Slot, string Command, array<byte> Params)
{
	local array<byte> Prefixed;

	AddInt(Slot, Prefixed);
	Append(Prefixed, Params);
	class'UR_NetSpike'.static.GetNetMgr().SendRemoteCommand(Command, Prefixed);
}

/// Client: reads the slot a host command is for; true if it is for us.
static function bool ReadIsForMe(out array<byte> Params)
{
	local int Slot;

	Slot = GetInt(Params);
	return Slot == ALL_SLOTS || Slot == GetSpike().LocalSlot;
}

/// Commands sent by the clients (prefixed with the sender's slot).
static function bool IsClientCommand(string Command)
{
	return Command == class'UR_Actions'.const.CMD_ACTION || Command == class'UR_Actions'.const.CMD_END_TURN || Command == class'UR_TurnSync'.const.CMD_TAKE_BACK
		|| Command == class'UR_Actions'.const.CMD_HACK_CHOICE || Command == class'UR_Actions'.const.CMD_HACK_CANCEL
		|| Command == class'UR_NetSpike'.const.CMD_CLIENT_READY || Command == class'UR_NetSpike'.const.CMD_MOVE_REQUEST
		|| Command == CMD_PRESENT || Command == CMD_IN_MENU || Command == CMD_NO_MAP || Command == class'UR_GeoscapeSync'.const.CMD_ON_GEOSCAPE || Command == class'UR_StrategyChanges'.const.CMD_SQUAD_SLOT || Command == class'UR_StrategyChanges'.const.CMD_DISMISS || Command == class'UR_StrategyChanges'.const.CMD_CLASS_MOVIE || Command == class'UR_StrategyChanges'.const.CMD_GIVE_SOLDIER || Command == class'UR_SquadReady'.const.CMD_READY || Command == class'UR_SoldierBonds'.const.CMD_BOND || Command == class'UR_SoldierBonds'.const.CMD_BOND_NO || Command == class'UR_PlayerPlaces'.const.CMD_PLACE
		|| Command == class'UR_HistorySender'.const.CMD_XFER_ACK || Command == class'UR_NetSpike'.const.CMD_HISTORY_BASE
		|| Command == class'UR_Latency'.const.CMD_LATENCY_ANSWER || Command == class'UR_Latency'.const.CMD_CLIENT_HELD || Command == class'UR_Intents'.const.CMD_INTENT
		|| Command == class'UR_CovertActions'.const.CMD_COVERT_VIEW || Command == class'UR_Pings'.const.CMD_PING_REQUEST
		|| Command == class'UR_Chat'.const.CMD_CHAT_SEND || Command == class'UR_DebriefStats'.const.CMD_DEBRIEF_HERE || Command == class'UR_CoopPoster'.const.CMD_POSTER_DONE
		|| Command == class'UR_NetSpike'.const.CMD_AVENGER_OPEN || Command == class'UR_ClientLogs'.const.CMD_LOG_PART
		|| Command == class'UR_ClientLogs'.const.CMD_LOG_ASK || Command == class'UR_HistorySender'.const.CMD_PIECES_ASK
		|| Command == class'UR_TestAbilities'.const.CMD_ANSWER;
}

/// Commands sent by the host (prefixed with the slot they are for).
static function bool IsHostCommand(string Command)
{
	return Command == class'UR_Actions'.const.CMD_ACTION_RESULT || Command == class'UR_NetSpike'.const.CMD_LOAD_MISSION
		|| Command == class'UR_NetSpike'.const.CMD_MOVE_RESULT || Command == class'UR_TurnSync'.const.CMD_TURN_STATUS
		|| Command == class'UR_Ownership'.const.CMD_OWNERSHIP || Command == CMD_WELCOME || Command == CMD_REFUSED
		|| Command == CMD_ROSTER || Command == CMD_ROLL_CALL || Command == CMD_MISSION_END || Command == CMD_SUMMARY_SHOWN || Command == class'UR_Ownership'.const.CMD_PLAN
		|| Command == CMD_SESSION_CLOSED || Command == class'UR_NetSpike'.const.CMD_LOAD_STRATEGY || Command == class'UR_NetSpike'.const.CMD_SAVE_MAP
		|| Command == class'UR_StrategyChanges'.const.CMD_STRATEGY_RESULT || Command == class'UR_PostMission'.const.CMD_POST_MISSION || Command == class'UR_PostMission'.const.CMD_GEOSCAPE_TIME || Command == class'UR_AlertSync'.const.CMD_ALERT || Command == class'UR_AlertSync'.const.CMD_ALERT_CLOSE || Command == class'UR_AlertSync'.const.CMD_MISSION_WINDOW || Command == class'UR_GeoscapeSync'.const.CMD_MOVERS || Command == class'UR_AlertSync'.const.CMD_HOST_SCREEN || Command == class'UR_NarrativeSync'.const.CMD_NARRATIVE || Command == class'UR_SquadReady'.const.CMD_READY_STATE || Command == class'UR_Achievements'.const.CMD_ACHIEVEMENT || Command == CMD_HOST_PLACE || Command == class'UR_SoldierBonds'.const.CMD_BOND_NOTICE || Command == class'UR_IntroSync'.const.CMD_INTRO || Command == class'UR_PlayerPlaces'.const.CMD_PLACES
		|| Command == class'UR_HistorySender'.const.CMD_XFER_START || Command == class'UR_Latency'.const.CMD_LATENCY || Command == class'UR_Latency'.const.CMD_HOST_HELD
		|| Command == class'UR_Intents'.const.CMD_INTENT_RESULT || Command == class'UR_Intents'.const.CMD_INTENT_NOTICE || Command == class'UR_Intents'.const.CMD_INTENT_RIGHTS || Command == class'UR_Tweaks'.const.CMD_TWEAKS
		|| Command == class'UR_Pings'.const.CMD_PING_SHOW || Command == class'UR_Chat'.const.CMD_CHAT_SHOW
		|| Command == class'UR_DebriefStats'.const.CMD_DEBRIEF_SOLDIER || Command == class'UR_DebriefStats'.const.CMD_DEBRIEF_END
		|| Command == class'UR_CampaignRecords'.const.CMD_DEBRIEF_RECORD || Command == class'UR_CoopPoster'.const.CMD_POSTER
		|| Command == class'UR_ClientLogs'.const.CMD_LOG_REQUEST || Command == class'UR_ClientLogs'.const.CMD_LOG_RELAY
		|| Command == class'UR_HistorySender'.const.CMD_PIECE || Command == class'UR_TestAbilities'.const.CMD_ORDER;
}

/// The colour of each player (unit flags, turn status): host dark blue, then orange yellow, green, violet.
static function string SlotHtmlColor(int Slot)
{
	switch (Slot)
	{
	case 0: return "3A6EE8";
	case 1: return "F59E1B"; // (orange yellow: the game's yellow, FDCE2B, is its warnings' and its halo's for a waiting cinematic)
	case 2: return "53B45E";
	default: return "B46BE8";
	}
}

/// Text in the player's colour (HTML, for Flash text fields).
static function string ColorForSlot(string Text, int Slot)
{
	return "<font color='#" $ SlotHtmlColor(Slot) $ "'>" $ Text $ "</font>";
}

/// "Host" / "Player 2" in the player's colour (screens).
/// A player's name, else "Host", "Player 2".
static function string SlotLabel(int Slot)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike != none && Slot >= 0 && Slot < Spike.PlayerNames.Length && CleanName(Spike.PlayerNames[Slot]) != "")
		return CleanName(Spike.PlayerNames[Slot]);
	return Slot == HOST_SLOT ? default.m_strHost : Repl(default.m_strPlayer, "%N", string(Slot + 1));
}

/// A name fit to show (in HTML texts): no markup, MAX_NAME_LENGTH characters at most; "" for the game's placeholders
/// (no Steam: "Player", "SteamworksNotInitialized#...").
static function string CleanName(string RawName)
{
	local string Clean;

	if (RawName == "Player" || InStr(RawName, "SteamworksNotInitialized") != INDEX_NONE)
		return "";
	Clean = Repl(Repl(Repl(Repl(RawName, "<", ""), ">", ""), "&", ""), "\"", "");
	while (Left(Clean, 1) == " ")
		Clean = Mid(Clean, 1);
	while (Right(Clean, 1) == " ")
		Clean = Left(Clean, Len(Clean) - 1);
	return Left(Clean, MAX_NAME_LENGTH);
}

static function string ColoredSlotLabel(int Slot)
{
	return ColorForSlot(SlotLabel(Slot), Slot);
}

/// The players in the game, for the lobby lists: "Host, Player 2 (you), Player 3 (away)".
static function string RosterText(int LocalSlot)
{
	local UR_NetSpike Spike;
	local string Text;
	local int Slot;

	Spike = GetSpike();
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] == STATE_EMPTY)
			continue;
		Text $= (Text == "" ? "" : ", ") $ ColoredSlotLabel(Slot);
		if (Slot == LocalSlot)
			Text @= default.m_strYou;
		else if (Spike.PlayerStates[Slot] == STATE_AWAY)
			Text @= default.m_strAway;
	}
	return Text;
}

/// The players of the session, one per line (main menu box, Co-op screen): "Host (you)", "Player 2 (loading) 45 ms"...
/// bNoPing: without the latencies (what changes the list, not only its values).
static function string RosterLines(int LocalSlot, optional bool bNoPing)
{
	local UR_NetSpike Spike;
	local string Text, Line;
	local int Slot;

	Spike = GetSpike();
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] == STATE_EMPTY)
			continue;
		Line = ColoredSlotLabel(Slot);
		if (Slot == LocalSlot)
			Line @= default.m_strYou;
		else if (Spike.PlayerStates[Slot] == STATE_AWAY)
			Line @= default.m_strAway;
		else if (Spike.PlayerStates[Slot] == STATE_LOADING || Spike.PlayerStates[Slot] == STATE_RETURNING)
			Line @= default.m_strLoadingTag;
		if (!bNoPing && class'UR_Latency'.static.PingText(Slot) != "")
			Line @= class'UR_Latency'.static.PingText(Slot);
		Text $= (Text == "" ? "" : "<br/>") $ Line; // HTML text fields
	}
	return Text;
}

/// "the host" / "player 2" (for messages).
static function string SlotName(int Slot)
{
	return Slot == HOST_SLOT ? "host" : "player " $ (Slot + 1);
}

//---------------------------------------------------------------------------------------
// Helpers
//---------------------------------------------------------------------------------------

static function Append(out array<byte> Target, array<byte> Source)
{
	local int Idx;

	for (Idx = 0; Idx < Source.Length; ++Idx)
		Target.AddItem(Source[Idx]);
}

static function AddInt(int Value, out array<byte> Params)
{
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Value, Params);
}

static function AddString(string Value, out array<byte> Params)
{
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Value, Params);
}

static function int GetInt(out array<byte> Params)
{
	return class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
}

static function string GetString(out array<byte> Params)
{
	return class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}

defaultproperties
{
	GameplayDlcIds(0) = "DLC_2"
	GameplayDlcIds(1) = "DLC_3"
	GameplayDlcIds(2) = "TLE"
	GameplayDlcNames(0) = "Alien Hunters"
	GameplayDlcNames(1) = "Shen's Last Gift"
	GameplayDlcNames(2) = "Tactical Legacy Pack"
}
