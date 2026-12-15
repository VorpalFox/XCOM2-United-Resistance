//---------------------------------------------------------------------------------------
//  FILE:    UR_UICovertActionStaffSlot.uc
//  PURPOSE: A covert action's slot (ModClassOverride). Every player may put its soldiers there (#17): in a co-op
//           session, the soldier's name in its player's colour (playtest of 2026-12-15). Else the game's.
//---------------------------------------------------------------------------------------

class UR_UICovertActionStaffSlot extends UICovertActionStaffSlot;

function Update(string SlotLabel, string SlotValue, string SlotButton, string SlotImage, optional string RankImage = "", optional string ClassImage = "", optional string SlotButton2 = "")
{
	super.Update(class'UR_StrategyClientListener'.static.OwnerColoredStaffName(StaffSlotRef.ObjectID, SlotLabel), SlotValue, SlotButton,
		SlotImage, RankImage, ClassImage, SlotButton2);
}
