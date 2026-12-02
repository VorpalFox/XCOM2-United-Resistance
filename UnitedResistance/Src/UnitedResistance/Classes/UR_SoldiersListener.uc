//---------------------------------------------------------------------------------------
//  FILE:    UR_SoldiersListener.uc
//  PURPOSE: The soldiers panel (lobby in the mission): on the host's tactical HUD while it hosts, a
//           "CO-OP SOLDIERS" button opens a list of the XCOM soldiers with their player; a click on a soldier
//           gives it to the next player (host, player 2, player 3... back to the host, UR_Ownership.CycleOwner).
//           Before the launch it fills the table that the launch completes (a soldier given to nobody stays the
//           host's); during the mission the change is sent to the players at once.
//           The panel opens by itself the first time a player joins.
//  NOTE:    no reference to the HUD or its panels is kept (listeners live for the whole game, see
//           UR_ShellListener): the HUD is looked up each time; plain values only.
//---------------------------------------------------------------------------------------

class UR_SoldiersListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;
const ROW_HEIGHT = 34;
const PANEL_WIDTH = 560;
const NAME_WIDTH = 300;

var localized string m_strButton;
var localized string m_strTitle;

var bool bOpen;          // the panel is shown
var bool bAutoOpened;    // opened by itself once (first player in the lobby)
var string LastSignature; // what the panel shows (soldiers, owners, players): rebuilt when it changes

event OnInit(UIScreen Screen)
{
	if (class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike() == none)
		return;
	bOpen = false;
	bAutoOpened = false;
	LastSignature = "";
	Screen.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the HUD
}

static function bool IsHosting()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return Spike != none && Spike.bHostingServer && !Spike.bIsSharedMissionClient && class'UR_Session'.static.IsCoopHostActive();
}

function Poll()
{
	local UITacticalHUD HUD;
	local UIButton ToggleButton;
	local string Signature;

	HUD = class'UR_HostTacticalListener'.static.FindHUD();
	if (HUD == none)
		return;
	ToggleButton = UIButton(HUD.GetChildByName('UR_SoldiersButton', false));
	if (!IsHosting())
	{
		if (ToggleButton != none)
			ToggleButton.Hide();
		SetOpen(false);
		return;
	}
	if (ToggleButton == none)
	{
		ToggleButton = HUD.Spawn(class'UIButton', HUD).InitButton('UR_SoldiersButton', m_strButton, OnToggleClicked);
		ToggleButton.AnchorTopCenter();
		ToggleButton.SetPosition(-80, 190);
	}
	ToggleButton.Show();
	// The first time a player is in the lobby, the panel opens by itself (time to give the soldiers before the launch).
	if (!bAutoOpened && class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike().bHostCoopPending
		&& class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY) > 0)
	{
		bAutoOpened = true;
		SetOpen(true);
	}
	if (!bOpen)
		return;
	Signature = ComputeSignature();
	if (Signature != LastSignature)
		Rebuild();
}

function OnToggleClicked(UIButton Button)
{
	SetOpen(!bOpen);
}

function SetOpen(bool bNewOpen)
{
	local UITacticalHUD HUD;
	local UIPanel Panel;

	bOpen = bNewOpen;
	if (bOpen)
	{
		Rebuild();
		return;
	}
	HUD = class'UR_HostTacticalListener'.static.FindHUD();
	Panel = HUD != none ? HUD.GetChildByName('UR_SoldiersPanel', false) : none;
	if (Panel != none)
		Panel.Remove();
	LastSignature = "";
}

/// The soldiers, their owners and the players who can receive them.
static function string ComputeSignature()
{
	local array<XComGameState_Unit> Units;
	local array<int> Slots;
	local string Text;
	local int Idx;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
		Text $= Units[Idx].ObjectID $ ":" $ class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID) $ " ";
	class'UR_Ownership'.static.GetAssignableSlots(Slots);
	Text $= "/";
	for (Idx = 0; Idx < Slots.Length; ++Idx)
		Text $= " " $ Slots[Idx];
	return Text;
}

function Rebuild()
{
	local UITacticalHUD HUD;
	local UIPanel Panel;
	local UIBGBox Background;
	local UIText Text;
	local UIButton Button;
	local array<XComGameState_Unit> Units;
	local int Idx;

	HUD = class'UR_HostTacticalListener'.static.FindHUD();
	if (HUD == none)
		return;
	Panel = HUD.GetChildByName('UR_SoldiersPanel', false);
	if (Panel != none)
		Panel.Remove();
	LastSignature = ComputeSignature();
	class'UR_NetSpike'.static.GetXComUnits(Units);

	Panel = HUD.Spawn(class'UIPanel', HUD).InitPanel('UR_SoldiersPanel');
	Panel.AnchorTopCenter();
	Panel.SetPosition(-PANEL_WIDTH / 2, 235);
	Panel.SetSize(PANEL_WIDTH, 50 + Units.Length * ROW_HEIGHT);
	Background = Panel.Spawn(class'UIBGBox', Panel).InitBG('UR_SoldiersBG', 0, 0, PANEL_WIDTH, 50 + Units.Length * ROW_HEIGHT);
	Background.SetAlpha(85);
	Text = Panel.Spawn(class'UIText', Panel).InitText('UR_SoldiersTitle');
	Text.SetPosition(12, 8);
	Text.SetWidth(PANEL_WIDTH - 24);
	Text.SetText(class'UIUtilities_Text'.static.GetColoredText(m_strTitle, eUIState_Normal, 20));
	for (Idx = 0; Idx < Units.Length; ++Idx)
	{
		Button = Panel.Spawn(class'UIButton', Panel).InitButton(name("UR_Soldier_" $ Units[Idx].ObjectID), Units[Idx].GetFullName(), OnSoldierClicked);
		Button.SetPosition(12, 42 + Idx * ROW_HEIGHT);
		Button.SetWidth(NAME_WIDTH);
		Text = Panel.Spawn(class'UIText', Panel).InitText(name("UR_SoldierOwner_" $ Units[Idx].ObjectID));
		Text.SetPosition(NAME_WIDTH + 30, 44 + Idx * ROW_HEIGHT);
		Text.SetWidth(PANEL_WIDTH - NAME_WIDTH - 40);
		Text.SetText(class'UIUtilities_Text'.static.GetColoredText(
			class'UR_Players'.static.ColoredSlotLabel(class'UR_Ownership'.static.GetOwner(Units[Idx].ObjectID)), eUIState_Normal, 22));
	}
}

function OnSoldierClicked(UIButton Button)
{
	local int UnitID;

	UnitID = int(Mid(string(Button.MCName), Len("UR_Soldier_")));
	if (UnitID <= 0)
		return;
	class'UR_Ownership'.static.CycleOwner(UnitID);
	// Update the owner in place (removing the clicked button from its own click would be unsafe).
	UpdateOwnerText(UnitID);
	LastSignature = ComputeSignature();
}

static function UpdateOwnerText(int UnitID)
{
	local UIPanel Panel;
	local UIText Text;

	Panel = FindPanel();
	Text = Panel != none ? UIText(Panel.GetChildByName(name("UR_SoldierOwner_" $ UnitID), false)) : none;
	if (Text != none)
		Text.SetText(class'UIUtilities_Text'.static.GetColoredText(
			class'UR_Players'.static.ColoredSlotLabel(class'UR_Ownership'.static.GetOwner(UnitID)), eUIState_Normal, 22));
}

//---------------------------------------------------------------------------------------
// (automated test)
//---------------------------------------------------------------------------------------

static function UIPanel FindPanel()
{
	local UITacticalHUD HUD;

	HUD = class'UR_HostTacticalListener'.static.FindHUD();
	return HUD != none ? HUD.GetChildByName('UR_SoldiersPanel', false) : none;
}

static function UIButton FindSoldierButton(int UnitID)
{
	local UIPanel Panel;

	Panel = FindPanel();
	return Panel != none ? UIButton(Panel.GetChildByName(name("UR_Soldier_" $ UnitID), false)) : none;
}

static function string GetOwnerText(int UnitID)
{
	local UIPanel Panel;
	local UIText Text;

	Panel = FindPanel();
	Text = Panel != none ? UIText(Panel.GetChildByName(name("UR_SoldierOwner_" $ UnitID), false)) : none;
	return Text != none ? Text.Text : "";
}

static function UIButton FindToggleButton()
{
	local UITacticalHUD HUD;

	HUD = class'UR_HostTacticalListener'.static.FindHUD();
	return HUD != none ? UIButton(HUD.GetChildByName('UR_SoldiersButton', false)) : none;
}

defaultproperties
{
	ScreenClass = class'UITacticalHUD'
}
