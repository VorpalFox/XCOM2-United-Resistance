//---------------------------------------------------------------------------------------
//  FILE:    UR_UIToDoWidget.uc
//  PURPOSE: The Avenger's to-do notices (ModClassOverride; UR_PlayerPlaces moves the widget). The soldiers' notices
//           (a promotion, a bond) are their players': each player sees those of its own soldiers only (playtest of
//           2026-12-15). Every other notice, the game's.
//---------------------------------------------------------------------------------------

class UR_UIToDoWidget extends UIToDoWidget;

function array<UIToDoMessage> GetSoldierStatusMessages(XComGameStateHistory History, XComGameState_HeadquartersXCom XComHQ)
{
	return OwnSoldiersOnly(super.GetSoldierStatusMessages(History, XComHQ));
}

function array<UIToDoMessage> GetSoldierBondMessages(XComGameStateHistory History, XComGameState_HeadquartersXCom XComHQ)
{
	return OwnSoldiersOnly(super.GetSoldierBondMessages(History, XComHQ));
}

/// The notices about another player's soldier dropped (a bond: kept if either soldier is ours); the others kept (e.g.
/// "recruit soldiers": no soldier).
function array<UIToDoMessage> OwnSoldiersOnly(array<UIToDoMessage> Messages)
{
	local array<UIToDoMessage> Kept;
	local UIToDoMessage Msg;
	local XComGameState_Unit Unit;
	local StateObjectReference BondmateRef;
	local SoldierBond BondData;

	foreach Messages(Msg)
	{
		Unit = Msg.HotLinkRef.ObjectID > 0 ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Msg.HotLinkRef.ObjectID)) : none;
		if (Unit == none || class'UR_StrategyClientListener'.static.IsOwnSoldier(Unit.ObjectID)
			|| (Unit.HasSoldierBondAvailable(BondmateRef, BondData) && class'UR_StrategyClientListener'.static.IsOwnSoldier(BondmateRef.ObjectID)))
			Kept.AddItem(Msg);
	}
	return Kept;
}
