//---------------------------------------------------------------------------------------
//  FILE:    UR_UIRecruitSoldiers.uc
//  PURPOSE: The recruitment screen (ModClassOverride). On a client on the host's Avenger, a recruit confirmed (its
//           button, a double click, the keyboard) is an intent: the host hires it for this player (UR_Intents.Recruit).
//           Elsewhere, the game's.
//---------------------------------------------------------------------------------------

class UR_UIRecruitSoldiers extends UIRecruitSoldiers;

simulated function OnRecruitSelected(UIList kList, int itemIndex)
{
	if (!class'UR_StrategyClientListener'.static.IsStrategyClient())
	{
		super.OnRecruitSelected(kList, itemIndex);
		return;
	}
	if (itemIndex < 0 || itemIndex >= m_arrRecruits.Length)
		return;
	if (!class'UR_Intents'.static.IsAllowed(class'UR_Intents'.const.CAT_RECRUIT))
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		class'UR_Intents'.static.Banner(class'UR_Intents'.default.m_strRefused,
			class'UR_Intents'.static.ReasonText(class'UR_Intents'.const.REASON_NO_SPEND_SUPPLIES, ""), eUIState_Bad);
		return;
	}
	if (class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies() < class'UIUtilities_Strategy'.static.GetResistanceHQ().GetRecruitSupplyCost())
	{
		NotEnoughSuppliesDialogue();
		return;
	}
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("StrategyUI_Recruit_Soldier");
	class'UR_Intents'.static.Send(class'UR_Intents'.const.CAT_RECRUIT, class'UR_Intents'.const.VERB_START, m_arrRecruits[itemIndex].ObjectID);
}
