//---------------------------------------------------------------------------------------
//  FILE:    UR_StrategySpike.uc
//  PURPOSE: (dev, temporary) Level 3, step 4 spike: how does the game's network carry a single game state from a
//           client on the Avenger to the host? SendMergeGameState and SendGameState are native and undocumented:
//           does the host add the state to its history by itself (before any check of ours), does the sender, does
//           the change come back to the client with the next partial history? Measured by the automated test
//           (-FromAvenger, UR_AutoTest.AvengerClientTick): the client renames the first soldier of the crew
//           (nickname URProbe0 through SendMergeGameState, then URProbe1 through SendGameState), everything is logged
//           on both sides ("Spike:" lines). To be removed once step 4 is built.
//---------------------------------------------------------------------------------------

class UR_StrategySpike extends Object;

const PROBE_NICKNAME = "URProbe";

/// Client on the Avenger: one probe. Kind 0: SendMergeGameState, 1: SendGameState.
static function SendProbe(int Kind)
{
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local XComGameStateNetworkManager NetMgr;
	local int FramesBefore;

	History = `XCOMHISTORY;
	NetMgr = class'XComGameStateNetworkManager'.static.GetGameStateNetworkManager();
	Unit = GetProbeUnit();
	if (Unit == none)
	{
		`log("Spike: no soldier in the crew, probe " $ Kind $ " not sent",, 'UnitedResistance');
		return;
	}
	FramesBefore = History.GetNumGameStates();
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR spike probe " $ Kind);
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	Unit.SetUnitName(Unit.GetFirstName(), Unit.GetLastName(), PROBE_NICKNAME $ Kind);
	`log("Spike: client sends probe " $ Kind $ " (" $ (Kind == 0 ? "SendMergeGameState" : "SendGameState") $ ") on "
		$ Unit.GetFirstName() $ " " $ Unit.GetLastName() $ " (" $ Unit.ObjectID $ "), frames " $ FramesBefore
		$ ", current history index " $ History.GetCurrentHistoryIndex() $ ", out queue " $ NetMgr.OutGameData.Length,, 'UnitedResistance');
	if (Kind == 0)
		NetMgr.SendMergeGameState(NewGameState);
	else
		NetMgr.SendGameState(NewGameState, History.GetCurrentHistoryIndex());
	`log("Spike: client after the send: frames " $ History.GetNumGameStates() $ ", state history index " $ NewGameState.HistoryIndex
		$ ", out queue " $ NetMgr.OutGameData.Length $ ", latest nickname " $ GetLatestNickname(Unit.ObjectID),, 'UnitedResistance');
	// As the MP lobby does once the state is sent (UIMPShell_Lobby.SendPlayerUpdate): the local pending state is dropped.
	if (NewGameState.HistoryIndex < 0)
		History.CleanupPendingGameState(NewGameState);
}

/// Client: what our history says now (after a partial history of the host).
static function LogClientView(string Why)
{
	local XComGameState_Unit Unit;

	Unit = GetProbeUnit();
	if (Unit != none && InStr(Unit.GetNickName(true), PROBE_NICKNAME) >= 0)
		`log("Spike: client (" $ Why $ "): frames " $ `XCOMHISTORY.GetNumGameStates() $ ", probe soldier nickname " $ Unit.GetNickName(true),, 'UnitedResistance');
}

/// Host: a game state arrived (Kind as in SendProbe).
static function OnHostReceived(int Kind, XComGameState GameState)
{
	local XComGameStateHistory History;
	local XComGameState_BaseObject StateObject;
	local XComGameState Latest;
	local string Objects;

	History = `XCOMHISTORY;
	if (GameState == none)
	{
		`log("Spike: host received " $ (Kind == 0 ? "a merge game state" : "a game state") $ ": none",, 'UnitedResistance');
		return;
	}
	foreach GameState.IterateByClassType(class'XComGameState_BaseObject', StateObject)
	{
		Objects $= (Objects == "" ? "" : ", ") $ StateObject.Class.Name $ " " $ StateObject.ObjectID;
		if (XComGameState_Unit(StateObject) != none)
			Objects $= " (nickname in the state " $ XComGameState_Unit(StateObject).GetNickName(true) $ ", in the history " $ GetLatestNickname(StateObject.ObjectID) $ ")";
	}
	Latest = History.GetGameStateFromHistory(History.GetCurrentHistoryIndex());
	`log("Spike: host received " $ (Kind == 0 ? "a merge game state" : "a game state") $ ": context "
		$ (GameState.GetContext() != none ? GameState.GetContext().SummaryString() : "none") $ ", state history index " $ GameState.HistoryIndex
		$ ", host frames " $ History.GetNumGameStates() $ ", latest frame is this state " $ (Latest == GameState)
		$ ", latest frame context " $ ((Latest != none && Latest.GetContext() != none) ? Latest.GetContext().SummaryString() : "none")
		$ ", objects: " $ Objects,, 'UnitedResistance');
}

/// Host, before a partial history goes out: the frames it carries.
static function LogFramesSent(int FromFrame, int ToFrame)
{
	local XComGameStateHistory History;
	local XComGameState Frame;
	local int Idx;
	local string Text;

	History = `XCOMHISTORY;
	for (Idx = FromFrame; Idx < ToFrame && Idx < FromFrame + 20; ++Idx)
	{
		Frame = History.GetGameStateFromHistory(Idx);
		Text $= (Text == "" ? "" : " | ") $ Idx $ ": " $ ((Frame != none && Frame.GetContext() != none) ? Frame.GetContext().SummaryString() : "none");
	}
	`log("Spike: host frames sent " $ FromFrame $ " -> " $ ToFrame $ ": " $ Text,, 'UnitedResistance');
}

/// The first soldier of the crew (the same one on both sides: the histories are the same).
static function XComGameState_Unit GetProbeUnit()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local int Idx;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
		return none;
	for (Idx = 0; Idx < XComHQ.Crew.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Crew[Idx].ObjectID));
		if (Unit != none && Unit.IsSoldier())
			return Unit;
	}
	return none;
}

static function string GetLatestNickname(int UnitID)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	return Unit != none ? Unit.GetNickName(true) : "none";
}
