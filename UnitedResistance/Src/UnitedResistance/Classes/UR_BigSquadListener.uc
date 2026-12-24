//---------------------------------------------------------------------------------------
//  FILE:    UR_BigSquadListener.uc
//  PURPOSE: The squad screen (the host's, the game's own class, or a client's UR_UISquadSelect): its slot list scaled
//           down to fit the screen when there are more than 6 slots (#96, UR_BiggerMissions.FitSlotList), once the
//           list is ready.
//---------------------------------------------------------------------------------------

class UR_BigSquadListener extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	local UISquadSelect Squad;

	Squad = UISquadSelect(Screen);
	if (Squad == none || Squad.m_kSlotList == none)
		return;
	if (Squad.m_kSlotList.bIsInited)
		class'UR_BiggerMissions'.static.FitSlotList(Squad);
	else
		Squad.m_kSlotList.AddOnInitDelegate(OnSlotListInited);
}

function OnSlotListInited(UIPanel Panel)
{
	Panel.ClearOnInitDelegate(OnSlotListInited);
	class'UR_BiggerMissions'.static.FitSlotList(UISquadSelect(Panel.Screen), true);
}

defaultproperties
{
	ScreenClass = none // any screen, UISquadSelect checked in OnInit (a client's is our subclass, ScreenClass wants the exact class)
}
