//---------------------------------------------------------------------------------------
//  FILE:    UR_CoopPoster.uc
//  PURPOSE: #125, the co-op poster: after a co-op mission, the game's automatic poster is replaced by one with the best
//           soldiers of each player and the players' names, in every player's poster gallery.
//           - The host picks them on its mission summary (UIMissionSummary), from the debrief's numbers (UR_DebriefStats:
//             the most kills, then the most damage dealt), alive and fit for the photobooth: the 2 best of each player
//             with 2 or 3 players, the best of each with 4 (6 at most: no formation holds more). Fewer than 2 players with
//             a soldier on it: the game's poster as usual.
//           - The formation: "Duo" for 2 soldiers, else a random one that holds them (the game's rule). The text: the
//             mission's name, then the players' names ("Fx & Max").
//           - The choice goes to the players (CMD_POSTER, with the mission's id: an old one is never used); each one
//             takes the same poster on its own summary (UR_Photobooth_CoopAutoGen), in its gallery for the campaign
//             (the host's, which the players play). The game's own poster is skipped (bUserPhotoTaken).
//           - Taken as soon as the summary shows (not at Continue, as the game does: #93, the players' notice delayed),
//             the 3D view faded out as the game does (the photo's camera takes it over). The host's Continue (its button,
//             its keys) waits for every player's poster (CMD_POSTER_DONE), PosterWaitSeconds at most.
//           One per summary (UR_CoopPosterListener), it goes with it.
//---------------------------------------------------------------------------------------

class UR_CoopPoster extends Actor config(Game);

const CMD_POSTER = "UR_Poster";          // H -> C (all): int the mission's id, string formation, the title, the names (UR_Chat.AddText), int count, count unit ids
const CMD_POSTER_DONE = "UR_PosterDone"; // C -> H: our poster is taken (or given up)

const MAX_SOLDIERS = 6;      // the largest formation
const MIN_PLAYERS = 2;

var config float PosterWaitSeconds; // 15: the host's Continue waits this long at most for the players' posters

var UR_Photobooth_CoopAutoGen AutoGen;
var float Elapsed;
var bool bChoiceDone;   // host: chosen (or the game's poster kept)
var bool bStarted;
var bool bTextSet;
var bool bTaken;
var bool bHolding;      // host: Continue held
var bool bHandlerOn;
var array<int> AwaitedSlots; // host: the players taking the poster

//---------------------------------------------------------------------------------------
// The summary's actor
//---------------------------------------------------------------------------------------

static function Ensure()
{
	local WorldInfo World;
	local UR_CoopPoster Existing;

	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.DynamicActors(class'UR_CoopPoster', Existing)
	{
		return;
	}
	World.Spawn(class'UR_CoopPoster');
}

static function UIMissionSummary SummaryScreen()
{
	if (`PRES == none || `PRES.ScreenStack == none)
		return none;
	return UIMissionSummary(`PRES.ScreenStack.GetFirstInstanceOf(class'UIMissionSummary'));
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}

static function int CurrentMissionID()
{
	local XComGameState_HeadquartersXCom XComHQ;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	return XComHQ != none ? XComHQ.MissionRef.ObjectID : 0;
}

event Tick(float DeltaTime)
{
	local UIMissionSummary Summary;
	local UR_NetSpike Spike;

	super.Tick(DeltaTime);
	Summary = SummaryScreen();
	Spike = GetSpike();
	if (Summary == none || Spike == none)
	{
		Destroy();
		return;
	}
	Elapsed += DeltaTime;
	if (class'UR_Session'.static.IsCoopHostActive())
	{
		if (!bChoiceDone)
			HostChoose(Spike);
		bChoiceDone = true;
		HostWait(Summary, Spike);
	}
	if (!bStarted && Spike.PosterUnitIDs.Length > 0 && Spike.PosterMissionID == CurrentMissionID())
		StartPhoto(Summary, Spike);
	if (AutoGen != none && !bTextSet)
		TrySetText(Spike);
}

event Destroyed()
{
	StopHandler();
	if (AutoGen != none)
		AutoGen.Destroy();
	AutoGen = none;
	super.Destroyed();
}

//---------------------------------------------------------------------------------------
// Host: the soldiers, the formation, the text
//---------------------------------------------------------------------------------------

/// A soldier's place among its player's best: the most kills, then the most damage dealt.
static function bool IsBetter(UR_NetSpike Spike, int Row, int Other)
{
	local int Kills, OtherKills;

	Kills = class'UR_DebriefStats'.static.StatOf(Spike, Row, class'UR_DebriefStats'.const.STAT_KILLS);
	OtherKills = class'UR_DebriefStats'.static.StatOf(Spike, Other, class'UR_DebriefStats'.const.STAT_KILLS);
	if (Kills != OtherKills)
		return Kills > OtherKills;
	return class'UR_DebriefStats'.static.StatOf(Spike, Row, class'UR_DebriefStats'.const.STAT_DEALT)
		> class'UR_DebriefStats'.static.StatOf(Spike, Other, class'UR_DebriefStats'.const.STAT_DEALT);
}

/// A player's soldiers fit for the photo, the best first.
static function array<int> BestRows(UR_NetSpike Spike, int Slot)
{
	local array<int> Rows;
	local XComGameState_Unit Unit;
	local int Row, Idx;

	Rows.Length = 0;
	for (Row = 0; Row < Spike.DebriefIDs.Length; ++Row)
	{
		if (Spike.DebriefSlots[Row] != Slot)
			continue;
		Unit = class'UR_DebriefStats'.static.GetUnit(Spike.DebriefIDs[Row]);
		if (Unit == none || !Unit.UnitIsValidForPhotobooth())
			continue;
		Idx = 0;
		while (Idx < Rows.Length && !IsBetter(Spike, Row, Rows[Idx]))
			++Idx;
		Rows.InsertItem(Idx, Row);
	}
	return Rows;
}

/// The formation for this many soldiers (the game's rule: Solo, Duo, else a random one that holds them).
static function name ChooseFormation(int NumSoldiers)
{
	local array<X2PropagandaPhotoTemplate> Formations;
	local array<name> Fitting;
	local int Idx;

	if (NumSoldiers == 1)
		return 'Solo';
	if (NumSoldiers == 2)
		return 'Duo';
	class'X2Photobooth'.static.GetPhotobooth().GetFormations(Formations);
	for (Idx = 0; Idx < Formations.Length; ++Idx)
	{
		if (Formations[Idx].DataName != 'Solo' && Formations[Idx].DataName != 'Duo' && Formations[Idx].NumSoldiers >= NumSoldiers)
			Fitting.AddItem(Formations[Idx].DataName);
	}
	return Fitting.Length > 0 ? Fitting[Rand(Fitting.Length)] : '';
}

/// "Fx & Max", "Fx, Max & Sam".
static function string JoinNames(array<int> Slots)
{
	local string Names;
	local int Idx;

	for (Idx = 0; Idx < Slots.Length; ++Idx)
	{
		if (Idx > 0)
			Names $= Idx == Slots.Length - 1 ? " & " : ", ";
		Names $= class'UR_Players'.static.SlotLabel(Slots[Idx]);
	}
	return Names;
}

static function string MissionTitle()
{
	local XComGameState_BattleData BattleData;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	return BattleData != none ? BattleData.m_strOpName : "";
}

/// The soldiers of the poster, sent to the players; none (the game's poster) with fewer than 2 players on it.
function HostChoose(UR_NetSpike Spike)
{
	local array<int> Slots, Rows, IDs;
	local int Slot, PerPlayer, Idx, Pick;
	local array<byte> Params;

	Spike.PosterUnitIDs.Length = 0;
	if (!Spike.bDebriefReady)
		return;
	for (Slot = 0; Slot < class'UR_Players'.const.MAX_PLAYERS; ++Slot)
	{
		// (through a local: BestRows(...).Length read 0 here, every soldier left out; autotest of 2026-12-18)
		Rows = BestRows(Spike, Slot);
		if (Rows.Length > 0)
			Slots.AddItem(Slot);
	}
	if (Slots.Length < MIN_PLAYERS)
	{
		class'UR_Log'.static.Add("Poster: " $ Slots.Length $ " player(s) with a soldier on it, the game's poster");
		return;
	}
	PerPlayer = Slots.Length >= 4 ? 1 : 2;
	for (Idx = 0; Idx < Slots.Length; ++Idx)
	{
		Rows = BestRows(Spike, Slots[Idx]);
		for (Pick = 0; Pick < Rows.Length && Pick < PerPlayer && IDs.Length < MAX_SOLDIERS; ++Pick)
			IDs.AddItem(Spike.DebriefIDs[Rows[Pick]]);
	}
	Spike.PosterUnitIDs = IDs;
	Spike.PosterMissionID = CurrentMissionID();
	Spike.PosterFormation = ChooseFormation(IDs.Length);
	Spike.PosterTitle = MissionTitle();
	Spike.PosterNames = JoinNames(Slots);

	class'UR_Players'.static.AddInt(Spike.PosterMissionID, Params);
	class'UR_Players'.static.AddString(string(Spike.PosterFormation), Params);
	class'UR_Chat'.static.AddText(Spike.PosterTitle, Params);
	class'UR_Chat'.static.AddText(Spike.PosterNames, Params);
	class'UR_Players'.static.AddInt(IDs.Length, Params);
	for (Idx = 0; Idx < IDs.Length; ++Idx)
		class'UR_Players'.static.AddInt(IDs[Idx], Params);
	AwaitedSlots.Length = 0;
	for (Slot = 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] == class'UR_Players'.const.STATE_SYNCED)
			AwaitedSlots.AddItem(Slot);
	}
	Spike.PosterDoneSlots.Length = 0;
	if (`XCOMNETMANAGER.HasConnections())
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_POSTER, Params);
	class'UR_Log'.static.Add("Poster: " $ IDs.Length $ " soldier(s) of " $ Slots.Length $ " players, formation " $ Spike.PosterFormation
		$ ", sent to " $ AwaitedSlots.Length $ " player(s)");
}

//---------------------------------------------------------------------------------------
// Both: the photo
//---------------------------------------------------------------------------------------

function StartPhoto(UIMissionSummary Summary, UR_NetSpike Spike)
{
	bStarted = true;
	Summary.bUserPhotoTaken = true; // (the game's own poster: not taken)
	// as the game: the photo's camera takes over the view (black behind the summary until the map goes)
	if (`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_LadderProgress', true) == none)
		class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().ClientSetCameraFade(true, MakeColor(0, 0, 0), vect2d(0, 1), 0.0);
	AutoGen = Spawn(class'UR_Photobooth_CoopAutoGen', self);
	AutoGen.ChosenIDs = Spike.PosterUnitIDs;
	AutoGen.FormationName = Spike.PosterFormation;
	AutoGen.Init();
	AutoGen.RequestPhoto(OnPhotoTaken);
	class'UR_Log'.static.Add("Poster: taking the co-op poster (" $ Spike.PosterUnitIDs.Length $ " soldier(s))");
}

/// The game wrote its own text once the soldiers are placed (its first phase): ours instead, before the capture
/// (the poster is captured a few frames later, AutoGenGetFrameDelay).
function TrySetText(UR_NetSpike Spike)
{
	local X2Photobooth Photobooth;

	Photobooth = class'X2Photobooth'.static.GetPhotobooth();
	if (Photobooth == none || Photobooth.m_kAutoGenCaptureState == eAGCS_Idle || Photobooth.m_kAutoGenCaptureState == eAGCS_TickPhase1)
		return;
	bTextSet = true;
	Photobooth.SetTextLayoutByType(eTLT_DoubleLine);
	if (Photobooth.GetNumTextBoxes() < 2)
	{
		Photobooth.SetTextBoxString(0, Spike.PosterTitle @ "-" @ Spike.PosterNames);
		return;
	}
	Photobooth.SetTextBoxString(0, Spike.PosterTitle);
	Photobooth.SetTextBoxString(1, Spike.PosterNames);
}

function OnPhotoTaken()
{
	local array<byte> Params;

	bTaken = true;
	if (AutoGen != none)
		AutoGen.Destroy(); // (as the game's summary does)
	AutoGen = none;
	class'UR_Log'.static.Add("Poster: the co-op poster is in the gallery");
	Params.Length = 0;
	if (!class'UR_Session'.static.IsCoopHostActive()) // (a player: the host waits for it)
		class'UR_Players'.static.SendToHost(CMD_POSTER_DONE, Params);
}

//---------------------------------------------------------------------------------------
// Network
//---------------------------------------------------------------------------------------

/// Client: the host's choice, taken on our summary (Tick).
static function OnPoster(array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Count, Idx;

	Spike = GetSpike();
	Spike.PosterMissionID = class'UR_Players'.static.GetInt(Params);
	Spike.PosterFormation = name(class'UR_Players'.static.GetString(Params));
	Spike.PosterTitle = class'UR_Chat'.static.GetText(Params);
	Spike.PosterNames = class'UR_Chat'.static.GetText(Params);
	Count = class'UR_Players'.static.GetInt(Params);
	Spike.PosterUnitIDs.Length = 0;
	for (Idx = 0; Idx < Count; ++Idx)
		Spike.PosterUnitIDs.AddItem(class'UR_Players'.static.GetInt(Params));
	class'UR_Log'.static.Add("Poster: the host's choice received, " $ Count $ " soldier(s)");
}

/// Host: a player's poster is taken.
static function OnDone(int Slot)
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike.PosterDoneSlots.Find(Slot) == INDEX_NONE)
		Spike.PosterDoneSlots.AddItem(Slot);
	class'UR_Log'.static.Add("Poster: the " $ class'UR_Players'.static.SlotName(Slot) $ "'s poster is taken");
}

//---------------------------------------------------------------------------------------
// Host: Continue waits for the posters
//---------------------------------------------------------------------------------------

function bool IsEveryoneDone(UR_NetSpike Spike)
{
	local int Idx;

	if (!bTaken)
		return false;
	for (Idx = 0; Idx < AwaitedSlots.Length; ++Idx)
	{
		if (Spike.PosterDoneSlots.Find(AwaitedSlots[Idx]) == INDEX_NONE && class'UR_Players'.static.GetState(AwaitedSlots[Idx]) == class'UR_Players'.const.STATE_SYNCED)
			return false;
	}
	return true;
}

function HostWait(UIMissionSummary Summary, UR_NetSpike Spike)
{
	local bool bHold;

	bHold = bStarted && Elapsed < PosterWaitSeconds && !IsEveryoneDone(Spike);
	if (bHold == bHolding)
		return;
	bHolding = bHold;
	if (Summary.NavHelp != none && Summary.NavHelp.ContinueButton != none)
	{
		if (bHold)
			Summary.NavHelp.ContinueButton.DisableButton();
		else
			Summary.NavHelp.ContinueButton.EnableButton();
	}
	if (bHold)
	{
		StartHandler();
		return;
	}
	StopHandler();
	class'UR_Log'.static.Add("Poster: Continue given back (" $ (IsEveryoneDone(Spike) ? "every poster taken" : "waited " $ int(Elapsed) $ " s") $ ")");
}

/// The summary's Continue keys, held while the posters are taken (its button is greyed).
function bool OnRawKey(name Key, int ActionMask, bool bCtrl, bool bAlt, bool bShift)
{
	if (!bHolding || SummaryScreen() == none)
		return false;
	return Key == 'Enter' || Key == 'SpaceBar' || Key == 'XboxTypeS_A';
}

function StartHandler()
{
	local XComInputBase Input;

	Input = XComInputBase(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().PlayerInput);
	if (bHandlerOn || Input == none)
		return;
	Input.SetRawInputHandler(OnRawKey);
	bHandlerOn = true;
}

function StopHandler()
{
	local PlayerController LocalPC;
	local XComInputBase Input;

	if (!bHandlerOn)
		return;
	bHandlerOn = false;
	LocalPC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	Input = LocalPC != none ? XComInputBase(LocalPC.PlayerInput) : none;
	if (Input == none)
		return;
	// (RemoveRawInputHandler pops an error dialog when ours isn't on top: see UR_UICoopScreen)
	if (Input.ListenersArray.Length > 0 && Input.ListenersArray[Input.ListenersArray.Length - 1] == OnRawKey)
		Input.RemoveRawInputHandler(OnRawKey);
	else
		Input.ListenersArray.RemoveItem(OnRawKey);
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // (the summary pauses the game)
}
