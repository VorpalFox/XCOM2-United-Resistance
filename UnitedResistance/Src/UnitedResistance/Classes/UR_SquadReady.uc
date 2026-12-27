//---------------------------------------------------------------------------------------
//  FILE:    UR_SquadReady.uc
//  PURPOSE: Level 3 (playtest of 2026-12-05): the mission leaves when everyone is ready. On the squad screen, in a
//           co-op session, every player (the host too) has a READY button instead of the launch; a line says who is
//           ready and who the squad waits for. When the host and every player on its Avenger are ready, the host's
//           screen launches the mission (UISquadSelect.OnLaunchMission, its usual checks) and the players follow the
//           host to the geoscape (UR_PostMission: the "launched" flag of its stage). The last confirmation (the mission
//           window on the geoscape) stays the host's.
//---------------------------------------------------------------------------------------

class UR_SquadReady extends Object;

const CMD_READY = "UR_Ready";             // C -> H (slot): int 1 ready, 0 not
const CMD_READY_STATE = "UR_ReadyState";  // H -> C (all): int count, slots ready; int count, slots waited for

var localized string m_strReady;          // the button, not ready yet
var localized string m_strNotReady;       // the button, once ready (a click takes it back)
var localized string m_strReadyLine;      // "%READY" / "%WAITING"
var localized string m_strNobody;

//---------------------------------------------------------------------------------------
// Both
//---------------------------------------------------------------------------------------

/// The READY button and the line, on this squad screen (made once, updated).
static function UpdatePanel(UISquadSelect Squad, bool bReady, string LineText, delegate<UIButton.OnClickedDelegate> OnClicked)
{
	local UIButton Button;
	local UIText Line;
	local UIBGBox Background;

	// (direct children: the squad screen's tree is big, #84)
	Button = UIButton(class'UR_PlayerPlaces'.static.DirectChild(Squad, 'UR_ReadyButton'));
	Line = UIText(class'UR_PlayerPlaces'.static.DirectChild(Squad, 'UR_ReadyLine'));
	if (Button == none)
	{
		Button = Squad.Spawn(class'UIButton', Squad).InitButton('UR_ReadyButton', default.m_strReady, OnClicked);
		Button.AnchorBottomRight();
		Button.SetPosition(-330, -60); // under the slots: higher, it covered the rightmost slot's info (#96)
		// at the top right, on a background (playtest 4: at the bottom it showed behind the soldiers)
		Background = Squad.Spawn(class'UIBGBox', Squad).InitBG('UR_ReadyBG', 0, 0, 620, 70);
		Background.AnchorTopRight();
		Background.SetPosition(-650, 110);
		Background.SetAlpha(80);
		Line = Squad.Spawn(class'UIText', Squad).InitText('UR_ReadyLine');
		Line.AnchorTopRight();
		Line.SetPosition(-640, 118);
		Line.SetWidth(600);
	}
	if (Button.Text != (bReady ? default.m_strNotReady : default.m_strReady))
		Button.SetText(bReady ? default.m_strNotReady : default.m_strReady);
	if (Squad.LaunchButton != none && Squad.LaunchButton.bIsVisible)
		Squad.LaunchButton.Hide(); // the launch is everyone's READY
	Line.SetHtmlText(LineText); // (only when it changed)
}

/// "READY: host, player 2 - WAITING FOR: player 3" (coloured names).
static function string LineText(array<int> Ready, array<int> Waiting)
{
	return class'UIUtilities_Text'.static.GetColoredText(Repl(Repl(default.m_strReadyLine, "%READY", Names(Ready)), "%WAITING", Names(Waiting)), eUIState_Normal, 20);
}

static function string Names(array<int> Slots)
{
	local string Text;
	local int Idx;

	for (Idx = 0; Idx < Slots.Length; ++Idx)
		Text $= (Idx == 0 ? "" : ", ") $ class'UR_Players'.static.ColoredSlotLabel(Slots[Idx]);
	return Text == "" ? default.m_strNobody : Text;
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host, its squad screen (UR_StrategyClientListener.HostApplyTo, every 0.25 s): the panel, the state to the players,
/// the launch once everyone is ready.
static function HostUpdate(UISquadSelect Squad, UR_StrategyClientListener Listener)
{
	local UR_NetSpike Spike;
	local array<int> Ready, Waiting;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || Squad.bLaunched || !Squad.bIsInited)
		return;
	if (Spike.SquadReadyScreen != Squad.Name)
	{
		// a new squad screen: nobody ready yet
		Spike.SquadReadyScreen = Squad.Name;
		Spike.SquadReadySlots.Length = 0;
		Spike.SquadReadySent = "";
		Spike.bHostNavHidden = false;
		Spike.SquadMissionID = 0;
	}
	HostLockNavigation(Squad, Spike);
	HostShareState(Spike, Ready, Waiting);
	UpdatePanel(Squad, Spike.SquadReadySlots.Find(class'UR_Players'.const.HOST_SLOT) != INDEX_NONE, LineText(Ready, Waiting), Listener.OnHostReadyClicked);
	if (Waiting.Length > 0)
		return;
	if (!Squad.CanLaunchMission())
	{
		class'UR_Log'.static.Add("SquadReady: everyone is ready, but the squad cannot launch: the host's READY taken back");
		Spike.SquadReadySlots.RemoveItem(class'UR_Players'.const.HOST_SLOT);
		class'UR_StrategyClientListener'.static.ShowHostOnlyWarning(class'UISquadSelect'.default.m_strLaunch);
		return;
	}
	class'UR_Log'.static.Add("SquadReady: everyone is ready, the mission leaves");
	Spike.bSquadLaunched = true;
	Spike.SquadMissionID = class'UIUtilities_Strategy'.static.GetXComHQ().MissionRef.ObjectID;
	Squad.OnLaunchMission(Squad.LaunchButton);
}

/// Host: who is ready and who is waited for (the host and the players on its Avenger), told to the players when it changes.
static function HostShareState(UR_NetSpike Spike, out array<int> Ready, out array<int> Waiting)
{
	local array<byte> Params;
	local string Key;
	local int Slot, Idx;

	for (Slot = 0; Slot < Spike.PlayerStates.Length; ++Slot)
	{
		if (Slot != class'UR_Players'.const.HOST_SLOT && class'UR_Players'.static.GetState(Slot) != class'UR_Players'.const.STATE_AVENGER)
			continue;
		if (Spike.SquadReadySlots.Find(Slot) != INDEX_NONE)
			Ready.AddItem(Slot);
		else
			Waiting.AddItem(Slot);
	}
	Key = Names(Ready) $ "|" $ Names(Waiting);
	if (Key == Spike.SquadReadySent)
		return;
	Spike.SquadReadySent = Key;
	class'UR_Players'.static.AddInt(Ready.Length, Params);
	for (Idx = 0; Idx < Ready.Length; ++Idx)
		class'UR_Players'.static.AddInt(Ready[Idx], Params);
	class'UR_Players'.static.AddInt(Waiting.Length, Params);
	for (Idx = 0; Idx < Waiting.Length; ++Idx)
		class'UR_Players'.static.AddInt(Waiting[Idx], Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_READY_STATE, Params);
}

/// Host: we are ready on this squad screen (#64: our slots locked, UR_StrategyClientListener.LockOtherSlots).
static function bool IsHostReady(UISquadSelect Squad)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return Spike != none && Spike.SquadReadyScreen == Squad.Name && Spike.SquadReadySlots.Find(class'UR_Players'.const.HOST_SLOT) != INDEX_NONE;
}

/// Host, ready: the squad screen's navigation help (back, strip the gear, build items...) hidden, the game's put back
/// once not ready (#64: a ready player changes nothing but its READY).
static function HostLockNavigation(UISquadSelect Squad, UR_NetSpike Spike)
{
	local UINavigationHelp NavHelp;

	if (`HQPRES == none || `HQPRES.m_kAvengerHUD == none || `HQPRES.ScreenStack.GetCurrentScreen() != Squad)
		return; // (a screen on top has its own help)
	NavHelp = `HQPRES.m_kAvengerHUD.NavHelp;
	if (IsHostReady(Squad))
	{
		// (the game adds it again on its own updates: checked at each poll)
		if (NavHelp.bBackButton || NavHelp.m_arrButtonClickDelegates.Length > 0)
			NavHelp.ClearButtonHelp();
		Spike.bHostNavHidden = true;
		return;
	}
	if (!Spike.bHostNavHidden)
		return;
	Spike.bHostNavHidden = false;
	Squad.UpdateNavHelp();
}

/// Host: our READY button.
static function ToggleHostReady()
{
	ToggleSlot(class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike(), class'UR_Players'.const.HOST_SLOT);
}

static function ToggleSlot(UR_NetSpike Spike, int Slot)
{
	if (Spike.SquadReadySlots.Find(Slot) != INDEX_NONE)
		Spike.SquadReadySlots.RemoveItem(Slot);
	else
		Spike.SquadReadySlots.AddItem(Slot);
	class'UR_Log'.static.Add("SquadReady: the " $ class'UR_Players'.static.SlotName(Slot) $ (Spike.SquadReadySlots.Find(Slot) != INDEX_NONE ? " is ready" : " is not ready any more"));
}

/// Host: a player says it is ready, or not any more.
static function OnReady(int Slot, array<byte> Params)
{
	local UR_NetSpike Spike;
	local bool bReady;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	bReady = class'UR_Players'.static.GetInt(Params) != 0;
	if ((Spike.SquadReadySlots.Find(Slot) != INDEX_NONE) != bReady)
		ToggleSlot(Spike, Slot);
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client, the host's squad screen here (UR_StrategyClientListener.ApplyTo): our READY and the host's line.
static function ClientUpdate(UR_UISquadSelect Squad, UR_StrategyClientListener Listener)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none || !Squad.bIsInited)
		return;
	if (Spike.SquadReadyScreen != Squad.Name)
	{
		Spike.SquadReadyScreen = Squad.Name;
		Spike.bClientReady = false;
	}
	UpdatePanel(Squad, Spike.bClientReady, Spike.ClientReadyLine, Listener.OnClientReadyClicked);
	if (Squad.IsLockOutdated())
		Squad.LockForClient(); // (#64: ready, our slots locked too; #28: a slot's player changed by the host)
}

/// Client: our READY button: to the host.
static function ToggleClientReady()
{
	local UR_NetSpike Spike;
	local array<byte> Params;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Spike.bClientReady = !Spike.bClientReady;
	class'UR_Players'.static.AddInt(Spike.bClientReady ? 1 : 0, Params);
	class'UR_Players'.static.SendToHost(CMD_READY, Params);
	class'UR_Log'.static.Add("SquadReady: we are " $ (Spike.bClientReady ? "ready" : "not ready any more") $ ", sent to the host");
}

/// Client: who is ready on the host's squad screen.
static function OnReadyState(array<byte> Params)
{
	local UR_NetSpike Spike;
	local array<int> Ready, Waiting;
	local int Count, Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Count = class'UR_Players'.static.GetInt(Params);
	for (Idx = 0; Idx < Count; ++Idx)
		Ready.AddItem(class'UR_Players'.static.GetInt(Params));
	Count = class'UR_Players'.static.GetInt(Params);
	for (Idx = 0; Idx < Count; ++Idx)
		Waiting.AddItem(class'UR_Players'.static.GetInt(Params));
	Spike.ClientReadyLine = LineText(Ready, Waiting);
	Spike.bClientReady = Ready.Find(Spike.LocalSlot) != INDEX_NONE;
}
