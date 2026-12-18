//---------------------------------------------------------------------------------------
//  FILE:    UR_HitchLogger.uc
//  PURPOSE: #81, measure first: which Avenger screens the base game rebuilds slowly, solo included. Every frame of
//           HITCH_MS or more on the Avenger is counted; one coming right after a screen event (opened, back on
//           top, closed: UR_HitchListener) is logged with that screen, the likely rebuild. Every SUMMARY_INTERVAL, the
//           count and the worst frame. A profiler-less look: it says where to profile, not why.
//           Timed with the wall clock (WallMs): the engine clamps each frame to 200 ms (RealTimeSeconds included), and
//           Actor.Clock is off in this build (0 every time).
//           Spawned in the Avenger's map by UR_HitchListener, it dies with the map. Off with bEnabled (XComGame.ini).
//---------------------------------------------------------------------------------------

class UR_HitchLogger extends Actor config(Game);

const HITCH_MS = 100;          // a frame this long or more is a hitch (10 frames per second)
const EVENT_WINDOW_MS = 1000;  // after a screen event, a hitch is put on that screen
const SUMMARY_INTERVAL_MS = 60000;
const DAY_MS = 86400000;

var config bool bEnabled;

var int LastTickMs;
var string LastScreenEvent;    // "opened UIArmory_MainMenu"...
var int LastScreenEventMs;
var int NumHitches;            // since the last summary
var int WorstHitch;            // ms
var string WorstAt;
var int LastSummaryMs;

/// The wall clock, in ms since midnight (Object.GetSystemTime: about 1 to 16 ms steps on Windows, not clamped).
static function int WallMs(Object Obj)
{
	local int Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec;

	Obj.GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec);
	return ((Hour * 60 + Min) * 60 + Sec) * 1000 + MSec;
}

/// Ms from Start to End, across midnight.
static function int ElapsedMs(int Start, int End)
{
	return End >= Start ? End - Start : End + DAY_MS - Start;
}

/// UR_HitchListener: a screen of the Avenger opened, came back on top or closed.
static function NoteScreenEvent(string What, UIScreen Screen)
{
	local UR_HitchLogger Logger;

	if (!default.bEnabled || Screen == none || Screen.Movie == none || XComHQPresentationLayer(Screen.Movie.Pres) == none)
		return;
	Logger = FindOrSpawn(Screen);
	Logger.LastScreenEvent = What @ Screen.Class.Name;
	Logger.LastScreenEventMs = WallMs(Logger);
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
	LastSummaryMs = WallMs(self);
	class'UR_Log'.static.Add("Perf: Avenger hitches logged (frames of " $ HITCH_MS $ " ms or more, wall clock)");
}

event Tick(float DeltaTime)
{
	local int Now, Frame;

	super.Tick(DeltaTime);
	// (real time: the geoscape's time compression doesn't count)
	Now = WallMs(self);
	Frame = ElapsedMs(LastTickMs, Now);
	if (LastTickMs > 0 && Frame >= HITCH_MS)
		OnHitch(Frame, Now);
	LastTickMs = Now;
	if (ElapsedMs(LastSummaryMs, Now) >= SUMMARY_INTERVAL_MS)
		LogSummary(Now);
}

function OnHitch(int Frame, int Now)
{
	local string Where;

	Where = CurrentScreenName();
	++NumHitches;
	if (Frame > WorstHitch)
	{
		WorstHitch = Frame;
		WorstAt = Where;
	}
	if (LastScreenEvent != "" && ElapsedMs(LastScreenEventMs, Now) <= EVENT_WINDOW_MS)
		class'UR_Log'.static.Add("Perf: frame of " $ Frame $ " ms on " $ Where $ ", " $ ElapsedMs(LastScreenEventMs, Now) $ " ms after: " $ LastScreenEvent);
}

function LogSummary(int Now)
{
	if (NumHitches > 0)
		class'UR_Log'.static.Add("Perf: " $ NumHitches $ " frame(s) of " $ HITCH_MS $ " ms or more in the last " $ ElapsedMs(LastSummaryMs, Now) / 1000
			$ " s, the worst " $ WorstHitch $ " ms on " $ WorstAt);
	NumHitches = 0;
	WorstHitch = 0;
	WorstAt = "";
	LastSummaryMs = Now;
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
