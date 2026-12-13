//---------------------------------------------------------------------------------------
//  FILE:    UR_UIRoom.uc
//  PURPOSE: A room of the Avenger (ModClassOverride). On a client on the host's Avenger, EXCAVATE (its button, the
//           keyboard, the window "begin excavation?" when leaving a staffed room) is an intent: the host starts the
//           clearing (UR_Intents.ClearRoom). Leaving without excavating takes the engineers out (intents too). The room
//           is left at once: the game's own exit asked again while the host had not answered yet (playtest: stuck).
//           Elsewhere, the game's.
//---------------------------------------------------------------------------------------

class UR_UIRoom extends UIRoom;

simulated function StartExcavation(UIButton Button)
{
	if (!class'UR_StrategyClientListener'.static.IsStrategyClient())
	{
		super.StartExcavation(Button);
		return;
	}
	if (GetRoom().GetClearRoomProject() == none)
	{
		if (class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_FACILITY_BUILD))
			class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_FACILITY_BUILD, class'UR_Intents'.const.VERB_CLEAR, RoomRef.ObjectID);
		else
			class'UR_Intents'.static.Banner(class'UR_Intents'.default.m_strRefused,
				class'UR_Intents'.static.ReasonText(class'UR_Intents'.const.REASON_DENIED, ""), eUIState_Bad);
	}
	LeaveRoom();
}

simulated function ClearRoomCB(Name eAction)
{
	local XComGameState_HeadquartersRoom Room;
	local XComGameState_StaffSlot Slot;
	local int Idx;

	if (!class'UR_StrategyClientListener'.static.IsStrategyClient() || eAction == 'eUIAction_Accept')
	{
		super.ClearRoomCB(eAction);
		return;
	}
	// left without excavating: the engineers out, as the game empties the room's slots
	Room = GetRoom();
	for (Idx = 0; Room != none && Idx < Room.BuildSlots.Length; ++Idx)
	{
		Slot = Room.GetBuildSlot(Idx);
		if (Slot != none && Slot.IsSlotFilled() && class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_STAFF_MOVE))
			class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_STAFF_MOVE, class'UR_Intents'.const.VERB_UNASSIGN, Slot.ObjectID);
	}
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClose");
	LeaveRoom();
}

/// The game's exit without its check of the staffed room (the host's answer comes later).
simulated function LeaveRoom()
{
	SetTimer(0.01, false, nameof(UIRoom_FinishTransitionExit));
}
