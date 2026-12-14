//---------------------------------------------------------------------------------------
//  FILE:    UR_UICovertActions.uc
//  PURPOSE: The covert actions' screen (ModClassOverride). On a shared Avenger (UR_CovertActions), every player's:
//           - the action shown is told to the host (the preparation lasts while someone looks at it); changing action
//             or leaving no longer empties the slots here (the host does it, for the player who leaves);
//           - a slot's click: one's own soldier put in or taken out, the host running it (an intent from a client),
//             another player's soldier refused with its player named; the soldier list greys the others' soldiers;
//           - an optional cost chosen or dropped the same way, under the spending rights;
//           - the launch: the host's game, or a client's intent under the "covert actions" right.
//           Elsewhere, the game's.
//---------------------------------------------------------------------------------------

class UR_UICovertActions extends UICovertActions;

var StateObjectReference PendingSlotRef; // the slot whose soldier list is open (OnUnitPicked)

simulated function OnInit()
{
	super.OnInit();
	if (class'UR_CovertActions'.static.IsShared())
		class'UR_CovertActions'.static.SetViewing(IsCovertActionInProgress() ? 0 : ActionRef.ObjectID);
}

simulated function SelectedItemChanged(UIList ContainerList, int ItemIndex)
{
	local int OldID;

	OldID = ActionRef.ObjectID;
	super.SelectedItemChanged(ContainerList, ItemIndex);
	if (ActionRef.ObjectID != OldID && class'UR_CovertActions'.static.IsShared() && !IsCovertActionInProgress())
		class'UR_CovertActions'.static.SetViewing(ActionRef.ObjectID);
}

simulated function SelectAction(XComGameState_CovertAction actionToSelect)
{
	super.SelectAction(actionToSelect);
	if (class'UR_CovertActions'.static.IsShared() && !IsCovertActionInProgress())
		class'UR_CovertActions'.static.SetViewing(ActionRef.ObjectID);
}

/// Shared: the slots are everybody's, the host empties them for the player who leaves (UR_CovertActions.Leave); only
/// the drawing is cleared here.
simulated function ClearSlots()
{
	local int Idx;

	if (!class'UR_CovertActions'.static.IsShared())
	{
		super.ClearSlots();
		return;
	}
	for (Idx = 0; Idx <= 4; Idx++)
		AS_SetSlotData(Idx, 0, "", "", "", "", "", "", "");
}

simulated function OnRemoved()
{
	super.OnRemoved();
	if (class'UR_CovertActions'.static.IsShared())
		class'UR_CovertActions'.static.SetViewing(0);
}

/// Shared: drawn again from the latest history (UR_StrategyClientListener.RefreshScreen); an action launched meanwhile
/// (by another player) closes it, as the game's launch does.
function RefreshShared()
{
	if (!bActionInProgress && IsCovertActionInProgress())
	{
		CloseScreen();
		return;
	}
	UpdateData();
}

/// Shared: the launch greyed without the right (a client).
function RefreshConfirmPanel()
{
	super.RefreshConfirmPanel();
	if (LaunchButton != none && class'UR_StrategyClientListener'.static.IsStrategyClient()
		&& !class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_COVERT_LAUNCH))
		LaunchButton.SetDisabled(true, class'UR_Intents'.static.ReasonText(class'UR_Intents'.const.REASON_DENIED, ""));
}

simulated function OnMouseEvent(int cmd, array<string> args)
{
	local string CallbackObj;
	local int SlotIndex;

	if (!class'UR_CovertActions'.static.IsShared() || cmd != class'UIUtilities_Input'.const.FXS_L_MOUSE_UP || args.Length < 2)
	{
		super.OnMouseEvent(cmd, args);
		return;
	}
	// (UICovertActions.OnMouseEvent: "slotMC_<n>", its button)
	CallbackObj = args[args.Length - 2];
	if (InStr(CallbackObj, "slot") == -1)
	{
		super.OnMouseEvent(cmd, args);
		return;
	}
	SlotIndex = GetRightMost(CallbackObj) != "" ? int(GetRightMost(CallbackObj)) : -1;
	if (SlotIndex >= 0 && SlotIndex < SlotContainer.ActionSlots.Length)
		ClickSlot(SlotContainer.ActionSlots[SlotIndex], args[args.Length - 1]);
	super(UIScreen).OnMouseEvent(cmd, args);
}

/// Shared: a slot's button (UICovertActionStaffSlot.HandleClick, UICovertActionCostSlot.HandleClick), the host
/// running it.
function ClickSlot(UICovertActionSlot Slot, string ButtonName)
{
	local UICovertActionStaffSlot StaffSlot;
	local UICovertActionCostSlot CostSlot;
	local XComGameState_StaffSlot SlotState;

	if (GetAction() == none || GetAction().bStarted || GetAction().bCompleted)
		return;
	CostSlot = UICovertActionCostSlot(Slot);
	if (CostSlot != none)
	{
		class'UR_CovertActions'.static.Act(class'UR_Intents'.const.CAT_COVERT_COST,
			CostSlot.IsCostPurchased() ? class'UR_Intents'.const.VERB_CANCEL : class'UR_Intents'.const.VERB_START, ActionRef.ObjectID, string(CostSlot.CostIndex));
		return;
	}
	StaffSlot = UICovertActionStaffSlot(Slot);
	SlotState = StaffSlot != none ? XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(StaffSlot.StaffSlotRef.ObjectID)) : none;
	if (SlotState == none)
		return;
	if (ButtonName == "theButton2")
	{
		// the loadout: our own soldier's
		if (SlotState.IsSlotFilled() && IsOthersSoldier(SlotState.GetAssignedStaff()))
			class'UR_StrategyClientListener'.static.ShowOtherPlayersSoldier(SlotState.GetAssignedStaffRef().ObjectID);
		else if (SlotState.IsSlotFilled())
			`HQPRES.UIArmory_Loadout(SlotState.GetAssignedStaffRef());
		return;
	}
	if (ButtonName != "theButton")
		return;
	if (SlotState.IsSlotFilled())
	{
		if (IsOthersSoldier(SlotState.GetAssignedStaff()))
		{
			class'UR_StrategyClientListener'.static.ShowOtherPlayersSoldier(SlotState.GetAssignedStaffRef().ObjectID);
			return;
		}
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("StrategyUI_Staff_Remove");
		class'UR_CovertActions'.static.Act(class'UR_Intents'.const.CAT_COVERT_SLOT, class'UR_Intents'.const.VERB_UNASSIGN, SlotState.ObjectID, "");
		return;
	}
	if (!SlotState.IsUnitAvailableForThisSlot())
		return;
	`SOUNDMGR.PlaySoundEvent("Play_MenuOpenSmall");
	PendingSlotRef = SlotState.GetReference();
	`HQPRES.UIPersonnel_CovertAction(OnUnitPicked, PendingSlotRef);
}

/// Shared: a unit picked in a slot's list (in place of UICovertActionStaffSlot.OnPersonnelRefSelected).
function OnUnitPicked(StateObjectReference UnitRef)
{
	local XComGameState_StaffSlot SlotState;

	SlotState = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(PendingSlotRef.ObjectID));
	if (SlotState == none || SlotState.GetAssignedStaffRef().ObjectID == UnitRef.ObjectID)
		return;
	if (IsOthersSoldier(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitRef.ObjectID))))
	{
		class'UR_StrategyClientListener'.static.ShowOtherPlayersSoldier(UnitRef.ObjectID);
		return;
	}
	`XSTRATEGYSOUNDMGR.PlayPersistentSoundEvent("UI_CovertOps_AddSoldier");
	class'UR_CovertActions'.static.Act(class'UR_Intents'.const.CAT_COVERT_SLOT, class'UR_Intents'.const.VERB_ASSIGN, SlotState.ObjectID, string(UnitRef.ObjectID));
}

/// Another player's soldier (engineers and scientists are nobody's).
static function bool IsOthersSoldier(XComGameState_Unit Unit)
{
	return Unit != none && Unit.IsSoldier() && !class'UR_StrategyClientListener'.static.IsOwnSoldier(Unit.ObjectID);
}

/// Shared: the host's launch is the game's (its confirmation), noted for the new soldier; a client's, an intent after
/// the same question.
simulated public function OnLaunchClicked(UIButton button)
{
	local TDialogueBoxData DialogData;

	if (!class'UR_CovertActions'.static.IsShared() || !CanBeginAction())
	{
		super.OnLaunchClicked(button);
		return;
	}
	if (!class'UR_StrategyClientListener'.static.IsStrategyClient())
	{
		class'UR_CovertActions'.static.NoteOwnLaunch(ActionRef.ObjectID);
		super.OnLaunchClicked(button);
		return;
	}
	if (!class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_COVERT_LAUNCH))
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		class'UR_Intents'.static.Banner(class'UR_Intents'.default.m_strRefused, class'UR_Intents'.static.ReasonText(class'UR_Intents'.const.REASON_DENIED, ""), eUIState_Bad);
		return;
	}
	DialogData.eType = eDialog_Normal;
	DialogData.strTitle = class'UIAlert'.default.m_strConfirmCovertActionLabel;
	DialogData.strText = GetActionName();
	DialogData.strAccept = class'UIAlert'.default.m_strConfirmCovertActionOK;
	DialogData.strCancel = class'UIUtilities_Text'.default.m_strGenericCancel;
	DialogData.fnCallback = OnLaunchConfirmed;
	Movie.Pres.UIRaiseDialog(DialogData);
}

function OnLaunchConfirmed(name eAction)
{
	if (eAction != 'eUIAction_Accept')
		return;
	if (class'UR_CovertActions'.static.Act(class'UR_Intents'.const.CAT_COVERT_LAUNCH, class'UR_Intents'.const.VERB_START, ActionRef.ObjectID, ""))
		`XSTRATEGYSOUNDMGR.PlayPersistentSoundEvent("UI_CovertOps_Confirm_Action");
}
