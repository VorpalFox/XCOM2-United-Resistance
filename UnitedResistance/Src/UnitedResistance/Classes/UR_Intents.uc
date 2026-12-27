//---------------------------------------------------------------------------------------
//  FILE:    UR_Intents.uc
//  PURPOSE: 3.0 (#12): a client on the host's Avenger acts on the campaign by intents, not by game states.
//
//           Its own soldiers go as game states (UR_StrategyChanges): nobody else touches them. The campaign does not
//           work this way: everything goes through the Avenger HQ object, which the host and the geoscape's time change
//           all the time, so a state built on the client would almost always be refused as stale. Instead the client
//           sends what it wants ("start research X"); the host checks that it is possible now and runs it with the
//           game's own functions (the ones the game's screens call), so the game's rules, costs, events and narration
//           apply as they are. Everybody gets the result with the next partial history.
//
//           An intent: a category (a family of actions, the unit of the host's rights), a verb, an object (ObjectID)
//           and a free string (for later categories). The host answers the sender (CMD_INTENT_RESULT: accepted, or a
//           reason key shown in the player's language) and tells every player what happened (CMD_INTENT_NOTICE, the
//           game's own banner, UIEventNotices).
//
//           Rights: a host setting per category (UR_UIIntentRights, from the RIGHTS button of the main menu's co-op box
//           while hosting), kept in UR_Settings.IntentRights; everything allowed by default. Where the game replaces
//           the current project with other calls (research, Shadow Chamber), three levels: start and replace, start
//           only (nothing in progress), nothing; elsewhere two. The host sends them with the roster and on every
//           change (CMD_INTENT_RIGHTS); only the screens of the allowed categories become active on a client
//           (UR_StrategyClientListener.IsIntentScreen), and the host refuses anyway what the rights do not allow.
//
//           Where the client's intent is caught: at the screen's confirmation, the list's OnItemDoubleClicked (its
//           entries' button, double click and Enter; where the level 3 blocking already caught it), not in the
//           client's ruleset. The ruleset only sees the game states the confirmation builds, after the game's code ran
//           on the client: a research started there also completes an instant project and plays its narration
//           locally (XComGameState_HeadquartersXCom.SetNewResearchProject), and its switch submits three states
//           that would have to be guessed back into one action. At the confirmation, nothing of the game ran yet.
//
//           #13: research, the Shadow Chamber (the same screen, UIChooseResearch) and the proving ground
//           (UIChooseProject). One research at a time: the last choice wins (the game pauses the current one), with a
//           notice naming the project it replaced. The proving ground's queue (UIFacility_ProvingGround): moving a
//           project up or down goes with starting one (the same right), cancelling one (refunded) is a right of its own.
//
//           #14: engineering (UIInventory_BuildItems: an item built, the data its template's name) and the black market
//           (UIBlackMarket_Buy: a reward bought; UIBlackMarket_Sell: items sold, the data "item:quantity,..."), the
//           Avenger landed at the open market (its geoscape button opens it on a client).
//
//           #15: facilities: one built in an empty room (UIChooseFacility; object: the room, data: its template), an
//           upgrade (UIChooseUpgrade, instant; object: the facility, data: its template), a construction cancelled (the
//           room's CANCEL on the Avenger's grid, refunded; object: the room). A room's clearing goes with building
//           (UIRoom's EXCAVATE; verb clear), its cancel with a construction's; removing a facility is a right of its own
//           (the grid's REMOVE).
//
//           #16: engineers and scientists in the staff slots of facilities and rooms (the slot's drop-down list; object:
//           the slot, data: the unit, "unit:ghost:ghost's slot:paired unit"). Picking a free one assigns it; picking one
//           busy elsewhere moves it (the game empties its old slot), as does replacing a slot's unit, and emptying a
//           slot unassigns: those are the other right.
//
//           #104: soldiers in the slots that hold them (training center, infirmary, psionics, the guerrilla school, bond
//           training; object: the slot, data "unit:paired unit:choice", the choice: the class to train, or the psionic
//           ability's "rank:branch"). No right: each player puts and takes back its own soldiers, in a free slot; another
//           player's soldier stays where it is (the reason names that player). Bond training of two players' soldiers
//           starts once both players asked for it (the first one waits, UR_SoldierBonds tells them).
//
//           #18: the resistance orders, while the end of the month's window is open on the host (UR_UIStrategyPolicy,
//           shared, blocking: only the host closes it). No right: every player moves the cards (object: the card; assign,
//           data "faction:slot", the faction 0 for the wild card slots; unassign: back to the hand). The last move wins.
//
//           #17: the covert actions (UR_CovertActions): one's own soldiers in the slots of the action one looks at
//           (no right), its optional costs (the spending rights), its launch (a right: allowed or not).
//
//           #105: a soldier recruited (UIRecruitSoldiers, UR_StrategyChanges.TryForwardRecruit; object: the recruit). It belongs to the
//           player who recruited it.
//
//           Spending: on top of its own right, an intent that costs something needs the right of each currency it spends
//           (CheckSpending, from the cost of its template): supplies, intel, materials (alloys, elerium, cores, and the
//           corpses some projects use). What only spends has no right of its own (SpendingCategory): recruiting,
//           engineering, the black market's purchases, a facility's upgrade.
//---------------------------------------------------------------------------------------

class UR_Intents extends Object dependson(UR_NetSpike);

const NOTICE_TITLE_SIZE = 18;    // the notice banner's sentence (the game fits a long one down to about this)
const NOTICE_NAME_SIZE = 30;     // its second line: what the player started
const NOTICE_REPLACED_SIZE = 18; // after it: what it replaced (the line takes no break)
const CMD_INTENT = "UR_Intent";              // C -> H (slot): string category, string verb, int object, string data
const CMD_INTENT_RESULT = "UR_IntentResult"; // H -> C (slot): int accepted (0/1), string category, string reason key, string reason detail, int frame
const CMD_INTENT_NOTICE = "UR_IntentNotice"; // H -> C (all): int player slot, string category, string verb, int object, int replaced object, string detail, int frame
const CMD_INTENT_RIGHTS = "UR_IntentRights"; // H -> C (all): string rights (category:right, comma separated; absent: RIGHT_FULL)

const CAT_RESEARCH = "research";      // the laboratory's research (UIChooseResearch)
const CAT_SHADOW = "shadow";          // the Shadow Chamber's projects (UIChooseResearch, bShadowChamber)
const CAT_PROVING = "provingground";  // the proving ground's projects (UIChooseProject) and their order in its queue
const CAT_PROVING_CANCEL = "provingcancel"; // a proving ground project cancelled (its queue's cancel button, refunded)
const CAT_BUILD = "build";            // engineering: an item built (UIInventory_BuildItems; data: its template)
const CAT_MARKET_BUY = "marketbuy";   // the black market: a reward bought (UIBlackMarket_Buy; object: the reward)
const CAT_MARKET_SELL = "marketsell"; // the black market: items sold (UIBlackMarket_Sell; data: item:quantity,...)
const CAT_FACILITY_BUILD = "facilitybuild";     // a facility built in a room (UIChooseFacility)
const CAT_FACILITY_UPGRADE = "facilityupgrade"; // a facility's upgrade (UIChooseUpgrade)
const CAT_FACILITY_CANCEL = "facilitycancel";   // a facility's construction or a room's clearing cancelled (the grid's CANCEL)
const CAT_FACILITY_REMOVE = "facilityremove";   // a facility removed (the grid's REMOVE; object: the facility)
const CAT_STAFF_ASSIGN = "staffassign"; // a free engineer or scientist put in an empty slot
const CAT_STAFF_MOVE = "staffmove";     // one taken out of a slot: emptied, replaced, or moved from another slot
const CAT_ORDERS = "orders";           // #18: a resistance order played or taken back, the orders' window open (no right)
const CAT_SOLDIER_SLOT = "soldierslot"; // #104: one's own soldier put in a free soldier slot, or taken out (no right)
const CAT_COVERT_SLOT = "covertslot";     // #17: a unit put in a covert action's slot or taken out (UR_CovertActions; no right)
const CAT_COVERT_COST = "covertcost";     // #17: a covert action's optional cost chosen or dropped (data: its index; the spending rights)
const CAT_COVERT_LAUNCH = "covertlaunch"; // #17: a covert action launched (object: the action)
const CAT_RECRUIT = "recruit";          // a soldier recruited, for the player who recruits it (its right: CAT_SPEND_SUPPLIES)
const CAT_SPEND_SUPPLIES = "spendsupplies"; // spending supplies (CheckSpending)
const CAT_SPEND_MATERIALS = "spendmaterials"; // spending alloys, elerium, cores (and corpses)
const CAT_SPEND_INTEL = "spendintel";       // spending intel
const SPENDS_SUPPLIES = 1;  // SpentCurrencies' flags
const SPENDS_MATERIALS = 2;
const SPENDS_INTEL = 4;
const VERB_ASSIGN = "assign";
const VERB_UNASSIGN = "unassign";
const VERB_CLEAR = "clear";           // a room cleared (CAT_FACILITY_BUILD; object: the room)
const VERB_REMOVE = "remove";
const VERB_START = "start";
const VERB_MOVE_UP = "up";            // a queue's project one place up (object: the project)
const VERB_MOVE_DOWN = "down";
const VERB_CANCEL = "cancel";         // a queue's project cancelled (object: the project)
const ALL_CATEGORIES = "research,shadow,provingground,facilitybuild,staffassign,covertlaunch,spendsupplies,spendmaterials,spendintel,marketsell"; // every category with its own right, in the order of the rights window
const RIGHTS_GROUPS = "0,0,0,1,1,1,2,2,2,2"; // the rights window's group of each one: research and development, construction, staff and covert actions, spending
const RIGHT_NONE = 0;   // the players may not
const RIGHT_START = 1;  // the first level: start (research: when nothing is in progress; proving ground: and reorder;
                        // facilities: build and clear; staff: put a free one in an empty slot)
const RIGHT_FULL = 2;   // everything (the default): replace the research, cancel a project or a construction, move staff

// Reason keys (CMD_INTENT_RESULT): each player reads them in its own language (ReasonText).
const REASON_DENIED = "Denied";
const REASON_NOT_ON_AVENGER = "NotOnAvenger";
const REASON_HOST_BUSY = "HostBusy";
const REASON_UNKNOWN = "Unknown";
const REASON_NOT_AVAILABLE = "NotAvailable";
const REASON_CANNOT_AFFORD = "CannotAfford";
const REASON_ALREADY_CURRENT = "AlreadyCurrent";
const REASON_SHADOW_IN_PROGRESS = "ShadowInProgress";
const REASON_NO_FACILITY = "NoFacility";
const REASON_NO_REPLACE = "NoReplace";
const REASON_NOT_AT_MARKET = "NotAtMarket";
const REASON_NO_POWER = "NoPower";
const REASON_ROOM_TAKEN = "RoomTaken";
const REASON_CANNOT_MOVE = "CannotMove";
const REASON_NO_SPEND_SUPPLIES = "NoSpendSupplies";
const REASON_NO_SPEND_INTEL = "NoSpendIntel";
const REASON_NO_SPEND_MATERIALS = "NoSpendMaterials";
const REASON_OTHER_PLAYER = "OtherPlayer"; // #104: another player's soldier (detail: that player)
const PENDING_TIMEOUT = 15.0;              // s: an intent's answer and change awaited at most this long (IsWaitingHost)
const REASON_WAITING = "Waiting";          // #104: bond training kept until the other player asks for it too (not a refusal)

var localized string m_strRefused;          // banner title of a refusal
var localized string m_strCatResearch;      // the rights window's labels, by category
var localized string m_strCatShadow;
var localized string m_strCatProving;
var localized string m_strCatBuild;
var localized string m_strCatMarketBuy;
var localized string m_strCatMarketSell;
var localized string m_strBuilt;            // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strBought;           // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strSold;             // %PLAYER
var localized string m_strSoldAmount;       // %NAME: the supplies received
var localized string m_strReasonNotAtMarket;
var localized string m_strReasonNoPower;
var localized string m_strReasonRoomTaken;
var localized string m_strCatFacilityBuild;
var localized string m_strCatFacilityUpgrade;
var localized string m_strCatFacilityRemove;
var localized string m_strCatStaffAssign;
var localized string m_strCatSpendSupplies;
var localized string m_strCatSpendIntel;
var localized string m_strCatSpendMaterials;
var localized string m_strReasonNoSpendMaterials;
var localized string m_strReasonNoSpendSupplies;
var localized string m_strReasonNoSpendIntel;
var localized string m_strRecruited;          // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strStaffAssigned;      // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strStaffMoved;         // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strStaffUnassigned;    // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strReasonCannotMove;
var localized string m_strSoldierAssigned;    // %PLAYER (the notice's sentence; the soldier goes under it)
var localized string m_strSoldierUnassigned;  // %PLAYER
var localized string m_strReasonOtherPlayer;  // %NAME: the soldier's player
var localized string m_strOrderPlayed;        // %PLAYER (#18)
var localized string m_strOrderRemoved;       // %PLAYER
var localized string m_strCatCovertLaunch;   // #17: the rights window's line
var localized string m_strCovertAssigned;     // %PLAYER (the notice's sentence; the unit goes under it)
var localized string m_strCovertUnassigned;   // %PLAYER
var localized string m_strCovertCostChosen;   // %PLAYER (the action goes under it)
var localized string m_strCovertCostDropped;  // %PLAYER
var localized string m_strCovertLaunched;     // %PLAYER
var localized string m_strWaitingHost;
var localized string m_strSlotTaken;          // a slot's choice screen closed: %PLAYER took the slot meanwhile
var localized string m_strUpgradeTaken;       // a facility's upgrades closed: another player upgraded it meanwhile        // a player's intent while its last one is not back from the host
var localized string m_strOrdersHostCloses;   // a player's resistance orders: only the host closes them
var localized string m_strFacilityRemoved;    // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strRoomClearing;       // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strFacilityBuilt;      // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strFacilityUpgraded;   // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strFacilityCancelled;  // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strRightStart;
var localized string m_strRightNone;
var localized string m_strRightAllowed;     // a category with two levels
var localized string m_strRightAll;         // the last level of the proving ground, facilities, staff: everything
var localized string m_strRightStartProving;  // their first level
var localized string m_strRightStartFacility;
var localized string m_strRightStartStaff;
var localized string m_strReasonNoReplace;
var localized string m_strResearchStarted;  // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strShadowStarted;    // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strProvingStarted;   // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strProvingMoved;     // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strProvingCancelled; // %PLAYER (the notice's sentence; what it is about goes under it)
var localized string m_strReplaces;         // %NAME: the project the new one replaced (third line)
var localized string m_strReasonDenied;
var localized string m_strReasonNotOnAvenger;
var localized string m_strReasonHostBusy;
var localized string m_strReasonUnknown;
var localized string m_strReasonNotAvailable;
var localized string m_strReasonCannotAfford;
var localized string m_strReasonAlreadyCurrent;
var localized string m_strReasonShadowInProgress;
var localized string m_strReasonNoFacility;

//---------------------------------------------------------------------------------------
// Rights (both sides)
//---------------------------------------------------------------------------------------

/// The players' right on this category (RIGHT_NONE, RIGHT_START, RIGHT_FULL): the host reads its setting, a client
/// the host's rights (CMD_INTENT_RIGHTS). A category not listed is RIGHT_FULL (everything allowed by default).
static function int RightOf(string Category)
{
	local array<string> Entries;
	local string Entry;

	ParseStringIntoArray(class'UR_NetSpike'.static.GetRole() == "host" ? class'UR_Settings'.default.IntentRights : GetSpike().HostIntentRights,
		Entries, ",", true);
	foreach Entries(Entry)
	{
		if (Left(Entry, Len(Category) + 1) == (Category $ ":"))
			return Clamp(int(Mid(Entry, Len(Category) + 1)), RIGHT_NONE, RIGHT_FULL);
	}
	return RIGHT_FULL;
}

static function bool IsAllowed(string Category)
{
	switch (Category)
	{
	case CAT_RECRUIT:
		return IsAllowed(CAT_SPEND_SUPPLIES);
	case CAT_MARKET_BUY:
		return IsAllowed(CAT_SPEND_INTEL);
	case CAT_BUILD:
	case CAT_FACILITY_UPGRADE:
		// what it costs decides (CheckSpending)
		return IsAllowed(CAT_SPEND_SUPPLIES) || IsAllowed(CAT_SPEND_MATERIALS);
	// the second level of a category's right
	case CAT_PROVING_CANCEL:
		return RightOf(CAT_PROVING) >= RIGHT_FULL;
	// building and clearing include cancelling them; everything adds removing a facility
	case CAT_FACILITY_CANCEL:
		return RightOf(CAT_FACILITY_BUILD) >= RIGHT_START;
	case CAT_FACILITY_REMOVE:
		return RightOf(CAT_FACILITY_BUILD) >= RIGHT_FULL;
	case CAT_STAFF_MOVE:
		return RightOf(CAT_STAFF_ASSIGN) >= RIGHT_FULL;
	case CAT_SOLDIER_SLOT:
		return true; // one's own soldiers (SoldierSlot)
	case CAT_ORDERS:
		return true; // the shared window of the orders
	case CAT_COVERT_SLOT:
	case CAT_COVERT_COST:
		return true; // one's own soldiers; the costs: the spending rights (CheckSpending)
	}
	return RightOf(Category) >= RIGHT_START;
}

/// A category whose new action may replace the one in progress, with other calls of the game (research and the
/// Shadow Chamber pause the current project).
static function bool HasReplace(string Category)
{
	return Category == CAT_RESEARCH || Category == CAT_SHADOW;
}

/// A category whose right has three levels (nothing, start, everything); the others: allowed or not.
static function bool HasLevels(string Category)
{
	return HasReplace(Category) || Category == CAT_PROVING || Category == CAT_FACILITY_BUILD || Category == CAT_STAFF_ASSIGN;
}

/// The rights window's group of a category (RIGHTS_GROUPS).
static function int GroupOf(string Category)
{
	local array<string> Groups, Categories;
	local int Idx;

	ParseStringIntoArray(RIGHTS_GROUPS, Groups, ",", true);
	Categories = AllCategories();
	Idx = Categories.Find(Category);
	return (Idx != INDEX_NONE && Idx < Groups.Length) ? int(Groups[Idx]) : 0;
}

static function array<string> AllCategories()
{
	local array<string> Categories;

	ParseStringIntoArray(ALL_CATEGORIES, Categories, ",", true);
	return Categories;
}

static function string CategoryLabel(string Category)
{
	switch (Category)
	{
	case CAT_RESEARCH: return default.m_strCatResearch;
	case CAT_SHADOW: return default.m_strCatShadow;
	case CAT_PROVING: return default.m_strCatProving;
	case CAT_BUILD: return default.m_strCatBuild;
	case CAT_MARKET_BUY: return default.m_strCatMarketBuy;
	case CAT_MARKET_SELL: return default.m_strCatMarketSell;
	case CAT_FACILITY_BUILD: return default.m_strCatFacilityBuild;
	case CAT_FACILITY_UPGRADE: return default.m_strCatFacilityUpgrade;
	case CAT_FACILITY_REMOVE: return default.m_strCatFacilityRemove;
	case CAT_STAFF_ASSIGN: return default.m_strCatStaffAssign;
	case CAT_COVERT_LAUNCH: return default.m_strCatCovertLaunch;
	case CAT_SPEND_SUPPLIES: return default.m_strCatSpendSupplies;
	case CAT_SPEND_INTEL: return default.m_strCatSpendIntel;
	case CAT_SPEND_MATERIALS: return default.m_strCatSpendMaterials;
	}
	return Category;
}

static function string RightLabel(string Category, int Right)
{
	if (Right <= RIGHT_NONE)
		return default.m_strRightNone;
	if (!HasLevels(Category))
		return default.m_strRightAllowed;
	if (Right >= RIGHT_FULL)
		return default.m_strRightAll; // ("all" on every line, the replacing one included: playtest of 2026-12-14)
	switch (Category)
	{
	case CAT_PROVING: return default.m_strRightStartProving;
	case CAT_FACILITY_BUILD: return default.m_strRightStartFacility;
	case CAT_STAFF_ASSIGN: return default.m_strRightStartStaff;
	}
	return default.m_strRightStart;
}

/// Host: the right of a category (UR_UIIntentRights): kept in the settings, and the players told at once.
static function SetRight(string Category, int Right)
{
	local array<string> Entries, Kept;
	local string Entry, Text;
	local int Idx;

	if (RightOf(Category) == Right)
		return;
	ParseStringIntoArray(class'UR_Settings'.default.IntentRights, Entries, ",", true);
	foreach Entries(Entry)
	{
		if (Left(Entry, Len(Category) + 1) != (Category $ ":"))
			Kept.AddItem(Entry);
	}
	if (Right != RIGHT_FULL)
		Kept.AddItem(Category $ ":" $ Right);
	for (Idx = 0; Idx < Kept.Length; ++Idx)
		Text $= (Idx == 0 ? "" : ",") $ Kept[Idx];
	class'UR_Settings'.static.SetIntentRights(Text);
	class'UR_Log'.static.Add("Intents: the players' right on " $ Category $ " now " $ Right $ " ('" $ Text $ "')");
	if (class'UR_NetSpike'.static.GetRole() == "host")
		SendRights();
}

/// Host: its rights to every player (with the roster: on every arrival and change of the players; and at each change).
static function SendRights()
{
	local array<byte> Params;

	class'UR_Players'.static.AddString(class'UR_Settings'.default.IntentRights, Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_INTENT_RIGHTS, Params);
}

static function ReceiveRights(array<byte> Params)
{
	local string Rights;

	Rights = class'UR_Players'.static.GetString(Params);
	if (Rights != GetSpike().HostIntentRights)
		class'UR_Log'.static.Add("Intents: the host's rights now '" $ Rights $ "'");
	GetSpike().HostIntentRights = Rights;
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

static function bool Send(string Category, string Verb, int ObjectID, optional string Data)
{
	local array<byte> Params;

	// One at a time: the screen shows the last one's change once the host's history brings it (playtest of 2026-12-14)
	if (IsWaitingHost())
	{
		class'UR_Log'.static.Add("Intents: " $ Category $ " " $ Verb $ " " $ DescribeObject(ObjectID) $ " not sent, the last one not back from the host yet");
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		Banner(default.m_strWaitingHost, "", eUIState_Warning);
		return false;
	}
	GetSpike().PendingIntentFrame = -1;
	GetSpike().PendingIntentTime = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	class'UR_Log'.static.Add("Intents: " $ Category $ " " $ Verb $ " " $ DescribeObject(ObjectID) $ (Data != "" ? " (" $ Data $ ")" : "") $ ", sent to the host");
	class'UR_Players'.static.AddString(Category, Params);
	class'UR_Players'.static.AddString(Verb, Params);
	class'UR_Players'.static.AddInt(ObjectID, Params);
	class'UR_Players'.static.AddString(Data, Params);
	class'UR_Players'.static.SendToHost(CMD_INTENT, Params);
	++GetSpike().NumIntentsSent;
	return true;
}

/// Client: our last intent not back yet: no answer, or its change not in our history (at most PENDING_TIMEOUT).
static function bool IsWaitingHost()
{
	local UR_NetSpike Spike;

	Spike = GetSpike();
	if (Spike == none || Spike.PendingIntentTime <= 0)
		return false;
	if (class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - Spike.PendingIntentTime > PENDING_TIMEOUT
		|| (Spike.PendingIntentFrame >= 0 && `XCOMHISTORY.GetNumGameStates() >= Spike.PendingIntentFrame))
		Spike.PendingIntentTime = 0;
	return Spike.PendingIntentTime > 0;
}

/// Client, every frame on the Avenger: the notices whose change came with the host's history shown, our intent's wait over.
static function ClientTick(UR_NetSpike Spike)
{
	local UR_NetSpike.UR_HeldNotice Held;
	local float Now;
	local int Idx;

	IsWaitingHost();
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	for (Idx = 0; Idx < Spike.HeldNotices.Length; ++Idx)
	{
		Held = Spike.HeldNotices[Idx];
		if (`XCOMHISTORY.GetNumGameStates() < Held.Frame && Now - Held.Time <= PENDING_TIMEOUT)
			continue;
		Spike.HeldNotices.Remove(Idx, 1);
		--Idx;
		CountNotice(Held.Slot);
		ShowNotice(Held.Slot, Held.Category, Held.Verb, Held.ObjectID, Held.ReplacedID, Held.Detail);
	}
}

/// Client: the host's answer. A refusal shows why, in the game's banner.
static function ReceiveResult(array<byte> Params)
{
	local int Accepted;
	local string Category, ReasonKey, Detail;

	Accepted = class'UR_Players'.static.GetInt(Params);
	Category = class'UR_Players'.static.GetString(Params);
	ReasonKey = class'UR_Players'.static.GetString(Params);
	Detail = class'UR_Players'.static.GetString(Params);
	GetSpike().PendingIntentFrame = class'UR_Players'.static.GetInt(Params);
	if (Accepted != 0)
	{
		++GetSpike().NumIntentsAccepted;
		class'UR_Log'.static.Add("Intents: the host ran our " $ Category $ " intent");
		return;
	}
	++GetSpike().NumIntentsRefused;
	GetSpike().PendingIntentTime = 0;
	GetSpike().LastIntentRefusal = ReasonKey;
	class'UR_Log'.static.Add("Intents: the host refused our " $ Category $ " intent: " $ ReasonKey $ (Detail != "" ? " (" $ Detail $ ")" : ""));
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
	Banner(default.m_strRefused, ReasonText(ReasonKey, Detail), eUIState_Bad);
}

/// Every player: what another player did (the host too, for the clients' intents).
static function ReceiveNotice(array<byte> Params)
{
	local UR_NetSpike.UR_HeldNotice Held;
	local int Slot, ObjectID, ReplacedID, Frame;
	local string Category, Verb, Detail;

	Slot = class'UR_Players'.static.GetInt(Params);
	Category = class'UR_Players'.static.GetString(Params);
	Verb = class'UR_Players'.static.GetString(Params);
	ObjectID = class'UR_Players'.static.GetInt(Params);
	ReplacedID = class'UR_Players'.static.GetInt(Params);
	Detail = class'UR_Players'.static.GetString(Params);
	Frame = class'UR_Players'.static.GetInt(Params);
	// shown with the change: the notice comes at once, the host's history seconds later (playtest of 2026-12-14)
	if (`XCOMHISTORY.GetNumGameStates() < Frame)
	{
		Held.Slot = Slot;
		Held.Category = Category;
		Held.Verb = Verb;
		Held.ObjectID = ObjectID;
		Held.ReplacedID = ReplacedID;
		Held.Detail = Detail;
		Held.Frame = Frame;
		Held.Time = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
		GetSpike().HeldNotices.AddItem(Held);
		return;
	}
	CountNotice(Slot);
	ShowNotice(Slot, Category, Verb, ObjectID, ReplacedID, Detail);
}

static function CountNotice(int Slot)
{
	++GetSpike().NumIntentNotices;
	if (Slot == class'UR_Players'.const.HOST_SLOT)
		++GetSpike().NumHostNotices;
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host: a player's intent. Checked, run with the game's functions, answered; the notice goes to everybody.
static function OnIntent(int Slot, array<byte> Params)
{
	local string Category, Verb, Data, Reason, Detail;
	local int ObjectID, ReplacedID;

	Category = class'UR_Players'.static.GetString(Params);
	Verb = class'UR_Players'.static.GetString(Params);
	ObjectID = class'UR_Players'.static.GetInt(Params);
	Data = class'UR_Players'.static.GetString(Params);
	// (what the host did itself since its last frame: told before this intent's changes)
	GetSpike().GetHostNotices().Flush();
	if (!IsAllowed(Category))
		Reason = REASON_DENIED;
	else if (class'UR_Players'.static.GetState(Slot) != class'UR_Players'.const.STATE_AVENGER)
		Reason = REASON_NOT_ON_AVENGER;
	else if (`TACTICALRULES != none || `XCOMGAME.GameRuleset == none || `HQPRES == none)
		Reason = REASON_HOST_BUSY;
	else if (CheckSpending(Category, Verb, ObjectID, Data) != "")
		Reason = CheckSpending(Category, Verb, ObjectID, Data);
	else if (Category == CAT_RECRUIT && Verb == VERB_START)
		Reason = Recruit(Slot, ObjectID, Detail);
	else if (Category == CAT_SOLDIER_SLOT)
		Reason = SoldierSlot(Slot, Verb, ObjectID, Data, Detail);
	else if (Category == CAT_ORDERS)
		Reason = Orders(Verb, ObjectID, Data, Detail);
	else if (Category == CAT_COVERT_SLOT || Category == CAT_COVERT_COST || Category == CAT_COVERT_LAUNCH)
		Reason = class'UR_CovertActions'.static.Run(Slot, Category, Verb, ObjectID, Data, Detail);
	else
		Reason = Run(Category, Verb, ObjectID, Data, ReplacedID, Detail);
	if (Reason == REASON_WAITING)
	{
		class'UR_Log'.static.Add("Intents: " $ Category $ " " $ Verb $ " by the " $ class'UR_Players'.static.SlotName(Slot) $ " kept, the other player's awaited");
		SendResult(Slot, true, Category, "", "");
		return;
	}
	if (Reason != "")
	{
		++GetSpike().NumIntentsRefused;
		class'UR_Log'.static.Add("Intents: " $ Category $ " " $ Verb $ " " $ DescribeObject(ObjectID) $ " by the " $ class'UR_Players'.static.SlotName(Slot)
			$ " refused: " $ Reason $ (Detail != "" ? " (" $ Detail $ ")" : ""));
		SendResult(Slot, false, Category, Reason, Detail);
		GetSpike().GetHostNotices().Refresh();
		return;
	}
	++GetSpike().NumIntentsApplied;
	GetSpike().LastIntentObjectID = ObjectID;
	class'UR_Log'.static.Add("Intents: " $ Category $ " " $ Verb $ " " $ DescribeObject(ObjectID) $ " by the " $ class'UR_Players'.static.SlotName(Slot)
		$ " done" $ (ReplacedID > 0 ? ", replaces " $ DescribeObject(ReplacedID) : ""));
	class'UR_StrategyClientListener'.static.RefreshOpenScreens();
	SendResult(Slot, true, Category, "", "");
	SendNotice(Slot, Category, Verb, ObjectID, ReplacedID, Detail);
	GetSpike().GetHostNotices().Refresh();
}

/// Host: what it did itself, to the players only (UR_HostNotices).
static function SendHostNotice(string Category, string Verb, int ObjectID, int ReplacedID, string Detail)
{
	local array<byte> Params;

	++GetSpike().NumHostNoticesSent;
	class'UR_Log'.static.Add("Intents: the host's own " $ Category $ " " $ Verb $ " " $ DescribeObject(ObjectID) $ (Detail != "" ? " (" $ Detail $ ")" : "") $ ", told to the players");
	class'UR_Players'.static.AddInt(class'UR_Players'.const.HOST_SLOT, Params);
	class'UR_Players'.static.AddString(Category, Params);
	class'UR_Players'.static.AddString(Verb, Params);
	class'UR_Players'.static.AddInt(ObjectID, Params);
	class'UR_Players'.static.AddInt(ReplacedID, Params);
	class'UR_Players'.static.AddString(Detail, Params);
	class'UR_Players'.static.AddInt(`XCOMHISTORY.GetNumGameStates(), Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_INTENT_NOTICE, Params);
}

/// Host: runs the intent; "" if done, else the reason key (Detail: what the player should know, e.g. the project).
/// ObjectID: what the notice names (a queue's project: its tech, the project may be gone).
static function string Run(string Category, string Verb, out int ObjectID, string Data, out int ReplacedID, out string Detail)
{
	if (Category == CAT_PROVING && (Verb == VERB_MOVE_UP || Verb == VERB_MOVE_DOWN))
		return MoveProvingGround(ObjectID, Verb == VERB_MOVE_UP, Detail);
	if (Category == CAT_PROVING_CANCEL && Verb == VERB_CANCEL)
		return CancelProvingGround(ObjectID, Detail);
	if (Category == CAT_FACILITY_CANCEL && Verb == VERB_CANCEL)
		return CancelFacility(ObjectID, Detail);
	if (Category == CAT_FACILITY_BUILD && Verb == VERB_CLEAR)
		return ClearRoom(ObjectID, Detail);
	if (Category == CAT_FACILITY_REMOVE && Verb == VERB_REMOVE)
		return RemoveFacility(ObjectID, Detail);
	if ((Category == CAT_STAFF_ASSIGN || Category == CAT_STAFF_MOVE) && (Verb == VERB_ASSIGN || Verb == VERB_UNASSIGN))
		return Staff(Verb, ObjectID, Data, Detail);
	if (Verb != VERB_START)
		return REASON_UNKNOWN;
	switch (Category)
	{
	case CAT_BUILD:
		return BuildItem(Data, ObjectID, Detail);
	case CAT_MARKET_BUY:
		return BuyFromMarket(ObjectID, Detail);
	case CAT_MARKET_SELL:
		ObjectID = 0;
		return SellToMarket(Data, Detail);
	case CAT_FACILITY_BUILD:
		return BuildFacility(ObjectID, Data, Detail);
	case CAT_FACILITY_UPGRADE:
		return UpgradeFacility(ObjectID, Data, Detail);
	case CAT_RESEARCH:
		return StartResearch(false, ObjectID, ReplacedID, Detail);
	case CAT_SHADOW:
		return StartResearch(true, ObjectID, ReplacedID, Detail);
	case CAT_PROVING:
		return StartProvingGround(ObjectID, Detail);
	}
	return REASON_UNKNOWN;
}

/// Host: a research (or Shadow Chamber project) started as the research screen does it (UIChooseResearch.OnTechTableOption
/// and its confirmation callbacks, without their dialog: the player confirmed on its own screen). The current project,
/// if any, is paused: the last choice wins.
static function string StartResearch(bool bShadow, int TechID, out int ReplacedID, out string Detail)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Tech TechState, CurrentTech;
	local X2TechTemplate Template;
	local XComGameState NewGameState;
	local array<StateObjectReference> Available;

	History = `XCOMHISTORY;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	TechState = XComGameState_Tech(History.GetGameStateForObjectID(TechID));
	if (TechState == none)
		return REASON_UNKNOWN;
	Template = TechState.GetMyTemplate();
	Detail = TechState.GetDisplayName();
	if (Template.bShadowProject != bShadow || Template.bProvingGround)
		return REASON_NOT_AVAILABLE;
	if (bShadow && !XComHQ.HasFacilityByName('ShadowChamber'))
		return REASON_NO_FACILITY;
	// (the game opens no research screen while a Shadow Chamber project runs: XComHQPresentationLayer.UIChooseResearch)
	if (!bShadow && XComHQ.HasActiveShadowProject())
		return REASON_SHADOW_IN_PROGRESS;
	CurrentTech = bShadow ? XComHQ.GetCurrentShadowTech() : XComHQ.GetCurrentResearchTech();
	if (CurrentTech != none && CurrentTech.ObjectID == TechID)
		return REASON_ALREADY_CURRENT;
	if (!XComHQ.HasPausedProject(TechState.GetReference()))
	{
		Available = XComHQ.GetAvailableTechsForResearch(bShadow); // (no Find on a function's result)
		if (Available.Find('ObjectID', TechID) == INDEX_NONE)
			return REASON_NOT_AVAILABLE;
		if (!XComHQ.MeetsRequirmentsAndCanAffordCost(Template.Requirements, Template.Cost, XComHQ.ResearchCostScalars, 0.0, Template.AlternateRequirements))
			return REASON_CANNOT_AFFORD;
	}
	ReplacedID = (CurrentTech != none && (bShadow ? XComHQ.HasActiveShadowProject() : XComHQ.HasResearchProject())) ? CurrentTech.ObjectID : 0;
	if (ReplacedID > 0 && RightOf(bShadow ? CAT_SHADOW : CAT_RESEARCH) < RIGHT_FULL)
		return REASON_NO_REPLACE;
	if (bShadow)
	{
		// UIChooseResearch.ConfirmSwitchShadowProjectPopupCallback
		if (XComHQ.HasActiveShadowProject())
		{
			NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Pause Shadow Project");
			XComHQ.PauseShadowProject(NewGameState);
			`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
			XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
			XComHQ.HandlePowerOrStaffingChange();
		}
	}
	else if (XComHQ.HasResearchProject())
	{
		// UIChooseResearch.ConfirmSwitchResearchPopup, then its callback
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Switch Research Event");
		`XEVENTMGR.TriggerEvent('SwitchFirstResearch', , , NewGameState);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Pause Research Project");
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		XComHQ.PauseResearchProject(NewGameState);
		`XEVENTMGR.TriggerEvent('SwitchResearch', , , NewGameState);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		XComHQ.HandlePowerOrStaffingChange();
	}
	else if ((!TechState.IsInstant() && !Template.bAutopsy) || XComHQ.GetObjectiveStatus('T0_M6_WelcomeToLabsPt2') == eObjectiveState_InProgress)
	{
		// UIChooseResearch.OnTechTableOption, no current research
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Choose Research Event");
		`XEVENTMGR.TriggerEvent('ChooseResearch', TechState, TechState, NewGameState);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	}
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	XComHQ.SetNewResearchProject(TechState.GetReference());
	return "";
}

/// Host: a proving ground project, added to its queue. The game builds it in the screen itself
/// (UIChooseProject.StartNewProvingGroundProject): it runs on a screen of ours that is never shown (UR_UIChooseProject).
static function string StartProvingGround(int TechID, out string Detail)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Tech TechState;
	local X2TechTemplate Template;
	local UR_UIChooseProject Screen;
	local array<StateObjectReference> Available;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	TechState = XComGameState_Tech(`XCOMHISTORY.GetGameStateForObjectID(TechID));
	if (TechState == none)
		return REASON_UNKNOWN;
	Template = TechState.GetMyTemplate();
	Detail = TechState.GetDisplayName();
	if (!XComHQ.HasFacilityByName('ProvingGround'))
		return REASON_NO_FACILITY;
	Available = XComHQ.GetAvailableProvingGroundProjects();
	if (!Template.bProvingGround || Available.Find('ObjectID', TechID) == INDEX_NONE)
		return REASON_NOT_AVAILABLE;
	// (UIChooseProject.OnTechTableOption)
	if (!XComHQ.HasPausedProject(TechState.GetReference())
		&& !XComHQ.MeetsRequirmentsAndCanAffordCost(Template.Requirements, Template.Cost, XComHQ.ProvingGroundCostScalars, XComHQ.ProvingGroundPercentDiscount, Template.AlternateRequirements))
		return REASON_CANNOT_AFFORD;
	Screen = `HQPRES.Spawn(class'UR_UIChooseProject', `HQPRES);
	Screen.StartHidden(TechState.GetReference());
	Screen.Destroy();
	return "";
}

/// Host: a project of the proving ground's queue one place up or down, as its screen does it
/// (UIFacility_ProvingGround.OnUpButtonClicked / OnDownButtonClicked). ObjectID: the project, then its tech.
static function string MoveProvingGround(out int ObjectID, bool bUp, out string Detail)
{
	local XComGameState_FacilityXCom Facility;
	local XComGameState NewGameState;
	local StateObjectReference Moved;
	local int Idx, Other;

	Idx = FindQueuedProject(ObjectID, Facility, Detail);
	if (Facility == none)
		return REASON_NO_FACILITY;
	if (Idx == INDEX_NONE)
		return REASON_NOT_AVAILABLE;
	Other = bUp ? Idx - 1 : Idx + 1;
	if (Other < 0 || Other >= Facility.BuildQueue.Length)
		return REASON_NOT_AVAILABLE;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState(bUp ? "Edit Build Queue: Move Item Up" : "Edit Build Queue: Move Item Top");
	Facility = XComGameState_FacilityXCom(NewGameState.ModifyStateObject(class'XComGameState_FacilityXCom', Facility.ObjectID));
	Moved = Facility.BuildQueue[Idx];
	Facility.BuildQueue[Idx] = Facility.BuildQueue[Other];
	Facility.BuildQueue[Other] = Moved;
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
	return "";
}

/// Host: a project of the proving ground's queue cancelled, its cost refunded, as its screen does it
/// (UIFacility_ProvingGround.OnCancelProjectPopupCallback). ObjectID: the project, then its tech.
static function string CancelProvingGround(out int ObjectID, out string Detail)
{
	local XComGameState_FacilityXCom Facility;
	local XComGameState NewGameState;
	local StateObjectReference ProjectRef;

	ProjectRef.ObjectID = ObjectID;
	if (FindQueuedProject(ObjectID, Facility, Detail) == INDEX_NONE)
		return Facility == none ? REASON_NO_FACILITY : REASON_NOT_AVAILABLE;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Edit Build Queue: Remove Proving Ground Project");
	class'XComGameStateContext_HeadquartersOrder'.static.CancelProvingGroundProject(NewGameState, ProjectRef);
	class'X2StrategyGameRulesetDataStructures'.static.ForceUpdateObjectivesUI();
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
	return "";
}

/// Host: a project's place in the proving ground's queue (INDEX_NONE if not there); ObjectID becomes its tech.
static function int FindQueuedProject(out int ObjectID, out XComGameState_FacilityXCom Facility, out string Detail)
{
	local XComGameState_HeadquartersProjectProvingGround Project;
	local int Idx;

	Facility = class'UIUtilities_Strategy'.static.GetXComHQ().GetFacilityByName('ProvingGround');
	Project = XComGameState_HeadquartersProjectProvingGround(`XCOMHISTORY.GetGameStateForObjectID(ObjectID));
	if (Facility == none || Project == none)
		return INDEX_NONE;
	Idx = Facility.BuildQueue.Find('ObjectID', ObjectID);
	ObjectID = Project.ProjectFocus.ObjectID;
	Detail = ObjectName(ObjectID);
	return Idx;
}

/// Host: an item built, as engineering does it (UIInventory_BuildItems.ManufactureItem: its cost paid, a project if it
/// takes time, else in the inventory at once). Detail, once built: its template's name (the notice's).
static function string BuildItem(string TemplateName, out int ObjectID, out string Detail)
{
	local X2ItemTemplateManager ItemManager;
	local X2ItemTemplate ItemTemplate;
	local array<X2ItemTemplate> Buildable;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_FacilityXCom Facility;
	local XComGameState_Item ItemState;
	local XComGameState_HeadquartersProjectBuildItem ItemProject;
	local XComGameState NewGameState;
	local float EngBonus;

	ItemManager = class'X2ItemTemplateManager'.static.GetItemTemplateManager();
	ItemTemplate = ItemManager.FindItemTemplate(name(TemplateName));
	if (ItemTemplate == none)
		return REASON_UNKNOWN;
	Detail = ItemTemplate.GetItemFriendlyName();
	Buildable = ItemManager.GetBuildableItemTemplates();
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Facility = XComHQ.GetFacilityByName('Storage');
	if (Facility == none)
		return REASON_NO_FACILITY;
	// (UIInventory_BuildItems.CanBuildItem: during the engineering tutorial, its item only)
	if (Buildable.Find(ItemTemplate) == INDEX_NONE || (!class'XComGameState_HeadquartersXCom'.static.IsObjectiveCompleted(class'UIInventory_BuildItems'.default.WelcomeEngineeringObjective)
		&& ItemTemplate.DataName != class'UIInventory_BuildItems'.default.TutorialBuildItem))
		return REASON_NOT_AVAILABLE;
	EngBonus = class'UIUtilities_Strategy'.static.GetEngineeringDiscount(ItemTemplate.Requirements.RequiredEngineeringScore);
	if (!XComHQ.MeetsRequirmentsAndCanAffordCost(ItemTemplate.Requirements, ItemTemplate.Cost, XComHQ.ItemBuildCostScalars, EngBonus, ItemTemplate.AlternateRequirements))
		return REASON_CANNOT_AFFORD;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Adding Item Project");
	ItemState = ItemTemplate.CreateInstanceFromTemplate(NewGameState);
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	XComHQ.PayStrategyCost(NewGameState, ItemTemplate.Cost, XComHQ.ItemBuildCostScalars, EngBonus);
	if (ItemTemplate.GetPointsToComplete() > 0)
	{
		Facility = XComGameState_FacilityXCom(NewGameState.ModifyStateObject(class'XComGameState_FacilityXCom', Facility.ObjectID));
		ItemProject = XComGameState_HeadquartersProjectBuildItem(NewGameState.CreateNewStateObject(class'XComGameState_HeadquartersProjectBuildItem'));
		ItemProject.SetProjectFocus(ItemState.GetReference(), NewGameState, Facility.GetReference());
		ItemProject.SavedDiscountPercent = EngBonus;
		XComHQ.Projects.AddItem(ItemProject.GetReference());
		Facility.BuildQueue.AddItem(ItemProject.GetReference());
	}
	else
	{
		ItemState.OnItemBuilt(NewGameState);
		XComHQ.PutItemInInventory(NewGameState, ItemState);
		`XEVENTMGR.TriggerEvent('ItemConstructionCompleted', ItemState, ItemState, NewGameState);
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
	class'X2StrategyGameRulesetDataStructures'.static.ForceUpdateObjectivesUI();
	// (the notice names the template: the item reaches the players with the next history, after the notice)
	ObjectID = 0;
	Detail = string(ItemTemplate.DataName);
	return "";
}

/// Host: the open black market, where the Avenger is (the game opens its screen only there).
static function XComGameState_BlackMarket OpenMarketHere()
{
	local XComGameState_BlackMarket Market;
	local XComGameState_ScanningSite Site;

	Market = class'UIUtilities_Strategy'.static.GetBlackMarket();
	Site = class'UIUtilities_Strategy'.static.GetXComHQ().GetCurrentScanningSite();
	return (Market != none && Market.bIsOpen && Site != none && Site.ObjectID == Market.ObjectID) ? Market : none;
}

/// Host: a reward of the black market bought (UIBlackMarket_Buy.OnPurchaseClicked: XComGameState_BlackMarket.BuyBlackMarketItem).
static function string BuyFromMarket(int RewardID, out string Detail)
{
	local XComGameState_BlackMarket Market;
	local array<Commodity> ForSale;
	local StateObjectReference RewardRef;
	local int Idx;

	Detail = ObjectName(RewardID);
	Market = OpenMarketHere();
	if (Market == none)
		return REASON_NOT_AT_MARKET;
	ForSale = Market.GetForSaleList();
	RewardRef.ObjectID = RewardID;
	Idx = ForSale.Find('RewardRef', RewardRef);
	if (Idx == INDEX_NONE)
		return REASON_NOT_AVAILABLE;
	if (!class'UIUtilities_Strategy'.static.GetXComHQ().CanAffordCommodity(ForSale[Idx]))
		return REASON_CANNOT_AFFORD;
	Detail = CostData(ForSale[Idx]); // (the notice: its price)
	Market.BuyBlackMarketItem(RewardRef);
	return "";
}

/// A black market reward's price, for the notice: "resource:quantity,..." (named in each player's language).
static function string CostData(Commodity Item)
{
	local StrategyCost Cost;
	local string Data;
	local int Idx;

	Cost = class'XComGameState_HeadquartersXCom'.static.GetScaledStrategyCost(Item.Cost, Item.CostScalars, Item.DiscountPercent);
	for (Idx = 0; Idx < Cost.ResourceCosts.Length; ++Idx)
		Data $= (Data == "" ? "" : ",") $ Cost.ResourceCosts[Idx].ItemTemplateName $ ":" $ Cost.ResourceCosts[Idx].Quantity;
	return Data;
}

/// "25 Intel, 10 Supplies" from CostData.
static function string CostText(string Data)
{
	local array<string> Entries;
	local X2ItemTemplate Template;
	local string Entry, Text;

	ParseStringIntoArray(Data, Entries, ",", true);
	foreach Entries(Entry)
	{
		Template = class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(name(Left(Entry, InStr(Entry, ":"))));
		Text $= (Text == "" ? "" : ", ") $ Mid(Entry, InStr(Entry, ":") + 1) @ (Template != none ? Template.GetItemFriendlyName() : Left(Entry, InStr(Entry, ":")));
	}
	return Text;
}

/// Host: items sold to the black market at its prices (UIBlackMarket_Sell.OnConfirmButtonClicked). Detail: the supplies received.
static function string SellToMarket(string Data, out string Detail)
{
	local XComGameState_BlackMarket Market;
	local XComGameState_Item ItemState;
	local XComGameState NewGameState;
	local array<string> Entries;
	local string Entry;
	local int ItemID, Quantity, PriceIdx, Supplies, Total;

	Market = OpenMarketHere();
	if (Market == none)
		return REASON_NOT_AT_MARKET;
	ParseStringIntoArray(Data, Entries, ",", true);
	// (all checked before anything is sold)
	foreach Entries(Entry)
	{
		ItemID = int(Left(Entry, InStr(Entry, ":")));
		Quantity = int(Mid(Entry, InStr(Entry, ":") + 1));
		ItemState = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(ItemID));
		PriceIdx = FindMarketPrice(Market, ItemID);
		if (ItemState == none || PriceIdx == INDEX_NONE || Quantity <= 0 || Quantity > ItemState.Quantity)
		{
			Detail = ItemState != none ? ItemState.GetMyTemplate().GetItemFriendlyName() : string(ItemID);
			return REASON_NOT_AVAILABLE;
		}
	}
	if (Entries.Length == 0)
		return REASON_NOT_AVAILABLE;
	Supplies = class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies();
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trading Post Exchange");
	Market = XComGameState_BlackMarket(NewGameState.ModifyStateObject(class'XComGameState_BlackMarket', Market.ObjectID));
	foreach Entries(Entry)
	{
		ItemID = int(Left(Entry, InStr(Entry, ":")));
		Quantity = int(Mid(Entry, InStr(Entry, ":") + 1));
		ItemState = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(ItemID));
		class'X2StrategyGameRulesetDataStructures'.static.TradingPostTransaction(NewGameState, Market, ItemState, Market.BuyPrices[FindMarketPrice(Market, ItemID)].Price, Quantity);
	}
	`XEVENTMGR.TriggerEvent('BlackMarketGoodsSold', , , NewGameState);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	Total = class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies() - Supplies;
	Detail = string(Total);
	return "";
}

/// Host: a facility in an empty room (UIChooseFacility.OnAccept: CanBuildFacility, CanBuildInRoom, then
/// XComHQ.AddFacilityProject). The notice: the template (Detail), not the room.
static function string BuildFacility(out int RoomID, string TemplateName, out string Detail)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersRoom Room;
	local X2FacilityTemplate Template;
	local array<X2FacilityTemplate> Buildable;
	local int ScienceReq, EngineeringReq;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(RoomID));
	Template = X2FacilityTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(TemplateName)));
	if (Room == none || Template == none)
		return REASON_UNKNOWN;
	Detail = Template.DisplayName;
	// (UIFacilityGrid_FacilityOverlay.IsAvailableForConstruction, UIChooseFacility.CanBuildInRoom)
	if (Room.HasFacility() || Room.UnderConstruction || Room.ConstructionBlocked || Room.Locked)
		return REASON_ROOM_TAKEN;
	Buildable = class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().GetBuildableFacilityTemplates();
	if (Buildable.Find(Template) == INDEX_NONE)
		return REASON_NOT_AVAILABLE;
	// (UIChooseFacility.CanBuildFacility: cost, power, staffing)
	if (!XComHQ.MeetsRequirmentsAndCanAffordCost(Template.Requirements, Template.Cost, XComHQ.FacilityBuildCostScalars, XComHQ.GetPendingFacilityDiscountPercent(Template.DataName)))
		return REASON_CANNOT_AFFORD;
	if (Template.iPower < 0 && XComHQ.GetPowerConsumed() + Abs(Template.iPower) > XComHQ.GetPowerProduced() && !Room.HasShieldedPowerCoil())
		return REASON_NO_POWER;
	if (Template.CalculateStaffingRequirementFn != none)
	{
		Template.CalculateStaffingRequirementFn(Template, ScienceReq, EngineeringReq);
		if (XComHQ.GetEngineeringScore(true) < EngineeringReq || XComHQ.GetScienceScore(true) < ScienceReq)
			return REASON_NOT_AVAILABLE;
	}
	XComHQ.AddFacilityProject(Room.GetReference(), Template);
	RoomID = 0;
	Detail = string(Template.DataName);
	return "";
}

/// Host: a facility's upgrade, instant, as UIChooseUpgrade.StartUpgradeFacility does it (after its OnAccept's checks).
static function string UpgradeFacility(out int FacilityID, string TemplateName, out string Detail)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_FacilityXCom FacilityState;
	local XComGameState_FacilityUpgrade UpgradeState;
	local X2FacilityUpgradeTemplate Template;
	local array<X2FacilityUpgradeTemplate> Buildable;
	local XComGameState NewGameState;
	local XComNarrativeMoment UpgradeNarrative;
	local int Discount;

	History = `XCOMHISTORY;
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	FacilityState = XComGameState_FacilityXCom(History.GetGameStateForObjectID(FacilityID));
	Template = X2FacilityUpgradeTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(TemplateName)));
	if (FacilityState == none || Template == none)
		return REASON_UNKNOWN;
	Detail = Template.DisplayName;
	Buildable = FacilityState.GetBuildableUpgrades(); // (not those done)
	if (Buildable.Find(Template) == INDEX_NONE)
		return REASON_NOT_AVAILABLE;
	Discount = XComHQ.GetPendingFacilityDiscountPercent(Template.DataName);
	if (!XComHQ.MeetsRequirmentsAndCanAffordCost(Template.Requirements, Template.Cost, XComHQ.FacilityUpgradeCostScalars, Discount))
		return REASON_CANNOT_AFFORD;
	if (Template.iPower < 0 && !FacilityState.GetRoom().HasShieldedPowerCoil() && XComHQ.GetPowerConsumed() - Template.iPower > XComHQ.GetPowerProduced())
		return REASON_NO_POWER;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Start Facility Upgrade");
	UpgradeState = Template.CreateInstanceFromTemplate(NewGameState);
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
	XComHQ.RemovePendingFacilityDiscountPercent(Template.DataName);
	XComHQ.PayStrategyCost(NewGameState, Template.Cost, XComHQ.FacilityUpgradeCostScalars, Discount);
	FacilityState = XComGameState_FacilityXCom(NewGameState.ModifyStateObject(class'XComGameState_FacilityXCom', FacilityState.ObjectID));
	FacilityState.Upgrades.AddItem(UpgradeState.GetReference());
	UpgradeState.Facility = FacilityState.GetReference();
	UpgradeState.OnUpgradeAdded(NewGameState, FacilityState);
	`XEVENTMGR.TriggerEvent('UpgradeCompleted', UpgradeState, FacilityState, NewGameState);
	if (FacilityState.GetMyTemplate().FacilityUpgradedNarrative != "")
	{
		UpgradeNarrative = XComNarrativeMoment(`CONTENT.RequestGameArchetype(FacilityState.GetMyTemplate().FacilityUpgradedNarrative));
		if (UpgradeNarrative != none)
			`HQPRES.UINarrative(UpgradeNarrative);
	}
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	class'X2StrategyGameRulesetDataStructures'.static.CheckForPowerStateChange();
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	if (XComHQ.PowerState == ePowerState_Red && FacilityState.GetPowerOutput() < 0)
	{
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Warning No Power");
		`XEVENTMGR.TriggerEvent('WarningNoPower', , , NewGameState);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	}
	`GAME.GetGeoscape().m_kBase.SetAvengerVisibility(true); // (the rooms redrawn)
	FacilityID = 0;
	Detail = string(Template.DataName);
	return "";
}

/// Host: a facility's construction cancelled, refunded (UIFacilityGrid_FacilityOverlay.CancelConstructionDialogueCallback).
/// Not a room's clearing (staff).
static function string CancelFacility(out int RoomID, out string Detail)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersRoom Room;
	local XComGameState_HeadquartersProjectBuildFacility Project;
	local XComGameState_FacilityXCom Facility;

	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(RoomID));
	if (Room == none)
		return REASON_UNKNOWN;
	// a room's clearing (UIFacilityGrid_FacilityOverlay.CancelClearRoomDialogueCallback)
	if (Room.ClearingRoom && XComHQ.GetClearRoomProject(Room.GetReference()) != none)
	{
		Detail = Room.HasSpecialFeature() ? string(Room.GetSpecialFeature().DataName) : "";
		XComHQ.CancelClearRoomProject(XComHQ.GetClearRoomProject(Room.GetReference()));
		class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
		RoomID = 0;
		return "";
	}
	Project = Room.UnderConstruction ? XComHQ.GetFacilityProject(Room.GetReference()) : none;
	if (Project == none)
		return REASON_NOT_AVAILABLE;
	Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Project.ProjectFocus.ObjectID));
	Detail = Facility != none ? string(Facility.GetMyTemplateName()) : "";
	XComHQ.CancelFacilityProject(Project);
	class'X2StrategyGameRulesetDataStructures'.static.CheckForPowerStateChange();
	class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
	RoomID = 0;
	return "";
}

/// Host: a room's clearing started (UIRoom.StartExcavation: XComGameState_HeadquartersRoom.StartClearRoom), if the grid
/// offers it (UIFacilityGrid_FacilityOverlay.IsAvailableForClearing). Its engineers: the staff's rights (#16).
static function string ClearRoom(out int RoomID, out string Detail)
{
	local XComGameState_HeadquartersRoom Room;

	Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(RoomID));
	if (Room == none)
		return REASON_UNKNOWN;
	Detail = Room.HasSpecialFeature() ? Room.GetSpecialFeature().UnclearedDisplayName : "";
	if (!Room.HasSpecialFeature() || !Room.ConstructionBlocked || Room.ClearingRoom || Room.Locked || Room.GetClearRoomProject() != none)
		return REASON_NOT_AVAILABLE;
	Room.StartClearRoom();
	RoomID = 0;
	Detail = string(Room.GetSpecialFeature().DataName);
	return "";
}

/// Host: a facility removed, as the grid's REMOVE does it (UIFacilityGrid_FacilityOverlay.RemoveFacilityDialogueCallback):
/// its staff out first.
static function string RemoveFacility(out int FacilityID, out string Detail)
{
	local XComGameState_FacilityXCom Facility;

	Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(FacilityID));
	if (Facility == none)
		return REASON_UNKNOWN;
	Detail = Facility.GetMyTemplate().DisplayName;
	if (!Facility.CanRemove())
		return REASON_NOT_AVAILABLE;
	Detail = string(Facility.GetMyTemplateName());
	`GAME.GetGeoscape().m_kBase.m_kCrewMgr.VacateAllCrew(Facility.GetRoom().MapIndex);
	Facility.RemoveEntity();
	class'X2StrategyGameRulesetDataStructures'.static.CheckForPowerStateChange();
	class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
	`GAME.GetGeoscape().m_kBase.SetAvengerVisibility(true);
	FacilityID = 0;
	return "";
}

/// Host: an engineer or scientist in a slot, or a slot emptied, as the slot's list does it (UIStaffSlot.OnPersonnelSelected:
/// XComGameState_StaffSlot.AssignStaffToSlot, EmptySlot). The right it needs is decided here, from the host's state: a
/// unit taken out of a slot (emptied, replaced, moved) is CAT_STAFF_MOVE. ObjectID: the slot, then the unit (notice).
static function string Staff(string Verb, out int SlotID, string Data, out string Detail)
{
	local XComGameState_StaffSlot Slot;
	local XComGameState_Unit Unit;
	local StaffUnitInfo UnitInfo;
	local array<string> Parts;

	Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(SlotID));
	if (Slot == none)
		return REASON_UNKNOWN;
	if (Slot.IsSoldierSlot() || Slot.IsLocked())
		return REASON_NOT_AVAILABLE;
	if (Verb == VERB_UNASSIGN)
	{
		Unit = Slot.GetAssignedStaff();
		if (Unit == none)
			return REASON_NOT_AVAILABLE;
		Detail = Unit.GetFullName();
		if (!IsAllowed(CAT_STAFF_MOVE))
			return REASON_DENIED;
		if (!Slot.CanBeEmptied())
			return REASON_CANNOT_MOVE;
		Slot.EmptySlot();
		class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
		SlotID = Unit.ObjectID;
		return "";
	}
	ParseStringIntoArray(Data, Parts, ":", false);
	UnitInfo.UnitRef.ObjectID = Parts.Length > 0 ? int(Parts[0]) : 0;
	UnitInfo.bGhostUnit = Parts.Length > 1 && Parts[1] == "1";
	UnitInfo.GhostLocation.ObjectID = Parts.Length > 2 ? int(Parts[2]) : 0;
	UnitInfo.PairUnitRef.ObjectID = Parts.Length > 3 ? int(Parts[3]) : 0;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitInfo.UnitRef.ObjectID));
	if (Unit == none)
		return REASON_UNKNOWN;
	Detail = Unit.GetFullName();
	if (Slot.GetAssignedStaffRef().ObjectID == UnitInfo.UnitRef.ObjectID && !UnitInfo.bGhostUnit)
		return REASON_ALREADY_CURRENT;
	if (!Slot.ValidUnitForSlot(UnitInfo))
		return REASON_NOT_AVAILABLE;
	if (!IsAllowed(IsStaffMove(Slot, Unit, UnitInfo) ? CAT_STAFF_MOVE : CAT_STAFF_ASSIGN))
		return REASON_DENIED;
	if (!Slot.AssignStaffToSlot(UnitInfo))
		return REASON_CANNOT_MOVE;
	class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
	SlotID = Unit.ObjectID;
	return "";
}

/// Both: one's own soldier in a soldier slot (data "unit:paired unit:choice") or taken out: a client sends it, the host
/// runs it as its player (the bond training of its soldier with a player's; its own slots are the game's).
static function bool SoldierSlotAction(string Verb, int SlotID, optional string Data)
{
	local string Reason, Detail;

	if (class'UR_StrategyClientListener'.static.IsStrategyClient())
		return Send(CAT_SOLDIER_SLOT, Verb, SlotID, Data);
	Reason = SoldierSlot(class'UR_Players'.const.HOST_SLOT, Verb, SlotID, Data, Detail);
	class'UR_Log'.static.Add("Intents: our own soldierslot " $ Verb $ " " $ SlotID $ " (" $ Data $ "): " $ (Reason == "" ? "done" : Reason));
	if (Reason != "" && Reason != REASON_WAITING)
	{
		`XSTRATEGYSOUNDMGR.PlaySoundEvent("Play_MenuClickNegative");
		Banner(default.m_strRefused, ReasonText(Reason, Detail), eUIState_Bad);
	}
	class'UR_StrategyClientListener'.static.RefreshOpenScreens();
	return true;
}

/// Host: #104, a player's soldier put in a soldier slot or taken out, as the slot's screens do it (UIFacility_*Slot and
/// their dialogs' callbacks: XComGameState_StaffSlot.FillSlot, EmptySlotStopProject; UIChooseClass.OnClassSelected,
/// UIChoosePsiAbility.OnAbilitySelected, UISoldierBondConfirmScreen.ConfirmClicked). Only the player's own soldiers, in
/// a free slot. ObjectID: the slot, then the soldier (the notice's).
static function string SoldierSlot(int Player, string Verb, out int SlotID, string Data, out string Detail)
{
	local XComGameState_StaffSlot Slot;
	local XComGameState_Unit Unit, Pair;
	local StaffUnitInfo UnitInfo;
	local array<string> Parts;
	local int Owner, PairOwner, Other;

	Slot = XComGameState_StaffSlot(`XCOMHISTORY.GetGameStateForObjectID(SlotID));
	if (Slot == none)
		return REASON_UNKNOWN;
	if (!Slot.IsSoldierSlot() || Slot.IsLocked())
		return REASON_NOT_AVAILABLE;
	if (Verb == VERB_UNASSIGN)
	{
		Unit = Slot.GetAssignedStaff();
		if (Unit == none)
			return REASON_NOT_AVAILABLE;
		Pair = Slot.GetPairedStaff();
		if (class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID) != Player && (Pair == none || class'UR_Ownership'.static.OwnerSlotOf(Pair.ObjectID) != Player))
		{
			Detail = class'UR_Players'.static.SlotLabel(class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID));
			return REASON_OTHER_PLAYER;
		}
		Detail = Unit.GetFullName();
		Slot.EmptySlotStopProject();
		class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
		SlotID = Unit.ObjectID;
		return "";
	}
	if (Verb != VERB_ASSIGN)
		return REASON_UNKNOWN;
	ParseStringIntoArray(Data, Parts, ":", false);
	UnitInfo.UnitRef.ObjectID = Parts.Length > 0 ? int(Parts[0]) : 0;
	UnitInfo.PairUnitRef.ObjectID = Parts.Length > 1 ? int(Parts[1]) : 0;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitInfo.UnitRef.ObjectID));
	Pair = UnitInfo.PairUnitRef.ObjectID > 0 ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitInfo.PairUnitRef.ObjectID)) : none;
	if (Unit == none || (UnitInfo.PairUnitRef.ObjectID > 0 && Pair == none))
		return REASON_UNKNOWN;
	Detail = Unit.GetFullName();
	// a slot taken: by another player's soldier, that player decides
	if (Slot.IsSlotFilled())
	{
		Owner = class'UR_Ownership'.static.OwnerSlotOf(Slot.GetAssignedStaffRef().ObjectID);
		if (Owner == Player || (Slot.GetPairedStaff() != none && class'UR_Ownership'.static.OwnerSlotOf(Slot.GetPairedStaff().ObjectID) == Player))
			return REASON_NOT_AVAILABLE;
		Detail = class'UR_Players'.static.SlotLabel(Owner);
		return REASON_OTHER_PLAYER;
	}
	Owner = class'UR_Ownership'.static.OwnerSlotOf(Unit.ObjectID);
	PairOwner = Pair != none ? class'UR_Ownership'.static.OwnerSlotOf(Pair.ObjectID) : Owner;
	if (Owner != Player && PairOwner != Player)
	{
		Detail = class'UR_Players'.static.SlotLabel(Owner);
		return REASON_OTHER_PLAYER;
	}
	if (!Slot.ValidUnitForSlot(UnitInfo))
		return REASON_NOT_AVAILABLE;
	Other = Owner != Player ? Owner : PairOwner;
	if (Other != Player && !class'UR_SoldierBonds'.static.AgreeTraining(Player, Other, Unit.ObjectID, Pair.ObjectID, SlotID))
		return REASON_WAITING;
	FillSoldierSlot(Slot, UnitInfo, Unit, Parts);
	SlotID = Unit.ObjectID;
	return "";
}

/// Host: #18, a resistance order played in a slot (data "faction:slot", 0: a wild card slot) or taken back to the hand,
/// as UIStrategyPolicy's moves do it (PlayCard, SwapSlotLocations, RemoveCardFromSlot): only while the host's window
/// of the end of the month is open. A card moved from a slot to a taken one: the two swapped when the other card fits
/// there, else the other one back to the hand. The card's position is the host's at that moment (the last move wins).
static function string Orders(string Verb, int CardID, string Data, out string Detail)
{
	local UIStrategyPolicy Screen;
	local XComGameState NewGameState;
	local XComGameState_StrategyCard Card, Other;
	local XComGameState_ResistanceFaction Faction;
	local array<StateObjectReference> Slots;
	local array<string> Parts;
	local int FromOwner, FromSlot, ToOwner, ToSlot;

	Screen = UIStrategyPolicy(`HQPRES.ScreenStack.GetFirstInstanceOf(class'UIStrategyPolicy'));
	if (Screen == none || !Screen.bResistanceReport)
		return REASON_NOT_AVAILABLE;
	Card = XComGameState_StrategyCard(`XCOMHISTORY.GetGameStateForObjectID(CardID));
	if (Card == none)
		return REASON_UNKNOWN;
	Detail = Card.GetDisplayName();
	FindCardSlot(CardID, FromOwner, FromSlot);
	if (FromSlot != INDEX_NONE && !Card.CanBeRemoved())
		return REASON_NOT_AVAILABLE;
	if (Verb == VERB_UNASSIGN)
	{
		if (FromSlot == INDEX_NONE)
			return REASON_NOT_AVAILABLE;
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Remove Card from Slot");
		SetCardSlot(NewGameState, FromOwner, FromSlot, 0);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
		return "";
	}
	if (Verb != VERB_ASSIGN)
		return REASON_UNKNOWN;
	ParseStringIntoArray(Data, Parts, ":", false);
	ToOwner = Parts.Length > 0 ? int(Parts[0]) : 0;
	ToSlot = Parts.Length > 1 ? int(Parts[1]) : -1;
	// the slot: one of the faction's (its own cards only), or a wild card slot
	if (ToOwner == 0)
		Slots = GetResistanceHQ().GetWildCardSlots();
	else
	{
		Faction = XComGameState_ResistanceFaction(`XCOMHISTORY.GetGameStateForObjectID(ToOwner));
		if (Faction == none || Faction.GetMyTemplateName() != Card.GetAssociatedFactionName())
			return REASON_NOT_AVAILABLE;
		Slots = Faction.GetCardSlots();
	}
	if (ToSlot < 0 || ToSlot >= Slots.Length)
		return REASON_NOT_AVAILABLE;
	if (Slots[ToSlot].ObjectID == CardID)
		return "";
	// a card from the hand: one the factions met give
	Slots = GetResistanceHQ().GetHandCards();
	if (FromSlot == INDEX_NONE && Slots.Find('ObjectID', CardID) == INDEX_NONE)
		return REASON_NOT_AVAILABLE;
	Slots = ToOwner == 0 ? GetResistanceHQ().GetWildCardSlots() : Faction.GetCardSlots();
	Other = XComGameState_StrategyCard(`XCOMHISTORY.GetGameStateForObjectID(Slots[ToSlot].ObjectID));
	if (Other != none && !Other.CanBeRemoved(Card.GetReference()))
		return REASON_NOT_AVAILABLE;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Place Card in Slot");
	if (FromSlot != INDEX_NONE)
		SetCardSlot(NewGameState, FromOwner, FromSlot, 0);
	SetCardSlot(NewGameState, ToOwner, ToSlot, CardID);
	if (FromSlot != INDEX_NONE && Other != none && CardFits(Other, FromOwner))
		SetCardSlot(NewGameState, FromOwner, FromSlot, Other.ObjectID);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	return "";
}

static function XComGameState_HeadquartersResistance GetResistanceHQ()
{
	return XComGameState_HeadquartersResistance(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersResistance'));
}

/// #18: the slot holding the card: its faction (0: the wild card slots) and index; the index INDEX_NONE if in the hand.
static function FindCardSlot(int CardID, out int Owner, out int SlotIndex)
{
	local XComGameState_ResistanceFaction Faction;
	local array<StateObjectReference> Slots;

	Owner = 0;
	Slots = GetResistanceHQ().GetWildCardSlots();
	SlotIndex = Slots.Find('ObjectID', CardID);
	if (SlotIndex != INDEX_NONE)
		return;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_ResistanceFaction', Faction)
	{
		Slots = Faction.GetCardSlots();
		SlotIndex = Slots.Find('ObjectID', CardID);
		if (SlotIndex != INDEX_NONE)
		{
			Owner = Faction.ObjectID;
			return;
		}
	}
}

/// #18: the card may go in this faction's slots (0: a wild card slot, any card).
static function bool CardFits(XComGameState_StrategyCard Card, int Owner)
{
	local XComGameState_ResistanceFaction Faction;

	if (Owner == 0)
		return true;
	Faction = XComGameState_ResistanceFaction(`XCOMHISTORY.GetGameStateForObjectID(Owner));
	return Faction != none && Faction.GetMyTemplateName() == Card.GetAssociatedFactionName();
}

/// #18: a card put in a slot (0: emptied), in the faction's slots or the wild card ones (the object modified once).
static function SetCardSlot(XComGameState NewGameState, int Owner, int SlotIndex, int CardID)
{
	local XComGameState_ResistanceFaction Faction;
	local XComGameState_HeadquartersResistance ResHQ;
	local StateObjectReference CardRef;

	CardRef.ObjectID = CardID;
	if (Owner == 0)
	{
		foreach NewGameState.IterateByClassType(class'XComGameState_HeadquartersResistance', ResHQ)
			break;
		if (ResHQ == none)
			ResHQ = XComGameState_HeadquartersResistance(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersResistance', GetResistanceHQ().ObjectID));
		if (CardID == 0)
			ResHQ.RemoveCardFromSlot(SlotIndex);
		else
			ResHQ.PlaceCardInSlot(CardRef, SlotIndex);
		return;
	}
	foreach NewGameState.IterateByClassType(class'XComGameState_ResistanceFaction', Faction)
	{
		if (Faction.ObjectID == Owner)
			break;
	}
	if (Faction == none || Faction.ObjectID != Owner)
		Faction = XComGameState_ResistanceFaction(NewGameState.ModifyStateObject(class'XComGameState_ResistanceFaction', Owner));
	if (CardID == 0)
		Faction.RemoveCardFromSlot(SlotIndex);
	else
		Faction.PlaceCardInSlot(CardRef, SlotIndex);
}

/// Host: the slot filled the way its screen does (the class chosen at the guerrilla school, the psionic ability, the
/// bond trained with its pair; elsewhere the slot's own project).
static function FillSoldierSlot(XComGameState_StaffSlot Slot, StaffUnitInfo UnitInfo, XComGameState_Unit Unit, array<string> Parts)
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersProjectTrainRookie TrainProject;
	local XComGameState_HeadquartersProjectPsiTraining PsiProject;
	local SoldierAbilityInfo Ability;

	if (Slot.GetMyTemplateName() == 'OTSStaffSlot' && Parts.Length > 2 && Parts[2] != "")
	{
		// UIChooseClass.OnClassSelected
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Staffing Train Rookie Slot");
		Slot.FillSlot(UnitInfo, NewGameState);
		foreach NewGameState.IterateByClassType(class'XComGameState_HeadquartersProjectTrainRookie', TrainProject)
		{
			TrainProject.NewClassName = name(Parts[2]);
			break;
		}
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	}
	else if (Unit.GetSoldierClassTemplateName() == 'PsiOperative' && Parts.Length > 3)
	{
		// UIChoosePsiAbility.OnAbilitySelected: a paused project of this ability resumed, else a new one
		Slot.FillSlot(UnitInfo);
		Ability.iRank = int(Parts[2]);
		Ability.iBranch = int(Parts[3]);
		XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Staffing Train Psi Operative Slot");
		PsiProject = XComHQ.GetPausedPsiAbilityTrainingProject(UnitInfo.UnitRef, Ability);
		if (PsiProject != none)
		{
			PsiProject = XComGameState_HeadquartersProjectPsiTraining(NewGameState.ModifyStateObject(PsiProject.Class, PsiProject.ObjectID));
			PsiProject.bForcePaused = false;
		}
		else
		{
			PsiProject = XComGameState_HeadquartersProjectPsiTraining(NewGameState.CreateNewStateObject(class'XComGameState_HeadquartersProjectPsiTraining'));
			PsiProject.iAbilityRank = Ability.iRank;
			PsiProject.iAbilityBranch = Ability.iBranch;
			PsiProject.SetProjectFocus(UnitInfo.UnitRef, NewGameState, Slot.Facility);
			XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID));
			XComHQ.Projects.AddItem(PsiProject.GetReference());
		}
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	}
	else if (UnitInfo.PairUnitRef.ObjectID > 0)
	{
		// UISoldierBondConfirmScreen.ConfirmClicked, the next bond level
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Confirm Soldier Bond Project");
		Slot.FillSlot(UnitInfo, NewGameState);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	}
	else
	{
		Slot.FillSlot(UnitInfo); // the dialogs' callbacks (respec, traits, psionic testing)
	}
	class'UIUtilities_Strategy'.static.GetXComHQ().HandlePowerOrStaffingChange();
}

/// Host: the spending rights an intent needs, from what it costs (its template's cost): "" if allowed, else the reason.
static function string CheckSpending(string Category, string Verb, int ObjectID, string Data)
{
	local StrategyCost Cost;
	local int Spent;

	if (Verb != VERB_START)
		return "";
	if (Category == CAT_RECRUIT)
		Spent = SPENDS_SUPPLIES;
	else if (FindCost(Category, ObjectID, Data, Cost))
		Spent = SpentCurrencies(Cost);
	if ((Spent & SPENDS_SUPPLIES) != 0 && !IsAllowed(CAT_SPEND_SUPPLIES))
		return REASON_NO_SPEND_SUPPLIES;
	if ((Spent & SPENDS_MATERIALS) != 0 && !IsAllowed(CAT_SPEND_MATERIALS))
		return REASON_NO_SPEND_MATERIALS;
	if ((Spent & SPENDS_INTEL) != 0 && !IsAllowed(CAT_SPEND_INTEL))
		return REASON_NO_SPEND_INTEL;
	return "";
}

/// The cost of what an intent starts (its template, the black market's price); false if it costs nothing known.
static function bool FindCost(string Category, int ObjectID, string Data, out StrategyCost Cost)
{
	local XComGameState_Tech Tech;
	local X2ItemTemplate Item;
	local X2FacilityTemplate Facility;
	local X2FacilityUpgradeTemplate Upgrade;
	local XComGameState_BlackMarket Market;
	local array<Commodity> ForSale;
	local StateObjectReference RewardRef;
	local XComGameState_CovertAction Action;
	local int Idx;

	switch (Category)
	{
	case CAT_RESEARCH:
	case CAT_SHADOW:
	case CAT_PROVING:
		Tech = XComGameState_Tech(`XCOMHISTORY.GetGameStateForObjectID(ObjectID));
		if (Tech == none)
			return false;
		Cost = Tech.GetMyTemplate().Cost;
		return true;
	case CAT_BUILD:
		Item = class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(name(Data));
		if (Item == none)
			return false;
		Cost = Item.Cost;
		return true;
	case CAT_FACILITY_BUILD:
		Facility = X2FacilityTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(Data)));
		if (Facility == none)
			return false;
		Cost = Facility.Cost;
		return true;
	case CAT_FACILITY_UPGRADE:
		Upgrade = X2FacilityUpgradeTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(Data)));
		if (Upgrade == none)
			return false;
		Cost = Upgrade.Cost;
		return true;
	case CAT_COVERT_COST:
	case CAT_COVERT_LAUNCH:
		// a cost chosen; the launch: the action's cost and the costs chosen (XComGameState_CovertAction.CanBeginAction)
		Action = XComGameState_CovertAction(`XCOMHISTORY.GetGameStateForObjectID(ObjectID));
		if (Action == none)
			return false;
		if (Category == CAT_COVERT_COST)
		{
			if (int(Data) < 0 || int(Data) >= Action.CostSlots.Length)
				return false;
			Cost = Action.CostSlots[int(Data)].Cost;
			return true;
		}
		Cost = Action.GetMyTemplate().Cost;
		for (Idx = 0; Idx < Action.CostSlots.Length; ++Idx)
		{
			if (Action.CostSlots[Idx].bPurchased)
				class'X2StrategyGameRulesetDataStructures'.static.AddCosts(Action.CostSlots[Idx].Cost, Cost);
		}
		return true;
	case CAT_MARKET_BUY:
		Market = XComGameState_BlackMarket(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BlackMarket'));
		if (Market == none)
			return false;
		ForSale = Market.GetForSaleList();
		RewardRef.ObjectID = ObjectID;
		Idx = ForSale.Find('RewardRef', RewardRef);
		if (Idx == INDEX_NONE)
			return false;
		Cost = ForSale[Idx].Cost;
		return true;
	}
	return false;
}

/// The currencies a cost spends (SPENDS_ flags): supplies, intel, materials (every other resource, and the artifacts: cores, corpses).
static function int SpentCurrencies(StrategyCost Cost)
{
	local ArtifactCost Part;
	local int Spent;

	foreach Cost.ResourceCosts(Part)
	{
		if (Part.Quantity <= 0)
			continue;
		if (Part.ItemTemplateName == 'Supplies')
			Spent = Spent | SPENDS_SUPPLIES;
		else if (Part.ItemTemplateName == 'Intel')
			Spent = Spent | SPENDS_INTEL;
		else
			Spent = Spent | SPENDS_MATERIALS;
	}
	foreach Cost.ArtifactCosts(Part)
	{
		if (Part.Quantity > 0)
			Spent = Spent | SPENDS_MATERIALS;
	}
	return Spent;
}

/// Host: a recruit hired as UIRecruitSoldiers.OnRecruitSelected does it (XComGameState_HeadquartersResistance.GiveRecruit),
/// then given to the player who recruited it (its planned owner: the squads to come).
static function string Recruit(int Slot, int RecruitID, out string Detail)
{
	local XComGameState_HeadquartersResistance ResistanceHQ;
	local XComGameState_Unit Unit;

	ResistanceHQ = class'UIUtilities_Strategy'.static.GetResistanceHQ();
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(RecruitID));
	if (Unit == none)
		return REASON_UNKNOWN;
	Detail = Unit.GetFullName();
	if (ResistanceHQ.Recruits.Find('ObjectID', RecruitID) == INDEX_NONE)
		return REASON_NOT_AVAILABLE;
	if (class'UIUtilities_Strategy'.static.GetXComHQ().GetSupplies() < ResistanceHQ.GetRecruitSupplyCost())
		return REASON_CANNOT_AFFORD;
	ResistanceHQ.GiveRecruit(Unit.GetReference());
	if (Slot != class'UR_Players'.const.HOST_SLOT)
		class'UR_Ownership'.static.SetPlannedOwner(RecruitID, Slot);
	`HQPRES.m_kAvengerHUD.UpdateResources();
	return "";
}

/// A unit put in this slot takes someone out of a slot: itself from another one (or a ghost from its slot), or the slot's.
static function bool IsStaffMove(XComGameState_StaffSlot Slot, XComGameState_Unit Unit, StaffUnitInfo UnitInfo)
{
	return Slot.IsSlotFilled() || UnitInfo.bGhostUnit || (Unit != none && Unit.StaffingSlot.ObjectID != 0);
}

static function int FindMarketPrice(XComGameState_BlackMarket Market, int ItemID)
{
	local int Idx;

	for (Idx = 0; Idx < Market.BuyPrices.Length; ++Idx)
	{
		if (Market.BuyPrices[Idx].ItemRef.ObjectID == ItemID)
			return Idx;
	}
	return INDEX_NONE;
}

static function SendResult(int Slot, bool bAccepted, string Category, string Reason, string Detail)
{
	local array<byte> Params;

	if (Slot <= 0)
		return;
	class'UR_Players'.static.AddInt(bAccepted ? 1 : 0, Params);
	class'UR_Players'.static.AddString(Category, Params);
	class'UR_Players'.static.AddString(Reason, Params);
	class'UR_Players'.static.AddString(Detail, Params);
	class'UR_Players'.static.AddInt(`XCOMHISTORY.GetNumGameStates(), Params);
	class'UR_Players'.static.SendToSlot(Slot, CMD_INTENT_RESULT, Params);
}

/// Host: tells every player (and itself) what a player did.
static function SendNotice(int Slot, string Category, string Verb, int ObjectID, int ReplacedID, string Detail)
{
	local array<byte> Params;

	class'UR_Players'.static.AddInt(Slot, Params);
	class'UR_Players'.static.AddString(Category, Params);
	class'UR_Players'.static.AddString(Verb, Params);
	class'UR_Players'.static.AddInt(ObjectID, Params);
	class'UR_Players'.static.AddInt(ReplacedID, Params);
	class'UR_Players'.static.AddString(Detail, Params);
	class'UR_Players'.static.AddInt(`XCOMHISTORY.GetNumGameStates(), Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_INTENT_NOTICE, Params);
	ShowNotice(Slot, Category, Verb, ObjectID, ReplacedID, Detail);
}

//---------------------------------------------------------------------------------------
// Display
//---------------------------------------------------------------------------------------

/// "<player> started the research <name>" (and what it replaced), in this game's language and names.
static function ShowNotice(int Slot, string Category, string Verb, int ObjectID, int ReplacedID, string Detail)
{
	local string Text, Subtitle, Replaced;

	switch (Category)
	{
	case CAT_RESEARCH: Text = default.m_strResearchStarted; break;
	case CAT_SHADOW: Text = default.m_strShadowStarted; break;
	case CAT_PROVING: Text = Verb == VERB_START ? default.m_strProvingStarted : default.m_strProvingMoved; break;
	case CAT_PROVING_CANCEL: Text = default.m_strProvingCancelled; break;
	case CAT_BUILD: Text = default.m_strBuilt; break;
	case CAT_MARKET_BUY: Text = default.m_strBought; break;
	case CAT_MARKET_SELL: Text = default.m_strSold; break;
	case CAT_FACILITY_BUILD: Text = Verb == VERB_CLEAR ? default.m_strRoomClearing : default.m_strFacilityBuilt; break;
	case CAT_FACILITY_UPGRADE: Text = default.m_strFacilityUpgraded; break;
	case CAT_FACILITY_CANCEL: Text = default.m_strFacilityCancelled; break;
	case CAT_FACILITY_REMOVE: Text = default.m_strFacilityRemoved; break;
	case CAT_STAFF_ASSIGN: Text = default.m_strStaffAssigned; break;
	case CAT_RECRUIT: Text = default.m_strRecruited; break;
	case CAT_STAFF_MOVE: Text = Verb == VERB_UNASSIGN ? default.m_strStaffUnassigned : default.m_strStaffMoved; break;
	case CAT_SOLDIER_SLOT: Text = Verb == VERB_UNASSIGN ? default.m_strSoldierUnassigned : default.m_strSoldierAssigned; break;
	case CAT_ORDERS: Text = Verb == VERB_UNASSIGN ? default.m_strOrderRemoved : default.m_strOrderPlayed; break;
	case CAT_COVERT_SLOT: Text = Verb == VERB_UNASSIGN ? default.m_strCovertUnassigned : default.m_strCovertAssigned; break;
	case CAT_COVERT_COST: Text = Verb == VERB_CANCEL ? default.m_strCovertCostDropped : default.m_strCovertCostChosen; break;
	case CAT_COVERT_LAUNCH: Text = default.m_strCovertLaunched; break;
	default: Text = "%PLAYER: " $ Category $ " " $ Verb;
	}
	if (X2SpecialRoomFeatureTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(Detail))) != none)
		Detail = X2SpecialRoomFeatureTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(Detail))).UnclearedDisplayName;
	else if ((Category == CAT_FACILITY_BUILD || Category == CAT_FACILITY_UPGRADE || Category == CAT_FACILITY_CANCEL || Category == CAT_FACILITY_REMOVE)
		&& X2FacilityTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(Detail))) != none)
		Detail = X2FacilityTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(Detail))).DisplayName;
	else if ((Category == CAT_FACILITY_UPGRADE)
		&& X2FacilityUpgradeTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(Detail))) != none)
		Detail = X2FacilityUpgradeTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(name(Detail))).DisplayName;
	if (Category == CAT_BUILD && class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(name(Detail)) != none)
		Detail = class'X2ItemTemplateManager'.static.GetItemTemplateManager().FindItemTemplate(name(Detail)).GetItemFriendlyName();
	// the sentence on top; under it what it is about, larger, then what it replaced, smaller
	Text = Repl(Text, "%PLAYER", class'UR_Players'.static.SlotLabel(Slot));
	Subtitle = ObjectID > 0 ? ObjectName(ObjectID) : Detail;
	if (Category == CAT_MARKET_SELL)
		Subtitle = Repl(default.m_strSoldAmount, "%NAME", Subtitle);
	Replaced = ReplacedID > 0 ? Repl(default.m_strReplaces, "%NAME", ObjectName(ReplacedID)) : "";
	if (Category == CAT_MARKET_BUY && Detail != "")
		Replaced = CostText(Detail); // its price, under the name
	class'UR_Log'.static.Add("Intents: notice '" $ Text $ "': '" $ Subtitle $ "'" $ (Replaced != "" ? " " $ Replaced : ""));
	Banner("<font size='" $ NOTICE_TITLE_SIZE $ "'>" $ Text $ "</font>", (Subtitle != "" ? "<font size='" $ NOTICE_NAME_SIZE $ "'>" $ Subtitle $ "</font>" : "")
		$ (Replaced != "" ? (Subtitle != "" ? "  " : "") $ "<font size='" $ NOTICE_REPLACED_SIZE $ "'>" $ Replaced $ "</font>" : ""), eUIState_Normal);
}

static function string ReasonText(string ReasonKey, string Detail)
{
	local string Text;

	switch (ReasonKey)
	{
	case REASON_DENIED: Text = default.m_strReasonDenied; break;
	case REASON_NOT_ON_AVENGER: Text = default.m_strReasonNotOnAvenger; break;
	case REASON_HOST_BUSY: Text = default.m_strReasonHostBusy; break;
	case REASON_UNKNOWN: Text = default.m_strReasonUnknown; break;
	case REASON_NOT_AVAILABLE: Text = default.m_strReasonNotAvailable; break;
	case REASON_CANNOT_AFFORD: Text = default.m_strReasonCannotAfford; break;
	case REASON_ALREADY_CURRENT: Text = default.m_strReasonAlreadyCurrent; break;
	case REASON_SHADOW_IN_PROGRESS: Text = default.m_strReasonShadowInProgress; break;
	case REASON_NO_FACILITY: Text = default.m_strReasonNoFacility; break;
	case REASON_NO_REPLACE: Text = default.m_strReasonNoReplace; break;
	case REASON_NOT_AT_MARKET: Text = default.m_strReasonNotAtMarket; break;
	case REASON_NO_POWER: Text = default.m_strReasonNoPower; break;
	case REASON_ROOM_TAKEN: Text = default.m_strReasonRoomTaken; break;
	case REASON_CANNOT_MOVE: Text = default.m_strReasonCannotMove; break;
	case REASON_NO_SPEND_SUPPLIES: Text = default.m_strReasonNoSpendSupplies; break;
	case REASON_NO_SPEND_INTEL: Text = default.m_strReasonNoSpendIntel; break;
	case REASON_NO_SPEND_MATERIALS: Text = default.m_strReasonNoSpendMaterials; break;
	case REASON_OTHER_PLAYER: Text = default.m_strReasonOtherPlayer; break;
	default: Text = ReasonKey;
	}
	return Repl(Text, "%NAME", Detail);
}

/// The game's strategy banner (top of the screen, a few seconds).
static function Banner(string Text, string Subtitle, EUIState State)
{
	local UIEventNotices Notices;

	Notices = EventNotices();
	if (Notices == none)
		return;
	KeepNoticesOnTop(Notices);
	Notices.NotifyBanner(Text, "", Subtitle, "", State);
}

/// The banners above the black market's screens (they covered them: playtest), only while one is open: everywhere else
/// they keep the game's place (on top of every screen, the host's geoscape stopped answering: playtest).
static function KeepNoticesOnTop(UIEventNotices Notices)
{
	local bool bOnTop, bWanted;

	if (Notices == none || Notices.Movie == none)
		return;
	bOnTop = Notices.Movie.HighestDepthScreens.Find(Notices) != INDEX_NONE;
	bWanted = Notices.Movie.Pres.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket') != none
		|| Notices.Movie.Pres.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket_Buy') != none
		|| Notices.Movie.Pres.ScreenStack.GetFirstInstanceOf(class'UIBlackMarket_Sell') != none;
	if (bWanted && !bOnTop)
		Notices.Movie.InsertHighestDepthScreen(Notices);
	else if (!bWanted && bOnTop)
		Notices.Movie.RemoveHighestDepthScreen(Notices);
}

static function UIEventNotices EventNotices()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? PC.Pres.m_kEventNotices : none;
}

/// Every frame in strategy (UR_StrategyMarker): the banners age on any screen. The game ages them only on the Avenger's
/// grid and the Geoscape: elsewhere they stayed, hidden, and the next banner showed them all again, for good.
static function AgeNotices(float DeltaTime)
{
	local UIEventNotices Notices;
	local int Idx, NumBefore;

	Notices = EventNotices();
	KeepNoticesOnTop(Notices);
	if (Notices == none || Notices.Notices.Length == 0 || (Notices.IsInState('Active') && Notices.bIsVisible))
		return; // (none, or the game's own Tick ages them)
	NumBefore = Notices.Notices.Length;
	for (Idx = Notices.Notices.Length - 1; Idx >= 0; --Idx)
	{
		Notices.Notices[Idx].DisplayTime += DeltaTime;
		if (Notices.Notices[Idx].DisplayTime <= Notices.Notices[Idx].MaxDisplayTime)
			continue;
		if (Notices.Notices[Idx].ListItem != none)
			Notices.Notices[Idx].ListItem.Remove();
		Notices.Notices.Remove(Idx, 1);
	}
	if (Notices.Notices.Length != NumBefore && Notices.bIsVisible)
		Notices.UpdateEventNotices();
}

/// A project's name in this game's language.
static function string ObjectName(int ObjectID)
{
	local XComGameState_BaseObject Object;
	local XComGameState_Reward Reward;

	Object = `XCOMHISTORY.GetGameStateForObjectID(ObjectID);
	if (XComGameState_Tech(Object) != none)
		return XComGameState_Tech(Object).GetDisplayName();
	if (XComGameState_Item(Object) != none)
		return XComGameState_Item(Object).GetMyTemplate().GetItemFriendlyName();
	if (XComGameState_Unit(Object) != none)
		return XComGameState_Unit(Object).GetFullName();
	if (XComGameState_StrategyCard(Object) != none)
		return XComGameState_StrategyCard(Object).GetDisplayName();
	if (XComGameState_CovertAction(Object) != none)
		return XComGameState_CovertAction(Object).GetDisplayName();
	Reward = XComGameState_Reward(Object);
	if (Reward != none)
	{
		if (Reward.RewardObjectReference.ObjectID > 0 && Reward.RewardObjectReference.ObjectID != ObjectID)
			return ObjectName(Reward.RewardObjectReference.ObjectID);
		return Reward.GetRewardString();
	}
	return string(ObjectID);
}

static function string DescribeObject(int ObjectID)
{
	local XComGameState_Tech TechState;

	TechState = XComGameState_Tech(`XCOMHISTORY.GetGameStateForObjectID(ObjectID));
	return TechState != none ? string(TechState.GetMyTemplateName()) $ " (" $ ObjectID $ ")" : string(ObjectID);
}

static function UR_NetSpike GetSpike()
{
	return class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
}
