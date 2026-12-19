//---------------------------------------------------------------------------------------
//  FILE:    UR_UICareer.uc
//  PURPOSE: #95: a soldier's career sheet, opened by the CAREER button of its soldier detail (UR_CareerListener),
//           solo or co-op, every player. The game's own numbers over the campaign (XComGameState_Analytics, per unit:
//           missions, kills, attacks, damage, days wounded, days of service; the game shows most of them only in the
//           memorial), then its co-op highlights: how many times it won each, and its best score at it (UR_CampaignRecords).
//---------------------------------------------------------------------------------------

class UR_UICareer extends UIScreen;

const FRAME_WIDTH = 680;
const LINE_HEIGHT = 30;
const VALUE_WIDTH = 260;
const FONT_SIZE = 20;

const STAT_MISSIONS = 0;
const STAT_KILLS = 1;
const STAT_ATTACKS = 2;
const STAT_DEALT = 3;
const STAT_TAKEN = 4;
const STAT_WOUNDED = 5;
const STAT_SERVICE = 6;
const NUM_STATS = 7;

var localized string m_strTitle;       // "%SOLDIER"
var localized array<string> m_strStats; // by STAT_...
var localized string m_strAttacks;     // "%HITS / %ALL (%PERCENT %)"
var localized string m_strDays;        // "%N days"
var localized string m_strFeatsHeader;
var localized string m_strFeatCount;   // "x%N, best %BEST"
var localized string m_strNoFeat;
var localized string m_strClose;

var int UnitID;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local XComGameState_Unit Unit;
	local array<string> Labels, Values;
	local UIBGBox Frame;
	local UIText Text;
	local UIButton Button;
	local int Idx, Left, Top, FrameHeight, LineY, NumFeatLines;

	super.InitScreen(InitController, InitMovie, InitName);
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	for (Idx = 0; Idx < NUM_STATS; ++Idx)
	{
		Labels.AddItem(Idx < m_strStats.Length ? m_strStats[Idx] : "");
		Values.AddItem(StatText(UnitID, Idx));
	}
	Labels.AddItem(""); // the highlights' header
	Values.AddItem("");
	NumFeatLines = AddFeatLines(Labels, Values);

	FrameHeight = 130 + Labels.Length * LINE_HEIGHT;
	Left = Movie.UI_RES_X / 2 - FRAME_WIDTH / 2;
	Top = Movie.UI_RES_Y / 2 - FrameHeight / 2;
	Frame = Spawn(class'UIBGBox', self).InitBG('UR_CareerBG', Left, Top, FRAME_WIDTH, FrameHeight);
	Frame.SetAlpha(95);
	Text = Spawn(class'UIText', self).InitText('UR_CareerTitle');
	Text.SetPosition(Left + 20, Top + 15);
	Text.SetWidth(FRAME_WIDTH - 40);
	Text.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(Repl(m_strTitle, "%SOLDIER", Unit != none ? Unit.GetName(eNameType_FullNick) : "?"), eUIState_Header, 24));
	LineY = Top + 65;
	for (Idx = 0; Idx < Labels.Length; ++Idx)
	{
		if (Idx == NUM_STATS)
		{
			// the highlights' header, then a line each (or "none yet")
			Text = Spawn(class'UIText', self).InitText('UR_CareerFeatsHeader');
			Text.SetPosition(Left + 30, LineY);
			Text.SetWidth(FRAME_WIDTH - 60);
			Text.SetText(class'UIUtilities_Text'.static.GetColoredText(NumFeatLines > 0 ? m_strFeatsHeader : m_strFeatsHeader $ " : " $ m_strNoFeat, eUIState_Header, FONT_SIZE));
			LineY += LINE_HEIGHT;
			continue;
		}
		Text = Spawn(class'UIText', self).InitText(name("UR_CareerLabel" $ Idx));
		Text.SetPosition(Left + 30, LineY);
		Text.SetWidth(FRAME_WIDTH - VALUE_WIDTH - 60);
		Text.SetText(class'UIUtilities_Text'.static.GetColoredText(Labels[Idx], eUIState_Normal, FONT_SIZE));
		Text = Spawn(class'UIText', self).InitText(name("UR_CareerValue" $ Idx));
		Text.SetPosition(Left + FRAME_WIDTH - VALUE_WIDTH - 30, LineY);
		Text.SetWidth(VALUE_WIDTH);
		Text.SetHtmlText(class'UIUtilities_Text'.static.AlignRight(class'UIUtilities_Text'.static.GetColoredText(Values[Idx], eUIState_Normal, FONT_SIZE)));
		LineY += LINE_HEIGHT;
	}
	Button = Spawn(class'UIButton', self).InitButton('UR_CareerClose', m_strClose, OnCloseClicked);
	Button.SetPosition(Movie.UI_RES_X / 2 - 120, LineY + 20);
	Button.SetWidth(240);
}

/// The game's number for a soldier (the attacks: those that hit; the times: in days).
static function int StatValue(int SoldierID, int Stat)
{
	local XComGameState_Analytics Analytics;
	local StateObjectReference UnitRef;

	Analytics = class'UR_CampaignRecords'.static.GetAnalytics();
	if (Analytics == none)
		return 0;
	UnitRef.ObjectID = SoldierID;
	switch (Stat)
	{
	case STAT_MISSIONS: return Round(Analytics.GetUnitFloatValue("ACC_UNIT_MISSIONS", UnitRef));
	case STAT_KILLS:    return Round(Analytics.GetUnitFloatValue("ACC_UNIT_KILLS", UnitRef));
	case STAT_ATTACKS:  return Round(Analytics.GetUnitFloatValue("ACC_UNIT_SUCCESSFUL_ATTACKS", UnitRef));
	case STAT_DEALT:    return Round(Analytics.GetUnitFloatValue("ACC_UNIT_DEALT_DAMAGE", UnitRef));
	case STAT_TAKEN:    return Round(Analytics.GetUnitFloatValue("ACC_UNIT_TAKEN_DAMAGE", UnitRef));
	case STAT_WOUNDED:  return Round(Analytics.GetUnitFloatValue("ACC_UNIT_HEALING", UnitRef) / 24.0);
	case STAT_SERVICE:  return Round(Analytics.GetUnitFloatValue("ACC_UNIT_SERVICE_LENGTH", UnitRef) / 24.0);
	}
	return 0;
}

/// The game's number for a soldier, as shown.
static function string StatText(int SoldierID, int Stat)
{
	local StateObjectReference UnitRef;
	local int Hits, All;

	switch (Stat)
	{
	case STAT_WOUNDED:
	case STAT_SERVICE:
		return Repl(default.m_strDays, "%N", StatValue(SoldierID, Stat));
	case STAT_ATTACKS:
		UnitRef.ObjectID = SoldierID;
		Hits = StatValue(SoldierID, Stat);
		All = class'UR_CampaignRecords'.static.GetAnalytics() != none ? Round(class'UR_CampaignRecords'.static.GetAnalytics().GetUnitFloatValue("ACC_UNIT_ATTACKS", UnitRef)) : 0;
		return Repl(Repl(Repl(default.m_strAttacks, "%HITS", Hits), "%ALL", All), "%PERCENT", All > 0 ? Hits * 100 / All : 0);
	}
	return string(StatValue(SoldierID, Stat));
}

/// Its highlights (UR_Debrief's titles) with a score, the most won first; their number.
function int AddFeatLines(out array<string> Labels, out array<string> Values)
{
	local array<int> Feats, Counts;
	local int Feat, Count, Best, Idx;

	for (Feat = 0; Feat < class'UR_Debrief'.const.NUM_FEATS; ++Feat)
	{
		Count = class'UR_CampaignRecords'.static.GetFeatCount(UnitID, Feat);
		if (!class'UR_CampaignRecords'.static.GetFeatBest(UnitID, Feat, Best))
			continue;
		for (Idx = 0; Idx < Counts.Length && Counts[Idx] >= Count; ++Idx)
		{
		}
		Feats.InsertItem(Idx, Feat);
		Counts.InsertItem(Idx, Count);
	}
	for (Idx = 0; Idx < Feats.Length; ++Idx)
	{
		Labels.AddItem(Feats[Idx] < class'UR_Debrief'.default.m_strFeats.Length ? class'UR_Debrief'.default.m_strFeats[Feats[Idx]] : "");
		class'UR_CampaignRecords'.static.GetFeatBest(UnitID, Feats[Idx], Best);
		Values.AddItem(Repl(Repl(m_strFeatCount, "%N", Counts[Idx]), "%BEST", class'UR_Debrief'.static.FeatValueText(Feats[Idx], Best)));
	}
	return Feats.Length;
}

function OnCloseClicked(UIButton Button)
{
	CloseScreen();
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (cmd == class'UIUtilities_Input'.const.FXS_KEY_ESCAPE || cmd == class'UIUtilities_Input'.const.FXS_BUTTON_B)
	{
		CloseScreen();
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

defaultproperties
{
	InputState = eInputState_Consume;
}
