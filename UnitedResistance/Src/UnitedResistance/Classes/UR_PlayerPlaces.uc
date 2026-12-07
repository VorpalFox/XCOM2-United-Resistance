//---------------------------------------------------------------------------------------
//  FILE:    UR_PlayerPlaces.uc
//  PURPOSE: On the Avenger, where every player is and what they do there:
//           - a list in the lower left corner, above the geoscape's button (the alerts moved next to the shortcuts) ("Host: Armory (Promoting a soldier)", "Player 2: Geoscape"...), the
//             names in the players' colours;
//           - on the Avenger's view (the rooms' grid), each player's room lit in their colour (the game's halo of a room
//             that needs attention, breathing), their names in its title (the geoscape is the bridge's room).
//           Each client sends its place and activity to the host when they change (CMD_PLACE), the host sends
//           everyone's when one changes (CMD_PLACES). Both are codes, read by each game in its own language: a room is
//           its facility's object id (the same in every history: the host's), shown with the facility's name; the
//           geoscape and the Avenger itself have their own codes; an activity is a screen of the room (ACT_*).
//           A room is the facility screen on the stack (UIFacility.FacilityRef); the screens the Avenger's shortcuts
//           open without it (research, armory, engineering, proving ground) count for their room. Nothing is shown
//           on the squad screen: everybody is there together.
//---------------------------------------------------------------------------------------

class UR_PlayerPlaces extends Object;

const CMD_PLACE = "UR_Place";   // C -> H: int our place, int our activity
const CMD_PLACES = "UR_Places"; // H -> C (all): int count, then each slot's place and activity

const PLACE_AWAY = -3;     // not on the Avenger (main menu, mission, loading): not listed
const PLACE_GEOSCAPE = -1;
const PLACE_AVENGER = 0;   // on the Avenger, in no room; above 0: a facility's object id

const ACT_NONE = 0;        // ACT_*: index in m_strActivities

const LINE_HEIGHT = 26;
const SHADOW_ALPHA = 80;   // the list's shadow, like the clock's: this alpha (%) from the screen's edge on SHADOW_SOLID,
const SHADOW_SOLID = 192;  // then fading out on SHADOW_FADE
const SHADOW_FADE = 256;
const SHADOW_STRIPS = 16;  // the fade: strips, each lighter than the last
const HALO_DIM = 0.45;      // the players' halos breathe: their colour between full and this share of it (the alpha would
const HALO_PERIOD = 2.0;    // fade the room's title too), in this many seconds

var localized string m_strAvenger;
var localized string m_strGeoscape;
var localized string m_strActivities[13]; // by ACT_* code (0: none)

//---------------------------------------------------------------------------------------
// Our place and activity
//---------------------------------------------------------------------------------------

static function int LocalPlace()
{
	local XComHQPresentationLayer Pres;
	local UIScreen Screen;
	local name FacilityName;
	local XComGameState_FacilityXCom Facility;
	local int Idx;

	Pres = `HQPRES;
	if (Pres == none || Pres.ScreenStack == none || `TACTICALRULES != none)
		return PLACE_AWAY;
	// top first: the geoscape or a room
	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		Screen = Pres.ScreenStack.Screens[Idx];
		if (Screen == none || Screen.bIsRemoved)
			continue;
		if (UIStrategyMap(Screen) != none)
			return PLACE_GEOSCAPE;
		if (UIFacility(Screen) != none && UIFacility(Screen).FacilityRef.ObjectID > 0)
			return UIFacility(Screen).FacilityRef.ObjectID;
	}
	// a room's screen opened by a shortcut of the Avenger's bar
	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		FacilityName = ShortcutFacility(Pres.ScreenStack.Screens[Idx]);
		if (FacilityName == '')
			continue;
		Facility = `XCOMHQ.GetFacilityByName(FacilityName);
		if (Facility != none)
			return Facility.ObjectID;
	}
	return PLACE_AVENGER;
}

static function name ShortcutFacility(UIScreen Screen)
{
	if (UIChooseResearch(Screen) != none)
		return 'PowerCore';
	if (UIArmory(Screen) != none || UIPersonnel(Screen) != none || UIRecruitSoldiers(Screen) != none)
		return 'Hangar';
	if (UIInventory_BuildItems(Screen) != none || UIBuildFacilities(Screen) != none || UIInventory_Storage(Screen) != none)
		return 'Storage';
	if (UIChooseProject(Screen) != none)
		return 'ProvingGround';
	return '';
}

/// What we do in the room: the topmost screen that says it (subclasses before their parents).
static function int LocalActivity()
{
	local XComHQPresentationLayer Pres;
	local UIScreen Screen;
	local int Idx;

	Pres = `HQPRES;
	if (Pres == none || Pres.ScreenStack == none)
		return ACT_NONE;
	for (Idx = 0; Idx < Pres.ScreenStack.Screens.Length; ++Idx)
	{
		Screen = Pres.ScreenStack.Screens[Idx];
		if (Screen == none || Screen.bIsRemoved)
			continue;
		if (UIStrategyMap(Screen) != none || UIFacility(Screen) != none)
			return ACT_NONE; // (the room itself, or the geoscape)
		if (UIBuildFacilities(Screen) != none) return 1;
		if (UIRecruitSoldiers(Screen) != none) return 2;
		if (UIResearchArchives(Screen) != none) return 3;
		if (UIChooseResearch(Screen) != none) return 4;
		if (UIInventory_BuildItems(Screen) != none) return 5;
		if (UIChooseProject(Screen) != none) return 6;
		if (UIArmory_Promotion(Screen) != none) return 7;
		if (UICustomize(Screen) != none) return 8;
		if (UIArmory_Loadout(Screen) != none) return 9;
		if (UISoldierBondScreen(Screen) != none) return 10;
		if (UIInventory_Storage(Screen) != none) return 11;
		if (UIPersonnel(Screen) != none) return 12;
	}
	return ACT_NONE;
}

/// A place (and activity) in our language: "Armory (Promoting a soldier)".
static function string PlaceName(int Place, optional int Activity)
{
	local XComGameState_FacilityXCom Facility;
	local string Text;

	switch (Place)
	{
	case PLACE_GEOSCAPE: Text = default.m_strGeoscape; break;
	case PLACE_AVENGER: Text = default.m_strAvenger; break;
	default:
		Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(Place));
		Text = Facility != none ? Facility.GetMyTemplate().DisplayName : default.m_strAvenger;
	}
	if (Activity > ACT_NONE && Activity < ArrayCount(default.m_strActivities) && default.m_strActivities[Activity] != "")
		Text $= " (" $ default.m_strActivities[Activity] $ ")";
	return Text;
}

//---------------------------------------------------------------------------------------
// Host
//---------------------------------------------------------------------------------------

/// Host, every tick on the Avenger (UR_PostMission.HostTick): our place, the players' who left; everyone's when one changed.
static function HostTick(UR_NetSpike Spike)
{
	local array<byte> Params;
	local string Signature;
	local int Slot;

	SetPlace(Spike, class'UR_Players'.const.HOST_SLOT, LocalPlace(), LocalActivity());
	for (Slot = 1; Slot < Spike.PlayerPlaces.Length; ++Slot)
	{
		if (class'UR_Players'.static.GetState(Slot) != class'UR_Players'.const.STATE_AVENGER)
			SetPlace(Spike, Slot, PLACE_AWAY, ACT_NONE);
	}
	for (Slot = 0; Slot < Spike.PlayerPlaces.Length; ++Slot)
		Signature $= Spike.PlayerPlaces[Slot] $ ":" $ Spike.PlayerActivities[Slot] $ ",";
	if (Signature != Spike.PlacesSignature)
	{
		Spike.PlacesSignature = Signature;
		class'UR_Players'.static.AddInt(Spike.PlayerPlaces.Length, Params);
		for (Slot = 0; Slot < Spike.PlayerPlaces.Length; ++Slot)
		{
			class'UR_Players'.static.AddInt(Spike.PlayerPlaces[Slot], Params);
			class'UR_Players'.static.AddInt(Spike.PlayerActivities[Slot], Params);
		}
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_PLACES, Params);
		class'UR_Log'.static.Add("PlayerPlaces: " $ Signature);
	}
	Draw(Spike);
}

static function SetPlace(UR_NetSpike Spike, int Slot, int Place, int Activity)
{
	while (Spike.PlayerPlaces.Length <= Slot)
		Spike.PlayerPlaces.AddItem(PLACE_AWAY);
	while (Spike.PlayerActivities.Length <= Slot)
		Spike.PlayerActivities.AddItem(ACT_NONE);
	Spike.PlayerPlaces[Slot] = Place;
	Spike.PlayerActivities[Slot] = Activity;
}

/// Host: a client's place and activity.
static function OnClientPlace(int Slot, array<byte> Params)
{
	local int Place;

	Place = class'UR_Players'.static.GetInt(Params);
	SetPlace(class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike(), Slot, Place, class'UR_Players'.static.GetInt(Params));
}

//---------------------------------------------------------------------------------------
// Client
//---------------------------------------------------------------------------------------

/// Client, every tick on the host's Avenger (UR_PostMission.ClientTick): ours to the host when it changed.
static function ClientTick(UR_NetSpike Spike)
{
	local array<byte> Params;
	local int Place, Activity;

	Place = LocalPlace();
	Activity = LocalActivity();
	if (Place != Spike.ClientPlaceSent || Activity != Spike.ClientActivitySent)
	{
		Spike.ClientPlaceSent = Place;
		Spike.ClientActivitySent = Activity;
		class'UR_Players'.static.AddInt(Place, Params);
		class'UR_Players'.static.AddInt(Activity, Params);
		class'UR_Players'.static.SendToHost(CMD_PLACE, Params);
	}
	if (Spike.LocalSlot > 0)
		SetPlace(Spike, Spike.LocalSlot, Place, Activity); // (ours shown at once)
	Draw(Spike);
}

/// Client: everyone's places and activities.
static function OnReceivePlaces(array<byte> Params)
{
	local UR_NetSpike Spike;
	local int Count, Slot, Place;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Count = class'UR_Players'.static.GetInt(Params);
	Spike.PlayerPlaces.Length = 0;
	Spike.PlayerActivities.Length = 0;
	for (Slot = 0; Slot < Count; ++Slot)
	{
		Place = class'UR_Players'.static.GetInt(Params);
		SetPlace(Spike, Slot, Place, class'UR_Players'.static.GetInt(Params));
	}
	++Spike.NumPlacesReceived;
}

//---------------------------------------------------------------------------------------
// The list and the rooms' frames
//---------------------------------------------------------------------------------------

/// "Host: Armory<br/>Player 2: Geoscape", the players on the Avenger; empty when we are alone there.
static function string ListText(UR_NetSpike Spike, out int NumLines)
{
	local string Text;
	local int Slot;

	NumLines = 0;
	for (Slot = 0; Slot < Spike.PlayerPlaces.Length; ++Slot)
	{
		if (Spike.PlayerPlaces[Slot] == PLACE_AWAY)
			continue;
		Text $= (Text == "" ? "" : "<br/>") $ "<b>" $ class'UR_Players'.static.ColoredSlotLabel(Slot) $ "</b>: " $ PlaceName(Spike.PlayerPlaces[Slot], Spike.PlayerActivities[Slot]);
		++NumLines;
	}
	return NumLines >= 2 ? Text : "";
}

/// The list on the left of the current screen (one per screen, hidden on the others), on a shadow; the rooms' halos.
static function Draw(UR_NetSpike Spike)
{
	local UIScreen Screen;
	local UIPanel Panel, Shadow;
	local UIText List;
	local string Text;
	local int NumLines, Strip, Idx;

	if (`HQPRES == none || `HQPRES.ScreenStack == none)
		return;
	Screen = `HQPRES.ScreenStack.GetCurrentScreen();
	// Only on the top screen. (No screen kept in UR_NetSpike: it outlives the map, and a reference to the map's actors
	// stops the game from freeing the map when it changes: a crash.)
	for (Idx = 0; Idx < `HQPRES.ScreenStack.Screens.Length; ++Idx)
	{
		if (`HQPRES.ScreenStack.Screens[Idx] != Screen && `HQPRES.ScreenStack.Screens[Idx] != none
			&& `HQPRES.ScreenStack.Screens[Idx].GetChildByName('UR_PlayerPlaces', false) != none)
			`HQPRES.ScreenStack.Screens[Idx].GetChildByName('UR_PlayerPlaces', false).Hide();
	}
	Text = ListText(Spike, NumLines);
	if (`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect') != none)
		Text = ""; // (the squad screen: everybody is there, its own line says who is ready)
	DrawHalos(Spike, Text != "");
	MoveToDoWidget();
	if (Screen == none)
		return;
	Panel = Screen.GetChildByName('UR_PlayerPlaces', false);
	if (Panel == none)
	{
		if (Text == "")
			return;
		Panel = Screen.Spawn(class'UIPanel', Screen).InitPanel('UR_PlayerPlaces');
		Panel.AnchorBottomLeft(); // above the geoscape's button, its corner freed (MoveToDoWidget; the top is taken by some rooms' own lines: playtest 7)
		// The shadow of the clock (lower right corner), mirrored: dark against the screen's edge, then fading out.
		Shadow = Screen.Spawn(class'UIPanel', Panel).InitPanel('UR_PlacesShadow', class'UIUtilities_Controls'.const.MC_GenericPixel);
		Shadow.SetColor(class'UIUtilities_Colors'.const.BLACK_HTML_COLOR);
		Shadow.SetAlpha(SHADOW_ALPHA);
		Shadow.DisableMouseHit();
		for (Strip = 0; Strip < SHADOW_STRIPS; ++Strip)
		{
			Shadow = Screen.Spawn(class'UIPanel', Panel).InitPanel(name("UR_PlacesFade" $ Strip), class'UIUtilities_Controls'.const.MC_GenericPixel);
			Shadow.SetColor(class'UIUtilities_Colors'.const.BLACK_HTML_COLOR);
			Shadow.SetAlpha(SHADOW_ALPHA * (SHADOW_STRIPS - Strip - 0.5) / SHADOW_STRIPS);
			Shadow.SetX(SHADOW_SOLID + Strip * SHADOW_FADE / SHADOW_STRIPS);
			Shadow.DisableMouseHit();
		}
		List = Screen.Spawn(class'UIText', Panel).InitText('UR_PlacesText');
		List.SetPosition(20, 6);
		List.SetWidth(SHADOW_SOLID + SHADOW_FADE);
	}
	Panel.SetPosition(0, -(NumLines * LINE_HEIGHT + 14) - 72);
	Panel.GetChildByName('UR_PlacesShadow', false).SetSize(SHADOW_SOLID, NumLines * LINE_HEIGHT + 14);
	for (Strip = 0; Strip < SHADOW_STRIPS; ++Strip)
		Panel.GetChildByName(name("UR_PlacesFade" $ Strip), false).SetSize(SHADOW_FADE / SHADOW_STRIPS, NumLines * LINE_HEIGHT + 14);
	List = UIText(Panel.GetChildByName('UR_PlacesText', false));
	List.SetHeight(NumLines * LINE_HEIGHT + 8);
	List.SetHtmlText(class'UIUtilities_Text'.static.GetColoredText(Text, eUIState_Normal, 20)); // (sent only when it changed)
	if (Text == "")
		Panel.Hide();
	else
		Panel.Show();
}

/// The to-do widget (the alerts' icons, bottom left by the geoscape's button) to the right of the shortcuts' bar: its
/// corner is the players' list's. The game puts it back on each screen change (UIToDoWidget.RefreshLocation): every
/// tick, moved again when it did. Not with a gamepad (the widget follows the navigation help there).
static function MoveToDoWidget()
{
	local UIAvengerHUD HUD;
	local float X, Y;

	HUD = `HQPRES.m_kAvengerHUD;
	if (HUD == none || HUD.ToDoWidget == none || HUD.Shortcuts == none || HUD.Shortcuts.CategoryBG == none || `ISCONTROLLERACTIVE)
		return;
	X = HUD.Shortcuts.X + HUD.Shortcuts.CategoryBG.Width + 16;
	Y = HUD.Shortcuts.Y - 5;
	if (HUD.ToDoWidget.Anchor != class'UIUtilities'.const.ANCHOR_BOTTOM_CENTER || HUD.ToDoWidget.X != X || HUD.ToDoWidget.Y != Y)
	{
		HUD.ToDoWidget.AnchorBottomCenter();
		HUD.ToDoWidget.SetPosition(X, Y);
	}
}

/// On the Avenger's view, each player's room lit like a room that needs attention (the game's own halo,
/// UIFacilityGrid_FacilityOverlay), in the player's colour; several players in a room: their colours in turn. To tell
/// it from the game's halo (a waiting cinematic: steady), ours breathes (its colour: HALO_*), and the room's title tab, shown
/// all the time, names the players. The game redraws its overlays (focus, updates): ours are put back when it did.
static function DrawHalos(UR_NetSpike Spike, bool bShow)
{
	local UIFacilityGrid Grid;
	local UIFacilityGrid_FacilityOverlay Overlay;
	local XComGameState_FacilityXCom Facility;
	local array<int> Slots;
	local string HaloColor, Title;
	local int Slot, Place, CicID, Idx;
	local float Now, Glow;
	local bool bOnView;

	Grid = `HQPRES.m_kFacilityGrid;
	if (Grid == none)
		return;
	bOnView = bShow && Grid.bIsVisible;
	Facility = `XCOMHQ.GetFacilityByName('CIC');
	CicID = Facility != none ? Facility.ObjectID : -100;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	Glow = HALO_DIM + (1 - HALO_DIM) * (0.5 + 0.5 * Sin(Now * 2 * Pi / HALO_PERIOD));
	foreach Grid.FacilityOverlays(Overlay)
	{
		Slots.Length = 0;
		Facility = Overlay.GetFacility();
		for (Slot = 0; bOnView && Facility != none && Slot < Spike.PlayerPlaces.Length; ++Slot)
		{
			Place = Spike.PlayerPlaces[Slot] == PLACE_GEOSCAPE ? CicID : Spike.PlayerPlaces[Slot]; // (the geoscape: the bridge)
			if (Place == Facility.ObjectID)
				Slots.AddItem(Slot);
		}
		Idx = Spike.HaloRooms.Find(Overlay.RoomMapIndex);
		if (Slots.Length == 0)
		{
			if (Idx != INDEX_NONE)
			{
				Spike.HaloRooms.Remove(Idx, 1);
				Overlay.BGColor = ""; // (makes the game send its own colour, title and alpha again)
				Overlay.Label = "";
				Overlay.UpdateData();
			}
			continue;
		}
		if (Idx == INDEX_NONE)
			Spike.HaloRooms.AddItem(Overlay.RoomMapIndex);
		Slot = Slots[int(Now / 1.5) % Slots.Length];
		HaloColor = "0x" $ Dimmed(class'UR_Players'.static.SlotHtmlColor(Slot), Glow); // (the overlay's own form: UIUtilities_Colors.GetHexColorFromState)
		if (Overlay.BGColor != HaloColor)
		{
			Overlay.BGColor = HaloColor;
			Overlay.MC.FunctionString("setBGColor", HaloColor);
		}
		if (!Overlay.bIsHighlighted)
		{
			Overlay.SetHighlighted(true);
			Overlay.SetBorderAlpha(100);
		}
		Title = Facility.GetMyTemplate().DisplayName $ " -";
		for (Idx = 0; Idx < Slots.Length; ++Idx)
			Title $= (Idx == 0 ? " " : ", ") $ class'UR_Players'.static.ColoredSlotLabel(Slots[Idx]);
		Overlay.SetLabel(Title); // (sent only when it changed)
	}
}

/// "RRGGBB" with each component times Share.
static function string Dimmed(string Hex, float Share)
{
	local string Result;
	local int Idx, Value;

	for (Idx = 0; Idx < 3; ++Idx)
	{
		Value = int(HexValue(Mid(Hex, Idx * 2, 2)) * Share);
		Result $= Right(ToHex(Clamp(Value, 0, 255)), 2);
	}
	return Result;
}

static function int HexValue(string Pair)
{
	local int Idx, Value, Digit;
	local string C;

	for (Idx = 0; Idx < Len(Pair); ++Idx)
	{
		C = Caps(Mid(Pair, Idx, 1));
		Digit = InStr("0123456789ABCDEF", C);
		Value = Value * 16 + Max(Digit, 0);
	}
	return Value;
}

/// (automated test) The place shown for a slot, and whether the list is on screen.
static function int ShownPlace(int Slot)
{
	local UR_NetSpike Spike;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	return Slot < Spike.PlayerPlaces.Length ? Spike.PlayerPlaces[Slot] : PLACE_AWAY;
}

static function bool ListShown()
{
	local UIScreen Screen;
	local UIPanel List;

	Screen = `HQPRES != none ? `HQPRES.ScreenStack.GetCurrentScreen() : none;
	List = Screen != none ? Screen.GetChildByName('UR_PlayerPlaces', false) : none;
	return List != none && List.bIsVisible;
}
