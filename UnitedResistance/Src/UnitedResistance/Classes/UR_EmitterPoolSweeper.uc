//---------------------------------------------------------------------------------------
//  FILE:    UR_EmitterPoolSweeper.uc
//  PURPOSE: #92, a base game leak: X2UnifiedProjectile takes its particle systems from the world's emitter pool, then
//           clears their OnSystemFinished delegate (the pool's), so they are never given back: the pool keeps every
//           projectile effect of the mission, memory grows and the frame rate drops with each shot (suppression:
//           much worse). In co-op every player visualizes every shot.
//           Every SWEEP_INTERVAL, the pool's components without a delegate, inactive and finished for GRACE seconds
//           (smoke and trails faded) are given back to the pool (EmitterPool.OnParticleSystemFinished), as the
//           Community Highlander does for the projectiles (its issue 720). Nothing is done when the Highlander is
//           loaded (it returns them itself), nor with bEnabled off (XComGame.ini).
//           The measure the issue asked for: the pool's size is logged every LOG_INTERVAL.
//           Spawned in the mission's map by UR_TurnStatusListener (host and clients), it dies with the map: no
//           reference to a component survives it. Works during a co-op session only, as the mod's other fixes.
//---------------------------------------------------------------------------------------

class UR_EmitterPoolSweeper extends Actor config(Game);

const SWEEP_INTERVAL = 5.0;   // seconds between two sweeps
const GRACE = 30.0;           // seconds a component stays finished and orphan before it goes back to the pool
const LOG_INTERVAL = 60.0;    // seconds between two logs of the pool's size

struct UR_Orphan
{
	var ParticleSystemComponent PSC;
	var float Since;           // RealTimeSeconds when it was first seen orphan
};

var config bool bEnabled;      // give the orphans back (off: only the pool's size is logged)

var array<UR_Orphan> Orphans;
var bool bHighlander;          // the Highlander's own fix is there
var int NumReturned;
var float LastLogTime;

/// Spawned once per map (UR_TurnStatusListener.OnInit).
static function SpawnIfNeeded(Actor Spawner)
{
	local UR_EmitterPoolSweeper Sweeper;

	foreach Spawner.DynamicActors(class'UR_EmitterPoolSweeper', Sweeper)
		return;
	Spawner.Spawn(class'UR_EmitterPoolSweeper');
}

event PostBeginPlay()
{
	super.PostBeginPlay();
	bHighlander = DynamicLoadObject("XComGame.CHEmitterPoolDelayedReturner", class'Class', true) != none;
	LastLogTime = WorldInfo.RealTimeSeconds;
	SetTimer(SWEEP_INTERVAL, true, nameof(Sweep));
	class'UR_Log'.static.Add("EmitterPool: sweeper on" $ (bHighlander ? " (Highlander: its own fix, only the size logged)" : (bEnabled ? "" : " (bEnabled off: only the size logged)")));
}

function Sweep()
{
	local EmitterPool Pool;
	local float Now;

	Pool = WorldInfo.MyEmitterPool;
	if (Pool == none || !class'UR_Session'.static.IsCoopSessionActive())
		return;
	Now = WorldInfo.RealTimeSeconds;
	if (bEnabled && !bHighlander)
		ReturnOrphans(Pool, Now);
	if (Now - LastLogTime < LOG_INTERVAL && Now >= LastLogTime)
		return;
	LastLogTime = Now;
	class'UR_Log'.static.Add("EmitterPool: " $ Pool.ActiveComponents.Length $ " active component(s), " $ Orphans.Length
		$ " orphan(s) waiting, " $ NumReturned $ " given back so far");
}

function ReturnOrphans(EmitterPool Pool, float Now)
{
	local ParticleSystemComponent PSC;
	local UR_Orphan Orphan;
	local int Idx;

	// 1) Those no longer orphan (back in use, given back by someone else) are forgotten
	for (Idx = Orphans.Length - 1; Idx >= 0; --Idx)
	{
		if (!IsOrphan(Orphans[Idx].PSC) || Pool.ActiveComponents.Find(Orphans[Idx].PSC) == INDEX_NONE)
			Orphans.Remove(Idx, 1);
	}
	// 2) The new ones
	foreach Pool.ActiveComponents(PSC)
	{
		if (IsOrphan(PSC) && Orphans.Find('PSC', PSC) == INDEX_NONE)
		{
			Orphan.PSC = PSC;
			Orphan.Since = Now;
			Orphans.AddItem(Orphan);
		}
	}
	// 3) Orphan for GRACE: back to the pool (never with none: the pool's function crashes on it, Highlander issue 1201)
	for (Idx = Orphans.Length - 1; Idx >= 0; --Idx)
	{
		if (Now - Orphans[Idx].Since < GRACE && Now >= Orphans[Idx].Since)
			continue;
		if (Orphans[Idx].PSC != none)
		{
			Pool.OnParticleSystemFinished(Orphans[Idx].PSC);
			++NumReturned;
		}
		Orphans.Remove(Idx, 1);
	}
}

/// Left by its user: no delegate (the pool's was cleared), not active, all its particles gone.
static function bool IsOrphan(ParticleSystemComponent PSC)
{
	return PSC != none && PSC.OnSystemFinished == none && !PSC.bIsActive && PSC.HasCompleted();
}

defaultproperties
{
	bHidden = true
}
