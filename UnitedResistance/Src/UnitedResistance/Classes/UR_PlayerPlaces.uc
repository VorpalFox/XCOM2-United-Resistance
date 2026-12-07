//---------------------------------------------------------------------------------------
//  FILE:    UR_PlayerPlaces.uc
//  PURPOSE: On the Avenger, where every player is and what they do there:
//           - a list on the left of the screen ("Host: Armory (Promoting a soldier)", "Player 2: Geoscape"...), the
//             names in the players' colours;
//           - on the Avenger's view (the rooms' grid), a frame in each player's colour around their room, with their
//             name (the geoscape is the bridge's room).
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
const FRAME_SIZE = 3;      // the rooms' frames: thickness, and the gap between two players' frames in the same room
const FRAME_GAP = 6;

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
		Text $= (Text == "" ? "" : "<br/>") $ class'UR_Players'.static.ColoredSlotLabel(Slot) $ ": " $ PlaceName(Spike.PlayerPlaces[Slot], Spike.PlayerActivities[Slot]);
		++NumLines;
	}
	return NumLines >= 2 ? Text : "";
}

/// The list on the left of the current screen (one text per screen, hidden on the others), and the rooms' frames.
static function Draw(UR_NetSpike Spike)
{
	local UIScreen Screen;
	local UIText List;
	local string Text;
	local int NumLines;

	if (`HQPRES == none || `HQPRES.ScreenStack == none)
		return;
	Screen = `HQPRES.ScreenStack.GetCurrentScreen();
	if (Spike.PlacesScreen != none && Spike.PlacesScreen != Screen && Spike.PlacesScreen.GetChildByName('UR_PlayerPlaces', false) != none)
		Spike.PlacesScreen.GetChildByName('UR_PlayerPlaces', false).Hide();
	Spike.PlacesScreen = Screen;
	Text = ListText(Spike, NumLines);
	if (`HQPRES.ScreenStack.GetFirstInstanceOf(class'UISquadSelect') != none)
		Text = ""; // (the squad screen: everybody is there, its own line says who is ready)
	DrawFrames(Spike, Text != "");
	if (Screen == none)
		return;
	List = UIText(Screen.GetChildByName('UR_PlayerPlaces', false));
	if (List == none)
	{
		if (Text == "")
			return;
		List = Screen.Spawn(class'UIText', Screen).InitText('UR_PlayerPlaces');
		List.SetAnchor(class'UIUtilities'.const.ANCHOR_MIDDLE_LEFT); // (the top is taken by some rooms' own lines: playtest 7)
	}
	List.SetPosition(30, -(NumLines * LINE_HEIGHT) / 2 - 60);
	List.SetSize(560, NumLines * LINE_HEIGHT + 8);
	List.SetHtmlText(class'UIUtilities_Text'.static.GetColoredText(Text, eUIState_Normal, 20)); // (sent only when it changed)
	if (Text == "")
		List.Hide();
	else
		List.Show();
}

/// On the Avenger's view, a frame in each player's colour around their room (several players: one inside the other),
/// their name in its corner. Children of the rooms' grid, placed on its rooms' overlays every tick (the camera moves).
static function DrawFrames(UR_NetSpike Spike, bool bShow)
{
	local UIFacilityGrid Grid;
	local UIFacilityGrid_FacilityOverlay Overlay;
	local XComGameState_FacilityXCom Facility;
	local array<int> RoomsDrawn;
	local int Slot, Place, Inset, Idx;
	local bool bOnView;

	Grid = `HQPRES.m_kFacilityGrid;
	if (Grid == none)
		return;
	bOnView = bShow && Grid.bIsVisible && (Grid.bIsFocused || `HQPRES.ScreenStack.GetCurrentScreen() == Grid);
	for (Slot = 0; Slot < 4; ++Slot)
	{
		Overlay = none;
		Place = (bOnView && Slot < Spike.PlayerPlaces.Length) ? Spike.PlayerPlaces[Slot] : PLACE_AWAY;
		if (Place == PLACE_GEOSCAPE)
		{
			Facility = `XCOMHQ.GetFacilityByName('CIC'); // the geoscape: the bridge
			Place = Facility != none ? Facility.ObjectID : PLACE_AWAY;
		}
		if (Place > 0)
		{
			foreach Grid.FacilityOverlays(Overlay)
			{
				if (Overlay.GetFacility() != none && Overlay.GetFacility().ObjectID == Place && Overlay.bIsVisible)
					break;
				Overlay = none;
			}
		}
		if (Overlay == none)
		{
			ShowFrame(Grid, Slot, false, 0, 0, 0, 0, 0);
			continue;
		}
		// the n-th player in this room: inside the previous frames
		Inset = 0;
		for (Idx = 0; Idx < RoomsDrawn.Length; ++Idx)
		{
			if (RoomsDrawn[Idx] == Place)
				Inset += FRAME_GAP;
		}
		RoomsDrawn.AddItem(Place);
		ShowFrame(Grid, Slot, true, Overlay.X + Inset, Overlay.Y + Inset, Overlay.Width - 2 * Inset, Overlay.Height - 2 * Inset, Inset);
	}
}

/// One player's frame: four lines and the name (created once, then moved).
static function ShowFrame(UIFacilityGrid Grid, int Slot, bool bShow, float X, float Y, float W, float H, int Inset)
{
	local UIPanel Line;
	local UIText Tag;
	local name LineName;
	local int Side;

	for (Side = 0; Side < 4; ++Side)
	{
		LineName = name("UR_Frame_" $ Slot $ "_" $ Side);
		Line = Grid.GetChildByName(LineName, false);
		if (Line == none)
		{
			if (!bShow)
				continue;
			Line = Grid.Spawn(class'UIPanel', Grid).InitPanel(LineName, class'UIUtilities_Controls'.const.MC_GenericPixel);
			Line.SetColor(class'UR_Players'.static.SlotHtmlColor(Slot));
			Line.SetAlpha(90);
			Line.bShouldPlayGenericUIAudioEvents = false;
			Line.DisableMouseHit();
		}
		if (!bShow)
		{
			Line.Hide();
			continue;
		}
		switch (Side)
		{
		case 0: Line.SetPosition(X, Y); Line.SetSize(W, FRAME_SIZE); break;                  // top
		case 1: Line.SetPosition(X, Y + H - FRAME_SIZE); Line.SetSize(W, FRAME_SIZE); break; // bottom
		case 2: Line.SetPosition(X, Y); Line.SetSize(FRAME_SIZE, H); break;                  // left
		case 3: Line.SetPosition(X + W - FRAME_SIZE, Y); Line.SetSize(FRAME_SIZE, H); break; // right
		}
		Line.Show();
	}
	Tag = UIText(Grid.GetChildByName(name("UR_FrameTag_" $ Slot), false));
	if (Tag == none)
	{
		if (!bShow)
			return;
		Tag = Grid.Spawn(class'UIText', Grid).InitText(name("UR_FrameTag_" $ Slot));
		Tag.SetHtmlText(class'UIUtilities_Text'.static.GetColoredText(class'UR_Players'.static.ColoredSlotLabel(Slot), eUIState_Normal, 18));
		Tag.SetSize(200, 24);
		Tag.DisableMouseHit();
	}
	if (!bShow)
	{
		Tag.Hide();
		return;
	}
	Tag.SetPosition(X + FRAME_SIZE + 4, Y + H - FRAME_SIZE - 26 - Inset * 3); // (inside its frame; the next player's one line higher)
	Tag.Show();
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
	local UR_NetSpike Spike;
	local UIPanel List;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	List = Spike.PlacesScreen != none ? Spike.PlacesScreen.GetChildByName('UR_PlayerPlaces', false) : none;
	return List != none && List.bIsVisible;
}
