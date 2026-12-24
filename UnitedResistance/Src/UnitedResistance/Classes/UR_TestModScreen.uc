//---------------------------------------------------------------------------------------
//  FILE:    UR_TestModScreen.uc
//  PURPOSE: (dev) Automated test: a strategy screen as another mod would make it (UR_ModCompat.IsModClass counts it as
//           such): a button, a panel that takes the clicks itself, a close button. On a client: all locked but the last.
//---------------------------------------------------------------------------------------

class UR_TestModScreen extends UIScreen;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Panel;

	super.InitScreen(InitController, InitMovie, InitName);
	Spawn(class'UIButton', self).InitButton('TestAction', "ACTION").SetPosition(300, 300);
	Panel = Spawn(class'UIBGBox', self).InitBG('TestPanel', 300, 400, 200, 60);
	Panel.ProcessMouseEvents(OnPanelMouseEvent);
	Spawn(class'UIButton', self).InitButton('TestClose', class'UIUtilities_Text'.default.m_strGenericCancel).SetPosition(300, 500);
}

/// A harmless change of its own, blocked on a client.
static function SubmitChange()
{
	local XComGameState NewGameState;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: a mod's change");
	NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
}

function OnPanelMouseEvent(UIPanel Panel, int Cmd)
{
}
