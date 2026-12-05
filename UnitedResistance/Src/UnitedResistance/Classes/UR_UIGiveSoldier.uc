//---------------------------------------------------------------------------------------
//  FILE:    UR_UIGiveSoldier.uc
//  PURPOSE: The soldier detail's "PLAYER: ..." entry (UR_StrategyClientListener.UpdateGiveButton): to whom the soldier
//           goes, a button per other player in the session, and Cancel (two players: one button, a confirmation;
//           playtest 4). Host: given at once (UR_Ownership.SetPlannedOwner, the players learn it); client: asked to
//           the host (UR_StrategyChanges.SendGiveSoldier, with the player).
//---------------------------------------------------------------------------------------

class UR_UIGiveSoldier extends UIScreen;

var localized string m_strTitle;   // "%SOLDIER"
var localized string m_strCancel;

var int UnitID;
var array<int> TargetSlots;        // the other players, in the buttons' order

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local XComGameState_Unit Unit;
	local array<int> Slots;
	local UIBGBox Frame;
	local UIText Title;
	local UIButton Button;
	local int Idx, CurrentOwner, NextY;

	super.InitScreen(InitController, InitMovie, InitName);
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	CurrentOwner = class'UR_Ownership'.static.OwnerSlotOf(UnitID);
	class'UR_Ownership'.static.GetAssignableSlots(Slots);
	for (Idx = 0; Idx < Slots.Length; ++Idx)
	{
		if (Slots[Idx] != CurrentOwner)
			TargetSlots.AddItem(Slots[Idx]);
	}
	Frame = Spawn(class'UIBGBox', self).InitBG('UR_GiveBG', Movie.UI_RES_X / 2 - 260, Movie.UI_RES_Y / 2 - 140, 520, 130 + 50 * TargetSlots.Length);
	Frame.SetAlpha(95);
	Title = Spawn(class'UIText', self).InitText('UR_GiveTitle');
	Title.SetPosition(Movie.UI_RES_X / 2 - 240, Movie.UI_RES_Y / 2 - 125);
	Title.SetWidth(480);
	Title.SetCenteredText(class'UIUtilities_Text'.static.GetColoredText(Repl(m_strTitle, "%SOLDIER", Unit != none ? Unit.GetFullName() : "?"), eUIState_Header, 24));
	NextY = Movie.UI_RES_Y / 2 - 70;
	for (Idx = 0; Idx < TargetSlots.Length; ++Idx)
	{
		Button = Spawn(class'UIButton', self).InitButton(name("UR_GiveTo" $ Idx), Caps(TargetSlots[Idx] == class'UR_Players'.const.HOST_SLOT ? class'UR_Players'.default.m_strHost
			: Repl(class'UR_Players'.default.m_strPlayer, "%N", string(TargetSlots[Idx] + 1))), OnTargetClicked);
		Button.SetPosition(Movie.UI_RES_X / 2 - 120, NextY);
		Button.SetWidth(240);
		NextY += 50;
	}
	Button = Spawn(class'UIButton', self).InitButton('UR_GiveCancel', m_strCancel, OnCancelClicked);
	Button.SetPosition(Movie.UI_RES_X / 2 - 120, NextY + 10);
	Button.SetWidth(240);
}

function OnTargetClicked(UIButton Button)
{
	local int Idx;

	Idx = int(Mid(string(Button.MCName), Len("UR_GiveTo")));
	if (Idx >= 0 && Idx < TargetSlots.Length)
		Give(UnitID, TargetSlots[Idx]);
	CloseScreen();
}

function OnCancelClicked(UIButton Button)
{
	CloseScreen();
}

/// The soldier to this player: the host does it, a client asks the host.
static function Give(int GivenUnitID, int TargetSlot)
{
	if (class'UR_StrategyClientListener'.static.IsStrategyClient())
	{
		class'UR_StrategyChanges'.static.SendGiveSoldier(GivenUnitID, TargetSlot);
		return;
	}
	class'UR_Ownership'.static.SetPlannedOwner(GivenUnitID, TargetSlot);
	class'UR_Ownership'.static.SendPlan();
	`log("Ownership: soldier " $ GivenUnitID $ " given to the " $ class'UR_Players'.static.SlotName(TargetSlot),, 'UnitedResistance');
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
