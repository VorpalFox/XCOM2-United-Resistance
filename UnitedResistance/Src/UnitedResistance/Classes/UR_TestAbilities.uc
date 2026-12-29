//---------------------------------------------------------------------------------------
//  FILE:    UR_TestAbilities.uc
//  PURPOSE: (dev) Automated test, -ModAbilities (#28): another mod's abilities, weapons and enemies in a mission for two.
//
//           Host, alone (PrepareTick): each soldier of the mission gets one of the mod's classes, every ability of its
//           tree and decks, the mod's weapons and items. Then it hosts, the client joins.
//           In the mission (HostTick): for each soldier, the client then the host use each ability that comes from the mod
//           (and an attack with each weapon of the mod), through the ability's button, else sent without it. Before each,
//           the scene is put back (action points, ammo, charges, cooldowns, test enemies), in several ways until the ability
//           has a target. After each, both games describe every unit (Describe) once at rest on the same frame: the
//           descriptions must be the same. Every few abilities, a whole enemy turn (reactions, the mod's enemies).
//           At the end (Report), one "AUTOTEST ABILITY" line per ability: what became of it for each player.
//
//           Orders to the client: UR_TestOrder (string verb, 7 ints); its answers: UR_TestAnswer (string).
//---------------------------------------------------------------------------------------

class UR_TestAbilities extends Object;

const CMD_ORDER = "UR_TestOrder";   // H -> C: string verb, int frames, ability, target, X, Y, Z, unit
const CMD_ANSWER = "UR_TestAnswer"; // C -> H: string
const ANSWER_LENGTH = 200; // characters of a description per message

const NUM_VARIANTS = 4;        // SetupScene
const ABILITIES_PER_TURN = 14;
const TEST_HP = 40;
const USE_TIMEOUT = 40.0;
const REST_TIMEOUT = 100.0;
const TURN_TIMEOUT = 300.0;

enum EKind
{
	eKind_Used,     // by the player
	eKind_Passive,
	eKind_Triggered, // by itself
};

struct TestedAbility
{
	var string Label;
	var name TemplateName;
	var int AbilityID;
	var int UnitID;
	var int Charges;
	var string Owner;       // the soldier's class
	var EKind Kind;
	var string Verdict[2];  // by the host, by the client
};

struct TestOrder
{
	var string Verb;
	var int NumFrames, AbilityID, TargetID, UnitID;
	var vector Location;
};

var UR_AutoTest Test;
var array<TestedAbility> Tested;
var array<string> NotTested;    // "what: why"
var array<int> SoldierIDs;
var int EnemyIDs[3];
var array<name> EnemyNames;     // the mod's, used in turn
var int NextEnemy;
var int PrepareStep, FirstFrame, HostStep, Current, CurrentSlot, Variant, NumSinceTurn, NumTurns, UseFrame, SyncTries, RestFrames, NumDifferent, NumStuck, NumRefused, NumWorked, TurnStep, TurnFrame;
var float StepTime, RestSince;
var string LastCode, ClientHow;
var bool bWaitLogged, bSyncSent, bClientLinesDone, bClientHow, bForTurn, bVerdictWanted;
var array<string> ClientLines, Answers; // host: the client's description; client: what it still has to send
var string ClientPart;
var TTile Home;
var array<TTile> Spots;         // around Home, in sight, by distance

// The use of an ability, on either game (UseTick)
var int UseStep, UseStart, UseResults;
var float UseTime;
var TestOrder Order;            // the one being carried out
var bool bOrder, bUseConfirmed;
var string How;

//---------------------------------------------------------------------------------------
// Preparation (host, alone in the mission)
//---------------------------------------------------------------------------------------

/// True once the soldiers are ready; false forever if no mod adds a class (the test ends).
function bool PrepareTick()
{
	local array<X2SoldierClassTemplate> Classes;
	local array<XComGameState_Unit> Units;
	local array<X2EquipmentTemplate> Items;
	local int Idx;

	if (PrepareStep == 2)
		return class'XComGameStateVisualizationMgr'.static.VisualizerIdleAndUpToDateWithHistory() && Test.Elapsed - StepTime > 5;
	if (PrepareStep == 1)
		return false;
	PrepareStep = 1;
	FindModClasses(Classes);
	if (Classes.Length == 0 && Test.ModEnemies == "")
	{
		Test.Fail("mod abilities: NO MOD WITH SOLDIER CLASSES IS ACTIVE. Activate Long War of the Chosen (and its required mods) in the launcher, then run this scenario again.");
		Test.Finish();
		return false;
	}
	class'UR_NetSpike'.static.GetXComUnits(Units);
	FindModItems(Items);
	FirstFrame = `XCOMHISTORY.GetCurrentHistoryIndex();
	for (Idx = 0; Idx < Units.Length && Classes.Length == 0; ++Idx)
	{
		if (Units[Idx].IsSoldier() && Units[Idx].GetVisualizer() != none) // (-ModEnemies without a mod's classes: the soldiers as they are)
			SoldierIDs.AddItem(Units[Idx].ObjectID);
	}
	for (Idx = 0; Idx < Units.Length && Classes.Length > 0; ++Idx)
	{
		if (!Units[Idx].IsSoldier() || Units[Idx].GetMyTemplateName() != 'Soldier' || Units[Idx].GetVisualizer() == none)
			continue;
		RemakeSoldier(Units[Idx].ObjectID, Classes[0], Items);
		SoldierIDs.AddItem(Units[Idx].ObjectID);
		Classes.Remove(0, 1);
	}
	for (Idx = 0; Idx < Classes.Length; ++Idx)
		NotTested.AddItem("class " $ Classes[Idx].DataName $ ": no soldier left for it (" $ SoldierIDs.Length $ " in this mission; -ModClasses picks them)");
	for (Idx = 0; Idx < Items.Length; ++Idx)
		NotTested.AddItem("item " $ Items[Idx].DataName $ ": no soldier left to carry it");
	FindModEnemies();
	ListAbilities();
	Test.Info("mod abilities: " $ SoldierIDs.Length $ " soldiers, " $ Tested.Length $ " abilities, " $ EnemyNames.Length $ " kinds of the mod's enemies");
	PrepareStep = 2;
	StepTime = Test.Elapsed;
	return false;
}

static function bool IsFromMod(X2DataTemplate Template)
{
	return Template != none && class'UR_ModCompat'.static.IsModClass(Template.ClassThatCreatedUs);
}

static function X2AbilityTemplate FindAbility(name TemplateName)
{
	return class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(TemplateName);
}

/// The soldier classes with a mod's ability in their tree; the ones made for another kind of soldier are only named.
function FindModClasses(out array<X2SoldierClassTemplate> Classes)
{
	local array<X2SoldierClassTemplate> All;
	local X2SoldierClassTemplate Template;
	local array<SoldierClassAbilitySlot> Slots;
	local SoldierClassAbilitySlot Slot;
	local int Rank;
	local bool bMod;

	All = class'X2SoldierClassTemplateManager'.static.GetSoldierClassTemplateManager().GetAllSoldierClassTemplates();
	foreach All(Template)
	{
		bMod = false;
		for (Rank = 0; Rank < Template.GetMaxConfiguredRank() && !bMod; ++Rank)
		{
			Slots = Template.GetAbilitySlots(Rank);
			foreach Slots(Slot)
			{
				bMod = bMod || IsFromMod(FindAbility(Slot.AbilityType.AbilityName));
			}
		}
		if (!bMod || (Test.ModClasses != "" && InStr("," $ Test.ModClasses $ ",", "," $ Template.DataName $ ",", false, true) == INDEX_NONE))
			continue;
		if (Template.SquaddieLoadout == '' || HasOwnCharacter(Template.DataName))
			NotTested.AddItem("class " $ Template.DataName $ ": its soldiers are a character of their own, not made from this mission's");
		else
			Classes.AddItem(Template);
	}
}

static function bool HasOwnCharacter(name ClassName)
{
	local X2CharacterTemplateManager Manager;
	local X2DataTemplate Template;

	Manager = class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager();
	foreach Manager.IterateTemplates(Template, none)
	{
		if (X2CharacterTemplate(Template) != none && X2CharacterTemplate(Template).DefaultSoldierClass == ClassName)
			return true;
	}
	return false;
}

/// The mod's items a soldier carries, with an ability of their own.
function FindModItems(out array<X2EquipmentTemplate> Items)
{
	local X2ItemTemplateManager Manager;
	local X2DataTemplate Data;
	local X2EquipmentTemplate Template;

	Manager = class'X2ItemTemplateManager'.static.GetItemTemplateManager();
	foreach Manager.IterateTemplates(Data, none)
	{
		Template = X2EquipmentTemplate(Data);
		if (Template != none && IsFromMod(Template) && Template.Abilities.Length > 0
			&& (Template.InventorySlot == eInvSlot_Utility || Template.InventorySlot == eInvSlot_GrenadePocket) && Template.iItemSize > 0)
			Items.AddItem(Template);
	}
}

function FindModEnemies()
{
	local X2CharacterTemplateManager Manager;
	local X2DataTemplate Data;
	local X2CharacterTemplate Template;
	local array<string> Wanted;
	local string WantedName;

	Manager = class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager();
	if (Test.ModEnemies != "")
	{
		Wanted = SplitString(Test.ModEnemies, ",", true);
		foreach Wanted(WantedName)
		{
			if (Test.Check(Manager.FindCharacterTemplate(name(WantedName)) != none, "mod abilities: the enemy " $ WantedName $ " exists in this game"))
				EnemyNames.AddItem(name(WantedName));
		}
		return;
	}
	foreach Manager.IterateTemplates(Data, none)
	{
		Template = X2CharacterTemplate(Data);
		if (Template != none && IsFromMod(Template) && (Template.bIsAlien || Template.bIsAdvent) && !Template.bIsCosmetic && !Template.bIsTurret
			&& !Template.bIsChosen && Template.UnitSize <= 1 && Template.strPawnArchetypes.Length > 0)
			EnemyNames.AddItem(Template.DataName);
	}
}

/// The soldier becomes one of this class, highest rank, with its whole tree, its decks and the mod's equipment.
function RemakeSoldier(int UnitID, X2SoldierClassTemplate ClassTemplate, out array<X2EquipmentTemplate> Items)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local array<XComGameState_Item> OldItems;
	local XComGameState_Item Item;
	local array<XGItem> OldVisualizers;
	local XGItem OldVisualizer;
	local StateObjectReference Ref;
	local array<SoldierClassAbilitySlot> Slots;
	local Object OldAbility;
	local int Rank, Branch, Num;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: soldier of class " $ ClassTemplate.DataName);
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', UnitID));
	Unit.bIgnoreItemEquipRestrictions = true;
	foreach Unit.Abilities(Ref)
	{
		OldAbility = `XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID);
		`XEVENTMGR.UnRegisterFromAllEvents(OldAbility);
	}
	Unit.Abilities.Length = 0;
	OldItems = Unit.GetAllInventoryItems(NewGameState, true);
	foreach OldItems(Item)
	{
		if (Item.InventorySlot == eInvSlot_Armor || Item.InventorySlot == eInvSlot_Backpack || !Unit.RemoveItemFromInventory(Item, NewGameState))
			continue;
		OldVisualizer = XGItem(`XCOMHISTORY.GetVisualizer(Item.ObjectID));
		if (OldVisualizer != none)
			OldVisualizers.AddItem(OldVisualizer);
	}
	Unit.ResetRankToRookie();
	Unit.AWCAbilities.Length = 0;
	for (Rank = 0; Rank < ClassTemplate.GetMaxConfiguredRank(); ++Rank)
		Unit.RankUpSoldier(NewGameState, ClassTemplate.DataName);
	for (Rank = 0; Rank < ClassTemplate.GetMaxConfiguredRank(); ++Rank)
	{
		Slots = ClassTemplate.GetAbilitySlots(Rank);
		for (Branch = 0; Branch < Max(Slots.Length, 4); ++Branch)
			Unit.BuySoldierProgressionAbility(NewGameState, Rank, Branch);
	}
	AddDeckAbilities(Unit, ClassTemplate);
	Unit.ApplySquaddieLoadout(NewGameState);
	EquipModWeapon(Unit, ClassTemplate, eInvSlot_PrimaryWeapon, NewGameState);
	EquipModWeapon(Unit, ClassTemplate, eInvSlot_SecondaryWeapon, NewGameState);
	for (Num = 0; Num < 3 && Items.Length > 0; ++Num)
	{
		Item = Items[0].CreateInstanceFromTemplate(NewGameState);
		if (!Unit.AddItemToInventory(Item, Items[0].InventorySlot, NewGameState))
			NotTested.AddItem("item " $ Items[0].DataName $ ": the game does not let a soldier carry it");
		Items.Remove(0, 1);
	}
	class'X2TacticalGameRuleset'.static.InitializeUnitAbilities(NewGameState, Unit);
	Unit.SetBaseMaxStat(eStat_HP, TEST_HP);
	Unit.SetCurrentStat(eStat_HP, TEST_HP);
	`TACTICALRULES.SubmitGameState(NewGameState);
	foreach OldVisualizers(OldVisualizer)
	{
		OldVisualizer.Destroy();
	}
	foreach OldItems(Item)
	{
		if (Item.InventorySlot != eInvSlot_Armor && Item.InventorySlot != eInvSlot_Backpack)
			`XCOMHISTORY.SetVisualizer(Item.ObjectID, none);
	}
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	XGUnit(Unit.GetVisualizer()).ApplyLoadoutFromGameState(Unit, none);
	Test.Info("mod abilities: " $ Unit.GetFullName() $ " (" $ UnitID $ ") is a " $ ClassTemplate.DataName $ ", rank " $ Unit.GetRank() $ ", " $ Unit.Abilities.Length $ " abilities, "
		$ DescribeItems(Unit));
}

static function string DescribeItems(XComGameState_Unit Unit)
{
	local array<XComGameState_Item> Items;
	local XComGameState_Item Item;
	local string Text;

	Items = Unit.GetAllInventoryItems(none, true);
	foreach Items(Item)
	{
		Text @= Item.GetMyTemplateName();
	}
	return Text;
}

/// The abilities its class can draw at random (the ones no soldier of the test has yet).
function AddDeckAbilities(XComGameState_Unit Unit, X2SoldierClassTemplate ClassTemplate)
{
	local ClassAgnosticAbility Extra;
	local array<SoldierClassAbilityType> Earned;
	local int Deck, Idx, Other;
	local bool bKnown;

	Earned = Unit.GetEarnedSoldierAbilities();
	for (Deck = 0; Deck < ClassTemplate.RandomAbilityDecks.Length; ++Deck)
	{
		for (Idx = 0; Idx < ClassTemplate.RandomAbilityDecks[Deck].Abilities.Length; ++Idx)
		{
			Extra.AbilityType = ClassTemplate.RandomAbilityDecks[Deck].Abilities[Idx];
			bKnown = !IsFromMod(FindAbility(Extra.AbilityType.AbilityName)) || Earned.Find('AbilityName', Extra.AbilityType.AbilityName) != INDEX_NONE;
			for (Other = 0; Other < SoldierIDs.Length && !bKnown; ++Other)
				bKnown = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierIDs[Other])).FindAbility(Extra.AbilityType.AbilityName).ObjectID > 0;
			if (bKnown)
				continue;
			Extra.bUnlocked = true;
			Unit.AWCAbilities.AddItem(Extra);
			Earned.AddItem(Extra.AbilityType);
		}
	}
}

/// A weapon of the mod its class may carry, one no soldier of the test has yet if there is one.
function EquipModWeapon(XComGameState_Unit Unit, X2SoldierClassTemplate ClassTemplate, EInventorySlot Slot, XComGameState NewGameState)
{
	local X2ItemTemplateManager Manager;
	local X2DataTemplate Data;
	local X2WeaponTemplate Template, Best;
	local XComGameState_Item Item;

	Manager = class'X2ItemTemplateManager'.static.GetItemTemplateManager();
	foreach Manager.IterateTemplates(Data, none)
	{
		Template = X2WeaponTemplate(Data);
		if (Template == none || !IsFromMod(Template) || Template.InventorySlot != Slot || Template.iItemSize <= 0 || !ClassTemplate.IsWeaponAllowedByClass(Template)
			|| Template.GameArchetype == "" || Template.Abilities.Length == 0)
			continue;
		if (Best == none || (IsCarried(Best.DataName) && !IsCarried(Template.DataName)))
			Best = Template;
	}
	Item = Unit.GetItemInSlot(Slot, NewGameState);
	if (Best == none || (Item != none && IsFromMod(Item.GetMyTemplate()) && !IsCarried(Item.GetMyTemplateName())))
		return;
	if (Item != none && !Unit.RemoveItemFromInventory(Item, NewGameState))
		return;
	Unit.AddItemToInventory(Best.CreateInstanceFromTemplate(NewGameState), Slot, NewGameState);
}

function bool IsCarried(name TemplateName)
{
	local array<XComGameState_Item> Items;
	local int Idx, ItemIdx;

	for (Idx = 0; Idx < SoldierIDs.Length; ++Idx)
	{
		Items = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierIDs[Idx])).GetAllInventoryItems(none, true);
		for (ItemIdx = 0; ItemIdx < Items.Length; ++ItemIdx)
		{
			if (Items[ItemIdx].GetMyTemplateName() == TemplateName)
				return true;
		}
	}
	return false;
}

/// Every ability of the mod the soldiers have, once each, and one attack of the base game per weapon of the mod.
function ListAbilities()
{
	local XComGameState_Unit Unit;
	local XComGameState_Ability AbilityState;
	local XComGameState_Item Weapon;
	local X2AbilityTemplate Template;
	local TestedAbility Entry, Empty;
	local int UnitIdx, Idx;

	for (UnitIdx = 0; UnitIdx < SoldierIDs.Length; ++UnitIdx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierIDs[UnitIdx]));
		for (Idx = 0; Idx < Unit.Abilities.Length; ++Idx)
		{
			AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Unit.Abilities[Idx].ObjectID));
			if (AbilityState == none || AbilityState.GetMyTemplate() == none)
				continue;
			Template = AbilityState.GetMyTemplate();
			Entry = Empty;
			Weapon = AbilityState.GetSourceWeapon();
			if (IsFromMod(Template))
				Entry.Label = string(Template.DataName);
			else if (Weapon != none && IsFromMod(Weapon.GetMyTemplate()) && AbilityState.IsAbilityInputTriggered() && Template.Hostility == eHostility_Offensive)
				Entry.Label = "attack with " $ Weapon.GetMyTemplateName();
			else if (Test.ModEnemies != "" && AbilityState.IsAbilityInputTriggered() && Template.Hostility == eHostility_Offensive)
				Entry.Label = string(Template.DataName);
			else
				continue;
			if (Tested.Find('Label', Entry.Label) != INDEX_NONE)
				continue;
			Entry.TemplateName = Template.DataName;
			Entry.AbilityID = AbilityState.ObjectID;
			Entry.UnitID = Unit.ObjectID;
			Entry.Charges = AbilityState.iCharges;
			Entry.Owner = string(Unit.GetSoldierClassTemplateName());
			Entry.Kind = eKind_Used;
			if (Template.bIsPassive)
				Entry.Kind = eKind_Passive;
			else if (!AbilityState.IsAbilityInputTriggered() || Template.eAbilityIconBehaviorHUD == eAbilityIconBehavior_NeverShow)
				Entry.Kind = eKind_Triggered; // (never a button: a counterattack, whose display needs the attack it answers)
			if (Entry.Kind == eKind_Used && class'UR_Actions'.static.IsHackAbility(Template.DataName))
			{
				Entry.Verdict[0] = "not tried: opens the hacking screen (the Hacking scenario)";
				Entry.Verdict[1] = Entry.Verdict[0];
			}
			else if (Entry.Kind == eKind_Used && class'UR_Actions'.static.IsSecondStepAbility(Template.DataName))
			{
				Entry.Verdict[0] = "not tried: second step of another ability";
				Entry.Verdict[1] = Entry.Verdict[0];
			}
			else if (Entry.Kind == eKind_Used && InStr("," $ Test.ModSkip $ ",", "," $ Entry.Label $ ",") != INDEX_NONE)
			{
				Entry.Verdict[0] = "done in another run (-ModSkip)";
				Entry.Verdict[1] = Entry.Verdict[0];
			}
			Tested.AddItem(Entry);
		}
	}
}

//---------------------------------------------------------------------------------------
// Host, in the mission
//---------------------------------------------------------------------------------------

function GotoHostStep(int NewStep)
{
	HostStep = NewStep;
	StepTime = Test.Elapsed;
	RestSince = 0;
}

/// Why the test does not start, once.
function WaitedTooLong()
{
	if (bWaitLogged || Test.Elapsed - StepTime < 90)
		return;
	bWaitLogged = true;
	Test.Info("mod abilities: still waiting to start: " $ class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) $ " of " $ Test.NumClients
		$ " client(s) synchronized, visualizer busy " $ class'XComGameStateVisualizationMgr'.static.VisualizerBusy() $ ", blocking " $ `XCOMVISUALIZATIONMGR.VisualizerBlockingAbilityActivation()
		$ ", frame " $ `XCOMVISUALIZATIONMGR.GetCurrenHistoryFrame() $ " of " $ `XCOMHISTORY.GetNumGameStates());
}

/// This game at rest for a second.
function bool AtRest()
{
	local int Shown;

	if (class'XComGameStateVisualizationMgr'.static.VisualizerBusy() || `XCOMVISUALIZATIONMGR.VisualizerBlockingAbilityActivation())
	{
		RestSince = 0;
		return false;
	}
	// (a frame with nothing to show leaves the visualizer's behind the history's, as after a share: steady is enough)
	Shown = `XCOMVISUALIZATIONMGR.GetCurrenHistoryFrame() + `XCOMHISTORY.GetNumGameStates();
	if (RestSince == 0 || Shown != RestFrames)
	{
		RestSince = Test.Elapsed;
		RestFrames = Shown;
	}
	return Test.Elapsed - RestSince > (class'XComGameStateVisualizationMgr'.static.VisualizerIdleAndUpToDateWithHistory() ? 1.0 : 3.0);
}

function HostTick(XComTacticalController PC)
{
	local float Waited;

	// (a help window keeps the visualizer busy until its click: the game's own, the mod's on its enemies)
	Test.CloseHelpWindow(PC.Pres);
	Waited = Test.Elapsed - StepTime;
	switch (HostStep)
	{
	case 0: // the client is in the mission: the same soldiers on both games
		if (class'UR_Players'.static.CountClients(class'UR_Players'.const.STATE_SYNCED) < Test.NumClients || !AtRest() || Waited < 8)
		{
			WaitedTooLong();
			return;
		}
		if (!FindHome())
		{
			Test.Fail("mod abilities: no open floor around the squad for the test's scene");
			GotoHostStep(9);
			return;
		}
		Current = -1;
		CurrentSlot = 1;
		SpawnEnemies();
		GotoHostStep(1);
		return;
	case 1:
		if (!AtRest() && Waited < 30)
			return;
		StartSync(false);
		return;
	case 2: // the next ability
		if (NumSinceTurn >= ABILITIES_PER_TURN || NumTurns < Test.EnemyTurns)
		{
			GotoHostStep(7);
			return;
		}
		if (Test.EnemyTurns > 0 || !PickNext())
		{
			GotoHostStep(NumSinceTurn > 0 ? 7 : 9);
			return;
		}
		Variant = 0;
		LastCode = "";
		SpawnEnemies();
		SetupScene(Tested[Current], Variant);
		GotoHostStep(3);
		return;
	case 3: // the scene is set: can it be used?
		if (!AtRest() && Waited < 30)
			return;
		if (BuildOrder())
		{
			++NumSinceTurn;
			ClientHow = "";
			bClientHow = false;
			UseFrame = `XCOMHISTORY.GetCurrentHistoryIndex();
			Order.NumFrames = `XCOMHISTORY.GetNumGameStates();
			if (CurrentSlot == 1)
				SendOrder();
			else
				StartUse();
			GotoHostStep(4);
			return;
		}
		if (++Variant < NUM_VARIANTS)
		{
			SetupScene(Tested[Current], Variant);
			GotoHostStep(3);
			return;
		}
		Tested[Current].Verdict[CurrentSlot] = "not tried: never available (" $ LastCode $ ")";
		Test.Info("mod abilities: " $ Tested[Current].Label $ " by " $ PlayerText() $ ": " $ Tested[Current].Verdict[CurrentSlot]);
		GotoHostStep(2);
		return;
	case 4: // used?
		if (CurrentSlot == 0)
			UseTick(PC);
		if (IsAbilitySince(Tested[Current].AbilityID, UseFrame))
		{
			if (CurrentSlot == 1 && !bClientHow && Waited < USE_TIMEOUT)
				return; // (its answer follows)
			GotoHostStep(5);
			return;
		}
		if (CurrentSlot == 1 && bClientHow)
		{
			if (InStr(ClientHow, "refused") != INDEX_NONE)
				++NumRefused;
			Tested[Current].Verdict[1] = "REFUSED (" $ ClientHow $ ")";
			Test.Fail("mod abilities: " $ Tested[Current].Label $ " by the client: " $ ClientHow);
			StartSync(false);
			return;
		}
		if (Waited > USE_TIMEOUT || (CurrentSlot == 0 && UseStep == 0))
		{
			Tested[Current].Verdict[CurrentSlot] = "NO EFFECT: nothing used after " $ int(Waited) $ " s (" $ How $ ")";
			Test.Fail("mod abilities: " $ Tested[Current].Label $ " by " $ PlayerText() $ ": " $ Tested[Current].Verdict[CurrentSlot]);
			UseStep = 0;
			StartSync(false);
		}
		return;
	case 5: // its visualization
		if (!AtRest())
		{
			if (Waited < REST_TIMEOUT)
				return;
			++NumStuck;
			Tested[Current].Verdict[CurrentSlot] = "STUCK: still playing after " $ int(Waited) $ " s";
			Test.Fail("mod abilities: " $ Tested[Current].Label $ " by " $ PlayerText() $ ": " $ Tested[Current].Verdict[CurrentSlot]);
		}
		if (Test.ModEnemies != "")
			LogRuler();
		StartSync(true);
		return;
	case 6:
		SyncTick(Waited);
		return;
	case 7: // the enemy's turn, soldiers on overwatch
		// (a soldier who counterattacks: enemies next to it)
		SpawnEnemies();
		SetupScene(Tested[Max(Current, 0)], Counterattacks(Tested[Max(Current, 0)].UnitID) ? 1 : 0);
		GotoHostStep(8);
		return;
	case 8:
		TurnTick(PC, Waited);
		return;
	case 9:
		Report();
		Order.Verb = "end";
		SendOrder();
		GotoHostStep(10);
		return;
	case 10:
		if (Waited > 6)
			Test.Finish();
		return;
	}
}

/// How the current player used the ability.
function string UseText()
{
	return CurrentSlot == 1 ? ClientHow : How;
}

function string PlayerText()
{
	return CurrentSlot == 1 ? "the client" : "the host";
}

/// The client's turn on every ability of a soldier, then the host's, then the next soldier.
function bool PickNext()
{
	local int Idx, SoldierIdx;

	for (SoldierIdx = 0; SoldierIdx < SoldierIDs.Length; ++SoldierIdx)
	{
		for (CurrentSlot = 1; CurrentSlot >= 0; --CurrentSlot)
		{
			for (Idx = 0; Idx < Tested.Length; ++Idx)
			{
				if (Tested[Idx].UnitID != SoldierIDs[SoldierIdx] || Tested[Idx].Kind != eKind_Used || Tested[Idx].Verdict[CurrentSlot] != "")
					continue;
				Current = Idx;
				if (class'UR_Ownership'.static.GetOwner(Tested[Idx].UnitID) != CurrentSlot)
					class'UR_Ownership'.static.GiveTo(Tested[Idx].UnitID, CurrentSlot);
				return true;
			}
		}
	}
	CurrentSlot = 0;
	return false;
}

/// Home: open floor near the squad, with free tiles in sight all around.
function bool FindHome()
{
	local XComGameState_Unit Unit;
	local TTile Tile, Spot;
	local array<TTile> Found;
	local GameRulesCache_VisibilityInfo Sight;
	local int DX, DY, X, Y, Distance;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierIDs[0]));
	for (DX = -12; DX <= 12; DX += 4)
	{
		for (DY = -12; DY <= 12; DY += 4)
		{
			Tile = Unit.TileLocation;
			Tile.X += DX;
			Tile.Y += DY;
			if (!Test.FreeFloorTile(Tile) || Tile.Z > Unit.TileLocation.Z + 1)
				continue;
			Found.Length = 0;
			for (Distance = 1; Distance <= 6; ++Distance)
			{
				for (X = -Distance; X <= Distance; ++X)
				{
					for (Y = -Distance; Y <= Distance; ++Y)
					{
						if (Max(Abs(X), Abs(Y)) != Distance)
							continue;
						Spot = Tile;
						Spot.X += X;
						Spot.Y += Y;
						if (Test.FreeFloorTile(Spot) && Abs(Spot.Z - Tile.Z) < 1 && `XWORLD.CanSeeTileToTile(Tile, Spot, Sight) && Sight.bClearLOS)
							Found.AddItem(Spot);
					}
				}
			}
			if (Found.Length > Spots.Length)
			{
				Home = Tile;
				Spots = Found;
			}
		}
	}
	Test.Info("mod abilities: the scene around (" $ Home.X $ "," $ Home.Y $ "," $ Home.Z $ "), " $ Spots.Length $ " free tiles in sight");
	return Spots.Length > 25;
}

/// The Num-th free tile at this distance of Home (or the next one out).
function TTile SpotAt(int Distance, int Num)
{
	local int Idx, Seen;

	for (Idx = 0; Idx < Spots.Length; ++Idx)
	{
		if (Max(Abs(Spots[Idx].X - Home.X), Abs(Spots[Idx].Y - Home.Y)) < Distance)
			continue;
		if (Seen >= Num * 3)
			return Spots[Idx];
		++Seen;
	}
	return Spots[Spots.Length - 1 - Num];
}

/// Three enemies alive: the mod's in turn, a robot of the base game last.
function SpawnEnemies()
{
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local name TemplateName;
	local XComGameState NewGameState;
	local XComGameState_AIGroup Group;
	local TTile Spot;
	local int Idx;

	for (Idx = 0; Idx < 3; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(EnemyIDs[Idx]));
		if (Unit != none && Unit.IsAlive() && !Unit.bRemovedFromPlay && !Unit.IsIncapacitated() && Unit.GetTeam() == eTeam_Alien)
			continue;
		TemplateName = 'AdvMEC_M1';
		if (Idx < 2 && EnemyNames.Length > 0)
			TemplateName = EnemyNames[NextEnemy++ % EnemyNames.Length];
		Spot = SpotAt(5, Idx);
		Ref = `SPAWNMGR.CreateUnit(`XWORLD.GetPositionFromTileCoordinates(Spot), TemplateName, eTeam_Alien, false,,,,, true);
		EnemyIDs[Idx] = Ref.ObjectID;
		if (Ref.ObjectID <= 0)
		{
			Test.Info("mod abilities: the enemy " $ TemplateName $ " could not be created");
			continue;
		}
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: enemy " $ TemplateName);
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Ref.ObjectID));
		Unit.SetBaseMaxStat(eStat_HP, TEST_HP);
		Unit.SetCurrentStat(eStat_HP, TEST_HP);
		if (Unit.GetGroupMembership() != none) // already seen: an alien ruler only reacts then
		{
			Group = XComGameState_AIGroup(NewGameState.ModifyStateObject(class'XComGameState_AIGroup', Unit.GetGroupMembership().ObjectID));
			Group.MarkGroupSighted(FirstXComSoldier(), NewGameState);
			Group.bProcessedScamper = true;
		}
		`TACTICALRULES.SubmitGameState(NewGameState);
		Test.Info("mod abilities: enemy " $ TemplateName $ " (" $ Ref.ObjectID $ ") created");
	}
}

static function XComGameState_Unit FirstXComSoldier()
{
	local XComGameState_Unit Unit;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.IsSoldier() && Unit.GetTeam() == eTeam_XCom && Unit.IsAlive() && !Unit.bRemovedFromPlay)
			return Unit;
	}
	return none;
}

/// The scene put back. Variant 0: enemies 5 tiles away; 1: enemies next to the soldier, nearly dead; 2: weapons nearly
/// empty, squad wounded, enemies 2 tiles away; 3: the soldier concealed.
function SetupScene(TestedAbility Entry, int SceneVariant)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local XComGameState_Ability AbilityState;
	local XComGameState_Effect EffectState;
	local array<XComGameState_Item> Items;
	local XComGameState_Item Item;
	local StateObjectReference Ref;
	local array<StateObjectReference> Refs;
	local TTile Spot;
	local int Idx, Distance;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("AUTOTEST: scene " $ SceneVariant $ " for " $ Entry.Label);
	XComGameStateContext_ChangeContainer(NewGameState.GetContext()).BuildVisualizationFn = BuildSceneVisualization;
	for (Idx = 0; Idx < SoldierIDs.Length; ++Idx)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierIDs[Idx]));
		if (!Unit.IsAlive())
			continue;
		Refs = Unit.AffectedByEffects;
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', SoldierIDs[Idx]));
		foreach Refs(Ref)
		{
			EffectState = XComGameState_Effect(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			if (EffectState != none && !EffectState.bRemoved && EffectState.GetX2Effect().BuffCategory == ePerkBuff_Penalty)
				EffectState.RemoveEffect(NewGameState, NewGameState, true);
		}
		Unit.ActionPoints.Length = 0;
		Unit.ActionPoints.AddItem(class'X2CharacterTemplateManager'.default.StandardActionPoint);
		Unit.ActionPoints.AddItem(class'X2CharacterTemplateManager'.default.StandardActionPoint);
		Unit.ReserveActionPoints.Length = 0;
		Unit.SetCurrentStat(eStat_HP, Unit.GetMaxStat(eStat_HP) - (SceneVariant == 2 ? 15 : 0));
		if (Unit.ObjectID != Entry.UnitID)
			continue;
		Unit.bRequiresVisibilityUpdate = true;
		Unit.SetVisibilityLocation(Home);
		if (SceneVariant == 3 && !Unit.IsConcealed())
			Unit.EnterConcealmentNewGameState(NewGameState);
		foreach Unit.Abilities(Ref)
		{
			AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			if (AbilityState == none || (AbilityState.iCooldown == 0 && AbilityState.ObjectID != Entry.AbilityID))
				continue;
			AbilityState = XComGameState_Ability(NewGameState.ModifyStateObject(class'XComGameState_Ability', Ref.ObjectID));
			AbilityState.iCooldown = 0;
			if (AbilityState.ObjectID == Entry.AbilityID)
				AbilityState.iCharges = Entry.Charges;
		}
		Items = Unit.GetAllInventoryItems(NewGameState, true);
		foreach Items(Item)
		{
			if (Item.GetClipSize() <= 0)
				continue;
			Item = XComGameState_Item(NewGameState.ModifyStateObject(class'XComGameState_Item', Item.ObjectID));
			Item.Ammo = Item.GetClipSize();
			if (SceneVariant == 2 && Item.InventorySlot == eInvSlot_PrimaryWeapon)
				Item.Ammo = 1;
		}
	}
	Distance = SceneVariant == 1 ? 1 : (SceneVariant == 2 ? 2 : 5);
	for (Idx = 0; Idx < 3; ++Idx)
	{
		if (EnemyIDs[Idx] <= 0)
			continue;
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', EnemyIDs[Idx]));
		if (!Unit.IsAlive())
			continue;
		Unit.SetCurrentStat(eStat_HP, SceneVariant == 1 ? 3 : int(Unit.GetMaxStat(eStat_HP)));
		Unit.bRequiresVisibilityUpdate = true;
		Spot = SpotAt(Distance, Idx);
		Unit.SetVisibilityLocation(Spot);
	}
	`TACTICALRULES.SubmitGameState(NewGameState);
}

/// Every unit of the scene put back on screen too (the game's own teleport only does the first one).
static function BuildSceneVisualization(XComGameState VisualizeGameState)
{
	local XComGameState_Unit Unit;
	local VisualizationActionMetadata Track, EmptyTrack;
	local X2Action_UpdateFOW FOWAction;

	foreach VisualizeGameState.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Track = EmptyTrack;
		Track.StateObject_NewState = Unit;
		Track.StateObject_OldState = Unit;
		Track.VisualizeActor = Unit.GetVisualizer();
		class'X2Action_SyncVisualizer'.static.AddToVisualizationTree(Track, VisualizeGameState.GetContext());
		FOWAction = X2Action_UpdateFOW(class'X2Action_UpdateFOW'.static.AddToVisualizationTree(Track, VisualizeGameState.GetContext()));
		FOWAction.ForceUpdate = true;
	}
}

/// The order to use the current ability, if the host's rules let it be used now.
function bool BuildOrder()
{
	local AvailableAction Action;
	local XComGameState_Ability AbilityState;
	local XComGameState_Unit Enemy;
	local TestOrder NewOrder;
	local TTile Tile;
	local int Idx, TargetIdx;

	if (!FindAction(Tested[Current].UnitID, Tested[Current].AbilityID, Action))
	{
		LastCode = "not among the soldier's actions";
		return false;
	}
	if (Action.AvailableCode != 'AA_Success')
	{
		LastCode = string(Action.AvailableCode);
		return false;
	}
	AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Tested[Current].AbilityID));
	NewOrder.Verb = "use";
	NewOrder.UnitID = Tested[Current].UnitID;
	NewOrder.AbilityID = Tested[Current].AbilityID;
	for (Idx = 0; Idx < 3 && NewOrder.TargetID == 0; ++Idx)
	{
		for (TargetIdx = 0; TargetIdx < Action.AvailableTargets.Length; ++TargetIdx)
		{
			if (Action.AvailableTargets[TargetIdx].PrimaryTarget.ObjectID == EnemyIDs[Idx] && EnemyIDs[Idx] > 0)
				NewOrder.TargetID = EnemyIDs[Idx];
		}
	}
	if (NewOrder.TargetID == 0 && Action.AvailableTargets.Length > 0)
		NewOrder.TargetID = Action.AvailableTargets[0].PrimaryTarget.ObjectID;
	Enemy = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(EnemyIDs[0]));
	if (NeedsLocation(AbilityState))
	{
		NewOrder.TargetID = 0;
		Tile = SpotAt(3, 1);
		if (Enemy != none && AbilityState.GetMyTemplate().Hostility == eHostility_Offensive)
			Tile = Enemy.TileLocation;
		NewOrder.Location = `XWORLD.GetPositionFromTileCoordinates(Tile);
	}
	Order = NewOrder;
	return true;
}

static function bool NeedsLocation(XComGameState_Ability AbilityState)
{
	return X2AbilityTarget_Cursor(AbilityState.GetMyTemplate().AbilityTargetStyle) != none;
}

static function bool FindAction(int UnitID, int AbilityID, out AvailableAction Found)
{
	local GameRulesCache_Unit UnitCache;
	local AvailableAction Action;
	local StateObjectReference Ref;

	Ref.ObjectID = UnitID;
	`TACTICALRULES.GetGameRulesCache_Unit(Ref, UnitCache);
	foreach UnitCache.AvailableActions(Action)
	{
		if (Action.AbilityObjectRef.ObjectID != AbilityID)
			continue;
		Found = Action;
		return true;
	}
	return false;
}

/// This ability activated in a frame after Frame.
static function bool IsAbilitySince(int AbilityID, int Frame)
{
	local XComGameStateContext_Ability Context;
	local int Idx;

	for (Idx = Frame + 1; Idx < `XCOMHISTORY.GetNumGameStates(); ++Idx)
	{
		Context = XComGameStateContext_Ability(`XCOMHISTORY.GetGameStateFromHistory(Idx).GetContext());
		if (Context != none && Context.InputContext.AbilityRef.ObjectID == AbilityID)
			return true;
	}
	return false;
}

//---------------------------------------------------------------------------------------
// Host: both games compared
//---------------------------------------------------------------------------------------

function StartSync(bool bVerdict)
{
	bVerdictWanted = bVerdict;
	SyncTries = 0;
	bSyncSent = false;
	GotoHostStep(6);
}

function SyncTick(float Waited)
{
	local array<string> Lines;
	local string Differences;
	local int Idx, NumLines;

	if (!bSyncSent)
	{
		if (!AtRest() && Waited < REST_TIMEOUT)
			return;
		bSyncSent = true;
		bClientLinesDone = false;
		ClientLines.Length = 0;
		ClientPart = "";
		Order.Verb = "describe";
		Order.UnitID = Current >= 0 ? Tested[Current].UnitID : 0;
		Order.NumFrames = `XCOMHISTORY.GetNumGameStates();
		SendOrder();
		StepTime = Test.Elapsed;
		return;
	}
	if (!bClientLinesDone)
	{
		if (Waited < REST_TIMEOUT)
			return;
		++NumStuck;
		SetVerdict("STUCK: the client's game is not at rest " $ int(Waited) $ " s later");
		GotoHostStep(9); // nothing after it would mean anything
		return;
	}
	if (Order.NumFrames != `XCOMHISTORY.GetNumGameStates() && SyncTries < 4)
	{
		++SyncTries;
		bSyncSent = false; // something else happened meanwhile
		return;
	}
	Describe(Order.UnitID, Lines);
	NumLines = Max(Lines.Length, ClientLines.Length);
	for (Idx = 0; Idx < NumLines; ++Idx)
	{
		if (Idx >= Lines.Length)
			Differences $= " | client only: " $ ClientLines[Idx];
		else if (Idx >= ClientLines.Length)
			Differences $= " | host only: " $ Lines[Idx];
		else if (Lines[Idx] != ClientLines[Idx])
			Differences $= " | " $ DescribeDifference(Lines[Idx], ClientLines[Idx]);
	}
	if (Differences != "" && SyncTries < 2)
	{
		++SyncTries;
		if (Waited < 3)
			return;
		bSyncSent = false;
		return;
	}
	SetVerdict(Differences == "" ? "" : "DIFFERENT" $ Differences);
	GotoHostStep(2);
}

/// Differences "" : the same on both games.
function SetVerdict(string Problem)
{
	local string What;

	What = bForTurn ? "enemy turn " $ NumTurns : (Current < 0 ? "the soldiers remade by the host" : Tested[Current].Label $ " by " $ PlayerText());
	bForTurn = false;
	if (Problem != "")
	{
		++NumDifferent;
		Test.Fail("mod abilities: " $ What $ ": " $ Problem);
	}
	else
		Test.Pass("mod abilities: " $ What $ ", the same on both games" $ (bVerdictWanted ? " (" $ UseText() $ ")" : ""));
	if (Current < 0 || !bVerdictWanted || Tested[Current].Verdict[CurrentSlot] != "")
		return;
	if (Problem == "")
		++NumWorked;
	Tested[Current].Verdict[CurrentSlot] = Problem == "" ? "worked, scene " $ Variant $ " (" $ UseText() $ ")" : Problem;
}

/// Only the fields that differ.
static function string DescribeDifference(string Ours, string Theirs)
{
	local array<string> OurFields, TheirFields;
	local string Text;
	local int Idx;

	OurFields = SplitString(Ours, ";");
	TheirFields = SplitString(Theirs, ";");
	Text = OurFields[0];
	for (Idx = 0; Idx < Max(OurFields.Length, TheirFields.Length); ++Idx)
	{
		if (Idx >= OurFields.Length || Idx >= TheirFields.Length)
			Text @= "[other number of fields]";
		else if (OurFields[Idx] != TheirFields[Idx])
			Text @= "[host " $ OurFields[Idx] $ " / client " $ TheirFields[Idx] $ "]";
	}
	return Text;
}

/// Both games: every unit in play as this game has it, one line each ("name;field;field…"); ActorID: with its hit chances.
function Describe(int ActorID, out array<string> Lines)
{
	local XComGameState_Unit Unit;
	local XComGameState_Ability AbilityState;
	local array<XComGameState_Item> Items;
	local XGUnit Visualizer;
	local UIUnitFlag Flag;
	local array<int> UnitIDs;
	local TTile PawnTile;
	local vector PawnLocation;
	local string Line;
	local int Idx, Num;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.bRemovedFromPlay || Unit.GetMyTemplate().bIsCosmetic || Unit.GetVisualizer() == none)
			continue;
		for (Num = 0; Num < UnitIDs.Length && UnitIDs[Num] < Unit.ObjectID; ++Num) {}
		UnitIDs.InsertItem(Num, Unit.ObjectID);
	}
	for (Num = 0; Num < UnitIDs.Length; ++Num)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitIDs[Num]));
		Line = Unit.ObjectID $ " " $ Unit.GetMyTemplateName() $ ";hp=" $ int(Unit.GetCurrentStat(eStat_HP)) $ "/" $ int(Unit.GetCurrentStat(eStat_ShieldHP)) $ "/" $ int(Unit.GetCurrentStat(eStat_ArmorMitigation)) $ "-" $ Unit.Shredded
			$ ";tile=" $ Unit.TileLocation.X $ "," $ Unit.TileLocation.Y $ "," $ Unit.TileLocation.Z $ ";team=" $ int(Unit.GetTeam()) $ ";hidden=" $ Unit.IsConcealed() $ ";ap=";
		for (Idx = 0; Idx < Unit.ActionPoints.Length; ++Idx)
			Line $= Unit.ActionPoints[Idx] $ ",";
		for (Idx = 0; Idx < Unit.ReserveActionPoints.Length; ++Idx)
			Line $= "reserve " $ Unit.ReserveActionPoints[Idx] $ ",";
		Line $= ";effects=";
		for (Idx = 0; Idx < Unit.AffectedByEffectNames.Length; ++Idx)
			Line $= Unit.AffectedByEffectNames[Idx] $ ",";
		Visualizer = XGUnit(Unit.GetVisualizer());
		if (Unit.IsAlive() && !Unit.IsIncapacitated() && Visualizer != none && Visualizer.GetPawn() != none)
		{
			// (what is on screen: the body on its tile, the HP over its head)
			PawnLocation = Visualizer.GetPawn().Location;
			PawnTile = `XWORLD.GetTileCoordinatesFromPosition(PawnLocation);
			Line $= ";body=" $ (Abs(PawnTile.X - Unit.TileLocation.X) + Abs(PawnTile.Y - Unit.TileLocation.Y) <= 1 ? "on its tile" : "at " $ PawnTile.X $ "," $ PawnTile.Y);
			Flag = `PRES.m_kUnitFlagManager.GetFlagForObjectID(Unit.ObjectID);
			if (Unit.GetTeam() == eTeam_XCom && Flag != none)
				Line $= ";shown hp=" $ Flag.m_currentHitPoints.GetValue();
		}
		if (Unit.GetTeam() == eTeam_XCom)
		{
			Line $= ";abilities=" $ Unit.Abilities.Length;
			for (Idx = 0; Idx < Unit.Abilities.Length; ++Idx)
			{
				AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Unit.Abilities[Idx].ObjectID));
				if (AbilityState != none && (AbilityState.iCooldown != 0 || AbilityState.iCharges != 0))
					Line $= "," $ AbilityState.GetMyTemplateName() $ ":" $ AbilityState.iCooldown $ ":" $ AbilityState.iCharges;
			}
			Items = Unit.GetAllInventoryItems(none, true);
			Line $= ";items=";
			for (Idx = 0; Idx < Items.Length; ++Idx)
				Line $= Items[Idx].GetMyTemplateName() $ ":" $ Items[Idx].Ammo $ ",";
			if (Unit.ObjectID == ActorID && Unit.IsAlive())
				Line $= ";chances=" $ DescribeChances(Unit);
		}
		Lines.AddItem(Line);
	}
}

/// The hit and critical chances this game computes for each attack of the soldier on each test enemy.
static function string DescribeChances(XComGameState_Unit Unit)
{
	local XComGameState_Ability AbilityState;
	local XComGameState_Unit Enemy;
	local ShotBreakdown Breakdown, EmptyBreakdown;
	local StateObjectReference AbilityRef;
	local string Text;
	local int Idx;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Enemy)
	{
		if (Enemy.GetTeam() != eTeam_Alien || !Enemy.IsAlive() || Enemy.bRemovedFromPlay || int(Enemy.GetBaseStat(eStat_HP)) != TEST_HP)
			continue;
		for (Idx = 0; Idx < Unit.Abilities.Length; ++Idx)
		{
			AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Unit.Abilities[Idx].ObjectID));
			if (AbilityState == none || !AbilityState.GetMyTemplate().DisplayTargetHitChance || !AbilityState.IsAbilityInputTriggered())
				continue;
			Breakdown = EmptyBreakdown;
			AbilityRef = AbilityState.GetReference();
			class'XComGameState_Ability'.static.LookupShotBreakdown(Unit.GetReference(), Enemy.GetReference(), AbilityRef, Breakdown);
			Text $= AbilityState.GetMyTemplateName() $ ">" $ Enemy.ObjectID $ ":" $ Breakdown.FinalHitChance $ "/" $ Breakdown.ResultTable[eHit_Crit] $ ",";
		}
	}
	return Text;
}

//---------------------------------------------------------------------------------------
// Host: the enemy's turn
//---------------------------------------------------------------------------------------

function TurnTick(XComTacticalController PC, float Waited)
{
	switch (TurnStep)
	{
	case 0:
		if (!AtRest() && Waited < 30)
			return;
		Overwatch();
		Order.Verb = "endturn";
		Order.NumFrames = `XCOMHISTORY.GetNumGameStates();
		SendOrder();
		TurnStep = 1;
		UseFrame = class'UR_TurnSync'.static.FindTurnBegin(-1, true);
		TurnFrame = `XCOMHISTORY.GetNumGameStates();
		return;
	case 1: // the client is ready: our End turn
		if (class'UR_TurnSync'.static.FindTurnBegin(-1, true) > UseFrame)
		{
			TurnStep = 2; // nobody could act any more: the turn ended by itself, and came back
			return;
		}
		if (class'UR_AutoTest'.static.AllClientsReady() && AtRest())
		{
			PC.PerformEndTurn(ePlayerEndTurnType_PlayerInput);
			TurnStep = 2;
			return;
		}
		break;
	case 2:
		if (class'UR_TurnSync'.static.FindTurnBegin(-1, true) > UseFrame && class'UR_TurnSync'.static.CheckXComTurn() == "" && AtRest())
		{
			TurnStep = 0;
			NumSinceTurn = 0;
			++NumTurns;
			bForTurn = true;
			LogEnemyMoves();
			StartSync(false);
			return;
		}
		break;
	}
	if (Waited < TURN_TIMEOUT)
		return;
	++NumStuck;
	Test.Fail("mod abilities: STUCK, the turn did not come back " $ int(Waited) $ " s after the end of ours (step " $ TurnStep $ ", " $ class'UR_TurnSync'.static.CheckXComTurn() $ ")");
	GotoHostStep(9);
}

/// The test's enemies: each part of their moves since our turn ended (a reaction shot interrupts one, then it goes on).
function LogEnemyMoves()
{
	local XComGameStateContext_Ability Context;
	local XComGameState_Unit Unit;
	local string Text;
	local int Frame, Idx;

	for (Frame = TurnFrame; Frame < `XCOMHISTORY.GetNumGameStates(); ++Frame)
	{
		Context = XComGameStateContext_Ability(`XCOMHISTORY.GetGameStateFromHistory(Frame).GetContext());
		if (Context == none || Context.InputContext.MovementPaths.Length == 0)
			continue;
		for (Idx = 0; Idx < 3; ++Idx)
		{
			if (EnemyIDs[Idx] != Context.InputContext.SourceObject.ObjectID)
				continue;
			Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(EnemyIDs[Idx],, Frame));
			Text $= " | " $ Frame $ ": " $ EnemyIDs[Idx] $ " " $ Context.InterruptionStatus $ " " $ Context.InterruptionHistoryIndex $ ">" $ Context.ResumeHistoryIndex
				$ " at " $ Unit.TileLocation.X $ "," $ Unit.TileLocation.Y;
		}
	}
	Test.Info("mod abilities: enemy turn " $ NumTurns $ ", moves:" $ Text);
}

/// Our soldiers on overwatch, on either game.
static function Overwatch()
{
	local array<XComGameState_Unit> Units;
	local XComGameState_Unit Unit;

	class'UR_NetSpike'.static.GetXComUnits(Units);
	foreach Units(Unit)
	{
		if (class'UR_Ownership'.static.IsLocallyControlled(Unit.ObjectID))
			class'XComGameStateContext_Ability'.static.ActivateAbilityByTemplateName(Unit.GetReference(), 'Overwatch', Unit.GetReference());
	}
}

//---------------------------------------------------------------------------------------
// Host: the report
//---------------------------------------------------------------------------------------

static function bool Counterattacks(int UnitID)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	return Unit.HasSoldierAbility('Combatives') || Unit.HasSoldierAbility('Brawler');
}

/// -ModEnemies: what an alien ruler's reaction to the ability just used depends on (X2AbilityTrigger_DLC_Day60OnAbilityActivated).
function LogRuler()
{
	local XComGameState_Unit Ruler, Before, After;
	local XComGameState_Ability AbilityState;
	local GameRulesCache_VisibilityInfo VisInfo;
	local StateObjectReference Ref;
	local int Idx;

	for (Idx = 0; Idx < 2; ++Idx)
	{
		Ruler = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(EnemyIDs[Idx]));
		if (Ruler == none)
			continue;
		Ref = Ruler.FindAbility('AlienRulerActionSystem');
		if (Ref.ObjectID == 0)
			continue;
		AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		Before = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Tested[Current].UnitID,, UseFrame));
		After = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Tested[Current].UnitID));
		`TACTICALRULES.VisibilityMgr.GetVisibilityInfo(Ruler.ObjectID, Tested[Current].UnitID, VisInfo);
		Test.Info("mod abilities: ruler " $ Ruler.ObjectID $ " alive=" $ Ruler.IsAlive() $ " unrevealed=" $ Ruler.IsUnrevealedAI() $ " (before " $ Ruler.IsUnrevealedAI(UseFrame)
			$ ") scampered=" $ Ruler.GetGroupMembership().bProcessedScamper $ " sighted=" $ Ruler.GetGroupMembership().EverSightedByEnemy $ " alert=" $ Ruler.GetCurrentStat(eStat_AlertLevel)
			$ " reaction=" $ AbilityState.CanActivateAbility(Ruler) $ " sees=" $ VisInfo.bVisibleGameplay $ " | soldier: points " $ Before.ActionPoints.Length $ " -> " $ After.ActionPoints.Length
			$ ", concealed=" $ After.IsConcealed() $ ", off=" $ `CHEATMGR.bAbilitiesDoNotTriggerAlienRulerAction);
	}
}

/// -ModEnemies: what these enemies did, during our turns (an alien ruler reacts to each action, #28) and in all.
function ReportEnemyActions()
{
	local XComGameStateContext_Ability Context;
	local XComGameStateContext_TacticalGameRule Rule;
	local XComGameState_Unit Unit;
	local XComGameState_Player Player;
	local XComGameState_BaseObject OldState;
	local string Actions;
	local int Frame, NumOurTurn, NumOther, NumReactions;
	local bool bOurTurn;

	bOurTurn = true;
	for (Frame = FirstFrame; Frame < `XCOMHISTORY.GetNumGameStates(); ++Frame)
	{
		Rule = XComGameStateContext_TacticalGameRule(`XCOMHISTORY.GetGameStateFromHistory(Frame).GetContext());
		if (Rule != none && Rule.GameRuleType == eGameRule_PlayerTurnBegin)
		{
			Player = XComGameState_Player(`XCOMHISTORY.GetGameStateForObjectID(Rule.PlayerRef.ObjectID));
			bOurTurn = Player != none && Player.GetTeam() == eTeam_XCom;
		}
		Context = XComGameStateContext_Ability(`XCOMHISTORY.GetGameStateFromHistory(Frame).GetContext());
		if (Context == none)
			continue;
		OldState = `XCOMHISTORY.GetGameStateForObjectID(Context.InputContext.SourceObject.ObjectID);
		Unit = XComGameState_Unit(OldState);
		if (Unit == none || EnemyNames.Find(Unit.GetMyTemplateName()) == INDEX_NONE)
			continue;
		if (!bOurTurn)
		{
			++NumOther;
			continue;
		}
		++NumOurTurn;
		if (Context.InputContext.AbilityTemplateName == 'AlienRulerActionSystem')
			++NumReactions;
		if (Len(Actions) < 1200 && Context.InterruptionStatus != eInterruptionStatus_Interrupt)
			Actions $= " " $ Context.InputContext.AbilityTemplateName;
	}
	Test.Info("mod abilities: actions of " $ Test.ModEnemies $ ": " $ NumOurTurn $ " during our turns, " $ NumOther $ " during the others';" $ Actions);
	if (InStr(Test.ModEnemies, "King") >= 0 || InStr(Test.ModEnemies, "Queen") >= 0)
		Test.Check(NumReactions > 0, "mod abilities: the alien ruler reacted " $ NumReactions $ " time(s) to our actions, during our turns");
}

function Report()
{
	local XComGameStateContext_Ability Context;
	local array<string> Names;
	local array<int> Counts;
	local XComGameState_Unit Source;
	local string Label;
	local int Idx, Found;

	if (Test.ModEnemies != "")
		ReportEnemyActions();
	// Every ability of the mod that ran, by whom: the ones that start by themselves, the enemies'
	for (Idx = FirstFrame; Idx < `XCOMHISTORY.GetNumGameStates(); ++Idx)
	{
		Context = XComGameStateContext_Ability(`XCOMHISTORY.GetGameStateFromHistory(Idx).GetContext());
		if (Context == none || !IsFromMod(FindAbility(Context.InputContext.AbilityTemplateName)))
			continue;
		Source = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Context.InputContext.SourceObject.ObjectID));
		Label = string(Context.InputContext.AbilityTemplateName);
		if (Source == none || SoldierIDs.Find(Source.ObjectID) == INDEX_NONE)
			Label = "enemy " $ Label;
		Found = Names.Find(Label);
		if (Found == INDEX_NONE)
		{
			Found = Names.Length;
			Names.AddItem(Label);
			Counts.AddItem(0);
		}
		++Counts[Found];
	}
	for (Idx = 0; Idx < Tested.Length; ++Idx)
	{
		Found = Names.Find(string(Tested[Idx].TemplateName));
		if (Tested[Idx].Kind == eKind_Used)
			Label = "client: " $ (Tested[Idx].Verdict[1] == "" ? "not tried: the test ended before" : Tested[Idx].Verdict[1]) $ " | host: "
				$ (Tested[Idx].Verdict[0] == "" ? "not tried: the test ended before" : Tested[Idx].Verdict[0]);
		else if (Tested[Idx].Kind == eKind_Passive)
			Label = "passive: the soldiers' effects and hit chances compared after each ability";
		else
			Label = Found == INDEX_NONE ? "starts by itself: its occasion never came" : "started by itself " $ Counts[Found] $ " time(s), both games compared after";
		class'UR_Log'.static.Add("AUTOTEST ABILITY " $ Tested[Idx].Label $ " | " $ Tested[Idx].Owner $ " | " $ Label);
	}
	for (Idx = 0; Idx < Names.Length; ++Idx)
	{
		if (Left(Names[Idx], 6) == "enemy ")
			class'UR_Log'.static.Add("AUTOTEST ABILITY " $ Mid(Names[Idx], 6) $ " | the mod's, used by an enemy " $ Counts[Idx] $ " time(s)");
	}
	for (Idx = 0; Idx < NotTested.Length; ++Idx)
		class'UR_Log'.static.Add("AUTOTEST ABILITY (not tested) " $ NotTested[Idx]);
	Test.Check(NumDifferent == 0 && NumStuck == 0 && NumRefused == 0 && (NumWorked > 0 || (Test.EnemyTurns > 0 && NumTurns >= Test.EnemyTurns)), "mod abilities: " $ NumWorked $ " uses the same on both games, " $ NumDifferent $ " different, "
		$ NumRefused $ " refused, " $ NumStuck $ " stuck, " $ NumTurns $ " enemy turn(s)");
}

//---------------------------------------------------------------------------------------
// Orders
//---------------------------------------------------------------------------------------

function SendOrder()
{
	local array<byte> Params;

	class'UR_Players'.static.AddString(Order.Verb, Params);
	class'UR_Players'.static.AddInt(Order.NumFrames, Params);
	class'UR_Players'.static.AddInt(Order.AbilityID, Params);
	class'UR_Players'.static.AddInt(Order.TargetID, Params);
	class'UR_Players'.static.AddInt(Order.UnitID, Params);
	class'UR_Players'.static.AddInt(int(Order.Location.X), Params);
	class'UR_Players'.static.AddInt(int(Order.Location.Y), Params);
	class'UR_Players'.static.AddInt(int(Order.Location.Z), Params);
	class'UR_Players'.static.SendToSlot(1, CMD_ORDER, Params);
}

/// Client.
function OnOrder(array<byte> Params)
{
	Order.Verb = class'UR_Players'.static.GetString(Params);
	Order.NumFrames = class'UR_Players'.static.GetInt(Params);
	Order.AbilityID = class'UR_Players'.static.GetInt(Params);
	Order.TargetID = class'UR_Players'.static.GetInt(Params);
	Order.UnitID = class'UR_Players'.static.GetInt(Params);
	Order.Location.X = class'UR_Players'.static.GetInt(Params);
	Order.Location.Y = class'UR_Players'.static.GetInt(Params);
	Order.Location.Z = class'UR_Players'.static.GetInt(Params);
	bOrder = true;
	StepTime = Test.Elapsed;
	RestSince = 0;
}

/// Host: "line …", "lines done", "used …".
function OnAnswer(array<byte> Params)
{
	local string Text;

	Text = class'UR_Players'.static.GetString(Params);
	if (Left(Text, 5) == "part ")
		ClientPart $= Mid(Text, 5);
	else if (Left(Text, 5) == "line ")
	{
		ClientLines.AddItem(ClientPart $ Mid(Text, 5));
		ClientPart = "";
	}
	else if (Text == "lines done")
		bClientLinesDone = true;
	else if (Left(Text, 5) == "used ")
	{
		ClientHow = Mid(Text, 5);
		bClientHow = true;
	}
}

static function Answer(string Text)
{
	local array<byte> Params;

	class'UR_Players'.static.AddString(Text, Params);
	class'UR_Players'.static.SendToHost(CMD_ANSWER, Params);
}

function ClientTick(XComTacticalController PC)
{
	local array<string> Lines;
	local int Idx;

	Test.CloseHelpWindow(PC.Pres);
	if (Answers.Length > 0)
	{
		Answer(Answers[0]);
		Answers.Remove(0, 1);
		return;
	}
	if (UseStep > 0)
	{
		UseTick(PC);
		if (UseStep == 0)
			Answer("used " $ How);
		return;
	}
	if (!bOrder)
		return;
	if (Order.Verb == "end")
	{
		bOrder = false;
		Test.Finish();
		return;
	}
	// (the host's changes first, played here too)
	if (`XCOMHISTORY.GetNumGameStates() < Order.NumFrames || !AtRest())
		return;
	bOrder = false;
	if (Order.Verb == "use")
		StartUse();
	else if (Order.Verb == "endturn")
	{
		Overwatch();
		PC.PerformEndTurn(ePlayerEndTurnType_PlayerInput);
	}
	else if (Order.Verb == "describe")
	{
		Describe(Order.UnitID, Lines);
		// (in pieces, one per tick: a message longer than a network bunch closes the connection)
		for (Idx = 0; Idx < Lines.Length; ++Idx)
		{
			while (Len(Lines[Idx]) > ANSWER_LENGTH)
			{
				Answers.AddItem("part " $ Left(Lines[Idx], ANSWER_LENGTH));
				Lines[Idx] = Mid(Lines[Idx], ANSWER_LENGTH);
			}
			Answers.AddItem("line " $ Lines[Idx]);
		}
		Answers.AddItem("lines done");
	}
}

//---------------------------------------------------------------------------------------
// An ability used as a player does, on either game
//---------------------------------------------------------------------------------------

function StartUse()
{
	UseStep = 1;
	bUseConfirmed = false;
	UseTime = Test.Elapsed;
	UseStart = `XCOMHISTORY.GetCurrentHistoryIndex();
	UseResults = GetSpike().NumActionResults;
	How = "";
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}

/// Our click had its effect: the host's answer here, the ability itself on the host.
function bool IsUseSeen()
{
	if (GetSpike().bHostingServer)
		return IsAbilitySince(Order.AbilityID, UseStart);
	return GetSpike().NumActionResults > UseResults;
}

function GotoUseStep(int NewStep)
{
	UseStep = NewStep;
	UseTime = Test.Elapsed;
}

/// UseStep 0 when it is over, How says what happened.
function UseTick(XComTacticalController PC)
{
	local UITacticalHUD HUD;
	local XComGameState_Unit Unit;
	local AvailableAction Action;
	local array<vector> Locations;
	local float Waited;
	local int Index, TargetIndex;

	Waited = Test.Elapsed - UseTime;
	HUD = `PRES.GetTacticalHUD();
	if (UseStep > 1 && IsUseSeen())
	{
		if (!GetSpike().bHostingServer && Left(GetSpike().LastActionResult, 2) != "OK")
			How = GetSpike().LastActionResult $ ", " $ How;
		UseStep = 0;
		return;
	}
	switch (UseStep)
	{
	case 1:
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Order.UnitID));
		if (PC.ControllingUnit.ObjectID != Order.UnitID)
			PC.Visualizer_SelectUnit(Unit);
		GotoUseStep(2);
		return;
	case 2: // its button
		if (Waited < 0.8)
			return;
		Index = FindButton(HUD);
		if (Index < 0)
		{
			How = "sent without a button: none in the bar";
			GotoUseStep(4);
			return;
		}
		How = "with its button";
		HUD.m_kAbilityHUD.DirectConfirmAbility(Index);
		GotoUseStep(3);
		return;
	case 3: // its target, then the button again
		if (Waited < 1.5)
			return;
		if (Waited < 14) // (a client's action comes back with the host's changes: several seconds with such soldiers)
		{
			if (bUseConfirmed)
				return;
			bUseConfirmed = true;
			FindAction(Order.UnitID, Order.AbilityID, Action);
			TargetIndex = FindTarget(Action);
			if (Order.TargetID > 0 && TargetIndex >= 0 && HUD.GetTargetingMethod() != none)
				HUD.GetTargetingMethod().DirectSetTarget(TargetIndex);
			if (Order.Location.X != 0)
				XCom3DCursor(PC.Pawn).CursorSetLocation(Order.Location);
			Index = FindButton(HUD);
			if (Index >= 0)
				HUD.m_kAbilityHUD.DirectConfirmAbility(Index);
			return;
		}
		// (the mouse over the window aims elsewhere, a friendly fire question…)
		class'UR_AutoTest'.static.CancelOpenDialog(PC);
		if (HUD.m_isMenuRaised)
			HUD.CancelTargetingAction();
		How = "sent without its button: no effect with it";
		GotoUseStep(4);
		return;
	case 4: // as the button does once the target is chosen
		if (Waited < 0.5)
			return;
		if (!FindAction(Order.UnitID, Order.AbilityID, Action) || Action.AvailableCode != 'AA_Success')
		{
			How = "refused here: " $ (Action.AvailableCode == '' ? "not among its actions" : string(Action.AvailableCode)) $ FreshCheck() $ ", " $ How;
			UseStep = 0;
			return;
		}
		if (Order.Location.X != 0)
			Locations.AddItem(Order.Location);
		class'XComGameStateContext_Ability'.static.ActivateAbility(Action, FindTarget(Action), Locations);
		GotoUseStep(5);
		return;
	case 5:
		if (Waited < 10)
			return;
		How = "nothing happened, " $ How;
		UseStep = 0;
		return;
	}
}

/// What the game says without its cache (kept until the history moves: computed before the sight lines, it stays wrong).
function string FreshCheck()
{
	local XComGameState_Ability AbilityState;
	local array<StateObjectReference> Seen;
	local AvailableAction Fresh;

	AbilityState = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Order.AbilityID));
	if (AbilityState == none)
		return " (unknown here)";
	Fresh.AbilityObjectRef = AbilityState.GetReference();
	AbilityState.UpdateAbilityAvailability(Fresh);
	class'X2TacticalVisibilityHelpers'.static.GetAllVisibleEnemyUnitsForUnit(Order.UnitID, Seen);
	return " (checked again now: " $ Fresh.AvailableCode $ ", " $ Fresh.AvailableTargets.Length $ " target(s), " $ Seen.Length $ " enemies seen)";
}

function int FindButton(UITacticalHUD HUD)
{
	local int Idx;

	if (HUD == none || HUD.m_kAbilityHUD == none)
		return -1;
	for (Idx = 0; Idx < HUD.m_kAbilityHUD.m_arrAbilities.Length; ++Idx)
	{
		if (HUD.m_kAbilityHUD.m_arrAbilities[Idx].AbilityObjectRef.ObjectID == Order.AbilityID)
			return Idx;
	}
	return -1;
}

function int FindTarget(AvailableAction Action)
{
	local int Idx;

	for (Idx = 0; Idx < Action.AvailableTargets.Length; ++Idx)
	{
		if (Action.AvailableTargets[Idx].PrimaryTarget.ObjectID == Order.TargetID)
			return Idx;
	}
	return Action.AvailableTargets.Length > 0 ? 0 : -1;
}

defaultproperties
{
}
