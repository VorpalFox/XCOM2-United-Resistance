//---------------------------------------------------------------------------------------
//  FILE:    UR_AlertSync.uc
//  PURPOSE: Level 3, geoscape G1: the host's alerts on the clients. Nearly every popup of the strategy layer (mission
//           found, resistance request, research done, facility built...) is a UIAlert built from plain data: its name
//           and a DynamicPropertySet (names, numbers, texts; XComPresentationLayerBase.CallUIAlert). When the host opens
//           one, its data goes to the clients, which open the same alert. Its callback (what a button does) stays on
//           the host: on a client the buttons only close its own copy. It closes on the clients when the host's closes.
//           G2, the same for the mission windows (UIMission_*, opened from the geoscape): the host sends which mission it
//           shows, the client opens it the game's way (XComHQPresentationLayer.OnMissionSelected: the right window for the
//           mission's source); launching is the host's (greyed, UR_StrategyClientListener).
//---------------------------------------------------------------------------------------

class UR_AlertSync extends Object;

const CMD_ALERT = "UR_Alert";           // H -> C (all): string id (the host's screen), the property set (WriteSet)
const CMD_ALERT_CLOSE = "UR_AlertClose"; // H -> C (all): string id
const CMD_MISSION_WINDOW = "UR_MissionWin"; // H -> C (all): string id (the host's screen), int the mission shown (G2)
const MAX_DEPTH = 6;                     // nested property arrays (ValueArray)

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host, every tick on the Avenger (UR_PostMission.HostTick): its new alerts to the clients, its closed ones too.
static function HostTick(UR_NetSpike Spike)
{
	local XComHQPresentationLayer Pres;
	local UIAlert Alert;
	local UIMission Mission;
	local array<string> Open;
	local array<byte> Params;
	local string Id, Key;
	local int Idx;

	Pres = `HQPRES;
	if (Pres == none || Pres.ScreenStack == none)
		return;
	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		Mission = UIMission(Pres.ScreenStack.Screens[Idx]);
		if (Mission != none && !Mission.bIsRemoved)
		{
			Id = string(Mission.Name);
			Open.AddItem(Id);
			Key = Id $ ":" $ Mission.MissionRef.ObjectID;
			if (Spike.HostMissionKeys.Find(Key) != INDEX_NONE || Mission.MissionRef.ObjectID <= 0)
				continue;
			if (Spike.HostAlertIds.Find(Id) == INDEX_NONE)
				Spike.HostAlertIds.AddItem(Id);
			Spike.HostMissionKeys.AddItem(Key); // (a guerrilla op's window shows 2 or 3 missions: each choice sent)
			`log("AlertSync: the host's mission window " $ Mission.Class.Name $ " (mission " $ Mission.MissionRef.ObjectID $ ") to the players",, 'UnitedResistance');
			Params.Length = 0;
			class'UR_Players'.static.AddString(Id, Params);
			class'UR_Players'.static.AddInt(Mission.MissionRef.ObjectID, Params);
			class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_MISSION_WINDOW, Params);
			continue;
		}
		Alert = UIAlert(Pres.ScreenStack.Screens[Idx]);
		if (Alert == none || Alert.bIsRemoved)
			continue;
		Id = string(Alert.Name);
		Open.AddItem(Id);
		if (Spike.HostAlertIds.Find(Id) != INDEX_NONE)
			continue;
		Spike.HostAlertIds.AddItem(Id);
		`log("AlertSync: the host's alert " $ Alert.eAlertName $ " (" $ Id $ ") to the players",, 'UnitedResistance');
		Params.Length = 0;
		class'UR_Players'.static.AddString(Id, Params);
		WriteSet(Alert.DisplayPropertySet, Params);
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_ALERT, Params);
	}
	for (Idx = Spike.HostAlertIds.Length - 1; Idx >= 0; --Idx)
	{
		if (Open.Find(Spike.HostAlertIds[Idx]) != INDEX_NONE)
			continue;
		Params.Length = 0;
		class'UR_Players'.static.AddString(Spike.HostAlertIds[Idx], Params);
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_ALERT_CLOSE, Params);
		ForgetMissionKeys(Spike, Spike.HostAlertIds[Idx]);
		Spike.HostAlertIds.Remove(Idx, 1);
	}
}

/// Host: a closed mission window's choices forgotten.
static function ForgetMissionKeys(UR_NetSpike Spike, string Id)
{
	local int Idx;

	for (Idx = Spike.HostMissionKeys.Length - 1; Idx >= 0; --Idx)
	{
		if (Left(Spike.HostMissionKeys[Idx], Len(Id) + 1) == (Id $ ":"))
			Spike.HostMissionKeys.Remove(Idx, 1);
	}
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client: the host opened an alert: the same here (on the host's Avenger only).
static function OnReceiveAlert(array<byte> Params)
{
	local UR_NetSpike Spike;
	local DynamicPropertySet Set;
	local XComHQPresentationLayer Pres;
	local string Id;
	local int Before;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Id = class'UR_Players'.static.GetString(Params);
	ReadSet(Set, Params, 0);
	Pres = `HQPRES;
	if (!Spike.bIsStrategyClient || Pres == none || Pres.ScreenStack == none)
		return;
	Before = Pres.ScreenStack.Screens.Length;
	Pres.CallUIAlert(Set);
	`log("AlertSync: the host's alert " $ Set.SecondaryRoutingKey $ " shown here",, 'UnitedResistance');
	if (Pres.ScreenStack.Screens.Length > Before && UIAlert(Pres.ScreenStack.GetCurrentScreen()) != none)
	{
		Spike.ClientAlertHostIds.AddItem(Id);
		Spike.ClientAlertScreenNames.AddItem(string(Pres.ScreenStack.GetCurrentScreen().Name));
	}
}

/// Client: the host shows a mission window: the same here (the game's way), or the other mission of a guerrilla op's
/// window already open.
static function OnReceiveMissionWindow(array<byte> Params)
{
	local UR_NetSpike Spike;
	local XComHQPresentationLayer Pres;
	local XComGameState_MissionSite MissionSite;
	local UIMission Window;
	local string Id;
	local int Idx, Before;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Id = class'UR_Players'.static.GetString(Params);
	MissionSite = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(class'UR_Players'.static.GetInt(Params)));
	Pres = `HQPRES;
	if (!Spike.bIsStrategyClient || Pres == none || Pres.ScreenStack == none || MissionSite == none)
		return;
	Idx = Spike.ClientAlertHostIds.Find(Id);
	if (Idx != INDEX_NONE)
	{
		Window = UIMission(FindScreen(Pres, Spike.ClientAlertScreenNames[Idx]));
		if (Window != none)
		{
			Window.SelectMission(MissionSite);
			return;
		}
	}
	Before = Pres.ScreenStack.Screens.Length;
	Pres.OnMissionSelected(MissionSite, true);
	`log("AlertSync: the host's mission window (mission " $ MissionSite.ObjectID $ ", " $ MissionSite.Source $ ") shown here",, 'UnitedResistance');
	if (Pres.ScreenStack.Screens.Length > Before && UIMission(Pres.ScreenStack.GetCurrentScreen()) != none)
	{
		Spike.ClientAlertHostIds.AddItem(Id);
		Spike.ClientAlertScreenNames.AddItem(string(Pres.ScreenStack.GetCurrentScreen().Name));
	}
}

static function UIScreen FindScreen(XComHQPresentationLayer Pres, string ScreenName)
{
	local int Idx;

	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		if (string(Pres.ScreenStack.Screens[Idx].Name) == ScreenName && !Pres.ScreenStack.Screens[Idx].bIsRemoved)
			return Pres.ScreenStack.Screens[Idx];
	}
	return none;
}

/// Client: the host closed an alert: ours too (if we have not closed it already).
static function OnReceiveClose(array<byte> Params)
{
	local UR_NetSpike Spike;
	local XComHQPresentationLayer Pres;
	local string Id, ScreenName;
	local int Idx;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Id = class'UR_Players'.static.GetString(Params);
	Idx = Spike.ClientAlertHostIds.Find(Id);
	if (Idx == INDEX_NONE)
		return;
	ScreenName = Spike.ClientAlertScreenNames[Idx];
	Spike.ClientAlertHostIds.Remove(Idx, 1);
	Spike.ClientAlertScreenNames.Remove(Idx, 1);
	Pres = `HQPRES;
	if (Pres == none || Pres.ScreenStack == none)
		return;
	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		if (string(Pres.ScreenStack.Screens[Idx].Name) == ScreenName && !Pres.ScreenStack.Screens[Idx].bIsRemoved)
		{
			`log("AlertSync: the host closed its alert, ours closes",, 'UnitedResistance');
			Pres.ScreenStack.Screens[Idx].CloseScreen();
			return;
		}
	}
}

//---------------------------------------------------------------------------------------
// The property set, written and read (the callback is not: it is the host's)
//---------------------------------------------------------------------------------------

static function WriteSet(const out DynamicPropertySet Set, out array<byte> Params)
{
	class'UR_Players'.static.AddString(string(Set.PrimaryRoutingKey), Params);
	class'UR_Players'.static.AddString(string(Set.SecondaryRoutingKey), Params);
	class'UR_Players'.static.AddInt((Set.bDisplayImmediate ? 1 : 0) + (Set.bDisplayOnAvengerSideViewIdle ? 2 : 0)
		+ (Set.bDisplayOnGeoscapeIdle ? 4 : 0) + (Set.bDisplayInTacticalIdle ? 8 : 0), Params);
	WriteProperties(Set.DynamicProperties, Params, 0);
}

static function WriteProperties(const out array<DynamicProperty> Properties, out array<byte> Params, int Depth)
{
	local int Idx;

	class'UR_Players'.static.AddInt(Depth < MAX_DEPTH ? Properties.Length : 0, Params);
	if (Depth >= MAX_DEPTH)
		return;
	for (Idx = 0; Idx < Properties.Length; ++Idx)
	{
		class'UR_Players'.static.AddString(string(Properties[Idx].Key), Params);
		class'UR_Players'.static.AddString(string(Properties[Idx].ValueName), Params);
		class'UR_Players'.static.AddInt(Properties[Idx].ValueInt, Params);
		class'UR_Players'.static.AddString(string(Properties[Idx].ValueFloat), Params);
		class'UR_Players'.static.AddString(Properties[Idx].ValueString, Params);
		class'UR_Players'.static.AddString(Properties[Idx].ValueVector.X $ "," $ Properties[Idx].ValueVector.Y $ "," $ Properties[Idx].ValueVector.Z, Params);
		WriteProperties(Properties[Idx].ValueArray, Params, Depth + 1);
	}
}

static function ReadSet(out DynamicPropertySet Set, out array<byte> Params, int Unused)
{
	local int Flags;

	Set.PrimaryRoutingKey = name(class'UR_Players'.static.GetString(Params));
	Set.SecondaryRoutingKey = name(class'UR_Players'.static.GetString(Params));
	Flags = class'UR_Players'.static.GetInt(Params);
	Set.bDisplayImmediate = (Flags & 1) != 0;
	Set.bDisplayOnAvengerSideViewIdle = (Flags & 2) != 0;
	Set.bDisplayOnGeoscapeIdle = (Flags & 4) != 0;
	Set.bDisplayInTacticalIdle = (Flags & 8) != 0;
	ReadProperties(Set.DynamicProperties, Params);
}

static function ReadProperties(out array<DynamicProperty> Properties, out array<byte> Params)
{
	local DynamicProperty Property;
	local array<string> Parts;
	local int Count, Idx;

	Count = class'UR_Players'.static.GetInt(Params);
	Properties.Length = 0;
	for (Idx = 0; Idx < Count; ++Idx)
	{
		Property.Key = name(class'UR_Players'.static.GetString(Params));
		Property.ValueName = name(class'UR_Players'.static.GetString(Params));
		Property.ValueInt = class'UR_Players'.static.GetInt(Params);
		Property.ValueFloat = float(class'UR_Players'.static.GetString(Params));
		Property.ValueString = class'UR_Players'.static.GetString(Params);
		ParseStringIntoArray(class'UR_Players'.static.GetString(Params), Parts, ",", false);
		Property.ValueVector.X = Parts.Length > 0 ? float(Parts[0]) : 0.0;
		Property.ValueVector.Y = Parts.Length > 1 ? float(Parts[1]) : 0.0;
		Property.ValueVector.Z = Parts.Length > 2 ? float(Parts[2]) : 0.0;
		Property.ValueArray.Length = 0;
		ReadProperties(Property.ValueArray, Params);
		Properties.AddItem(Property);
	}
}
