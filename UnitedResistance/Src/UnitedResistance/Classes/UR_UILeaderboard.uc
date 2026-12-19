//---------------------------------------------------------------------------------------
//  FILE:    UR_UILeaderboard.uc
//  PURPOSE: #95: the campaign's leaderboards, two entries of the Avenger's Command shortcuts (UR_MarketShortcut), solo
//           or co-op, every player. Every soldier of the campaign counts, the fallen too; a name in its player's colour.
//           - Highlights (KIND_FEATS): a line per co-op highlight with its best soldier, in two modes: the most times
//             won, or the best score (UR_CampaignRecords).
//           - Careers (KIND_CAREERS): one of the career sheet's numbers at a time (the game's own, UR_UICareer), a
//             button cycles them; the soldiers ranked by it.
//---------------------------------------------------------------------------------------

class UR_UILeaderboard extends UIScreen;

const KIND_FEATS = 0;
const KIND_CAREERS = 1;

const BOX_WIDTH = 640;
const LINE_HEIGHT = 30;
const LABEL_WIDTH = 230;  // highlights: their titles, in boxes with their tooltips
const RANK_WIDTH = 50;    // careers: the positions
const HELP_ALPHA = 40;
const VALUE_WIDTH = 160;
const FONT_SIZE = 18;
const HEAD_HEIGHT = 100;  // the title and the mode button
const MAX_RANKED = 16;    // careers: the soldiers shown

const MODE_MOST_WON = 0;
const MODE_BEST_SCORE = 1;

var localized string m_strCareersTitle;
var localized string m_strFeatsTitle;
var localized string m_strMostWon;    // the highlights' mode button
var localized string m_strBestScore;
var localized string m_strTimes;      // "x%N"
var localized string m_strRank;       // "%N."
var localized string m_strNobody;
var localized string m_strClose;

var int Kind;
var int Mode;   // KIND_FEATS: MODE_...; KIND_CAREERS: the number shown (UR_UICareer.STAT_...)
var array<XComGameState_Unit> Soldiers;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local XComGameState_Unit Unit;
	local UIBGBox Frame;
	local UIText Text;
	local UIButton Button;
	local int Left, Top, BoxHeight;

	super.InitScreen(InitController, InitMovie, InitName);
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.IsSoldier())
			Soldiers.AddItem(Unit);
	}
	BoxHeight = HEAD_HEIGHT + (Kind == KIND_FEATS ? class'UR_Debrief'.const.NUM_FEATS : MAX_RANKED) * LINE_HEIGHT + 30;
	Left = Movie.UI_RES_X / 2 - BOX_WIDTH / 2;
	Top = Movie.UI_RES_Y / 2 - BoxHeight / 2 - 30;
	Frame = Spawn(class'UIBGBox', self).InitBG('UR_BoardBG', Left, Top, BOX_WIDTH, BoxHeight);
	Frame.SetAlpha(90);
	Text = Spawn(class'UIText', self).InitText('UR_BoardTitle');
	Text.SetPosition(Left + 20, Top + 12);
	Text.SetWidth(BOX_WIDTH - 40);
	Text.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(Kind == KIND_FEATS ? m_strFeatsTitle : m_strCareersTitle, eUIState_Header, 26));
	Button = Spawn(class'UIButton', self).InitButton('UR_BoardMode', "", OnModeClicked);
	Button.SetPosition(Left + BOX_WIDTH / 2 - 150, Top + 52);
	Button.SetWidth(300);
	Button = Spawn(class'UIButton', self).InitButton('UR_BoardClose', m_strClose, OnCloseClicked);
	Button.SetPosition(Movie.UI_RES_X / 2 - 120, Top + BoxHeight + 20);
	Button.SetWidth(240);
	Fill();
}

function Fill()
{
	if (Kind == KIND_FEATS)
		FillFeats();
	else
		FillCareers();
}

/// A line: its label (a highlight's: in a box with its tooltip), a soldier, the value. The texts made once, then set
/// again (the modes).
function SetLine(int Line, string Label, XComGameState_Unit Soldier, string Value, optional string Help)
{
	local UIBGBox Frame;
	local UIPanel HelpBox;
	local UIText Text;
	local int PosX, PosY, LabelWidth;

	Frame = UIBGBox(GetChildByName('UR_BoardBG', false));
	PosX = Frame.X;
	PosY = Frame.Y + HEAD_HEIGHT + Line * LINE_HEIGHT;
	LabelWidth = Kind == KIND_FEATS ? LABEL_WIDTH : RANK_WIDTH;
	if (Help != "" && GetChildByName(name("UR_BoardHelp" $ Line), false) == none)
	{
		HelpBox = Spawn(class'UIPanel', self).InitPanel(name("UR_BoardHelp" $ Line), class'UIUtilities_Controls'.const.MC_GenericPixel);
		HelpBox.SetColor(class'UIUtilities_Colors'.const.BLACK_HTML_COLOR);
		HelpBox.SetAlpha(HELP_ALPHA);
		HelpBox.SetPosition(PosX + 14, PosY - 1);
		HelpBox.SetSize(LabelWidth, LINE_HEIGHT - 4);
		HelpBox.ProcessMouseEvents();
		HelpBox.SetTooltipText(Help);
	}
	Text = GetText(name("UR_BoardLabel" $ Line), PosX + 20, PosY, LabelWidth);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(Label, eUIState_Normal, FONT_SIZE));
	Text = GetText(name("UR_BoardName" $ Line), PosX + 30 + LabelWidth, PosY, BOX_WIDTH - LabelWidth - VALUE_WIDTH - 60);
	Text.SetHtmlText(class'UIUtilities_Text'.static.GetSizedText(Soldier != none ? SoldierText(Soldier) : (Label != "" ? m_strNobody : ""), FONT_SIZE));
	Text = GetText(name("UR_BoardValue" $ Line), PosX + BOX_WIDTH - VALUE_WIDTH - 20, PosY, VALUE_WIDTH);
	Text.SetHtmlText(class'UIUtilities_Text'.static.AlignRight(class'UIUtilities_Text'.static.GetColoredText(Soldier != none ? Value : "", eUIState_Normal, FONT_SIZE)));
}

function UIText GetText(name TextName, int PosX, int PosY, int TextWidth)
{
	local UIText Text;

	Text = UIText(GetChildByName(TextName, false));
	if (Text != none)
		return Text;
	Text = Spawn(class'UIText', self).InitText(TextName);
	Text.SetPosition(PosX, PosY);
	Text.SetWidth(TextWidth);
	Text.DisableMouseHit(); // (the tooltips' boxes under them take the mouse)
	return Text;
}

/// A soldier's name, in its player's colour in a co-op campaign.
static function string SoldierText(XComGameState_Unit Unit)
{
	local int Slot;

	Slot = class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID);
	return Slot >= 0 ? class'UR_Players'.static.ColorForSlot(Unit.GetName(eNameType_FullNick), Slot) : Unit.GetName(eNameType_FullNick);
}

/// Careers: the soldiers ranked by the number shown (none at 0), the first MAX_RANKED.
function FillCareers()
{
	local array<XComGameState_Unit> Ranked;
	local array<int> Values;
	local int Idx, Pos, Value;

	UIButton(GetChildByName('UR_BoardMode', false)).SetText(Caps(Mode < class'UR_UICareer'.default.m_strStats.Length ? class'UR_UICareer'.default.m_strStats[Mode] : ""));
	for (Idx = 0; Idx < Soldiers.Length; ++Idx)
	{
		Value = class'UR_UICareer'.static.StatValue(Soldiers[Idx].ObjectID, Mode);
		if (Value <= 0)
			continue;
		for (Pos = 0; Pos < Values.Length && Values[Pos] >= Value; ++Pos)
		{
		}
		Ranked.InsertItem(Pos, Soldiers[Idx]);
		Values.InsertItem(Pos, Value);
	}
	for (Idx = 0; Idx < MAX_RANKED; ++Idx)
	{
		if (Idx < Ranked.Length)
			SetLine(Idx, Repl(m_strRank, "%N", Idx + 1), Ranked[Idx], class'UR_UICareer'.static.StatText(Ranked[Idx].ObjectID, Mode));
		else
			SetLine(Idx, Idx == 0 ? m_strNobody : "", none, "");
	}
}

/// Highlights, in the current mode: a line per highlight, the soldier who won it most, or with the best score.
function FillFeats()
{
	local XComGameState_Unit Best;
	local int Feat, Idx, Value, BestValue;

	UIButton(GetChildByName('UR_BoardMode', false)).SetText(Mode == MODE_MOST_WON ? m_strMostWon : m_strBestScore);
	for (Feat = 0; Feat < class'UR_Debrief'.const.NUM_FEATS; ++Feat)
	{
		Best = none;
		BestValue = 0;
		for (Idx = 0; Idx < Soldiers.Length; ++Idx)
		{
			if (Mode == MODE_MOST_WON)
				Value = class'UR_CampaignRecords'.static.GetFeatCount(Soldiers[Idx].ObjectID, Feat);
			else if (!class'UR_CampaignRecords'.static.GetFeatBest(Soldiers[Idx].ObjectID, Feat, Value))
				continue;
			if ((Mode == MODE_MOST_WON && Value > BestValue) || (Mode == MODE_BEST_SCORE && (Best == none || Value > BestValue)))
			{
				Best = Soldiers[Idx];
				BestValue = Value;
			}
		}
		SetLine(Feat, Feat < class'UR_Debrief'.default.m_strFeats.Length ? class'UR_Debrief'.default.m_strFeats[Feat] : "",
			Best, Mode == MODE_MOST_WON ? Repl(m_strTimes, "%N", BestValue) : class'UR_Debrief'.static.FeatValueText(Feat, BestValue),
			Feat < class'UR_Debrief'.default.m_strFeatHelp.Length ? Repl(class'UR_Debrief'.default.m_strFeatHelp[Feat], "%N", class'UR_Debrief'.default.MinShotsForAccuracy) : "");
	}
}

function OnModeClicked(UIButton Button)
{
	Mode = (Mode + 1) % (Kind == KIND_FEATS ? 2 : class'UR_UICareer'.const.NUM_STATS);
	Fill();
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
