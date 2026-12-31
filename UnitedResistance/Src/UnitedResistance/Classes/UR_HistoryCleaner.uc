//---------------------------------------------------------------------------------------
//  FILE:    UR_HistoryCleaner.uc
//  PURPOSE: #134, #82. Host or solo, back on the Avenger after a mission: the ordinary enemies and civilians of the missions
//           before the last one, and what they carried, leave the campaign. The game keeps them all for good: after 62
//           missions, 2,048 of them for 151 soldiers, written again at every send to the players and every save.
//           Marked as removed in a plain game state; the game drops them itself when it archives, at the next mission.
//           Permanent in the campaign. When in doubt, kept: only known ordinary enemies (RemovableExact, RemovablePrefixes)
//           that nothing in the campaign refers to; nothing at all if another mod has objects of its own in the campaign (they
//           may refer to any unit), nor in Ironman (one save per campaign: no safety save).
//           Before a campaign's first cleaning, a save of ours: SAVE_NAME and the campaign's start time.
//           Spawned by the return from a mission (OnPostMission), dies with the map.
//---------------------------------------------------------------------------------------

class UR_HistoryCleaner extends Actor;

const SAVE_NAME = "UR_BeforeCleaning_";
const CALM_SECONDS = 5.0; // the Avenger free of the return's screens for that long
const SAVE_TIMEOUT = 60.0;
const SAFETY_SAVE_ASKED = 1; // UR_NetSpike.SafetySaveState
const SAFETY_SAVE_WRITTEN = 2;
const SAFETY_SAVE_FAILED = 3;

struct NameCount
{
	var name Key;
	var int Num;
};

// The game's ordinary enemies and civilians, by the start of their template's name and what may follow
// (never the Chosen, the rulers, the VIPs, the generals, the special characters, nor another mod's units).
var array<name> RemovableExact;
var array<string> RemovablePrefixes;
// The packages of the game's own campaign objects.
var array<name> GamePackages;

var float CalmTime, SaveTime;
var bool bSaving;
var array<int> Referenced;      // what the campaign refers to
var array<NameCount> Removed, Kept; // by template; by reason (the log)

static function Start()
{
	class'WorldInfo'.static.GetWorldInfo().Spawn(class'UR_HistoryCleaner');
}

event Tick(float DeltaTime)
{
	super.Tick(DeltaTime);
	if (class'UR_NetSpike'.static.GetRole() == "client")
	{
		Destroy();
		return;
	}
	if (bSaving)
	{
		WaitForSave(DeltaTime);
		return;
	}
	CalmTime = IsAvengerFree() ? CalmTime + DeltaTime : 0.0;
	if (CalmTime < CALM_SECONDS || IsSendingCampaign())
		return;
	if (!CanClean())
	{
		Destroy();
		return;
	}
	if (`ONLINEEVENTMGR.SaveNameToID("save_" $ GetSaveName()) < 0)
	{
		SaveFirst();
		return;
	}
	Clean();
	Destroy();
}

/// The after-action screens and the first pop-ups are over: the Avenger or the Geoscape on top, no mission on its way.
static function bool IsAvengerFree()
{
	local UIScreen Top;

	if (`TACTICALRULES != none || `HQPRES == none || `HQPRES.ScreenStack == none || !`HQPRES.AllowSaving())
		return false;
	if (`XCOMHISTORY.GetStartState() != none)
		return false; // a mission is being launched: nothing may come after its start state
	if (class'UR_PostMission'.static.HostStage() != class'UR_PostMission'.const.STAGE_NONE
		&& class'UR_PostMission'.static.HostStage() != class'UR_PostMission'.const.STAGE_GEOSCAPE)
		return false;
	Top = `HQPRES.ScreenStack.GetCurrentScreen();
	return UIFacilityGrid(Top) != none || UIStrategyMap(Top) != none;
}

/// Host: a player on the main menu waits for the whole campaign, or pieces of the history are still on their way.
static function bool IsSendingCampaign()
{
	if (class'UR_NetSpike'.static.GetRole() != "host")
		return false;
	return GetSpike().bHistorySenderBusy || class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_LOBBY) > 0;
}

/// One per campaign: its start time is the game's only unique mark of a campaign (its number is not).
static function string GetSaveName()
{
	local string StartTime, Digits, Letter;
	local int Idx;

	StartTime = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings')).StartTime;
	for (Idx = 0; Idx < Len(StartTime); ++Idx)
	{
		Letter = Mid(StartTime, Idx, 1);
		if (Letter >= "0" && Letter <= "9")
			Digits $= Letter;
	}
	return SAVE_NAME $ Digits;
}

/// Nothing is touched when another mod has objects of its own in the campaign: they may refer to any unit.
function bool CanClean()
{
	local XComGameState_CampaignSettings Settings;
	local XComGameState_BaseObject Obj;
	local name Package;

	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	if (Settings == none || Settings.bIronmanEnabled)
	{
		Log("nothing removed: " $ (Settings == none ? "no campaign settings" : "Ironman, no safety save possible"));
		return false;
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_BaseObject', Obj)
	{
		Package = Obj.Class.GetPackageName();
		if (GamePackages.Find(Package) == INDEX_NONE)
		{
			Log("nothing removed: another mod's object in the campaign (" $ Package $ "." $ Obj.Class.Name $ ")");
			return false;
		}
	}
	return true;
}

function SaveFirst()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	bSaving = true;
	SaveTime = 0;
	Log("first cleaning of this campaign: saving '" $ GetSaveName() $ "' first");
	`ONLINEEVENTMGR.SetPlayerDescription(GetSaveName()); // the file: "save_" and this name
	Spike.SafetySaveState = SAFETY_SAVE_ASKED;
	`ONLINEEVENTMGR.SaveGame(`AUTOSAVEMGR.GetNextSaveID(), false, false, Spike.OnSafetySaved); // (the spike outlives the map)
}

function WaitForSave(float DeltaTime)
{
	SaveTime += DeltaTime;
	if (GetSpike().SafetySaveState == SAFETY_SAVE_FAILED || SaveTime > SAVE_TIMEOUT)
	{
		`ONLINEEVENTMGR.SetPlayerDescription(""); // (the game clears it only once written: the player's next save would take it)
		Log("nothing removed: the safety save was not written");
		Destroy();
		return;
	}
	if (GetSpike().SafetySaveState != SAFETY_SAVE_WRITTEN || `ONLINEEVENTMGR.SaveNameToID("save_" $ GetSaveName()) < 0)
		return;
	bSaving = false;
	CalmTime = 0; // the player may have moved on meanwhile
}

function Clean()
{
	local XComGameState NewGameState;
	local array<int> UnitIDs, ItemIDs;
	local int Idx;
	local int StartMs;

	StartMs = class'UR_HitchLogger'.static.WallMs(self);
	FindUnits(UnitIDs);
	FindItems(UnitIDs, ItemIDs);
	Log("removed: " $ UnitIDs.Length $ " unit(s) and " $ ItemIDs.Length $ " item(s) of past missions;" $ Describe(Removed));
	Log("kept:" $ Describe(Kept));
	if (UnitIDs.Length == 0)
		return;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("UR: enemies of past missions removed");
	for (Idx = 0; Idx < ItemIDs.Length; ++Idx)
	{
		NewGameState.RemoveStateObject(ItemIDs[Idx]);
	}
	for (Idx = 0; Idx < UnitIDs.Length; ++Idx)
	{
		NewGameState.RemoveStateObject(UnitIDs[Idx]);
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	GetSpike().NumUnitsCleaned = UnitIDs.Length;
	Log("done in " $ (class'UR_HitchLogger'.static.WallMs(self) - StartMs) $ " ms");
}

function FindUnits(out array<int> UnitIDs)
{
	local XComGameState_Unit Unit;
	local XComGameState_BattleData Battle;
	local int LastMissionID;
	local name Reason;

	// the last mission's units came after its battle data: they stay until the next return
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_BattleData', Battle)
	{
		LastMissionID = Max(LastMissionID, Battle.ObjectID);
	}
	FindReferences();
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Reason = WhyKept(Unit, LastMissionID);
		if (Reason != '')
		{
			CountIn(Kept, Reason);
			if (Reason == 'OtherTemplate')
				CountIn(Kept, Unit.GetMyTemplateName());
			continue;
		}
		CountIn(Removed, Unit.GetMyTemplateName());
		UnitIDs.AddItem(Unit.ObjectID);
	}
}

function name WhyKept(XComGameState_Unit Unit, int LastMissionID)
{
	if (Unit.IsSoldier())
		return 'Soldier';
	if (Unit.IsChosen() || Unit.bCaptured || Unit.IsEngineer() || Unit.IsScientist())
		return 'CrewOrChosen';
	if (Unit.ObjectID > LastMissionID)
		return 'LastMission';
	if (!IsRemovable(Unit.GetMyTemplateName()))
		return 'OtherTemplate';
	if (Referenced.Find(Unit.ObjectID) != INDEX_NONE)
		return 'Referenced';
	return '';
}

function bool IsRemovable(name TemplateName)
{
	local int Idx;

	if (RemovableExact.Find(TemplateName) != INDEX_NONE)
		return true;
	for (Idx = 0; Idx < RemovablePrefixes.Length; ++Idx)
	{
		if (Left(string(TemplateName), Len(RemovablePrefixes[Idx])) ~= RemovablePrefixes[Idx])
			return true;
	}
	return false;
}

/// What the removed units carried, unless the campaign keeps it (the storage, the loot, another item).
function FindItems(out array<int> UnitIDs, out array<int> ItemIDs)
{
	local XComGameState_Item Item;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Item', Item)
	{
		if (Item.OwnerStateObject.ObjectID <= 0 || UnitIDs.Find(Item.OwnerStateObject.ObjectID) == INDEX_NONE)
			continue;
		if (Referenced.Find(Item.ObjectID) != INDEX_NONE)
			CountIn(Kept, 'ItemReferenced');
		else
			ItemIDs.AddItem(Item.ObjectID);
	}
}

//#region References
function FindReferences()
{
	local XComGameState_BaseObject Obj;

	Referenced.Length = 0;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_BaseObject', Obj)
	{
		if (XComGameState_Unit(Obj) != none)
			ReadUnit(XComGameState_Unit(Obj));
		else if (XComGameState_Item(Obj) != none)
			ReadItem(XComGameState_Item(Obj));
		else if (XComGameState_StaffSlot(Obj) != none)
		{
			Refer(XComGameState_StaffSlot(Obj).AssignedStaff.UnitRef);
			Refer(XComGameState_StaffSlot(Obj).AssignedStaff.PairUnitRef);
		}
		else if (XComGameState_Reward(Obj) != none)
			Refer(XComGameState_Reward(Obj).RewardObjectReference);
		else if (XComGameState_HeadquartersProject(Obj) != none)
		{
			Refer(XComGameState_HeadquartersProject(Obj).ProjectFocus);
			Refer(XComGameState_HeadquartersProject(Obj).AuxilaryReference);
		}
		else if (XComGameState_HeadquartersXCom(Obj) != none)
			ReadHeadquarters(XComGameState_HeadquartersXCom(Obj));
		else if (XComGameState_HeadquartersAlien(Obj) != none)
			ReferAll(XComGameState_HeadquartersAlien(Obj).CapturedSoldiers);
		else if (XComGameState_HeadquartersResistance(Obj) != none)
		{
			ReferAll(XComGameState_HeadquartersResistance(Obj).Recruits);
			ReferAll(XComGameState_HeadquartersResistance(Obj).PersonnelGoods);
		}
		else if (XComGameState_AdventChosen(Obj) != none)
			ReferAll(XComGameState_AdventChosen(Obj).CapturedSoldiers);
		else if (XComGameState_ChosenAction(Obj) != none)
			Refer(XComGameState_ChosenAction(Obj).StoredReference);
		else if (XComGameState_BattleData(Obj) != none)
		{
			ReferAll(XComGameState_BattleData(Obj).RewardUnits);
			ReferAll(XComGameState_BattleData(Obj).RewardUnitOriginals);
			Refer(XComGameState_BattleData(Obj).ChosenRef);
		}
		else if (XComGameState_WorldNarrativeActor(Obj) != none)
			Refer(XComGameState_WorldNarrativeActor(Obj).UnitThatSawMeRef);
		else if (XComGameState_LootDrop(Obj) != none)
			ReferAll(XComGameState_LootDrop(Obj).LootableItemRefs);
		else if (XComGameState_Effect(Obj) != none)
		{
			Refer(XComGameState_Effect(Obj).ApplyEffectParameters.SourceStateObjectRef);
			Refer(XComGameState_Effect(Obj).ApplyEffectParameters.TargetStateObjectRef);
			Refer(XComGameState_Effect(Obj).CreatedObjectReference);
		}
	}
}

/// A soldier's kills are not read: the game only counts them (KilledUnits.Length).
function ReadUnit(XComGameState_Unit Unit)
{
	local int Idx;

	if (!Unit.IsSoldier() && IsRemovable(Unit.GetMyTemplateName()))
		return; // (past enemies refer to each other)
	Refer(Unit.GhostSourceUnit);
	Refer(Unit.ShadowUnit_CopiedUnit);
	Refer(Unit.ChosenCaptorRef);
	for (Idx = 0; Idx < Unit.AllSoldierBonds.Length; ++Idx)
	{
		Refer(Unit.AllSoldierBonds[Idx].Bondmate);
	}
}

function ReadItem(XComGameState_Item Item)
{
	local XComGameState_Unit Carrier;

	if (Item.OwnerStateObject.ObjectID > 0)
		Carrier = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Item.OwnerStateObject.ObjectID));
	if (Carrier != none && !Carrier.IsSoldier() && IsRemovable(Carrier.GetMyTemplateName()))
		return; // (what a past enemy carried)
	Refer(Item.LoadedAmmo);
	Refer(Item.CosmeticUnitRef);
	Refer(Item.AttachedUnitRef);
	Refer(Item.LinkedEntity);
	Refer(Item.SoldierKitOwner);
	ReferAll(Item.ContainedItems);
}

function ReadHeadquarters(XComGameState_HeadquartersXCom HQ)
{
	local int Idx;

	ReferAll(HQ.Crew);
	ReferAll(HQ.Clerks);
	ReferAll(HQ.DeadCrew);
	ReferAll(HQ.Inventory);
	ReferAll(HQ.LootRecovered);
	ReferAll(HQ.Squad);
	Refer(HQ.TutorialSoldier);
	for (Idx = 0; Idx < HQ.AllSquads.Length; ++Idx)
	{
		ReferAll(HQ.AllSquads[Idx].SquadMembers);
	}
}

function Refer(StateObjectReference Ref)
{
	if (Ref.ObjectID > 0)
		Referenced.AddItem(Ref.ObjectID);
}

function ReferAll(array<StateObjectReference> Refs)
{
	local int Idx;

	for (Idx = 0; Idx < Refs.Length; ++Idx)
	{
		Refer(Refs[Idx]);
	}
}
//#endregion

//#region Statics
static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}

static function Log(string Text)
{
	class'UR_Log'.static.Add("History cleaning: " $ Text);
}

static function CountIn(out array<NameCount> Counts, name Key)
{
	local NameCount Count;
	local int Idx;

	Idx = Counts.Find('Key', Key);
	if (Idx == INDEX_NONE)
	{
		Count.Key = Key;
		Counts.AddItem(Count);
		Idx = Counts.Length - 1;
	}
	++Counts[Idx].Num;
}

static function string Describe(array<NameCount> Counts)
{
	local string Text;
	local int Idx;

	for (Idx = 0; Idx < Counts.Length; ++Idx)
	{
		Text @= Counts[Idx].Key $ "=" $ Counts[Idx].Num;
	}
	return Text;
}
//#endregion

defaultproperties
{
	bHidden = true
	bAlwaysTick = true // the strategy layer pauses (menus, alerts)
	GamePackages = (XComGame, DLC_1, DLC_2, DLC_3, TLE)
	RemovableExact = (Sectoid, Viper, Muton, Berserker, Archon, Andromedon, AndromedonRobot, Cyberus, Gatekeeper, Chryssalid, NeonateChryssalid, Faceless, SpectreM1, SpectreM2, Sectopod, ChryssalidCocoon, ChryssalidCocoonHuman, Civilian, HostileCivilian, FacelessCivilian, PsiZombie, PsiZombieHuman)
	RemovablePrefixes = ("AdvTrooperM", "AdvCaptainM", "AdvStunLancerM", "AdvShieldBearerM", "AdvMEC_M", "AdvPurifierM", "AdvPriestM", "AdvTurretM", "TheLost", "SpectralZombieM", "SpectralStunLancerM")
}
