//---------------------------------------------------------------------------------------
//  FILE:    X2DownloadableContentInfo_UnitedResistance.uc
//  PURPOSE: Mod entry point.
//           - Logs "Mod loaded" at startup (check Launch.log).
//           - Declares the mod's console commands (exec functions in a DLCInfo class are
//             picked up by the game's console; needs -allowconsole).
//---------------------------------------------------------------------------------------

class X2DownloadableContentInfo_UnitedResistance extends X2DownloadableContentInfo;

const MOD_VERSION = "4.3"; // shown on the main menu (UR_ShellListener)

var UR_NetSpike NetSpike;
var UR_AutoTest AutoTest; // (dev) automated test, off unless tools/autotest.ps1 wrote its config

// Ability templates using X2Ability_DefaultAbilitySet.OverwatchAbility_BuildVisualization (see PatchVisualizationTemplates)
var array<name> OverwatchVisualizationTemplates;

// Ability templates using X2Ability_DefaultAbilitySet.FinalizeHackAbility_BuildGameState (see PatchAbilityRules)
var array<name> FinalizeHackTemplates;

static event OnLoadedSavedGame()
{}

static event InstallNewCampaign(XComGameState StartState)
{}

/// A save loaded on the Avenger (host, solo, or a client's copy of the host's Avenger): the game registers its strategy
/// event listener templates only when coming back from a mission (XGStrategy.StartingFromTactical), ours too then.
static event OnLoadedSavedGameToStrategy()
{
	class'UR_BiggerMissions'.static.RegisterSquadListener();
	class'UR_Tweaks'.static.ApplyAcademy(); // (Pincer: solo or co-op known now)
	class'UR_ModCompat'.static.RemoveMissingRewardCards();
}

/// A mission leaves the Avenger (XGStrategy, host or solo): its tougher enemies (#96), the Pincer rule (#123).
static event OnPreMission(XComGameState StartGameState, XComGameState_MissionSite MissionState)
{
	class'UR_BiggerMissions'.static.AddMissionSitReps(StartGameState, MissionState);
	class'UR_BiggerMissions'.static.WidenArrival();
}

/// Back on the Avenger after a mission (XComGameStateContext_StrategyGameRule.CompleteStrategyFromTacticalTransfer).
static event OnPostMission()
{
	class'UR_Ownership'.static.FlushPendingPlans();
	class'UR_ModCompat'.static.RemoveMissingRewardCards(); // (a save loaded in the mission)
	ClearMissionContent();
	class'UR_HistoryCleaner'.static.Start(); // #134, #82
}

/// Back on the Avenger after a mission (host: OnPostMission; client: UR_HQGame.StartMatch, which never runs the game's
/// return): the mission's perk effects cache is dropped, it piled up over a long campaign (#91). No forced garbage
/// collection nor FlushArchetypeCache here: the mod this comes from saw intermittent crashes in the camera move back to
/// the Avenger with them.
static function ClearMissionContent()
{
	if (`CONTENT == none)
		return;
	`CONTENT.ClearPerkContentCache();
	class'UR_Log'.static.Add("Content: the mission's perk effects cache cleared");
}

/// Called once all templates have been created, at game startup.
static event OnPostTemplatesCreated()
{
	`log("Mod loaded - templates created.",, 'UnitedResistance');
	PatchStandardAimTemplates();
	PatchVisualizationTemplates();
	PatchAbilityRules();
	AddAcademyUnlocks();
	class'UR_ModCompat'.static.LogSharedOverrides();
}

/// The mod's GTS unlocks (UR_AcademyUnlocks) in the GTS's list, every difficulty's template: those of the tweaks
/// switched on (UR_Tweaks.ApplyAcademy, again at each change).
static function AddAcademyUnlocks()
{
	class'UR_Tweaks'.static.ApplyAcademy();
	`log("GTS: Pair Programming " $ (class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_PAIR_PROGRAMMING) ? "added" : "left out (tweak off)")
		$ ", Pincer " $ (class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_PINCER) ? "added" : "left out (tweak off)")
		$ ", Squad Size 0 and III " $ (class'UR_Tweaks'.static.IsOn(class'UR_Tweaks'.const.TWEAK_SQUAD_SIZE) ? "added"
			: (class'UR_Tweaks'.static.IsBlocked(class'UR_Tweaks'.const.TWEAK_SQUAD_SIZE) ? "left out (another mod changes the squad size)" : "left out (tweak off)")),, 'UnitedResistance');
}

/// Ability rules that must change for the mod's class overrides to work (see UR_AbilityRules).
static function PatchAbilityRules()
{
	local X2AbilityTemplateManager Manager;
	local X2AbilityTemplate Template;
	local name TemplateName;
	local int NumPatched;

	Manager = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager();
	foreach default.FinalizeHackTemplates(TemplateName)
	{
		Template = Manager.FindAbilityTemplate(TemplateName);
		if (Template != none)
		{
			Template.BuildNewGameStateFn = class'UR_AbilityRules'.static.FinalizeHackAbility_BuildGameState;
			++NumPatched;
		}
	}
	`log("FinalizeHack rule replaced in " $ NumPatched $ " ability templates",, 'UnitedResistance');
}

/// Ability templates whose visualization function has an IsMultiPlayerGame() test (true during a co-op
/// session): use the UR_Visualizations copy instead.
static function PatchVisualizationTemplates()
{
	local X2AbilityTemplateManager Manager;
	local X2DataTemplate DataTemplate;
	local X2AbilityTemplate Template;
	local int NumPatched;
	local delegate<X2AbilityTemplate.BuildVisualizationDelegate> OriginalOverwatchFn;

	OriginalOverwatchFn = class'X2Ability_DefaultAbilitySet'.static.OverwatchAbility_BuildVisualization;
	Manager = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager();
	foreach Manager.IterateTemplates(DataTemplate, none)
	{
		Template = X2AbilityTemplate(DataTemplate);
		// The delegate comparison only matches templates bound like ours (e.g. LongWatch); the ones created in
		// X2Ability_DefaultAbilitySet itself are bound differently, so they are also listed by name.
		if (Template != none && (Template.BuildVisualizationFn == OriginalOverwatchFn
			|| default.OverwatchVisualizationTemplates.Find(Template.DataName) != INDEX_NONE))
		{
			Template.BuildVisualizationFn = class'UR_Visualizations'.static.OverwatchAbility_BuildVisualization;
			++NumPatched;
		}
	}
	`log("Overwatch visualization replaced in " $ NumPatched $ " ability templates",, 'UnitedResistance');

	// Framing of the abilities of units the client does not see (after the overwatch copies: they are wrapped too).
	`log("Framing: visualization wrapped in " $ class'UR_Visualizations'.static.WrapFramingTemplates() $ " ability templates",, 'UnitedResistance');

	// Sync visualizations (rebuilt on load, i.e. when the client joins): skipped in MP by the originals.
	Template = Manager.FindAbilityTemplate('BlazingPinionsStage1'); // not BlazingPinionsStage1MP: that one is the real MP version
	if (Template != none)
		Template.BuildAppliedVisualizationSyncFn = class'UR_Visualizations'.static.BlazingPinionsStage1_BuildVisualizationSync;
	Template = Manager.FindAbilityTemplate('ArchonKingBlazingPinionsStage1'); // DLC Alien Hunters (none without it)
	if (Template != none)
		Template.BuildAppliedVisualizationSyncFn = class'UR_Visualizations'.static.ArchonKingBlazingPinionsStage1_BuildVisualizationSync;
	Template = Manager.FindAbilityTemplate('PsiBombStage1');
	if (Template != none)
		Template.BuildAffectedVisualizationSyncFn = class'UR_Visualizations'.static.PsiBombStage1_BuildAffectedVisualization;
	Template = Manager.FindAbilityTemplate('PsiDimensionalRiftStage1');
	if (Template != none)
		Template.BuildAffectedVisualizationSyncFn = class'UR_Visualizations'.static.DimensionalRift1_BuildAffectedVisualization;
	Template = Manager.FindAbilityTemplate('CocoonGestationTimeStage1');
	if (Template != none)
		Template.BuildAffectedVisualizationSyncFn = class'UR_Visualizations'.static.Cocoon_BuildVisualizationSyncDelegate;
}

/// The StandardAim hit calcs created in defaultproperties (e.g. X2Ability.SimpleStandardAim, used by the
/// standard shots) are not replaced by ModClassOverrides: swap them for UR_AbilityToHitCalc_StandardAim
/// copies in every ability template. One copy per original object, so templates that shared an object
/// still share one.
static function PatchStandardAimTemplates()
{
	local X2AbilityTemplateManager Manager;
	local X2DataTemplate DataTemplate;
	local X2AbilityTemplate Template;
	local array<X2AbilityToHitCalc_StandardAim> Originals;
	local array<UR_AbilityToHitCalc_StandardAim> Copies;
	local X2AbilityToHitCalc_StandardAim Original;
	local int Idx, NumPatched;

	Manager = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager();
	foreach Manager.IterateTemplates(DataTemplate, none)
	{
		Template = X2AbilityTemplate(DataTemplate);
		if (Template == none || Template.AbilityToHitCalc == none || Template.AbilityToHitCalc.Class != class'X2AbilityToHitCalc_StandardAim')
			continue;
		Original = X2AbilityToHitCalc_StandardAim(Template.AbilityToHitCalc);
		Idx = Originals.Find(Original);
		if (Idx == INDEX_NONE)
		{
			Originals.AddItem(Original);
			Copies.AddItem(class'UR_AbilityToHitCalc_StandardAim'.static.CopyFrom(Original));
			Idx = Originals.Length - 1;
		}
		Template.AbilityToHitCalc = Copies[Idx];
		++NumPatched;
	}
	`log("StandardAim hit calcs replaced in " $ NumPatched $ " ability templates (" $ Originals.Length $ " distinct objects)",, 'UnitedResistance');
}

//---------------------------------------------------------------------------------------
// Console commands - technical spike, step 1 (direct-IP connection + custom messages).
// Strings containing dots or spaces must be quoted: URJoin "192.168.1.20"
//---------------------------------------------------------------------------------------

/// Host a co-op session (like the main menu's Host button): listen on the given port. Also works in a mission (a
/// save, later the campaign): it is shared with the players as soon as they join.
exec function URHost(optional int Port = 7777)
{
	GetNetSpike().Host(Port);
}

/// Join a host. Without an address, joins 127.0.0.1 (second instance on the same PC).
exec function URJoin(optional string Address = "127.0.0.1", optional int Port = 7777)
{
	GetNetSpike().StartJoin(Address $ ":" $ Port); // like the main menu's Join button (UR_Hello, retries)
}

/// Close the connection.
// (dev) Host, in a shared mission: send the full history again to the connected clients (multiplayer study:
// a player who comes back makes every client receive the full history)
exec function URResendHistory()
{
	GetNetSpike().ResendFullHistory();
}

exec function URLeave()
{
	GetNetSpike().LeaveSession();
}

/// Send a text message to the other side: URSend "hello there"
exec function URSend(string Message)
{
	GetNetSpike().SendMessage(Message);
}

/// Send a ping; the other side answers automatically and the round trip is logged.
exec function URPing()
{
	GetNetSpike().SendPing();
}

/// Log the connection state.
exec function URStatus()
{
	GetNetSpike().LogStatus();
}

//---------------------------------------------------------------------------------------
// Console commands - technical spike, step 2a (shared mission).
//---------------------------------------------------------------------------------------

/// (dev) Host, in a tactical mission: share it now with the players not in it (normally automatic).
exec function URShare()
{
	GetNetSpike().ShareMission();
}

/// Client: game class used to load the shared mission. Default: XComGame.XComMPTacticalGame.
/// Debug only: XComGameInfo.SetGameType only accepts a fixed list of game classes, any other one
/// silently falls back to the solo XComTacticalGame (not synchronized).
exec function URClientGame(string GameClass)
{
	GetNetSpike().SetClientGameClass(GameClass);
}

/// (dev) Host on its Avenger: a campaign made ready to test the players' actions by hand: as the autotest does
/// (PrepareIntentTargets) resources, a free room and one to clear, an upgrade, researches and a Shadow Chamber project to
/// do again, the black market open (the Avenger stays where it is: the player flies there); then engineers and
/// scientists, the researches and the power the early facilities need, a free room if none (PrepareEarlyCampaign: after,
/// since the other undoes the last researches). Only the game in progress changes.
exec function URTestSetup()
{
	local string Done;

	if (`HQPRES == none || class'UIUtilities_Strategy'.static.GetXComHQ() == none || `TACTICALRULES != none)
	{
		class'UR_Log'.static.Add("URTestSetup: on the Avenger only");
		return;
	}
	Done = class'UR_AutoTest'.static.PrepareIntentTargets(4, false);
	Done = class'UR_AutoTest'.static.PrepareEarlyCampaign() $ "; " $ Done;
	class'UR_Log'.static.Add("URTestSetup: " $ Done);
	`HQPRES.NotifyBanner("URTestSetup", "", Done, "", eUIState_Good);
}

/// Client, in the shared mission: (re)start the replay mode by hand.
exec function URReplay()
{
	GetNetSpike().StartClientReplay();
}

//---------------------------------------------------------------------------------------
// Console commands - technical spike, step 2c (the client moves a soldier).
//---------------------------------------------------------------------------------------

/// Both sides, in mission: list the XCOM soldiers with their number.
exec function URUnits()
{
	GetNetSpike().ListUnits();
}

/// Client: ask the host to move soldier <Number> by <DX>,<DY> tiles. Example: URMove 1 3 0
exec function URMove(int Number, int DX, int DY)
{
	GetNetSpike().RequestMove(Number, DX, DY);
}

//---------------------------------------------------------------------------------------
// Console commands - prototype level 1.
//---------------------------------------------------------------------------------------

/// Client: 1 = send the actions made with the normal UI to the host (default), 0 = only log them.
exec function URForward(int Enable)
{
	GetNetSpike().SetForwardActions(Enable != 0);
}

//---------------------------------------------------------------------------------------

function UR_NetSpike GetNetSpike()
{
	return FindNetSpike();
}

/// The single spike instance, held by the DLCInfo object registered with the game
/// (so that console commands and screen listeners share the same state). Called dozens of times per frame: read in the
/// event manager's own list of the mods' entries (m_cachedDLCInfos, the one GetDLCInfos fills), not in the copy that
/// GetDLCInfos returns (2.0 #78). (A static function cannot keep it: only config defaults can be written, and an object
/// cannot be config.)
static function UR_NetSpike FindNetSpike()
{
	local array<X2DownloadableContentInfo> DLCInfos;
	local X2DownloadableContentInfo DLCInfo;
	local X2DownloadableContentInfo_UnitedResistance OurInfo;
	local XComOnlineEventMgr EventMgr;
	local int Idx;

	EventMgr = `ONLINEEVENTMGR;
	for (Idx = 0; Idx < EventMgr.m_cachedDLCInfos.Length; ++Idx)
	{
		OurInfo = X2DownloadableContentInfo_UnitedResistance(EventMgr.m_cachedDLCInfos[Idx]);
		if (OurInfo != none && OurInfo.NetSpike != none)
			return OurInfo.NetSpike;
	}
	DLCInfos = `ONLINEEVENTMGR.GetDLCInfos(false);
	foreach DLCInfos(DLCInfo)
	{
		OurInfo = X2DownloadableContentInfo_UnitedResistance(DLCInfo);
		if (OurInfo != none)
		{
			if (OurInfo.NetSpike == none)
			{
				OurInfo.NetSpike = new class'UR_NetSpike';
				`log("NetSpike created",, 'UnitedResistance');
			}
			return OurInfo.NetSpike;
		}
	}
	`log("FindNetSpike: our DLCInfo was not found!",, 'UnitedResistance');
	return none;
}

/// (dev) The single automated test object (reads its config when created).
static function UR_AutoTest FindAutoTest()
{
	local array<X2DownloadableContentInfo> DLCInfos;
	local X2DownloadableContentInfo DLCInfo;
	local X2DownloadableContentInfo_UnitedResistance OurInfo;

	DLCInfos = `ONLINEEVENTMGR.GetDLCInfos(false);
	foreach DLCInfos(DLCInfo)
	{
		OurInfo = X2DownloadableContentInfo_UnitedResistance(DLCInfo);
		if (OurInfo != none)
		{
			if (OurInfo.AutoTest == none)
				OurInfo.AutoTest = new class'UR_AutoTest';
			return OurInfo.AutoTest;
		}
	}
	return none;
}

defaultproperties
{
	OverwatchVisualizationTemplates(0)=Overwatch
	OverwatchVisualizationTemplates(1)=PistolOverwatch
	OverwatchVisualizationTemplates(2)=SniperRifleOverwatch
	OverwatchVisualizationTemplates(3)=LongWatch
	OverwatchVisualizationTemplates(4)=DarkEventAbility_Overwatch
	FinalizeHackTemplates(0)=FinalizeHack
	FinalizeHackTemplates(1)=ChallengeMode_Hack
	FinalizeHackTemplates(2)=ChallengeMode_Hack_Workstation
	FinalizeHackTemplates(3)=ChallengeMode_Hack_ObjectiveChest
	FinalizeHackTemplates(4)=FinalizeSKULLJACK
	FinalizeHackTemplates(5)=FinalizeSKULLMINE
	FinalizeHackTemplates(6)=FinalizeIntrusion
	FinalizeHackTemplates(7)=FinalizeHaywire
}
