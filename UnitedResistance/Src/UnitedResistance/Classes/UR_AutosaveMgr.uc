//---------------------------------------------------------------------------------------
//  FILE:    UR_AutosaveMgr.uc
//  PURPOSE: Replaces XComAutosaveMgr (ModClassOverrides; spawned by XComGameReplicationInfo).
//           DoQuicksave (F5) refuses to save when IsMultiPlayerGame() is true, which it is while
//           the host hosts a co-op session (see UR_Session). Solo rule on the host during the whole session
//           (missions, and the Avenger in a campaign). DoQuickload (F9) uses private functions of the base
//           class: not restored.
//           Unchanged elsewhere: the client never quicksaves (its game is a copy of the host's), and
//           DoQuickload (F9) stays blocked in a session (loading would desynchronize the client).
//---------------------------------------------------------------------------------------

class UR_AutosaveMgr extends XComAutosaveMgr;

/// The host of a co-op session, anywhere but in a mission shared by another host.
static function bool IsHostingSession()
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return Spike != none && Spike.bHostingServer && !Spike.bIsSharedMissionClient;
}

function DoQuicksave(delegate<XComOnlineEventMgr.WriteSaveGameComplete> QuicksaveCompleteCallback = none)
{
	local array<OnlineSaveGame> arrGames;
	local OnlineSaveGame kGame;
	local OnlineSaveGameDataMapping kData;
	local XComOnlineEventMgr EventMgr;
	local int iSaveSlot;
	local bool bIsIronman;
	local XComGameState_CampaignSettings CampaignSettingsStateObject;

	if (!IsHostingSession())
	{
		super.DoQuicksave(QuicksaveCompleteCallback);
		return;
	}

	// Solo version of the base class (without the IsMultiPlayerGame test).
	CampaignSettingsStateObject = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	if (CampaignSettingsStateObject != none)
		bIsIronman = CampaignSettingsStateObject.bIronmanEnabled;

	if (SavingEnabled() && !bIsIronman) // Ironman sessions cannot quick save
	{
		EventMgr = `ONLINEEVENTMGR;
		iSaveSlot = -1;
		EventMgr.GetSaveGames(arrGames); // assumes the manager's cache is up to date
		// (the base class also sets its private m_bWasIronman = false here: it is already false)

		// Find an existing quicksave
		foreach arrGames(kGame)
		{
			foreach kGame.SaveGames(kData)
			{
				if (kData.SaveGameHeader.bIsQuicksave)
				{
					iSaveSlot = kData.SaveGameHeader.SaveID;
					break;
				}
				if (iSaveSlot >= 0)
					break;
			}
		}
		if (iSaveSlot < 0) // could be our first quicksave
			iSaveSlot = GetNextSaveID();

		`log("UR_AutosaveMgr: quicksave on the host during a co-op session (slot " $ iSaveSlot $ ")",, 'UnitedResistance');
		if (QuicksaveCompleteCallback != none)
			SaveGameCompleteCallback = QuicksaveCompleteCallback;
		EventMgr.SaveGame(iSaveSlot, false, !bIsIronman, OnSaveGameComplete);
		EventMgr.SaveProfileSettings();
	}
	else if (QuicksaveCompleteCallback != none)
	{
		QuicksaveCompleteCallback(false); // saving disabled
	}
}
