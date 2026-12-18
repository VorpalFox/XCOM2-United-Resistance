//---------------------------------------------------------------------------------------
//  FILE:    UR_Debrief.uc
//  PURPOSE: #95, the mission debrief on the after-action screen (the squad lined up: the host's UIAfterAction, a client's
//           UR_UIAfterAction), a bit of friendly competition. Two semi-transparent boxes, the highlights at the top centre and
//           the statistics in the top right corner (the
//           clicks go through them but on the feats' lines: the promotions stay at hand), from the host's numbers
//           (UR_DebriefStats):
//           - the best of the mission: one line per feat, a short title (Grim Reaper, Eagle Eye...; what it measures in
//             its tooltip), then the funny ones (the tourist, most misses...), then the titles earned (fixed thresholds);
//             the soldier's name in a box of its player's colour (as Age of Empires III's skirmish recap: one colour
//             all over, that player did great); the funny ones' titles are jokes, the best ones' serious;
//           - the statistics: a column per player (kills, accuracy, damage dealt, taken, absorbed, healed), the best of
//             each line in its player's colour, in a grid (faint lines inside, a clear border around).
//           Waiting for everyone: a client on its after-action screen tells the host (UR_DebriefStats.SendHere, no
//           button); the host's Continue stays greyed ("waiting for the other squads") until every player still in the
//           game is there, then MinShowSeconds more, so that everyone sees the debrief (MaxWaitSeconds at most: a game
//           stuck elsewhere). Its keys (Escape, B, right click) are held meanwhile.
//           The campaign records beaten this mission at the end of the left side ("New record!", UR_CampaignRecords),
//           written in the campaign by the host here.
//           One per after-action screen (UR_DebriefListener), it goes with it.
//---------------------------------------------------------------------------------------

class UR_Debrief extends Actor config(Game);

const FEAT_KILLS = 0;
const FEAT_DODGES = 1;
const FEAT_ACCURACY = 2;
const FEAT_TAKEN = 3;
const FEAT_DEALT = 4;
const FEAT_HEALED = 5;
const FEAT_OBJECTIVES = 6;
const FEAT_TILES = 7;
const FEAT_BIGGEST_HIT = 8;
const FEAT_OVERWATCH_KILLS = 9;
const FEAT_TOURIST = 10;       // the funny ones from here
const FEAT_MISSES = 11;
const FEAT_FRIENDLY = 12;
const FEAT_TARGETED = 13;
const FEAT_WORST_MISS = 14;
const FEAT_SURVIVOR = 15;
const NUM_FEATS = 16;

const TITLE_RAMBO = 0;
const TITLE_STORMTROOPER = 1;
const TITLE_UNTOUCHABLE = 2;
const TITLE_ANGEL = 3;
const TITLE_MARATHON = 4;
const NUM_TITLES = 5;

const ROW_KILLS = 0;
const ROW_ACCURACY = 1;
const ROW_DEALT = 2;
const ROW_TAKEN = 3;
const ROW_ABSORBED = 4;
const ROW_HEALED = 5;
const NUM_ROWS = 6;

const PANEL_MARGIN = 20;        // from the screen's top right corner
const LINE_HEIGHT = 32;         // a highlight's row: its title's box, then a gap
const LABEL_WIDTH = 210;        // the highlights' titles, in boxes all this wide (the names aligned)
const LABEL_GAP = 6;            // between a title's box and its name's
const VALUE_ALPHA = 85;         // the names' boxes, in their players' colours: the name in white, the value in black
const SOLDIER_NAME_COLOR = "FFFFFF";
const FEAT_VALUE_COLOR = "000000";
const LABEL_HEIGHT = 28;
const LABEL_ALPHA = 75;
const BOX_TITLE_HEIGHT = 42;    // each box's title
const BOX_PADDING = 16;
const BOX_GAP = 24;
const FEATS_WIDTH = 720;
const TABLE_LABEL_WIDTH = 250;
const TABLE_COLUMN_WIDTH = 110;
const CELL_PADDING = 8;
const TABLE_ROW_HEIGHT = 32;
const TABLE_HEAD_HEIGHT = 58;   // the players' names: room for two lines
const CELL_TEXT_Y = 3;          // a cell's text under its row's top line
const MAX_LEFT_LINES = 30;
const BACKGROUND_ALPHA = 55;
const STATS_ALPHA = 75;         // the statistics' box: darker, for the grid
const SECTION_FONT_SIZE = 26;   // the boxes' titles
const GRID_INNER_ALPHA = 15;    // the table's lines inside: faint
const GRID_BORDER_ALPHA = 80;   // and around it: clear
const FONT_SIZE = 20;
const OTHER_VALUE_COLOR = "BFBFBF";

var config float MinShowSeconds;   // 4: the host's Continue greyed this long once every player is there
var config float MaxWaitSeconds;   // 120: the players waited for at most this long
var config int MinShotsForAccuracy; // 3: the best accuracy needs this many shots
var config int RamboKills;         // the titles' thresholds, per mission
var config int StormtrooperMisses; // missed at 80% or more
var config int UntouchableDodges;
var config int AngelHealed;
var config int MarathonTiles;

var localized string m_strWaiting;
var localized string m_strFeatValue;           // beside a feat's title: %NAME (%VALUE)
var localized array<string> m_strFeats;        // by FEAT_...: a short title
var localized array<string> m_strFeatHelp;     // by FEAT_...: what it measures (tooltip; %N the shots of the accuracy)
var localized array<string> m_strTitleHelp;    // by TITLE_...: what earns it (tooltip; %N the threshold)
var localized string m_strFeatsTitle;          // the boxes' titles
var localized string m_strStatsTitle;
var localized string m_strTitlesHeader;
var localized array<string> m_strTitles;       // by TITLE_...
var localized array<string> m_strRows;         // by ROW_...
var localized string m_strHP;                  // the survivor's value: %N HP

var float Elapsed;
var float AllHereAt;
var bool bHereSent;
var bool bDrawn;
var bool bWaiting;      // host: Continue held
var bool bHandlerOn;

//---------------------------------------------------------------------------------------
// The screen's actor
//---------------------------------------------------------------------------------------

static function Ensure()
{
	local WorldInfo World;
	local UR_Debrief Existing;

	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.DynamicActors(class'UR_Debrief', Existing)
	{
		return;
	}
	World.Spawn(class'UR_Debrief');
}

static function UIAfterAction AfterActionScreen()
{
	if (`HQPRES == none || `HQPRES.ScreenStack == none)
		return none;
	return UIAfterAction(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UIAfterAction'));
}

event Tick(float DeltaTime)
{
	local UIAfterAction Screen;
	local UR_NetSpike Spike;

	super.Tick(DeltaTime);
	Screen = AfterActionScreen();
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Screen == none || Spike == none)
	{
		StopHandler();
		Destroy();
		return;
	}
	Elapsed += DeltaTime;
	if (class'UR_HQGame'.static.IsStrategyClient())
	{
		if (!bHereSent)
			class'UR_DebriefStats'.static.SendHere();
		bHereSent = true;
	}
	else if (class'UR_AutosaveMgr'.static.IsHostingSession() && Spike.bDebriefReady)
	{
		class'UR_CampaignRecords'.static.WritePending(Spike); // (once: nothing left to write after)
		HostWait(Screen, Spike);
	}
	if (Spike.bDebriefReady && !bDrawn)
	{
		Draw(Screen, Spike);
		bDrawn = true;
	}
	ShowWaiting(Screen);
}

event Destroyed()
{
	StopHandler();
	super.Destroyed();
}

//---------------------------------------------------------------------------------------
// Host: waiting for everyone
//---------------------------------------------------------------------------------------

/// The players still in the game (not gone back to the main menu, not away) not on their after-action screen yet.
static function int CountMissing(UR_NetSpike Spike)
{
	local int Slot, Missing;

	for (Slot = 1; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Spike.PlayerStates[Slot] == class'UR_Players'.const.STATE_EMPTY || Spike.PlayerStates[Slot] == class'UR_Players'.const.STATE_LOBBY
			|| Spike.PlayerStates[Slot] == class'UR_Players'.const.STATE_AWAY)
			continue;
		if (Spike.DebriefArrived.Find(Slot) == INDEX_NONE)
			++Missing;
	}
	return Missing;
}

function HostWait(UIAfterAction Screen, UR_NetSpike Spike)
{
	if (CountMissing(Spike) > 0 && Elapsed < MaxWaitSeconds)
	{
		AllHereAt = -1;
		Hold(Screen, true);
		return;
	}
	if (AllHereAt < 0)
		AllHereAt = Elapsed;
	Hold(Screen, Elapsed - AllHereAt < MinShowSeconds);
}

/// Continue greyed (its button, its keys) or given back. Only while the after-action screen is on top (the navigation
/// help is the top screen's).
function Hold(UIAfterAction Screen, bool bHold)
{
	local UINavigationHelp NavHelp;

	if (!bHold)
	{
		if (bWaiting)
		{
			bWaiting = false;
			StopHandler();
			// (AddContinueButton reuses the greyed button without enabling it: given back here)
			NavHelp = `HQPRES.m_kAvengerHUD != none ? `HQPRES.m_kAvengerHUD.NavHelp : none;
			if (NavHelp != none && NavHelp.ContinueButton != none && NavHelp.ContinueButton.IsDisabled)
				NavHelp.ContinueButton.SetDisabled(false);
			Screen.UpdateNavHelp(); // (its Continue again)
			class'UR_Log'.static.Add("Debrief: every player saw it, the host may go on");
		}
		return;
	}
	if (!bWaiting)
		class'UR_Log'.static.Add("Debrief: the host's Continue held, waiting for the players");
	bWaiting = true;
	StartHandler();
	if (`HQPRES.ScreenStack.GetCurrentScreen() != Screen)
		return;
	NavHelp = `HQPRES.m_kAvengerHUD != none ? `HQPRES.m_kAvengerHUD.NavHelp : none;
	if (NavHelp != none && NavHelp.ContinueButton != none && !NavHelp.ContinueButton.IsDisabled)
		NavHelp.ContinueButton.SetDisabled(true, m_strWaiting);
}

/// The after-action screen's Continue keys, held while waiting (its button is greyed).
function bool OnRawKey(name Key, int ActionMask, bool bCtrl, bool bAlt, bool bShift)
{
	if (!bWaiting || AfterActionScreen() == none || `HQPRES.ScreenStack.GetCurrentScreen() != AfterActionScreen())
		return false;
	return Key == 'Escape' || Key == 'RightMouseButton' || Key == 'XboxTypeS_B' || Key == 'XboxTypeS_X';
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
	local PlayerController PC;
	local XComInputBase Input;

	if (!bHandlerOn)
		return;
	bHandlerOn = false;
	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	Input = PC != none ? XComInputBase(PC.PlayerInput) : none;
	if (Input == none)
		return;
	// (RemoveRawInputHandler pops an error dialog when ours isn't on top: see UR_UICoopScreen)
	if (Input.ListenersArray.Length > 0 && Input.ListenersArray[Input.ListenersArray.Length - 1] == OnRawKey)
		Input.RemoveRawInputHandler(OnRawKey);
	else
		Input.ListenersArray.RemoveItem(OnRawKey);
}

/// The host's line under the panel while players are missing.
function ShowWaiting(UIAfterAction Screen)
{
	local UIPanel Panel;
	local UIText Status;
	local bool bShow;

	Panel = Screen.GetChildByName('UR_Debrief', false);
	Status = Panel != none ? UIText(Panel.GetChildByName('UR_DebriefStatus', false)) : none;
	if (Status == none)
		return;
	bShow = bWaiting && AllHereAt < 0;
	if (bShow != Status.bIsVisible)
	{
		if (bShow)
			Status.Show();
		else
			Status.Hide();
	}
}

//---------------------------------------------------------------------------------------
// The numbers
//---------------------------------------------------------------------------------------

static function int StatValue(UR_NetSpike Spike, int Row, int Index)
{
	return class'UR_DebriefStats'.static.StatOf(Spike, Row, Index);
}

/// A soldier's score for a feat (the highest wins), false if not in the running.
static function bool FeatScore(UR_NetSpike Spike, int Feat, int Row, out int Score)
{
	local int Shots;

	switch (Feat)
	{
	case FEAT_KILLS:           Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_KILLS); break;
	case FEAT_DODGES:          Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_DODGES); break;
	case FEAT_TAKEN:           Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_TAKEN); break;
	case FEAT_DEALT:           Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_DEALT); break;
	case FEAT_HEALED:          Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_HEALED); break;
	case FEAT_OBJECTIVES:      Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_OBJECTIVES); break;
	case FEAT_TILES:           Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_TILES); break;
	case FEAT_BIGGEST_HIT:     Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_BIGGEST_HIT); break;
	case FEAT_OVERWATCH_KILLS: Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_OVERWATCH_KILLS); break;
	case FEAT_MISSES:          Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_MISSES); break;
	case FEAT_FRIENDLY:        Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_FRIENDLY); break;
	case FEAT_TARGETED:        Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_TARGETED); break;
	case FEAT_WORST_MISS:      Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_WORST_MISS); break;
	case FEAT_ACCURACY:
		Shots = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_SHOTS);
		if (Shots < Max(1, default.MinShotsForAccuracy))
			return false;
		Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_HITS) * 100 / Shots;
		return true;
	case FEAT_TOURIST:
		if (StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_KILLS) > 0)
			return false;
		Score = StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_TILES);
		break;
	case FEAT_SURVIVOR:
		// alive, and half of the HP lost at least (playtest of 2026-12-18: not a survivor at full health)
		if (StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_DEAD) != 0
			|| StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_FINAL_HP) * 2 > StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_MAX_HP))
			return false;
		Score = -StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_FINAL_HP); // (the fewest HP wins)
		return true;
	default:
		return false;
	}
	return Score > 0;
}

/// The soldier who did best at a feat (the first one on a tie), INDEX_NONE if nobody is in the running.
static function int BestRow(UR_NetSpike Spike, int Feat, out int BestScore)
{
	local int Row, Best, Score;

	Best = INDEX_NONE;
	for (Row = 0; Row < Spike.DebriefIDs.Length; ++Row)
	{
		if (FeatScore(Spike, Feat, Row, Score) && (Best == INDEX_NONE || Score > BestScore))
		{
			Best = Row;
			BestScore = Score;
		}
	}
	return Best;
}

/// Kills in hundredths: "3", "2.5".
static function string KillsText(int Hundredths)
{
	local int Tenths;

	Tenths = Round(Hundredths / 10.0);
	return (Tenths / 10) $ (Tenths % 10 != 0 ? "." $ (Tenths % 10) : "");
}

static function string FeatValueText(int Feat, int Score)
{
	switch (Feat)
	{
	case FEAT_KILLS:      return KillsText(Score);
	case FEAT_ACCURACY:
	case FEAT_WORST_MISS: return Score $ "%";
	case FEAT_SURVIVOR:   return Repl(default.m_strHP, "%N", string(-Score));
	}
	return string(Score);
}

/// A soldier earned this title this mission.
static function bool HasTitle(UR_NetSpike Spike, int Title, int Row)
{
	switch (Title)
	{
	case TITLE_RAMBO:        return default.RamboKills > 0 && StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_KILLS) >= default.RamboKills * 100;
	case TITLE_STORMTROOPER: return default.StormtrooperMisses > 0 && StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_BAD_MISSES) >= default.StormtrooperMisses;
	case TITLE_UNTOUCHABLE:  return default.UntouchableDodges > 0 && StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_DODGES) >= default.UntouchableDodges;
	case TITLE_ANGEL:        return default.AngelHealed > 0 && StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_HEALED) >= default.AngelHealed;
	case TITLE_MARATHON:     return default.MarathonTiles > 0 && StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_TILES) >= default.MarathonTiles;
	}
	return false;
}

/// The players of the soldiers, in slot order.
static function array<int> DebriefPlayers(UR_NetSpike Spike)
{
	local array<int> Slots;
	local int Slot;

	for (Slot = 0; Slot < class'UR_Players'.const.MAX_PLAYERS; ++Slot)
	{
		if (Spike.DebriefSlots.Find(Slot) != INDEX_NONE)
			Slots.AddItem(Slot);
	}
	return Slots;
}

/// A player's total for a line of the table; false when it has none (accuracy without a shot).
static function bool PlayerValue(UR_NetSpike Spike, int Slot, int Line, out int Value)
{
	local int Row, Shots, Hits;

	Value = 0;
	for (Row = 0; Row < Spike.DebriefIDs.Length; ++Row)
	{
		if (Spike.DebriefSlots[Row] != Slot)
			continue;
		switch (Line)
		{
		case ROW_KILLS:    Value += StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_KILLS); break;
		case ROW_DEALT:    Value += StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_DEALT); break;
		case ROW_TAKEN:    Value += StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_TAKEN); break;
		case ROW_ABSORBED: Value += StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_ABSORBED); break;
		case ROW_HEALED:   Value += StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_HEALED); break;
		case ROW_ACCURACY:
			Shots += StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_SHOTS);
			Hits += StatValue(Spike, Row, class'UR_DebriefStats'.const.STAT_HITS);
			break;
		}
	}
	if (Line != ROW_ACCURACY)
		return true;
	if (Shots == 0)
		return false;
	Value = Hits * 100 / Shots;
	return true;
}

static function string PlayerValueText(int Line, int Value)
{
	if (Line == ROW_KILLS)
		return KillsText(Value);
	if (Line == ROW_ACCURACY)
		return Value $ "%";
	return string(Value);
}

//---------------------------------------------------------------------------------------
// The panel
//---------------------------------------------------------------------------------------

static function string Sized(string Html)
{
	return "<font size='" $ FONT_SIZE $ "'>" $ Html $ "</font>";
}

/// The highlights' rows: the feats, the funny ones, the titles earned (under their header), then the records beaten.
/// Labels: a row's title in its box ("" for a header or a record: Values alone, across); Values: the soldier's name
/// (white) and the value (black); Helps: what the title measures (its tooltip, "" for none); Slots: the player whose
/// colour fills the name's box (INDEX_NONE: none).
static function LeftLines(UR_NetSpike Spike, out array<string> Labels, out array<string> Values, out array<string> Helps, out array<int> Slots)
{
	local array<string> RecordLines;
	local int Feat, Title, Row, Score, Idx;
	local bool bHeader;

	Labels.Length = 0;
	Values.Length = 0;
	Helps.Length = 0;
	Slots.Length = 0;
	for (Feat = 0; Feat < NUM_FEATS; ++Feat)
	{
		Row = BestRow(Spike, Feat, Score);
		if (Row == INDEX_NONE || Feat >= default.m_strFeats.Length || default.m_strFeats[Feat] == "")
			continue;
		Labels.AddItem(default.m_strFeats[Feat]);
		Values.AddItem(Repl(Repl(default.m_strFeatValue, "%NAME", SoldierText(Spike, Row)), "%VALUE", "<font color='#" $ FEAT_VALUE_COLOR $ "'>" $ FeatValueText(Feat, Score) $ "</font>"));
		Slots.AddItem(Spike.DebriefSlots[Row]);
		Helps.AddItem(Feat < default.m_strFeatHelp.Length ? Repl(default.m_strFeatHelp[Feat], "%N", default.MinShotsForAccuracy) : "");
	}
	for (Title = 0; Title < NUM_TITLES && Title < default.m_strTitles.Length; ++Title)
	{
		for (Row = 0; Row < Spike.DebriefIDs.Length; ++Row)
		{
			if (!HasTitle(Spike, Title, Row))
				continue;
			if (!bHeader)
			{
				Labels.AddItem("");
				Values.AddItem(class'UIUtilities_Text'.static.GetColoredText(default.m_strTitlesHeader, eUIState_Header, FONT_SIZE));
				Helps.AddItem("");
				Slots.AddItem(INDEX_NONE);
			}
			bHeader = true;
			Labels.AddItem(default.m_strTitles[Title]);
			Values.AddItem(SoldierText(Spike, Row));
			Slots.AddItem(Spike.DebriefSlots[Row]);
			Helps.AddItem(Title < default.m_strTitleHelp.Length ? Repl(default.m_strTitleHelp[Title], "%N", TitleThreshold(Title)) : "");
		}
	}
	RecordLines = class'UR_CampaignRecords'.static.FlagLines(Spike);
	for (Idx = 0; Idx < RecordLines.Length; ++Idx)
	{
		Labels.AddItem("");
		Values.AddItem(RecordLines[Idx]);
		Helps.AddItem("");
		Slots.AddItem(INDEX_NONE);
	}
	if (Labels.Length > MAX_LEFT_LINES)
	{
		Labels.Length = MAX_LEFT_LINES;
		Values.Length = MAX_LEFT_LINES;
		Helps.Length = MAX_LEFT_LINES;
		Slots.Length = MAX_LEFT_LINES;
	}
}

static function string SoldierText(UR_NetSpike Spike, int Row)
{
	return "<font color='#" $ SOLDIER_NAME_COLOR $ "'>" $ class'UR_Chat'.static.Sanitize(Spike.DebriefNames[Row]) $ "</font>";
}

static function int TitleThreshold(int Title)
{
	switch (Title)
	{
	case TITLE_RAMBO: return default.RamboKills;
	case TITLE_STORMTROOPER: return default.StormtrooperMisses;
	case TITLE_UNTOUCHABLE: return default.UntouchableDodges;
	case TITLE_ANGEL: return default.AngelHealed;
	case TITLE_MARATHON: return default.MarathonTiles;
	}
	return 0;
}

function Draw(UIAfterAction Screen, UR_NetSpike Spike)
{
	local UIPanel Panel, TablePanel;
	local UIText Text;
	local array<string> Labels, Values, Helps;
	local array<int> Players, Slots;
	local int Idx, FeatsHeight, StatsWidth, StatsHeight;

	LeftLines(Spike, Labels, Values, Helps, Slots);
	Players = DebriefPlayers(Spike);
	FeatsHeight = BOX_TITLE_HEIGHT + Labels.Length * LINE_HEIGHT + 2 * BOX_PADDING;
	StatsWidth = TABLE_LABEL_WIDTH + Players.Length * TABLE_COLUMN_WIDTH + 2 * BOX_PADDING;
	StatsHeight = BOX_TITLE_HEIGHT + TABLE_HEAD_HEIGHT + NUM_ROWS * TABLE_ROW_HEIGHT + 2 * BOX_PADDING;

	// the highlights at the top centre (the panel itself draws nothing: left mouse-enabled, for the titles' tooltips;
	// every part but those lets the clicks through)
	Panel = NewPart(Screen, Screen, class'UIPanel').InitPanel('UR_Debrief');
	Panel.SetAnchor(class'UIUtilities'.const.ANCHOR_TOP_CENTER);
	Panel.SetPosition(-FEATS_WIDTH / 2, PANEL_MARGIN);
	NewBox(Screen, Panel, 'UR_DebriefFeatsBG', 0, 0, FEATS_WIDTH, FeatsHeight, BACKGROUND_ALPHA);
	Text = NewText(Screen, Panel, 'UR_DebriefFeatsTitle', BOX_PADDING, BOX_PADDING, FEATS_WIDTH - 2 * BOX_PADDING);
	Text.SetHtmlText(class'UIUtilities_Text'.static.GetColoredText(m_strFeatsTitle, eUIState_Header, SECTION_FONT_SIZE));
	for (Idx = 0; Idx < Labels.Length; ++Idx)
		DrawHighlight(Screen, Panel, Idx, BOX_PADDING + BOX_TITLE_HEIGHT + Idx * LINE_HEIGHT, Labels[Idx], Values[Idx], Helps[Idx], Slots[Idx]);
	// the host's line while the players are missing (ShowWaiting), under the highlights
	Text = NewText(Screen, Panel, 'UR_DebriefStatus', 0, FeatsHeight + 8, FEATS_WIDTH);
	Text.SetHtmlText(class'UIUtilities_Text'.static.AlignCenter(class'UIUtilities_Text'.static.GetColoredText(m_strWaiting, eUIState_Warning, FONT_SIZE)));
	Text.Hide();

	// the statistics in the top right corner
	TablePanel = NewPart(Screen, Screen, class'UIPanel').InitPanel('UR_DebriefTable');
	TablePanel.SetAnchor(class'UIUtilities'.const.ANCHOR_TOP_RIGHT);
	TablePanel.SetPosition(-StatsWidth - PANEL_MARGIN, PANEL_MARGIN);
	TablePanel.DisableMouseHit();
	DrawTable(Screen, Spike, TablePanel, Players, 0, 0, StatsWidth, StatsHeight);
	class'UR_Log'.static.Add("Debrief: shown, " $ Labels.Length $ " line(s), " $ Players.Length $ " player(s)");
}

/// A highlight's row: its title in a darker box of fixed width (hovered: what it measures), the name beside it; a
/// header or a record across the row.
function DrawHighlight(UIScreen Screen, UIPanel Panel, int Idx, int Y, string Label, string Value, string Help, int Slot)
{
	local UIPanel LabelBox, ValueBox;
	local UIText Text;

	if (Label == "")
	{
		Text = NewText(Screen, Panel, name("UR_DebriefLine" $ Idx), BOX_PADDING, Y + 2, FEATS_WIDTH - 2 * BOX_PADDING);
		Text.SetHtmlText(Sized(Value));
		return;
	}
	LabelBox = NewPart(Screen, Panel, class'UIPanel').InitPanel(name("UR_DebriefLabelBG" $ Idx), class'UIUtilities_Controls'.const.MC_GenericPixel);
	LabelBox.SetColor(class'UIUtilities_Colors'.const.BLACK_HTML_COLOR);
	LabelBox.SetAlpha(LABEL_ALPHA);
	LabelBox.SetPosition(BOX_PADDING, Y);
	LabelBox.SetSize(LABEL_WIDTH, LABEL_HEIGHT);
	Text = NewText(Screen, Panel, name("UR_DebriefLabel" $ Idx), BOX_PADDING + CELL_PADDING, Y + 1, LABEL_WIDTH - 2 * CELL_PADDING);
	Text.SetHtmlText(Sized("<font color='#" $ class'UIUtilities_Colors'.const.NORMAL_HTML_COLOR $ "'>" $ Label $ "</font>"));
	ValueBox = NewPart(Screen, Panel, class'UIPanel').InitPanel(name("UR_DebriefValueBG" $ Idx), class'UIUtilities_Controls'.const.MC_GenericPixel);
	ValueBox.SetColor(class'UR_Players'.static.SlotHtmlColor(Slot));
	ValueBox.SetAlpha(VALUE_ALPHA);
	ValueBox.SetPosition(BOX_PADDING + LABEL_WIDTH + LABEL_GAP, Y);
	ValueBox.SetSize(FEATS_WIDTH - 2 * BOX_PADDING - LABEL_WIDTH - LABEL_GAP, LABEL_HEIGHT);
	ValueBox.DisableMouseHit();
	Text = NewText(Screen, Panel, name("UR_DebriefLine" $ Idx), BOX_PADDING + LABEL_WIDTH + LABEL_GAP + CELL_PADDING, Y + 1,
		FEATS_WIDTH - 2 * BOX_PADDING - LABEL_WIDTH - LABEL_GAP - 2 * CELL_PADDING);
	Text.SetHtmlText(Sized(Value));
	// the title's box takes the mouse (the texts let it through): its tooltip
	if (Help == "")
	{
		LabelBox.DisableMouseHit();
		return;
	}
	LabelBox.ProcessMouseEvents();
	LabelBox.SetTooltipText(Help);
}

/// The table: a column per player, the best of each line in its player's colour, in a grid.
function DrawTable(UIScreen Screen, UR_NetSpike Spike, UIPanel Panel, array<int> Players, int BoxX, int BoxY, int BoxWidth, int BoxHeight)
{
	local UIText Text;
	local array<int> Values;
	local array<byte> HasValue;
	local int GridX, GridY, GridWidth, GridHeight, Line, Col, Best, Value, CellY;

	NewBox(Screen, Panel, 'UR_DebriefStatsBG', BoxX, BoxY, BoxWidth, BoxHeight, STATS_ALPHA);
	Text = NewText(Screen, Panel, 'UR_DebriefStatsTitle', BoxX + BOX_PADDING, BoxY + BOX_PADDING, BoxWidth - 2 * BOX_PADDING);
	Text.SetHtmlText(class'UIUtilities_Text'.static.GetColoredText(m_strStatsTitle, eUIState_Header, SECTION_FONT_SIZE));

	GridX = BoxX + BOX_PADDING;
	GridY = BoxY + BOX_PADDING + BOX_TITLE_HEIGHT;
	GridWidth = TABLE_LABEL_WIDTH + Players.Length * TABLE_COLUMN_WIDTH;
	GridHeight = TABLE_HEAD_HEIGHT + NUM_ROWS * TABLE_ROW_HEIGHT;
	DrawGrid(Screen, Panel, GridX, GridY, GridWidth, GridHeight, Players.Length);

	for (Col = 0; Col < Players.Length; ++Col)
	{
		Text = NewText(Screen, Panel, name("UR_DebriefHead" $ Col), GridX + TABLE_LABEL_WIDTH + Col * TABLE_COLUMN_WIDTH + CELL_PADDING, GridY + CELL_TEXT_Y,
			TABLE_COLUMN_WIDTH - 2 * CELL_PADDING);
		// centred, as the players' names on the Avenger (UR_PlayerPlaces): a long name wraps onto the second line (playtest
		// of 2026-12-18: without the paragraph, the line after the first word stayed empty)
		Text.SetHeight(TABLE_HEAD_HEIGHT - CELL_TEXT_Y);
		Text.SetCenteredText(Sized(class'UR_Players'.static.ColoredSlotLabel(Players[Col])));
	}
	for (Line = 0; Line < NUM_ROWS; ++Line)
	{
		CellY = GridY + TABLE_HEAD_HEIGHT + Line * TABLE_ROW_HEIGHT + CELL_TEXT_Y;
		Text = NewText(Screen, Panel, name("UR_DebriefRow" $ Line), GridX + CELL_PADDING, CellY, TABLE_LABEL_WIDTH - 2 * CELL_PADDING);
		Text.SetHtmlText(Sized(Line < m_strRows.Length ? m_strRows[Line] : ""));
		Values.Length = 0;
		HasValue.Length = 0;
		Best = INDEX_NONE;
		for (Col = 0; Col < Players.Length; ++Col)
		{
			HasValue.AddItem(PlayerValue(Spike, Players[Col], Line, Value) ? 1 : 0);
			Values.AddItem(Value);
			if (HasValue[Col] != 0 && Value > 0 && (Best == INDEX_NONE || Value > Values[Best]))
				Best = Col;
		}
		for (Col = 0; Col < Players.Length; ++Col)
		{
			Text = NewText(Screen, Panel, name("UR_DebriefCell" $ Line $ "_" $ Col), GridX + TABLE_LABEL_WIDTH + Col * TABLE_COLUMN_WIDTH + CELL_PADDING, CellY,
				TABLE_COLUMN_WIDTH - 2 * CELL_PADDING);
			if (HasValue[Col] == 0)
				Text.SetHtmlText(Sized("<font color='#" $ OTHER_VALUE_COLOR $ "'>-</font>"));
			else if (Col == Best)
				Text.SetHtmlText(Sized(class'UR_Players'.static.ColorForSlot(PlayerValueText(Line, Values[Col]), Players[Col])));
			else
				Text.SetHtmlText(Sized("<font color='#" $ OTHER_VALUE_COLOR $ "'>" $ PlayerValueText(Line, Values[Col]) $ "</font>"));
		}
	}
}

/// Faint lines between the rows and the columns, a clear border around.
function DrawGrid(UIScreen Screen, UIPanel Panel, int X, int Y, int Width, int Height, int NumPlayers)
{
	local int Idx;

	for (Idx = 1; Idx <= NUM_ROWS; ++Idx)
		NewLine(Screen, Panel, name("UR_DebriefGridRow" $ Idx), X, Y + TABLE_HEAD_HEIGHT + (Idx - 1) * TABLE_ROW_HEIGHT, Width, 1, GRID_INNER_ALPHA);
	for (Idx = 0; Idx < NumPlayers; ++Idx)
		NewLine(Screen, Panel, name("UR_DebriefGridCol" $ Idx), X + TABLE_LABEL_WIDTH + Idx * TABLE_COLUMN_WIDTH, Y, 1, Height, GRID_INNER_ALPHA);
	NewLine(Screen, Panel, 'UR_DebriefGridTop', X, Y, Width, 2, GRID_BORDER_ALPHA);
	NewLine(Screen, Panel, 'UR_DebriefGridBottom', X, Y + Height - 2, Width, 2, GRID_BORDER_ALPHA);
	NewLine(Screen, Panel, 'UR_DebriefGridLeft', X, Y, 2, Height, GRID_BORDER_ALPHA);
	NewLine(Screen, Panel, 'UR_DebriefGridRight', X + Width - 2, Y, 2, Height, GRID_BORDER_ALPHA);
}

static function NewBox(UIScreen Screen, UIPanel Parent, name BoxName, int X, int Y, int Width, int Height, int Alpha)
{
	local UIPanel Background;

	Background = NewPart(Screen, Parent, class'UIPanel').InitPanel(BoxName, class'UIUtilities_Controls'.const.MC_GenericPixel);
	Background.SetColor(class'UIUtilities_Colors'.const.BLACK_HTML_COLOR);
	Background.SetAlpha(Alpha);
	Background.SetPosition(X, Y);
	Background.SetSize(Width, Height);
	Background.DisableMouseHit();
}

static function NewLine(UIScreen Screen, UIPanel Parent, name LineName, int X, int Y, int Width, int Height, int Alpha)
{
	local UIPanel Part;

	Part = NewPart(Screen, Parent, class'UIPanel').InitPanel(LineName, class'UIUtilities_Controls'.const.MC_GenericPixel);
	Part.SetColor(class'UIUtilities_Colors'.const.WHITE_HTML_COLOR);
	Part.SetAlpha(Alpha);
	Part.SetPosition(X, Y);
	Part.SetSize(Width, Height);
	Part.DisableMouseHit();
}

static function UIText NewText(UIScreen Screen, UIPanel Parent, name TextName, int X, int Y, int Width)
{
	local UIText Text;

	Text = UIText(NewPart(Screen, Parent, class'UIText')).InitText(TextName);
	Text.SetPosition(X, Y);
	Text.SetWidth(Width);
	Text.DisableMouseHit();
	return Text;
}

static function UIPanel NewPart(UIScreen Screen, UIPanel Parent, class<UIPanel> PartClass)
{
	local UIPanel Part;

	Part = Screen.Spawn(PartClass, Parent);
	Part.bAnimateOnInit = false;
	return Part;
}

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // the strategy layer pauses (menus, alerts)
	AllHereAt = -1
}
