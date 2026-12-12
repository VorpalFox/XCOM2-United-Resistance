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

const SHADOW_ALPHA = 80;   // the list's shadow, like the clock's: this alpha (%) from the screen's edge on SHADOW_SOLID,
const SHADOW_SOLID = 192;  // then fading out on SHADOW_FADE
const SHADOW_FADE = 256;
const SHADOW_STRIPS = 16;  // the fade: strips, each lighter than the last
const MAX_ROWS = 4;        // the list's rows: one per player
const ROW_X = 10;
const ROW_HEIGHT = 42;     // (room for a place on two lines, playtest)
const ROW_GAP = 4;
const PAD_TOP = 14;        // (more above than below: the rows sit low, playtest 7)
const PAD_BOTTOM = 8;
const NAME_WIDTH = 170;    // the names' boxes, all this wide (the places aligned); a longer name: two lines
const NAME_CHARS_PER_LINE = 17;
const NAME_BOX_ALPHA = 60;
const NAME_FONT = 22;
const PLACE_FONT = 20;
const ACTIVITY_FONT = 16; // the activity after the place, smaller and in italics (playtest)
const PLACE_LEADING = -5;  // the activity's line closer to its place's than the rows (playtest)
const PLACE_RAISE = 4;     // the place just above the row's middle, its activity below it (playtest)
const HALO_DIM = 0.45;      // the players' halos breathe: their colour between full and this share of it (the alpha would
const HALO_PERIOD = 2.0;    // fade the room's title too), in this many seconds
const HALO_INTERVAL = 0.1;  // the halos' colour sent at most this often (#71)
const NAV_BUTTON_WIDTH = 52; // the navigation help's icon buttons (back, geoscape), moved next to the shortcuts (if Flash gives no width)
const NAV_BUTTON_Y = 18;
const GEOSCAPE_NEARER = 3; // the geoscape: the back button this many times nearer the middle (than one button's width away),
const GEOSCAPE_SHIFT = 1.5833; // then this many buttons' widths to the left,
const GEOSCAPE_SCALE = 0.76; // and this much smaller (its bottom where it was)
const GEOSCAPE_NUDGE = -4;  // and this many units more to the left (negative: towards the middle; playtest 7, to the pixel)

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

/// A place (and activity) in our language: "Armory (Promoting a soldier)". ActivityFontSize: the activity in that size,
/// in italics, on its own line, indented (HTML; playtest).
static function string PlaceName(int Place, optional int Activity, optional int ActivityFontSize)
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
	if (Activity <= ACT_NONE || Activity >= ArrayCount(default.m_strActivities) || default.m_strActivities[Activity] == "")
		return Text;
	if (ActivityFontSize > 0)
		return Text $ "<br/><font size='" $ ActivityFontSize $ "'><i>&nbsp;&nbsp;&nbsp;&nbsp;(" $ default.m_strActivities[Activity] $ ")</i></font>";
	return Text $ " (" $ default.m_strActivities[Activity] $ ")";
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

/// The players on the Avenger, by slot; none when we are alone there.
static function ListedSlots(UR_NetSpike Spike, out array<int> Slots)
{
	local int Slot;

	Slots.Length = 0;
	for (Slot = 0; Slot < Spike.PlayerPlaces.Length; ++Slot)
	{
		if (Spike.PlayerPlaces[Slot] != PLACE_AWAY)
			Slots.AddItem(Slot);
	}
	if (Slots.Length < 2)
		Slots.Length = 0;
}

/// The list in the lower left corner of the current screen (one per screen, hidden on the others), on a shadow: a row
/// per player, the name in a box of its colour, then the place. The rooms' halos.
/// A part of the list, shown at once: a panel fades in after a delay of 0.05 s per panel before it on its parent
/// (UIPanel.AnimateIn), and the geoscape's screen holds hundreds (its map's items): the list came about 12 s after the
/// geoscape (#68).
static function UIPanel NewPart(UIScreen Screen, UIPanel Parent, class<UIPanel> PartClass)
{
	local UIPanel Part;

	Part = Screen.Spawn(PartClass, Parent);
	Part.bAnimateOnInit = false;
	return Part;
}

static function Draw(UR_NetSpike Spike)
{
	local UIScreen Screen;
	local UIPanel Panel, Shadow, NameBox;
	local UIText NameText;
	local UIText PlaceText;
	local array<int> Slots;
	local string Label, Key;
	local int Strip, Idx, Row, Height, RowY;
	local bool bTwoLines;

	if (`HQPRES == none || `HQPRES.ScreenStack == none)
		return;
	Screen = `HQPRES.ScreenStack.GetCurrentScreen();
	ListedSlots(Spike, Slots);
	if (`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect') != none)
		Slots.Length = 0; // (the squad screen: everybody is there, its own line says who is ready)
	DrawHalos(Spike, Slots.Length > 0);
	MoveHudButtons(Spike);
	if (Screen == none)
		return;
	// Drawn again only when what it shows changed (every frame: #71). (No screen kept in UR_NetSpike: it outlives the
	// map, and a reference to the map's actors stops the game from freeing the map when it changes: a crash. Its name.)
	Panel = DirectChild(Screen, 'UR_PlayerPlaces');
	Key = DrawKey(Spike, Screen, Slots);
	if (Panel != none && Key == Spike.PlacesDrawKey)
		return;
	Spike.PlacesDrawKey = Key;
	// Only on the top screen.
	for (Idx = 0; Idx < `HQPRES.ScreenStack.Screens.Length; ++Idx)
	{
		if (`HQPRES.ScreenStack.Screens[Idx] != Screen && `HQPRES.ScreenStack.Screens[Idx] != none
			&& DirectChild(`HQPRES.ScreenStack.Screens[Idx], 'UR_PlayerPlaces') != none)
			DirectChild(`HQPRES.ScreenStack.Screens[Idx], 'UR_PlayerPlaces').Hide();
	}
	if (Panel == none)
	{
		if (Slots.Length == 0)
			return;
		Panel = NewPart(Screen, Screen, class'UIPanel').InitPanel('UR_PlayerPlaces');
		Panel.AnchorBottomLeft(); // its own corner (MoveHudButtons; the top is taken by some rooms' own lines: playtest 7)
		// The shadow of the clock (lower right corner), mirrored: dark against the screen's edge, then fading out.
		Shadow = NewPart(Screen, Panel, class'UIPanel').InitPanel('UR_PlacesShadow', class'UIUtilities_Controls'.const.MC_GenericPixel);
		Shadow.SetColor(class'UIUtilities_Colors'.const.BLACK_HTML_COLOR);
		Shadow.SetAlpha(SHADOW_ALPHA);
		Shadow.DisableMouseHit();
		for (Strip = 0; Strip < SHADOW_STRIPS; ++Strip)
		{
			Shadow = NewPart(Screen, Panel, class'UIPanel').InitPanel(name("UR_PlacesFade" $ Strip), class'UIUtilities_Controls'.const.MC_GenericPixel);
			Shadow.SetColor(class'UIUtilities_Colors'.const.BLACK_HTML_COLOR);
			Shadow.SetAlpha(SHADOW_ALPHA * (SHADOW_STRIPS - Strip - 0.5) / SHADOW_STRIPS);
			Shadow.SetX(SHADOW_SOLID + Strip * SHADOW_FADE / SHADOW_STRIPS);
			Shadow.DisableMouseHit();
		}
		// a row per player: the name in a box of its colour (all the same width: the places are aligned), the place
		for (Row = 0; Row < MAX_ROWS; ++Row)
		{
			NameBox = NewPart(Screen, Panel, class'UIPanel').InitPanel(name("UR_PlaceBox" $ Row), class'UIUtilities_Controls'.const.MC_GenericPixel);
			NameBox.SetSize(NAME_WIDTH, ROW_HEIGHT);
			NameBox.SetX(ROW_X);
			NameBox.DisableMouseHit();
			NameText = UIText(NewPart(Screen, Panel, class'UIText')).InitText(name("UR_PlaceName" $ Row));
			NameText.SetWidth(NAME_WIDTH - 8);
			NameText.SetX(ROW_X + 4);
			PlaceText = UIText(NewPart(Screen, Panel, class'UIText')).InitText(name("UR_PlacePlace" $ Row));
			PlaceText.SetWidth(SHADOW_SOLID + SHADOW_FADE - ROW_X - NAME_WIDTH - 12);
			PlaceText.SetX(ROW_X + NAME_WIDTH + 12);
		}
	}
	Height = PAD_TOP + Slots.Length * (ROW_HEIGHT + ROW_GAP) - ROW_GAP + PAD_BOTTOM;
	// against the screen's bottom; above the geoscape's button when it is in the corner (the geoscape's own help)
	Panel.SetPosition(0, -Height - (Spike.bHudButtonsMoved ? 0 : 72));
	Panel.GetChildByName('UR_PlacesShadow', false).SetSize(SHADOW_SOLID, Height);
	for (Strip = 0; Strip < SHADOW_STRIPS; ++Strip)
		Panel.GetChildByName(name("UR_PlacesFade" $ Strip), false).SetSize(SHADOW_FADE / SHADOW_STRIPS, Height);
	for (Row = 0; Row < MAX_ROWS; ++Row)
	{
		NameBox = Panel.GetChildByName(name("UR_PlaceBox" $ Row), false);
		NameText = UIText(Panel.GetChildByName(name("UR_PlaceName" $ Row), false));
		PlaceText = UIText(Panel.GetChildByName(name("UR_PlacePlace" $ Row), false));
		if (Row >= Slots.Length)
		{
			NameBox.Hide();
			NameText.Hide();
			PlaceText.Hide();
			continue;
		}
		RowY = PAD_TOP + Row * (ROW_HEIGHT + ROW_GAP);
		Label = class'UR_Players'.static.SlotLabel(Slots[Row]);
		bTwoLines = Len(Label) > NAME_CHARS_PER_LINE; // (a long name: two lines, centred in its box)
		if (NameBox.Tag != name(class'UR_Players'.static.SlotHtmlColor(Slots[Row])))
		{
			// (SetColor makes the panel opaque again: its alpha after it)
			NameBox.Tag = name(class'UR_Players'.static.SlotHtmlColor(Slots[Row]));
			NameBox.SetColor(class'UR_Players'.static.SlotHtmlColor(Slots[Row]));
			NameBox.Alpha = -1;
			NameBox.SetAlpha(NAME_BOX_ALPHA);
		}
		NameBox.SetY(RowY);
		NameText.SetHeight(ROW_HEIGHT);
		NameText.SetY(RowY + (bTwoLines ? 1 : (ROW_HEIGHT - NAME_FONT - 8) / 2));
		NameText.SetCenteredText("<font size='" $ (bTwoLines ? NAME_FONT - 4 : NAME_FONT) $ "' color='#FFFFFF'><b>" $ Label $ "</b></font>");
		PlaceText.SetHeight(2 * ROW_HEIGHT); // (room for the activity's line, below the row's middle)
		PlaceText.SetY(RowY + (ROW_HEIGHT - PLACE_FONT - 8) / 2 - PLACE_RAISE);
		PlaceText.SetHtmlText("<textformat leading='" $ PLACE_LEADING $ "'>" $ class'UIUtilities_Text'.static.GetColoredText(
			PlaceName(Spike.PlayerPlaces[Slots[Row]], Spike.PlayerActivities[Slots[Row]], ACTIVITY_FONT), eUIState_Normal, PLACE_FONT) $ "</textformat>");
		NameBox.Show();
		NameText.Show();
		PlaceText.Show();
	}
	if (Slots.Length == 0)
		Panel.Hide();
	else
		Panel.Show();
}

/// What the list shows on Screen: its rows (slot, which gives the colour; raw name; place; activity) and its corner. Cheap:
/// made every frame.
static function string DrawKey(UR_NetSpike Spike, UIScreen Screen, array<int> Slots)
{
	local string Key;
	local int Idx;

	Key = Screen.Name $ (Spike.bHudButtonsMoved ? "+" : "-");
	for (Idx = 0; Idx < Slots.Length; ++Idx)
	{
		Key $= "|" $ Slots[Idx] $ ":" $ (Slots[Idx] < Spike.PlayerNames.Length ? Spike.PlayerNames[Slots[Idx]] : "")
			$ ":" $ Spike.PlayerPlaces[Slots[Idx]] $ ":" $ (Slots[Idx] < Spike.PlayerActivities.Length ? Spike.PlayerActivities[Slots[Idx]] : 0);
	}
	return Key;
}

/// Parent's child of this name, among its direct children only (GetChildByName walks the whole tree: #71).
static function UIPanel DirectChild(UIPanel Parent, name ChildName)
{
	local UIPanel Child;

	foreach Parent.ChildPanels(Child)
	{
		if (Child != none && Child.MCName == ChildName)
			return Child;
	}
	return none;
}

/// The Avenger's bottom bar gathered in its middle, the lower left corner left to the players' list (playtest 7):
/// - the to-do widget (the alerts' icons) to the right of the shortcuts' bar;
/// - the navigation help's left buttons (the geoscape's, the back button) to its left; on the geoscape (no bar), nearer
///   the middle.
/// The game puts them back (UIToDoWidget.RefreshLocation on each screen change, the navigation help's Flash when its
/// buttons change): every tick, moved again. The buttons' right edge stays put (the geoscape's button, the last one,
/// does not move when the back button comes: their width is read from Flash). While the Avenger's HUD is shown (also
/// when the shortcuts' bar is not: the corner's own place could not be put back cleanly); not with a gamepad (the
/// widget and the help follow the gamepad's own layout).
static function MoveHudButtons(UR_NetSpike Spike)
{
	local UIAvengerHUD HUD;
	local UIPanel Left;
	local float X, Y, Width, Height, Scale, OldScale;
	local int NumLeft;
	local bool bGeoscape;

	HUD = `HQPRES.m_kAvengerHUD;
	if (HUD == none || HUD.Shortcuts == none || HUD.Shortcuts.CategoryBG == none || `ISCONTROLLERACTIVE)
		return;
	if (HUD.ToDoWidget != none)
	{
		X = HUD.Shortcuts.X + HUD.Shortcuts.CategoryBG.Width + 16;
		Y = HUD.Shortcuts.Y - 5;
		if (HUD.ToDoWidget.Anchor != class'UIUtilities'.const.ANCHOR_BOTTOM_CENTER || HUD.ToDoWidget.X != X || HUD.ToDoWidget.Y != Y)
		{
			HUD.ToDoWidget.AnchorBottomCenter();
			HUD.ToDoWidget.SetPosition(X, Y);
		}
	}
	Left = HUD.NavHelp != none ? HUD.NavHelp.LeftContainer : none;
	if (Left == none)
		return;
	// the Avenger's screens (its HUD shown), and the geoscape (the same help)
	Spike.bHudButtonsMoved = HUD.bIsVisible || `HQPRES.StrategyMap2D != none;
	if (!Spike.bHudButtonsMoved)
		return;
	// The building screens show only the back button (the geoscape's with a gamepad): the geoscape's too (playtest 7;
	// its hotlink closes them first).
	if (HUD.bIsVisible && !HUD.NavHelp.bGeoscapeButton && (UIBuildFacilities(`HQPRES.ScreenStack.GetCurrentScreen()) != none
		|| UIChooseFacility(`HQPRES.ScreenStack.GetCurrentScreen()) != none))
		HUD.NavHelp.AddGeoscapeButton();
	NumLeft = Max(1, (HUD.NavHelp.bBackButton ? 1 : 0) + (HUD.NavHelp.bGeoscapeButton ? 1 : 0));
	bGeoscape = `HQPRES.StrategyMap2D != none && `HQPRES.StrategyMap2D.bIsVisible;
	Scale = bGeoscape ? GEOSCAPE_SCALE : 1.0;
	if (Left.Tag != name("Scale" $ int(Scale * 100))) // (the scale it has, kept in its tag)
	{
		OldScale = Left.Tag == name("Scale" $ int(GEOSCAPE_SCALE * 100)) ? GEOSCAPE_SCALE : 1.0;
		Left.Tag = name("Scale" $ int(Scale * 100));
		Left.SetPanelScale(Scale);
	}
	else
	{
		OldScale = Scale;
	}
	Width = Left.MC.GetNum("_width") / OldScale; // (its size without the scale)
	Height = Left.MC.GetNum("_height") / OldScale;
	if (Width <= 0)
		Width = NumLeft * NAV_BUTTON_WIDTH;
	Y = HUD.Shortcuts.Y + NAV_BUTTON_Y;
	if (bGeoscape)
	{
		// the geoscape: no bar, nearer the middle; a bit smaller, its bottom where it was (playtest 7)
		X = -(Width + Width / NumLeft) / GEOSCAPE_NEARER - GEOSCAPE_SHIFT * Width / NumLeft - GEOSCAPE_NUDGE;
		Y += Height * (1 - GEOSCAPE_SCALE);
	}
	else
	{
		X = HUD.Shortcuts.X - Width - 12; // left of the shortcuts' bar
	}
	Left.SetAnchor(class'UIUtilities'.const.ANCHOR_BOTTOM_CENTER);
	Left.SetPosition(X, Y);
	Left.RealizeLocation(); // (sent again: the help's Flash places its container itself when its buttons change)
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
	if (bOnView && Spike.HaloRooms.Length > 0 && Now - Spike.LastHaloTime >= 0 && Now - Spike.LastHaloTime < HALO_INTERVAL)
		return; // (the breathing at about 10 Hz: one colour sent per lit room each time, #71)
	Spike.LastHaloTime = Now;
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
