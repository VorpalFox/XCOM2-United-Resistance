//---------------------------------------------------------------------------------------
//  FILE:    UR_UIBondWaitScreen.uc
//  PURPOSE: #117: "waiting for <player>": a first bond between soldiers of two players, confirmed here, while the
//           other player's own confirmation opens on their screen (UR_SoldierBonds, NOTICE_PROPOSED). CANCEL withdraws
//           our confirmation (the other player's popup closes). Closed by the host's answer (bond formed, declined,
//           not possible), or by itself once the bond is in the history or the session is over.
//---------------------------------------------------------------------------------------

class UR_UIBondWaitScreen extends UIScreen;

const PANEL_WIDTH = 600;
const PANEL_HEIGHT = 230;
const POLL_INTERVAL = 1.0;

var int UnitID1, UnitID2;
var int OtherSlot; // the player whose confirmation is awaited

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Panel;
	local UIBGBox Background;
	local UIText Text;
	local UIButton Button;

	super.InitScreen(InitController, InitMovie, InitName);
	Panel = Spawn(class'UIPanel', self).InitPanel('UR_BondWaitPanel');
	Panel.AnchorCenter();
	Panel.SetPosition(-PANEL_WIDTH / 2, -PANEL_HEIGHT / 2);
	Panel.SetSize(PANEL_WIDTH, PANEL_HEIGHT);
	Background = Spawn(class'UIBGBox', Panel).InitBG('UR_BondWaitBG', 0, 0, PANEL_WIDTH, PANEL_HEIGHT);
	Background.SetAlpha(92);

	Text = Spawn(class'UIText', Panel).InitText('UR_BondWaitTitle');
	Text.SetPosition(20, 12);
	Text.SetWidth(PANEL_WIDTH - 40);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(class'UR_SoldierBonds'.default.m_strTitle, eUIState_Header, 28));

	Text = Spawn(class'UIText', Panel).InitText('UR_BondWaitText');
	Text.SetPosition(20, 60);
	Text.SetSize(PANEL_WIDTH - 40, PANEL_HEIGHT - 120);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(class'UR_SoldierBonds'.static.NoticeText(class'UR_SoldierBonds'.default.m_strWaiting, UnitID1, UnitID2, OtherSlot), eUIState_Normal, 22));

	Button = Spawn(class'UIButton', Panel).InitButton('UR_BondWaitCancel', class'UIUtilities_Text'.default.m_strGenericCancel, OnCancelClicked);
	Button.SetPosition(20, PANEL_HEIGHT - 48);
	SetTimer(POLL_INTERVAL, true, nameof(Poll));
}

/// The host's answer may never come (the other player left, the session ended): the bond in the history, or no
/// session any more, close by itself.
function Poll()
{
	if (!class'UR_UIPersonnel_SoldierListItem'.static.IsCoopSession() || class'UR_SoldierBonds'.static.AreBonded(UnitID1, UnitID2))
		CloseScreen();
}

function OnCancelClicked(UIButton Button)
{
	Cancel();
}

/// CANCEL: our confirmation withdrawn (the other player's popup closes with a notice).
function Cancel()
{
	class'UR_Log'.static.Add("SoldierBonds: we stop waiting for the bond " $ UnitID1 $ " - " $ UnitID2);
	class'UR_SoldierBonds'.static.SayNo(UnitID1, UnitID2);
	CloseScreen();
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (!CheckInputIsReleaseOrDirectionRepeat(cmd, arg))
		return true;
	switch (cmd)
	{
	case class'UIUtilities_Input'.const.FXS_BUTTON_B:
	case class'UIUtilities_Input'.const.FXS_KEY_ESCAPE:
	case class'UIUtilities_Input'.const.FXS_R_MOUSE_DOWN:
		Cancel();
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

//---------------------------------------------------------------------------------------
// Opening, closing
//---------------------------------------------------------------------------------------

static function Open(int InUnitID1, int InUnitID2, int InOtherSlot)
{
	local XComPlayerController LocalPC;
	local UR_UIBondWaitScreen WaitScreen;

	LocalPC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (LocalPC == none || LocalPC.Pres == none || FindScreen(InUnitID1, InUnitID2) != none)
		return;
	WaitScreen = LocalPC.Pres.Spawn(class'UR_UIBondWaitScreen', LocalPC.Pres);
	WaitScreen.UnitID1 = InUnitID1;
	WaitScreen.UnitID2 = InUnitID2;
	WaitScreen.OtherSlot = InOtherSlot;
	LocalPC.Pres.ScreenStack.Push(WaitScreen);
}

/// The host's answer came (formed, declined, not possible): the wait is over.
static function CloseFor(int InUnitID1, int InUnitID2)
{
	local UR_UIBondWaitScreen WaitScreen;

	WaitScreen = FindScreen(InUnitID1, InUnitID2);
	if (WaitScreen != none)
		WaitScreen.CloseScreen();
}

/// The waiting screen of this pair (either order).
static function UR_UIBondWaitScreen FindScreen(int InUnitID1, int InUnitID2)
{
	local XComPlayerController LocalPC;
	local UR_UIBondWaitScreen WaitScreen;
	local int Idx;

	LocalPC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (LocalPC == none || LocalPC.Pres == none)
		return none;
	for (Idx = 0; Idx < LocalPC.Pres.ScreenStack.Screens.Length; ++Idx)
	{
		WaitScreen = UR_UIBondWaitScreen(LocalPC.Pres.ScreenStack.Screens[Idx]);
		if (WaitScreen != none && class'UR_SoldierBonds'.static.PairKey(WaitScreen.UnitID1, WaitScreen.UnitID2) == class'UR_SoldierBonds'.static.PairKey(InUnitID1, InUnitID2))
			return WaitScreen;
	}
	return none;
}
