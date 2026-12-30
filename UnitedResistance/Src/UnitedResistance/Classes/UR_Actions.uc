//---------------------------------------------------------------------------------------
//  FILE:    UR_Actions.uc
//  PURPOSE: Prototype level 1, work item 1: player actions sent by the client to the host.
//
//  Client: HandleClientContext() receives what the UI tried to submit (see UR_ClientRuleset),
//          encodes the essential part of an ability context and sends it (UR_Action).
//  Host:   ExecuteOnHost() decodes it, checks it against the host's own game rules
//          (the ability must be available right now, the target must be valid), then rebuilds
//          and submits the action itself: the client's context and random seed are never trusted.
//
//  Wire format of UR_Action (all ints):
//    AbilityID, SourceID, PrimaryTargetID,
//    NumMultiTargets, MultiTargetIDs...,
//    NumTargetLocations, (X, Y, Z)...          (Unreal units, rounded)
//    NumPathTiles, (X, Y, Z)...,               (first movement path, if any)
//    NumWaypointTiles, (X, Y, Z)...
//---------------------------------------------------------------------------------------

class UR_Actions extends Object;

const CMD_ACTION = "UR_Action";
const CMD_ACTION_RESULT = "UR_ActionResult";
const CMD_END_TURN = "UR_EndTurn"; // no parameters; answered with UR_ActionResult
const RANGE_TOLERANCE_UNITS = 144.0; // 1.5 tiles: rounding of the sent location, cursor snapping
const CMD_HACK_CHOICE = "UR_HackChoice"; // int UnitID, int reward option (see UR_UIHackingScreen)
const CMD_HACK_CANCEL = "UR_HackCancel"; // int UnitID

//---------------------------------------------------------------------------------------
// Client side
//---------------------------------------------------------------------------------------

/// Returns true if the context was sent to the host.
static function bool HandleClientContext(XComGameStateContext Context, string Via)
{
	local XComGameStateContext_Ability AbilityContext;
	local UR_NetSpike Spike;
	local array<byte> Params;

	if (Context == none)
		return false;

	// Fallback: XGPlayer.EndTurn submits a "skip turn" rule context (normally UR_TacticalController
	// intercepts the end turn button before that, see RequestEndTurn).
	if (XComGameStateContext_TacticalGameRule(Context) != none
		&& XComGameStateContext_TacticalGameRule(Context).GameRuleType == eGameRule_SkipTurn)
	{
		return RequestEndTurn(Via);
	}

	AbilityContext = XComGameStateContext_Ability(Context);
	if (AbilityContext == none)
	{
		// End turn, UI change containers... not handled yet (step 1c): log them to learn what the UI does.
		class'UR_Log'.static.Add("Client action: NOT SENT (" $ Via $ ") " $ Context.Class.Name $ ": " $ Context.SummaryString());
		class'UR_ModCompat'.static.NoteBlocked("tactical action not sent: " $ class'UR_ModCompat'.static.DescribeClass(Context.Class) $ ": " $ Context.SummaryString(),
			class'UR_ModCompat'.static.IsModClass(Context.Class));
		return false;
	}

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	class'UR_Log'.static.Add("Client action: " $ Describe(AbilityContext) @ "(via " $ Via $ ")");
	if (Spike == none || !Spike.bForwardActions)
	{
		class'UR_Log'.static.Add("Client action: forwarding disabled (URForward 0), dropped");
		return false;
	}

	if (IsSecondStepAbility(AbilityContext.InputContext.AbilityTemplateName))
	{
		class'UR_Log'.static.Add("Client action: second step of a two-step ability, not sent (the hacking screen sends UR_HackChoice)");
		return false;
	}
	if (IsHackAbility(AbilityContext.InputContext.AbilityTemplateName))
		Spike.PendingClientHackUnitID = AbilityContext.InputContext.SourceObject.ObjectID; // our own hack (UR_UIHackingScreen)

	Encode(AbilityContext, Params);
	class'UR_Players'.static.SendToHost(CMD_ACTION, Params);
	return true;
}

/// True for the first step of a two-step ability (Hack, SKULLJACK...): it has a finalizing ability.
static function bool IsHackAbility(name TemplateName)
{
	local X2AbilityTemplate Template;

	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(TemplateName);
	return Template != none && Template.FinalizeAbilityName != '';
}

/// Client side (UR_UIHackingScreen): the reward chosen on the hacking screen of our own hack.
static function SendHackChoice(int UnitID, int Option)
{
	local array<byte> Params;

	AddInt(UnitID, Params);
	AddInt(Option, Params);
	class'UR_Players'.static.SendToHost(CMD_HACK_CHOICE, Params);
	class'UR_Log'.static.Add("Client action: hack choice sent (unit " $ UnitID $ ", reward option " $ Option $ ")");
}

/// Client side (UR_UIHackingScreen): our own hack canceled on the hacking screen.
static function SendHackCancel(int UnitID)
{
	local array<byte> Params;

	AddInt(UnitID, Params);
	class'UR_Players'.static.SendToHost(CMD_HACK_CANCEL, Params);
	class'UR_Log'.static.Add("Client action: hack cancel sent (unit " $ UnitID $ ")");
}

/// True for the second step of a two-step ability (FinalizeHack, CancelHack...): never sent as an UR_Action,
/// the hacking screen sends UR_HackChoice / UR_HackCancel instead.
static function bool IsSecondStepAbility(name TemplateName)
{
	local X2AbilityTemplateManager Manager;
	local X2DataTemplate DataTemplate;
	local X2AbilityTemplate Template;

	Manager = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager();
	foreach Manager.IterateTemplates(DataTemplate, none)
	{
		Template = X2AbilityTemplate(DataTemplate);
		if (Template != none && (Template.FinalizeAbilityName == TemplateName || Template.CancelAbilityName == TemplateName))
			return true;
	}
	return false;
}

/// (dev, automated test) Send an UR_Action built by hand, aimed at a location, bypassing the UI:
/// used to check that the host refuses invalid actions.
static function SendRawLocationAction(int AbilityID, int SourceID, vector Location)
{
	local array<byte> Params;
	local array<TTile> EmptyTiles;

	AddInt(AbilityID, Params);
	AddInt(SourceID, Params);
	AddInt(0, Params); // no primary target
	AddInt(0, Params); // no multi-targets
	AddInt(1, Params);
	AddInt(Round(Location.X), Params);
	AddInt(Round(Location.Y), Params);
	AddInt(Round(Location.Z), Params);
	EmptyTiles.Length = 0;
	AddTiles(EmptyTiles, Params);
	AddTiles(EmptyTiles, Params);
	class'UR_Players'.static.SendToHost(CMD_ACTION, Params);
}

/// Client side: ask the host to end the XCOM turn. Returns true if the request was sent.
static function bool RequestEndTurn(string Via)
{
	local UR_NetSpike Spike;
	local array<byte> Params;

	class'UR_Log'.static.Add("Client action: end turn (via " $ Via $ ")");
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || !Spike.bForwardActions)
	{
		class'UR_Log'.static.Add("Client action: forwarding disabled (URForward 0), dropped");
		return false;
	}
	Params.Length = 0;
	class'UR_Players'.static.SendToHost(CMD_END_TURN, Params);
	return true;
}

/// Client side: the host's answer.
static function OnActionResult(string Message)
{
	class'UR_NetSpike'.static.Say("Host: " $ Message);
	if (Left(Message, 2) != "OK")
	{
		if (UR_ClientRuleset(`TACTICALRULES) != none)
			UR_ClientRuleset(`TACTICALRULES).bActionRefused = true;
		XComPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres).PlayUISound(eSUISound_MenuClickNegative);
	}
}

static function Encode(XComGameStateContext_Ability Context, out array<byte> Params)
{
	local int Idx;
	local array<TTile> EmptyTiles;

	AddInt(Context.InputContext.AbilityRef.ObjectID, Params);
	AddInt(Context.InputContext.SourceObject.ObjectID, Params);
	AddInt(Context.InputContext.PrimaryTarget.ObjectID, Params);

	AddInt(Context.InputContext.MultiTargets.Length, Params);
	for (Idx = 0; Idx < Context.InputContext.MultiTargets.Length; ++Idx)
		AddInt(Context.InputContext.MultiTargets[Idx].ObjectID, Params);

	AddInt(Context.InputContext.TargetLocations.Length, Params);
	for (Idx = 0; Idx < Context.InputContext.TargetLocations.Length; ++Idx)
	{
		AddInt(Round(Context.InputContext.TargetLocations[Idx].X), Params);
		AddInt(Round(Context.InputContext.TargetLocations[Idx].Y), Params);
		AddInt(Round(Context.InputContext.TargetLocations[Idx].Z), Params);
	}

	if (Context.InputContext.MovementPaths.Length > 0)
	{
		AddTiles(Context.InputContext.MovementPaths[0].MovementTiles, Params);
		AddTiles(Context.InputContext.MovementPaths[0].WaypointTiles, Params);
	}
	else
	{
		EmptyTiles.Length = 0;
		AddTiles(EmptyTiles, Params);
		AddTiles(EmptyTiles, Params);
	}
}

static function string Describe(XComGameStateContext_Ability Context)
{
	local string Text;

	Text = string(Context.InputContext.AbilityTemplateName) $ " [ability " $ Context.InputContext.AbilityRef.ObjectID $ "]";
	Text @= "by " $ Context.InputContext.SourceObject.ObjectID;
	if (Context.InputContext.PrimaryTarget.ObjectID > 0)
		Text @= "on " $ Context.InputContext.PrimaryTarget.ObjectID;
	if (Context.InputContext.MultiTargets.Length > 0)
		Text @= "+" $ Context.InputContext.MultiTargets.Length $ " multi-targets";
	if (Context.InputContext.TargetLocations.Length > 0)
		Text @= Context.InputContext.TargetLocations.Length $ " location(s)";
	if (Context.InputContext.MovementPaths.Length > 0)
		Text @= "path of " $ Context.InputContext.MovementPaths[0].MovementTiles.Length $ " tiles"
			$ (Context.InputContext.MovementPaths.Length > 1 ? " (+" $ (Context.InputContext.MovementPaths.Length - 1) $ " attached paths)" : "");
	return Text;
}

//---------------------------------------------------------------------------------------
// Host side
//---------------------------------------------------------------------------------------

/// Decodes an UR_Action, validates it with the host's rules and executes it. Returns the answer for the client.
static function string ExecuteOnHost(int SenderSlot, array<byte> Params)
{
	local XComGameStateHistory History;
	local XComGameState_Ability AbilityState;
	local XComGameState_Unit Unit;
	local GameRulesCache_Unit UnitCache;
	local AvailableAction Action, FoundAction;
	local int AbilityID, SourceID, PrimaryTargetID, Count, Idx, TargetIndex;
	local array<StateObjectReference> MultiTargets;
	local StateObjectReference TargetRef;
	local array<vector> TargetLocations;
	local vector Location;
	local array<TTile> PathTiles, WaypointTiles;
	local bool bFound;
	local string AbilityName, Message;
	local int HostMultiTargets;
	local AvailableTarget AreaTarget;
	local UR_NetSpike Spike;

	if (`TACTICALRULES == none)
		return "refused: the host is not in a tactical mission";
	HostMultiTargets = -1;

	// --- decode
	AbilityID = GetInt(Params);
	SourceID = GetInt(Params);
	PrimaryTargetID = GetInt(Params);
	Count = GetInt(Params);
	for (Idx = 0; Idx < Count; ++Idx)
	{
		TargetRef.ObjectID = GetInt(Params);
		MultiTargets.AddItem(TargetRef);
	}
	Count = GetInt(Params);
	for (Idx = 0; Idx < Count; ++Idx)
	{
		Location.X = GetInt(Params);
		Location.Y = GetInt(Params);
		Location.Z = GetInt(Params);
		TargetLocations.AddItem(Location);
	}
	GetTiles(Params, PathTiles);
	GetTiles(Params, WaypointTiles);

	// --- validate
	History = `XCOMHISTORY;
	AbilityState = XComGameState_Ability(History.GetGameStateForObjectID(AbilityID));
	if (AbilityState == none)
		return "refused: unknown ability " $ AbilityID;
	AbilityName = string(AbilityState.GetMyTemplateName());

	Unit = XComGameState_Unit(History.GetGameStateForObjectID(AbilityState.OwnerStateObject.ObjectID));
	if (Unit == none || Unit.ObjectID != SourceID)
		return "refused: " $ AbilityName $ " does not belong to unit " $ SourceID;
	if (Unit.GetTeam() != eTeam_XCom || !Unit.IsAlive())
		return "refused: " $ Unit.GetFullName() $ " is not a living XCOM soldier";
	if (class'UR_Ownership'.static.GetOwner(Unit.ObjectID) != SenderSlot)
		return "refused: " $ Unit.GetFullName() $ " is controlled by the " $ class'UR_Ownership'.static.OwnerName(class'UR_Ownership'.static.GetOwner(Unit.ObjectID));

	`TACTICALRULES.GetGameRulesCache_Unit(Unit.GetReference(), UnitCache);
	foreach UnitCache.AvailableActions(Action)
	{
		if (Action.AbilityObjectRef.ObjectID == AbilityID)
		{
			FoundAction = Action;
			bFound = true;
			break;
		}
	}
	if (!bFound)
		return "refused: " $ Unit.GetFullName() $ " cannot use " $ AbilityName $ " (not in its actions)";
	if (FoundAction.AvailableCode != 'AA_Success')
		return "refused: " $ Unit.GetFullName() $ " cannot use " $ AbilityName $ " now (" $ FoundAction.AvailableCode $ ")";

	// Target: must be one of the targets the host itself considers valid.
	TargetIndex = -1;
	if (FoundAction.AvailableTargets.Length > 0)
	{
		if (PrimaryTargetID > 0)
		{
			for (Idx = 0; Idx < FoundAction.AvailableTargets.Length; ++Idx)
			{
				if (FoundAction.AvailableTargets[Idx].PrimaryTarget.ObjectID == PrimaryTargetID)
				{
					TargetIndex = Idx;
					break;
				}
			}
			if (TargetIndex == -1)
				return "refused: invalid target " $ PrimaryTargetID $ " for " $ AbilityName;
		}
		else
		{
			TargetIndex = 0; // location-based ability (grenade...)
		}
	}

	// Location-based ability (grenade, cone, line...): the host checks the range and computes the
	// affected units itself, like the game's AI does. The client's multi-targets are only logged.
	// For unit-targeted abilities, the additional targets are the host's own (rules cache).
	if (TargetLocations.Length > 0)
	{
		Message = CheckTargetLocationsOnHost(AbilityState, Unit, TargetLocations);
		if (Message != "")
			return "refused: " $ AbilityName $ " " $ Message;
		if (AbilityState.GetMyTemplate().AbilityMultiTargetStyle != none)
		{
			if (TargetIndex < 0)
			{
				FoundAction.AvailableTargets.Length = 1;
				TargetIndex = 0;
			}
			AreaTarget = FoundAction.AvailableTargets[TargetIndex];
			AreaTarget.AdditionalTargets.Length = 0;
			AbilityState.GatherAdditionalAbilityTargetsForLocation(TargetLocations[0], AreaTarget);
			FoundAction.AvailableTargets[TargetIndex] = AreaTarget;
			HostMultiTargets = AreaTarget.AdditionalTargets.Length;
			class'UR_Log'.static.Add("Host: " $ AbilityName $ " multi-targets computed by the host: " $ HostMultiTargets
				$ " (client sent " $ MultiTargets.Length $ ")");
		}
	}

	if (IsSecondStepAbility(AbilityState.GetMyTemplateName()))
		return "refused: " $ AbilityName $ " is chosen on the hacking screen (UR_HackChoice)";

	// Two-step ability (hack...): the host's hacking screen must wait for the client's choice.
	if (IsHackAbility(AbilityState.GetMyTemplateName()))
	{
		Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
		Spike.PendingRemoteHackUnitID = Unit.ObjectID;
		Spike.PendingRemoteHackOption = 0;
	}

	// --- execute: the host builds its own context
	if (!class'XComGameStateContext_Ability'.static.ActivateAbility(FoundAction, TargetIndex, TargetLocations, none, PathTiles, WaypointTiles))
		return "failed: the host ruleset rejected " $ AbilityName;

	return "OK: " $ Unit.GetFullName() $ " uses " $ AbilityName
		$ (PrimaryTargetID > 0 ? " on " $ PrimaryTargetID : "")
		$ (PathTiles.Length > 0 ? " (path " $ PathTiles.Length $ " tiles)" : "")
		$ (HostMultiTargets >= 0 ? " (" $ HostMultiTargets $ " units in the area)" : "");
}

/// Host side: a location-targeted ability must aim within its range (the UI clamps the cursor to it).
/// Returns "" if valid, else the reason.
static function string CheckTargetLocationsOnHost(XComGameState_Ability AbilityState, XComGameState_Unit Unit, array<vector> TargetLocations)
{
	local X2AbilityTarget_Cursor CursorStyle;
	local XComWorldData World;
	local vector UnitPosition;
	local float RangeUnits, Dist;
	local int Idx;

	CursorStyle = X2AbilityTarget_Cursor(AbilityState.GetMyTemplate().AbilityTargetStyle);
	if (CursorStyle == none)
		return ""; // not aimed with a cursor (cone, line...): no range of its own to check here
	RangeUnits = `METERSTOUNITS(CursorStyle.GetCursorRangeMeters(AbilityState));
	if (RangeUnits <= 0)
		return ""; // unlimited
	World = class'XComWorldData'.static.GetWorldData();
	UnitPosition = World.GetPositionFromTileCoordinates(Unit.TileLocation);
	for (Idx = 0; Idx < TargetLocations.Length; ++Idx)
	{
		Dist = VSize(TargetLocations[Idx] - UnitPosition);
		if (Dist > RangeUnits + RANGE_TOLERANCE_UNITS)
			return "out of range (" $ int(Dist / class'XComWorldData'.const.WORLD_StepSize) $ " tiles, max "
				$ int(RangeUnits / class'XComWorldData'.const.WORLD_StepSize) $ ")";
	}
	return "";
}

/// Host side: the client pressed "End turn". Ends the XCOM turn, like the host's own button does.
/// TODO (work item 3, simultaneous turn): only end the turn once every player has finished.
static function string EndTurnOnHost()
{
	local X2TacticalGameRuleset Rules;
	local XComGameState_Player PlayerState;
	local XComGameStateContext_TacticalGameRule EndTurnContext;
	local XComTacticalController LocalController;

	Rules = `TACTICALRULES;
	if (Rules == none)
		return "refused: the host is not in a tactical mission";
	PlayerState = XComGameState_Player(`XCOMHISTORY.GetGameStateForObjectID(Rules.GetCachedUnitActionPlayerRef().ObjectID));
	if (PlayerState == none || PlayerState.TeamFlag != eTeam_XCom || Rules.GetStateName() != 'TurnPhase_UnitActions')
		return "refused: it is not the XCOM turn (" $ Rules.GetStateName() $ ")";

	// Same as XGPlayer.EndTurn: release the host's selection, then submit the skip turn rule.
	LocalController = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (LocalController != none)
		LocalController.Visualizer_ReleaseControl();

	EndTurnContext = XComGameStateContext_TacticalGameRule(class'XComGameStateContext_TacticalGameRule'.static.CreateXComGameStateContext());
	EndTurnContext.GameRuleType = eGameRule_SkipTurn;
	EndTurnContext.PlayerRef = PlayerState.GetReference();
	EndTurnContext.SetSendGameState(true);
	Rules.SubmitGameStateContext(EndTurnContext);
	EndTurnContext.SetSendGameState(false);
	return "OK: XCOM turn ended (every player ready)";
}

//---------------------------------------------------------------------------------------
// Encoding helpers
//---------------------------------------------------------------------------------------

static function AddInt(int Value, out array<byte> Params)
{
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Value, Params);
}

static function int GetInt(out array<byte> Params)
{
	return class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
}

static function AddTiles(array<TTile> Tiles, out array<byte> Params)
{
	local int Idx;

	AddInt(Tiles.Length, Params);
	for (Idx = 0; Idx < Tiles.Length; ++Idx)
	{
		AddInt(Tiles[Idx].X, Params);
		AddInt(Tiles[Idx].Y, Params);
		AddInt(Tiles[Idx].Z, Params);
	}
}

static function GetTiles(out array<byte> Params, out array<TTile> Tiles)
{
	local int Count, Idx;
	local TTile Tile;

	Tiles.Length = 0;
	Count = GetInt(Params);
	for (Idx = 0; Idx < Count; ++Idx)
	{
		Tile.X = GetInt(Params);
		Tile.Y = GetInt(Params);
		Tile.Z = GetInt(Params);
		Tiles.AddItem(Tile);
	}
}
