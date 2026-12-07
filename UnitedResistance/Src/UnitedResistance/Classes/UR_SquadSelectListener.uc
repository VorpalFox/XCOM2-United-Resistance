//---------------------------------------------------------------------------------------
//  FILE:    UR_SquadSelectListener.uc
//  PURPOSE: Campaign, host of a co-op session, on the squad screen (UISquadSelect): whenever the squad changes, the
//           players learn which of its soldiers are theirs (UR_Ownership.SendPlan, shown in their main menu box); the
//           mission starts with that split (UR_Ownership.FinalizeAtShare). The soldiers are given from their page
//           (PLAYER entry, UR_UIGiveSoldier): the squad screen's own "CO-OP SOLDIERS" button went (playtest 6, one way).
//  NOTE:    no reference to the screen or its panels is kept (listeners live for the whole game, see
//           UR_ShellListener): the screen is looked up each time.
//---------------------------------------------------------------------------------------

class UR_SquadSelectListener extends UIScreenListener;

const POLL_INTERVAL = 0.5;

var string LastSquad; // ObjectIDs of the squad when the plan was last sent (a plain string)

event OnInit(UIScreen Screen)
{
	if (UISquadSelect(Screen) == none || class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike() == none
		|| class'UR_HQGame'.static.IsStrategyClient()) // the host plans; a client sees the host's squad screen (UR_UISquadSelect)
		return;
	Screen.SetTimer(POLL_INTERVAL, true, nameof(Poll), self); // the timer dies with the screen
	Poll();
}

static function UISquadSelect FindScreen()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? UISquadSelect(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UISquadSelect')) : none;
}

function Poll()
{
	local array<XComGameState_Unit> Units;
	local string Squad;
	local int Idx;

	if (FindScreen() == none)
		return;
	if (!class'UR_AutosaveMgr'.static.IsHostingSession() || class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY)
		+ class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_AVENGER) == 0)
	{
		LastSquad = "";
		return;
	}
	// The squad changed (or a player came): the players see its current split.
	class'UR_Ownership'.static.GetSquadUnits(Units);
	for (Idx = 0; Idx < Units.Length; ++Idx)
		Squad $= Units[Idx].ObjectID $ " ";
	if (Squad != LastSquad)
	{
		LastSquad = Squad;
		class'UR_Ownership'.static.SendPlan();
	}
}

defaultproperties
{
	ScreenClass = none // any screen, UISquadSelect checked in OnInit: the screen is our subclass (UR_UISquadSelect), ScreenClass wants the exact class
}
