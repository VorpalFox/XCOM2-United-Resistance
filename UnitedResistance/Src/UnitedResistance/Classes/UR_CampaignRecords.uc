//---------------------------------------------------------------------------------------
//  FILE:    UR_CampaignRecords.uc
//  PURPOSE: #95, part 2: each player's records over the whole campaign, from the mission debrief's numbers
//           (UR_DebriefStats): the biggest single hit, the most kills by one soldier in a mission, the deadliest mission
//           (the player's kills), the most damage in a mission; and a counter: missions played. And each soldier's
//           highlights: how many times it won each of UR_Debrief's feats ("UR_Feat_<unit id>_<feat>"), and its best score at
//           each, won or not ("UR_FeatBest_<unit id>_<feat>"), on its career sheet (UR_UICareer) and the leaderboard
//           (UR_UILeaderboard).
//           Kept in the save by the host, in the game's own analytics (XComGameState_Analytics: a map of numbers, one
//           metric per player and record, "UR_Rec_<player id>_<record>"), so that a save stays readable without the mod
//           (a state object class of the mod would not be). The players read them in their copy of the host's history
//           (the Co-op screen's records page, UR_UICoopScreen).
//           At the end of a mission (host): the new values worked out (PrepareRecords), the records beaten flagged and
//           sent with the debrief ("New record!", UR_Debrief), then written on the after-action screen (WritePending: a
//           game state of the strategy layer, not one in the middle of the mission's end).
//           A player is its player id (UR_Settings.CoopPlayerId): its records follow it from session to session.
//---------------------------------------------------------------------------------------

class UR_CampaignRecords extends Object;

const CMD_DEBRIEF_RECORD = "UR_DebriefRecord"; // H -> C: int player's slot, int record, int new value

const REC_BIGGEST_HIT = 0;
const REC_SOLDIER_KILLS = 1;  // in hundredths (shared kills' fractions)
const REC_MISSION_KILLS = 2;  // in hundredths
const REC_MISSION_DEALT = 3;
const NUM_BESTS = 4;          // the records above: the highest kept, a beaten one flagged
const REC_MISSIONS = 4;       // counters from here: added up
const NUM_RECORDS = 5;

const METRIC_PREFIX = "UR_Rec_";
const FEAT_METRIC_PREFIX = "UR_Feat_";
const FEAT_BEST_PREFIX = "UR_FeatBest_";
const SURVIVOR_OFFSET = 1000; // the survivor's score is minus its HP left: kept above 0 (0: no score)

var localized array<string> m_strRecords;  // by REC_...
var localized string m_strNewRecordsHeader;
var localized string m_strNewRecordLine;   // "%PLAYER, %RECORD: %VALUE"

//---------------------------------------------------------------------------------------
// Reading
//---------------------------------------------------------------------------------------

static function string MetricName(string PlayerId, int Record)
{
	return METRIC_PREFIX $ PlayerId $ "_" $ Record;
}

static function XComGameState_Analytics GetAnalytics()
{
	return XComGameState_Analytics(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_Analytics', true));
}

/// A player's record (0: none yet).
static function int GetRecord(string PlayerId, int Record)
{
	local XComGameState_Analytics Analytics;

	Analytics = GetAnalytics();
	if (Analytics == none || PlayerId == "")
		return 0;
	return Round(Analytics.GetFloatValue(MetricName(PlayerId, Record)));
}

static function string FeatMetricName(int UnitID, int Feat)
{
	return FEAT_METRIC_PREFIX $ UnitID $ "_" $ Feat;
}

/// How many times this soldier won this highlight in the campaign's co-op missions.
static function int GetFeatCount(int UnitID, int Feat)
{
	local XComGameState_Analytics Analytics;

	Analytics = GetAnalytics();
	return Analytics != none ? Round(Analytics.GetFloatValue(FeatMetricName(UnitID, Feat))) : 0;
}

static function string FeatBestMetricName(int UnitID, int Feat)
{
	return FEAT_BEST_PREFIX $ UnitID $ "_" $ Feat;
}

/// This soldier's best score at this highlight in the campaign's co-op missions (UR_Debrief.FeatScore), false if none.
static function bool GetFeatBest(int UnitID, int Feat, out int Score)
{
	local XComGameState_Analytics Analytics;
	local int Stored;

	Analytics = GetAnalytics();
	Stored = Analytics != none ? Round(Analytics.GetFloatValue(FeatBestMetricName(UnitID, Feat))) : 0;
	if (Stored == 0)
		return false;
	Score = Stored - (Feat == class'UR_Debrief'.const.FEAT_SURVIVOR ? SURVIVOR_OFFSET : 0);
	return true;
}

static function string SlotPlayerId(UR_NetSpike Spike, int Slot)
{
	return (Slot >= 0 && Slot < Spike.PlayerIds.Length) ? Spike.PlayerIds[Slot] : "";
}

static function string RecordLabel(int Record)
{
	return Record < default.m_strRecords.Length ? default.m_strRecords[Record] : "";
}

static function string RecordValueText(int Record, int Value)
{
	if (Record == REC_SOLDIER_KILLS || Record == REC_MISSION_KILLS)
		return class'UR_Debrief'.static.KillsText(Value);
	return string(Value);
}

//---------------------------------------------------------------------------------------
// The end of a mission (host)
//---------------------------------------------------------------------------------------

/// A player's value of a record for this mission (the debrief's soldiers of that player).
static function int MissionValue(UR_NetSpike Spike, int Slot, int Record)
{
	local int Row, Value;

	if (Record == REC_MISSIONS)
		return 1;
	for (Row = 0; Row < Spike.DebriefIDs.Length; ++Row)
	{
		if (Spike.DebriefSlots[Row] != Slot)
			continue;
		switch (Record)
		{
		case REC_BIGGEST_HIT:   Value = Max(Value, class'UR_DebriefStats'.static.StatOf(Spike, Row, class'UR_DebriefStats'.const.STAT_BIGGEST_HIT)); break;
		case REC_SOLDIER_KILLS: Value = Max(Value, class'UR_DebriefStats'.static.StatOf(Spike, Row, class'UR_DebriefStats'.const.STAT_KILLS)); break;
		case REC_MISSION_KILLS: Value += class'UR_DebriefStats'.static.StatOf(Spike, Row, class'UR_DebriefStats'.const.STAT_KILLS); break;
		case REC_MISSION_DEALT: Value += class'UR_DebriefStats'.static.StatOf(Spike, Row, class'UR_DebriefStats'.const.STAT_DEALT); break;
		}
	}
	return Value;
}

/// UR_DebriefStats.OnTacticalGameEnd, the soldiers' players known: the records' new values (written later,
/// WritePending), the beaten ones flagged for the debrief. A first mission sets them without a flag.
static function PrepareRecords(UR_NetSpike Spike)
{
	local string PlayerId;
	local int Slot, Record, Old, Value, Feat, Row, Score;

	Spike.RecordMetrics.Length = 0;
	Spike.RecordValues.Length = 0;
	Spike.DebriefRecordSlots.Length = 0;
	Spike.DebriefRecordKeys.Length = 0;
	Spike.DebriefRecordValues.Length = 0;
	for (Slot = 0; Slot < class'UR_Players'.const.MAX_PLAYERS; ++Slot)
	{
		PlayerId = SlotPlayerId(Spike, Slot);
		if (PlayerId == "" || Spike.DebriefSlots.Find(Slot) == INDEX_NONE)
			continue;
		for (Record = 0; Record < NUM_RECORDS; ++Record)
		{
			Old = GetRecord(PlayerId, Record);
			Value = MissionValue(Spike, Slot, Record);
			if (Record >= NUM_BESTS)
			{
				if (Value > 0)
					QueueWrite(Spike, MetricName(PlayerId, Record), Old + Value);
				continue;
			}
			if (Value <= Old)
				continue;
			QueueWrite(Spike, MetricName(PlayerId, Record), Value);
			if (Old > 0)
				FlagRecord(Spike, Slot, Record, Value);
		}
	}
	// each highlight's winner: one more on its career sheet; every soldier's best scores
	for (Feat = 0; Feat < class'UR_Debrief'.const.NUM_FEATS; ++Feat)
	{
		Row = class'UR_Debrief'.static.BestRow(Spike, Feat, Score);
		if (Row != INDEX_NONE)
			QueueWrite(Spike, FeatMetricName(Spike.DebriefIDs[Row], Feat), GetFeatCount(Spike.DebriefIDs[Row], Feat) + 1);
		for (Row = 0; Row < Spike.DebriefIDs.Length; ++Row)
		{
			if (!class'UR_Debrief'.static.FeatScore(Spike, Feat, Row, Value) || (GetFeatBest(Spike.DebriefIDs[Row], Feat, Old) && Old >= Value))
				continue;
			Value += Feat == class'UR_Debrief'.const.FEAT_SURVIVOR ? SURVIVOR_OFFSET : 0;
			if (Value > 0)
				QueueWrite(Spike, FeatBestMetricName(Spike.DebriefIDs[Row], Feat), Value);
		}
	}
	class'UR_Log'.static.Add("Records: " $ Spike.RecordMetrics.Length $ " value(s) to write, " $ Spike.DebriefRecordSlots.Length $ " record(s) beaten");
}

static function QueueWrite(UR_NetSpike Spike, string Metric, int Value)
{
	Spike.RecordMetrics.AddItem(Metric);
	Spike.RecordValues.AddItem(Value);
}

static function FlagRecord(UR_NetSpike Spike, int Slot, int Record, int Value)
{
	Spike.DebriefRecordSlots.AddItem(Slot);
	Spike.DebriefRecordKeys.AddItem(Record);
	Spike.DebriefRecordValues.AddItem(Value);
}

/// Host, on the after-action screen (UR_Debrief): the new values in the campaign, in one game state (the players get
/// it with the next partial history).
static function WritePending(UR_NetSpike Spike)
{
	local XComGameState NewGameState;
	local XComGameState_Analytics Analytics;
	local int Idx;

	if (Spike.RecordMetrics.Length == 0)
		return;
	Analytics = GetAnalytics();
	if (Analytics != none)
	{
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("United Resistance: campaign records");
		Analytics = XComGameState_Analytics(NewGameState.ModifyStateObject(class'XComGameState_Analytics', Analytics.ObjectID));
		for (Idx = 0; Idx < Spike.RecordMetrics.Length; ++Idx)
			Analytics.SetValue(Spike.RecordMetrics[Idx], Spike.RecordValues[Idx]);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
		class'UR_Log'.static.Add("Records: " $ Spike.RecordMetrics.Length $ " value(s) written in the campaign");
	}
	Spike.RecordMetrics.Length = 0;
	Spike.RecordValues.Length = 0;
}

//---------------------------------------------------------------------------------------
// The debrief's flags (network, debrief lines)
//---------------------------------------------------------------------------------------

/// Host: the records beaten, after the soldiers' rows (UR_DebriefStats.SendTo).
static function SendFlags(UR_NetSpike Spike, int Slot)
{
	local array<byte> Params;
	local int Idx;

	for (Idx = 0; Idx < Spike.DebriefRecordSlots.Length; ++Idx)
	{
		Params.Length = 0;
		class'UR_Players'.static.AddInt(Spike.DebriefRecordSlots[Idx], Params);
		class'UR_Players'.static.AddInt(Spike.DebriefRecordKeys[Idx], Params);
		class'UR_Players'.static.AddInt(Spike.DebriefRecordValues[Idx], Params);
		class'UR_Players'.static.SendToSlot(Slot, CMD_DEBRIEF_RECORD, Params);
	}
}

/// Client: a record beaten (the soldiers' first row cleared the last ones).
static function OnFlag(array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Slot, Record;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Slot = class'UR_Players'.static.GetInt(Params);
	Record = class'UR_Players'.static.GetInt(Params);
	FlagRecord(Spike, Slot, Record, class'UR_Players'.static.GetInt(Params));
}

/// The debrief's "New record!" lines, in their players' colours.
static function array<string> FlagLines(UR_NetSpike Spike)
{
	local array<string> Lines;
	local string Line;
	local int Idx;

	for (Idx = 0; Idx < Spike.DebriefRecordSlots.Length; ++Idx)
	{
		if (Idx == 0)
			Lines.AddItem(default.m_strNewRecordsHeader);
		Line = Repl(Repl(Repl(default.m_strNewRecordLine, "%PLAYER", class'UR_Players'.static.SlotLabel(Spike.DebriefRecordSlots[Idx])),
			"%RECORD", RecordLabel(Spike.DebriefRecordKeys[Idx])), "%VALUE", RecordValueText(Spike.DebriefRecordKeys[Idx], Spike.DebriefRecordValues[Idx]));
		Lines.AddItem(class'UR_Players'.static.ColorForSlot(Line, Spike.DebriefRecordSlots[Idx]));
	}
	return Lines;
}
