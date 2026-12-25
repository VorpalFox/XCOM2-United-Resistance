//---------------------------------------------------------------------------------------
//  FILE:    UR_NarrativeMgr.uc
//  PURPOSE: Replaces UINarrativeMgr, the game's queue of narrative moments (ModClassOverrides). A full-screen movie
//           holds the whole game while it plays (XComPresentationLayerBase.UIPlayMovie -> XComEngine.WaitForMovie, on the
//           game's own thread): no frame, so nothing on the network, up to 98 s (measured, CIN_TP_WelcomeResistance).
//           With other players, they are told first (UR_Latency.TellHeld) and the movie starts TOLD_DELAY later, the time
//           for the message to leave (and for UR_NarrativeSync to send the host's movie to the players).
//---------------------------------------------------------------------------------------

class UR_NarrativeMgr extends UINarrativeMgr;

const TOLD_DELAY = 0.3; // seconds between the message and the movie

var XComNarrativeMoment ToldMoment; // the movie announced, about to start
var bool bToldMuffle;               // BeginConversation's parameter for it
var bool bToldPending;              // announced, not started yet

simulated function BeginConversation(optional bool bMuffleVOOnly = true)
{
	if (bPaused || `XENGINE.IsLoadingAudioPlaying() || !HoldsGame() || !class'UR_Latency'.static.TellHeld(true))
	{
		super.BeginConversation(bMuffleVOOnly);
		return;
	}
	ToldMoment = m_arrConversations[0].NarrativeMoment;
	bToldMuffle = bMuffleVOOnly;
	bToldPending = true;
	SetTimer(TOLD_DELAY, false, 'BeginToldMovie', self);
}

/// The players know: the movie. The next one of the queue may be announced before this returns: still held then.
simulated function BeginToldMovie()
{
	bToldPending = false;
	if (HoldsGame() && m_arrConversations[0].NarrativeMoment == ToldMoment)
		super.BeginConversation(bToldMuffle);
	if (!bToldPending)
		class'UR_Latency'.static.TellHeld(false);
}

/// The moment to play is a movie the game waits for.
simulated function bool HoldsGame()
{
	return m_arrConversations.Length > 0 && m_arrConversations[0].NarrativeMoment != none
		&& m_arrConversations[0].NarrativeMoment.eType == eNarrMoment_Bink && m_arrConversations[0].NarrativeMoment.strBink != ""
		&& !m_arrConversations[0].NarrativeMoment.PlayBinkOverGameplay;
}
