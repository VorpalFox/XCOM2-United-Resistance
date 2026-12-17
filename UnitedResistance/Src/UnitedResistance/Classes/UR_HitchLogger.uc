//---------------------------------------------------------------------------------------
//  FILE:    UR_HitchLogger.uc
//  PURPOSE: #81, measure first: which Avenger screens the base game rebuilds slowly, solo included. Every frame of
//           HITCH_SECONDS or more on the Avenger is counted; one coming right after a screen event (opened, back on
//           top, closed: UR_HitchListener) is logged with that screen, the likely rebuild. Every SUMMARY_INTERVAL, the
//           count and the worst frame. A profiler-less look: it says where to profile, not why.
//           Spawned in the Avenger's map by UR_HitchListener, it dies with the map. Off with bEnabled (XComGame.ini).
//---------------------------------------------------------------------------------------

class UR_HitchLogger extends Actor config(Game);

const HITCH_SECONDS = 0.1;     // a frame this long or more is a hitch (10 frames per second)
const EVENT_WINDOW = 1.0;      // seconds after a screen event a hitch is put on that screen
const SUMMARY_INTERVAL = 60.0; // seconds between two summaries

var config bool bEnabled;

var float LastTickTime;
var string LastScreenEvent;    // "opened UIArmory_MainMenu"...
var float LastScreenEventTime;
var int NumHitches;            // since the last summary
var float WorstHitch;
var string WorstAt;
var float LastSummaryTime;

/// UR_HitchListener: a screen of the Avenger opened, came back on top or closed.
static function NoteScreenEvent(string What, UIScreen Screen)
{
	local UR_HitchLogger Logger;

	if (!default.bEnabled || Screen == none || Screen.Movie == none || XComHQPresentationLayer(Screen.Movie.Pres) == none)
		return;
	Logger = FindOrSpawn(Screen);
	Logger.LastScreenEvent = What @ Screen.Class.Name;
	Logger.LastScreenEventTime = Logger.WorldInfo.RealTimeSeconds;
}

static function UR_HitchLogger FindOrSpawn(Actor Spawner)
{
	local UR_HitchLogger Logger;

	foreach Spawner.DynamicActors(class'UR_HitchLogger', Logger)
		return Logger;
	return Spawner.Spawn(class'UR_HitchLogger');
}

event PostBeginPlay()
{
	super.PostBeginPlay();
	LastSummaryTime = WorldInfo.RealTimeSeconds;
	class'UR_Log'.static.Add("Perf: Avenger hitches logged (frames of " $ int(HITCH_SECONDS * 1000) $ " ms or more)");
}

event Tick(float DeltaTime)
{
	local float Now, Frame;

	super.Tick(DeltaTime);
	// (real time: the geoscape's time compression doesn't count)
	Now = WorldInfo.RealTimeSeconds;
	Frame = Now - LastTickTime;
	if (LastTickTime > 0 && Frame >= HITCH_SECONDS)
		OnHitch(Frame, Now);
	LastTickTime = Now;
	if (Now - LastSummaryTime >= SUMMARY_INTERVAL)
		LogSummary(Now);
}

function OnHitch(float Frame, float Now)
{
	local string Where;

	Where = CurrentScreenName();
	++NumHitches;
	if (Frame > WorstHitch)
	{
		WorstHitch = Frame;
		WorstAt = Where;
	}
	if (LastScreenEvent != "" && Now - LastScreenEventTime <= EVENT_WINDOW)
		class'UR_Log'.static.Add("Perf: frame of " $ int(Frame * 1000) $ " ms on " $ Where $ ", " $ int((Now - LastScreenEventTime) * 1000) $ " ms after: " $ LastScreenEvent);
}

function LogSummary(float Now)
{
	if (NumHitches > 0)
		class'UR_Log'.static.Add("Perf: " $ NumHitches $ " frame(s) of " $ int(HITCH_SECONDS * 1000) $ " ms or more in the last " $ int(Now - LastSummaryTime)
			$ " s, the worst " $ int(WorstHitch * 1000) $ " ms on " $ WorstAt);
	NumHitches = 0;
	WorstHitch = 0;
	WorstAt = "";
	LastSummaryTime = Now;
}

function string CurrentScreenName()
{
	local XComPlayerController PC;
	local UIScreen Screen;

	PC = XComPlayerController(GetALocalPlayerController());
	Screen = (PC != none && PC.Pres != none) ? PC.Pres.ScreenStack.GetCurrentScreen() : none;
	return Screen != none ? string(Screen.Class.Name) : "no screen";
}

defaultproperties
{
	bAlwaysTick=true // (paused: still ticked, or the pause would count as one long frame)
}
