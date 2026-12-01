//---------------------------------------------------------------------------------------
//  FILE:    UR_TurnSync.uc
//  PURPOSE: Work item 3: simultaneous XCOM turn. Both players play the XCOM turn at the same time;
//           the turn ends only when BOTH have pressed End turn. The first one is "ready" and the
//           other one is told. When no XCOM soldier can act any more, the game ends the turn by
//           itself like in solo (unchanged).
//
//           State on the host only (UR_NetSpike.bHostEndTurnReady / bClientEndTurnReady), reset when
//           a new XCOM turn begins (ReadyTurnIndex: history index of the turn the flags belong to).
//           Host's button: UR_TacticalController.PerformEndTurn -> OnHostEndTurn.
//           Client's button: UR_MPTacticalController.PerformEndTurn -> UR_EndTurn -> OnClientEndTurn.
//           The host tells the client when it becomes ready (UR_TurnStatus).
//---------------------------------------------------------------------------------------

class UR_TurnSync extends Object;

const CMD_TURN_STATUS = "UR_TurnStatus"; // H -> C: int host ready, int client ready

/// Host: the host pressed End turn. Returns true if the turn ends now (both ready).
static function bool OnHostEndTurn()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	ResetIfNewTurn();
	Spike.bHostEndTurnReady = true;
	if (class'UR_Ownership'.static.IsPartnerAway())
	{
		Reset(); // the partner left: nobody to wait for
		return true;
	}
	if (Spike.bClientEndTurnReady)
	{
		class'UR_NetSpike'.static.Say("End of the XCOM turn: both players are ready");
		Reset();
		return true;
	}
	class'UR_NetSpike'.static.Say("You are ready to end the turn: waiting for your partner");
	SendStatus();
	return false;
}

/// Host: the client pressed End turn (UR_EndTurn). Returns the answer for the client.
static function string OnClientEndTurn()
{
	local UR_NetSpike Spike;
	local string Refusal;

	Refusal = CheckXComTurn();
	if (Refusal != "")
		return Refusal;
	Spike = GetSpike();
	ResetIfNewTurn();
	Spike.bClientEndTurnReady = true;
	if (Spike.bHostEndTurnReady)
	{
		Reset();
		return class'UR_Actions'.static.EndTurnOnHost();
	}
	class'UR_NetSpike'.static.Say("Your partner is ready to end the turn: press End turn when you are done");
	return "OK: ready, waiting for the host to end its turn";
}

/// Client: the host became ready.
static function OnStatusReceived(array<byte> Params)
{
	local int HostReady, ClientReady;

	HostReady = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	ClientReady = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	GetSpike().bPartnerEndTurnReady = HostReady != 0;
	if (HostReady != 0 && ClientReady == 0)
		class'UR_NetSpike'.static.Say("Your partner is ready to end the turn: press End turn when you are done");
}

static function SendStatus()
{
	local UR_NetSpike Spike;
	local array<byte> Params;

	Spike = GetSpike();
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Spike.bHostEndTurnReady ? 1 : 0, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Spike.bClientEndTurnReady ? 1 : 0, Params);
	class'UR_NetSpike'.static.GetNetMgr().SendRemoteCommand(CMD_TURN_STATUS, Params);
}

/// "" during the XCOM unit actions phase, else the refusal.
static function string CheckXComTurn()
{
	local X2TacticalGameRuleset Rules;
	local XComGameState_Player PlayerState;

	Rules = `TACTICALRULES;
	if (Rules == none)
		return "refused: the host is not in a tactical mission";
	PlayerState = XComGameState_Player(`XCOMHISTORY.GetGameStateForObjectID(Rules.GetCachedUnitActionPlayerRef().ObjectID));
	if (PlayerState == none || PlayerState.TeamFlag != eTeam_XCom || Rules.GetStateName() != 'TurnPhase_UnitActions')
		return "refused: it is not the XCOM turn (" $ Rules.GetStateName() $ ")";
	return "";
}

/// The ready flags belong to one XCOM turn: forget them when a newer one began.
static function ResetIfNewTurn()
{
	local UR_NetSpike Spike;
	local int TurnIndex;

	Spike = GetSpike();
	TurnIndex = FindTurnBegin(-1, true);
	if (TurnIndex != Spike.ReadyTurnIndex)
	{
		Spike.bHostEndTurnReady = false;
		Spike.bClientEndTurnReady = false;
		Spike.ReadyTurnIndex = TurnIndex;
	}
}

/// History index of the latest turn begin (XCOM or not) after AfterIndex, or -1.
static function int FindTurnBegin(int AfterIndex, bool bXCom)
{
	local XComGameStateHistory History;
	local XComGameState GameState;
	local XComGameStateContext_TacticalGameRule RuleContext;
	local XComGameState_Player PlayerState;
	local int Idx;

	History = `XCOMHISTORY;
	for (Idx = History.GetCurrentHistoryIndex(); Idx > AfterIndex; --Idx)
	{
		GameState = History.GetGameStateFromHistory(Idx);
		RuleContext = GameState != none ? XComGameStateContext_TacticalGameRule(GameState.GetContext()) : none;
		if (RuleContext == none || RuleContext.GameRuleType != eGameRule_PlayerTurnBegin)
			continue;
		PlayerState = XComGameState_Player(History.GetGameStateForObjectID(RuleContext.PlayerRef.ObjectID));
		if (PlayerState != none && (PlayerState.TeamFlag == eTeam_XCom) == bXCom)
			return Idx;
	}
	return -1;
}

static function Reset()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	Spike.bHostEndTurnReady = false;
	Spike.bClientEndTurnReady = false;
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}
