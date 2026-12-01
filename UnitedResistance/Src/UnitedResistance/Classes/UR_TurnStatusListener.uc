//---------------------------------------------------------------------------------------
//  FILE:    UR_TurnStatusListener.uc
//  PURPOSE: Work item 3, on screen: during a co-op session, a line at the top of the tactical HUD says who
//           the turn is waiting for (once this player pressed End turn), or who is already ready (before).
//           Hidden when nobody is ready. Host and clients (UR_TurnSync: EndTurnReadySlots, copied to the
//           clients with UR_TurnStatus; states of the players from the roster).
//           On the host, it also polls UR_TurnSync.HostPoll (turn ended without the button).
//  NOTE:    no reference to the HUD or its panels is kept (listeners live for the whole game, see
//           UR_ShellListener): the HUD is looked up each time; LastText is a plain string.
//---------------------------------------------------------------------------------------

class UR_TurnStatusListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;

var localized string m_strWaitingFor;  // "%NAMES"
var localized string m_strReady;       // "%NAMES"
var localized string m_strHost;
var localized string m_strPlayer;      // "%N"

var string LastText;

event OnInit(UIScreen Screen)
{
	local UIText StatusText;

	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike() == none)
		return;
	StatusText = Screen.Spawn(class'UIText', Screen).InitText('UR_TurnStatusText');
	StatusText.AnchorTopCenter();
	StatusText.SetPosition(-350, 70);
	StatusText.SetWidth(700);
	StatusText.Hide();
	LastText = "";
	Screen.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the HUD
}

function Poll()
{
	local UR_NetSpike Spike;
	local UIText StatusText;
	local string Text;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (class'UR_Session'.static.IsCoopHostActive())
		class'UR_TurnSync'.static.HostPoll();
	Text = class'UR_Session'.static.IsCoopSessionActive() ? GetText(Spike) : "";
	if (Text == LastText)
		return;
	LastText = Text;
	StatusText = FindStatusText();
	if (StatusText == none)
		return;
	if (Text == "")
	{
		StatusText.Hide();
		return;
	}
	StatusText.SetText(class'UIUtilities_Text'.static.GetColoredText(Text, class'UR_TurnSync'.static.IsReady(Spike.LocalSlot) ? eUIState_Good : eUIState_Warning, 24));
	StatusText.Show();
	`log("Turn status shown: " $ Text,, 'UnitedResistance');
}

/// "" when nobody is ready; else who the turn waits for (this player ready), or who is ready.
function string GetText(UR_NetSpike Spike)
{
	local int Slot;
	local string Waiting, Ready, SlotLabel;

	if (Spike.EndTurnReadySlots.Length == 0)
		return "";
	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Slot == Spike.LocalSlot)
			continue;
		SlotLabel = (Slot == class'UR_Players'.const.HOST_SLOT) ? m_strHost : Repl(m_strPlayer, "%N", string(Slot + 1));
		SlotLabel = class'UR_Players'.static.ColorForSlot(SlotLabel, Slot);
		if (class'UR_TurnSync'.static.IsReady(Slot))
			Ready $= (Ready == "" ? "" : ", ") $ SlotLabel;
		else if (Slot == class'UR_Players'.const.HOST_SLOT || Spike.PlayerStates[Slot] == class'UR_Players'.const.STATE_SYNCED)
			Waiting $= (Waiting == "" ? "" : ", ") $ SlotLabel;
	}
	if (class'UR_TurnSync'.static.IsReady(Spike.LocalSlot))
		return Waiting != "" ? Repl(m_strWaitingFor, "%NAMES", Waiting) : "";
	return Ready != "" ? Repl(m_strReady, "%NAMES", Ready) : "";
}

static function UIText FindStatusText()
{
	local UITacticalHUD HUD;

	HUD = class'UR_HostTacticalListener'.static.FindHUD();
	return HUD != none ? UIText(HUD.GetChildByName('UR_TurnStatusText', false)) : none;
}

/// (automated test) The text shown, "" if hidden.
static function string GetShownText()
{
	local UIText StatusText;

	StatusText = FindStatusText();
	return (StatusText != none && StatusText.bIsVisible) ? StatusText.Text : "";
}

defaultproperties
{
	ScreenClass = class'UITacticalHUD'
}
