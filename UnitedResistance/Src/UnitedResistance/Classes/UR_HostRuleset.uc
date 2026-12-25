//---------------------------------------------------------------------------------------
//  FILE:    UR_HostRuleset.uc
//  PURPOSE: Replaces X2TacticalGameRuleset, the solo tactical ruleset, i.e. the host's
//           (ModClassOverrides in XComEngine.ini). Behaves exactly like the original, except:
//           - InitializeUnitAbilities: units spawned during the mission (reinforcements, the Chosen,
//             hatchlings, the Lost...) skip the abilities not available in MP when
//             IsMultiPlayerGame() is true, which it is while hosting (see UR_Session). During a
//             co-op session, initialize them like the solo game.
//           The game calls it through the ruleset instance (`TACTICALRULES.InitializeUnitAbilities),
//           so this static override is used. Exact class only: the MP ruleset (UR_ClientRuleset) is
//           not affected.
//           - CreateTacticalGame (a new mission, not a loaded save): closes the host's server first
//             (UR_NetSpike.SuspendServer, opened again by UR_HostTacticalListener once the mission is created).
//             With a connection, the game skips the solo steps of the mission creation: aliens, objectives,
//             intro (the loading then waits for it forever).
//           - StartStatePositionUnits: a larger arrival zone for a squad of more than 9 (UR_BiggerMissions, #28).
//           - OnCleanupWorld: empties the network manager's contexts of the mission (they keep the map alive).
//           (dev) Starts the automated test's runner on the map at once (UR_AutoTestListener.EnsureRunner).
//---------------------------------------------------------------------------------------

class UR_HostRuleset extends X2TacticalGameRuleset;

simulated event PostBeginPlay()
{
	super.PostBeginPlay();
	SubscribeToOnCleanupWorld();
	class'UR_AutoTestListener'.static.EnsureRunner("the host's ruleset"); // does nothing unless the automated test runs
}

/// Leaving the map. With a connection the game believes it is a multiplayer game: the network manager (an engine
/// object, it outlives the map) keeps a context per action in ContextHistory, and a context points to visualization
/// actions of the map (CachedBeginMarker, an X2Action). The map could not be freed: crash when loading the Avenger
/// after a long mission ("World ... not cleaned up by garbage collection"). The MP ruleset empties it the same way
/// (X2TacticalMPGameRuleset.Cleanup); the connection stays.
simulated event OnCleanupWorld()
{
	local XComGameStateNetworkManager NetMgr;

	NetMgr = `XCOMNETMANAGER;
	if (NetMgr != none)
	{
		class'UR_Log'.static.Add("HostRuleset: leaving the map, the network manager kept " $ NetMgr.ContextHistory.Length $ " contexts from the mission"
			$ (NetMgr.ContextHistory.Length > 0 ? ": emptied" : ""));
		if (NetMgr.ContextHistory.Length > 0)
			NetMgr.ResetConnectionData();
	}
	super.OnCleanupWorld();
}

function StartStatePositionUnits()
{
	class'UR_BiggerMissions'.static.WidenArrivalAtStart(`XCOMHISTORY.GetStartState());
	super.StartStatePositionUnits();
}

simulated state CreateTacticalGame
{
	simulated event BeginState(name PreviousStateName)
	{
		local UR_NetSpike Spike;

		Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
		if (Spike != none)
			Spike.SuspendServer();
		super.BeginState(PreviousStateName);
	}
}

static simulated function InitializeUnitAbilities(XComGameState NewGameState, XComGameState_Unit NewUnit)
{
	local XComGameState_Player PlayerState;
	local array<AbilitySetupData> AbilityData;
	local X2AbilityTemplate AbilityTemplate;
	local int Idx;

	if (!class'UR_Session'.static.IsCoopHostActive())
	{
		super.InitializeUnitAbilities(NewGameState, NewUnit);
		return;
	}

	// Solo version of the base class (without the "not available in multiplayer" filter).
	PlayerState = XComGameState_Player(`XCOMHISTORY.GetGameStateForObjectID(NewUnit.ControllingPlayer.ObjectID));
	AbilityData = NewUnit.GatherUnitAbilitiesForInit(NewGameState, PlayerState);
	for (Idx = 0; Idx < AbilityData.Length; ++Idx)
	{
		AbilityTemplate = AbilityData[Idx].Template;
		if (!AbilityTemplate.IsTemplateAvailableToAnyArea(AbilityTemplate.BITFIELD_GAMEAREA_Tactical))
		{
			class'UR_Log'.static.Add("UR_HostRuleset: ability " $ AbilityTemplate.DataName $ " is not available in tactical");
			continue;
		}
		InitAbilityForUnit(AbilityTemplate, NewUnit, NewGameState, AbilityData[Idx].SourceWeaponRef, AbilityData[Idx].SourceAmmoRef);
	}
}
