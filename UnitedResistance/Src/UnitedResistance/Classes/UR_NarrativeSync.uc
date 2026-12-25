//---------------------------------------------------------------------------------------
//  FILE:    UR_NarrativeSync.uc
//  PURPOSE: Level 3: the host's narrative moments on the Avenger, played on the clients too. The cinematics of a
//           room's first visit (e.g. the labs), the advisors' lines, the videos... are narrative moments
//           (XComNarrativeMoment) that the campaign's objectives start on the host only (X2ObjectiveTemplate's narrative
//           triggers, on events: the client's history comes from the host, its events do not fire). They all go
//           through the narrative manager (XComPresentationLayerBase.UINarrative -> UINarrativeMgr.AddConversation):
//           the host looks at its queues each tick and sends each new moment (its object path, its conversation);
//           the client loads it and plays it the same way, without the host's callbacks (gameplay stays the host's).
//---------------------------------------------------------------------------------------

class UR_NarrativeSync extends Object;

const DEPARTURE_MOVIE = "X2NarrativeMoments.Strategy.GP_DarkVolunteerPT2_a"; // the final mission's departure (PlayFinalDeparture)
const CMD_NARRATIVE = "UR_Narrative"; // H -> C (all): string path of the XComNarrativeMoment, string conversation (cue name)

/// Host on the Avenger (UR_PostMission.HostTick): the moments that came in the narrative manager's queues since the last
/// tick go to the players.
static function HostTick(UR_NetSpike Spike)
{
	local UINarrativeMgr Mgr;
	local array<string> Keys;
	local array<name> Cues;
	local array<XComNarrativeMoment> Moments;
	local array<byte> Params;
	local string Key;
	local int Idx;

	if (`HQPRES == none)
		return;
	Mgr = `HQPRES.m_kNarrativeUIMgr;
	if (Mgr == none)
	{
		Spike.HostNarrativeKeys.Length = 0;
		return;
	}
	for (Idx = 0; Idx < Mgr.PendingConversations.Length; ++Idx)
		AddMoment(Mgr.PendingConversations[Idx].NarrativeMoment, Mgr.PendingConversations[Idx].CueName, Moments, Cues);
	for (Idx = 0; Idx < Mgr.m_arrConversations.Length; ++Idx)
		AddMoment(Mgr.m_arrConversations[Idx].NarrativeMoment, Mgr.m_arrConversations[Idx].CueName, Moments, Cues);
	for (Idx = 0; Idx < Mgr.m_arrVOOnlyConversations.Length; ++Idx)
		AddMoment(Mgr.m_arrVOOnlyConversations[Idx].NarrativeMoment, Mgr.m_arrVOOnlyConversations[Idx].CueName, Moments, Cues);
	for (Idx = 0; Idx < Moments.Length; ++Idx)
	{
		Key = PathName(Moments[Idx]) $ "|" $ Cues[Idx];
		Keys.AddItem(Key);
		if (Spike.HostNarrativeKeys.Find(Key) != INDEX_NONE)
			continue; // already sent while it waits or plays
		Params.Length = 0;
		class'UR_Players'.static.AddString(PathName(Moments[Idx]), Params);
		class'UR_Players'.static.AddString(string(Cues[Idx]), Params);
		class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_NARRATIVE, Params);
		++Spike.NumNarrativesSent;
		class'UR_Log'.static.Add("NarrativeSync: our narrative " $ Key $ " sent to the players");
	}
	Spike.HostNarrativeKeys = Keys;
}

static function AddMoment(XComNarrativeMoment Moment, name Cue, out array<XComNarrativeMoment> Moments, out array<name> Cues)
{
	if (Moment == none)
		return;
	Moments.AddItem(Moment);
	Cues.AddItem(Cue);
}

/// Client: the host plays this narrative moment: we play it too (no callback: what it unlocks is the host's).
static function OnReceive(array<byte> Params)
{
	local UR_NetSpike Spike;
	local XComPresentationLayerBase Pres;
	local XComNarrativeMoment Moment;
	local string Path, Cue;

	Path = class'UR_Players'.static.GetString(Params);
	Cue = class'UR_Players'.static.GetString(Params);
	if (Path ~= DEPARTURE_MOVIE)
		return; // played as our own squad screen closes
	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || XComHQPresentationLayer(Pres) == none)
	{
		class'UR_Log'.static.Add("NarrativeSync: the host's narrative " $ Path $ " ignored (not on the Avenger)");
		return;
	}
	Moment = XComNarrativeMoment(DynamicLoadObject(Path, class'XComNarrativeMoment'));
	if (Moment == none)
	{
		class'UR_Log'.static.Add("NarrativeSync: the host's narrative " $ Path $ " not found here");
		return;
	}
	Play(Pres, Moment, name(Cue));
	if (Spike != none)
	{
		++Spike.NumNarrativesPlayed;
		Spike.NarrativesPlayed.AddItem(Path);
	}
	class'UR_Log'.static.Add("NarrativeSync: playing the host's narrative " $ Path $ " (" $ Cue $ ")");
}

/// A narrative moment played here, without callback.
static function Play(XComPresentationLayerBase Pres, XComNarrativeMoment Moment, optional name Cue)
{
	// (the game makes the manager only in a standalone game)
	if (Pres.m_kNarrativeUIMgr == none)
		Pres.m_kNarrativeUIMgr = new(Pres) class'UINarrativeMgr';
	if (Pres.m_kNarrativeUIMgr.AddConversation(Cue, none, none, Moment, none, vect(0, 0, 0), false, 0.5))
		Pres.CheckNarrative();
}

/// Client, the squad leaving for the final mission (UR_UISquadSelect.GoToGeoscape): the host's game plays the Dark
/// Volunteer's movie as its squad screen closes, held by it for 100 s (playtest of 2026-12-21: the client saw
/// nothing, then took the silent host for a dead connection). The same movie here, at the same moment (our game held as
/// long: no silence counted, UR_Latency.OWN_FREEZE); the hallway's map for the host's next moments (sent once its movie
/// is over).
static function PlayFinalDeparture()
{
	if (`HQPRES == none)
		return;
	class'UR_Log'.static.Add("NarrativeSync: the final mission's departure movie played here, as on the host");
	`MAPS.AddStreamingMap("CIN_TP_Dark_Volunteer_pt2_Hallway_Narr", vect(0, 0, 0), Rot(0, 0, 0), true, false, true);
	class'Engine'.static.GetEngine().bDontSilenceGameAudioDuringBink = true; // (as the host: the movie's sound is a Wwise event)
	Play(`HQPRES, XComNarrativeMoment'X2NarrativeMoments.Strategy.GP_DarkVolunteerPT2_a');
}
