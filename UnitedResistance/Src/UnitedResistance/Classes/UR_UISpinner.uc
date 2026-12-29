//---------------------------------------------------------------------------------------
//  FILE:    UR_UISpinner.uc
//  PURPOSE: A small loading wheel: a ring of dots, one brighter than the others going round. Drawn with the game's
//           plain pixel (the game has no such control, and an image turns around its corner, not its centre).
//---------------------------------------------------------------------------------------

class UR_UISpinner extends UIPanel;

const NUM_DOTS = 8;
const DOT_SIZE = 5;
const STEP_TIME = 0.1;  // seconds: a turn takes NUM_DOTS of them
const MIN_ALPHA = 15;

var array<UIPanel> Dots;
var int Head; // the brightest dot

simulated function UR_UISpinner InitSpinner(name InitName, float Diameter)
{
	local UIPanel Dot;
	local float Angle, Radius;
	local int Idx;

	InitPanel(InitName);
	Radius = (Diameter - DOT_SIZE) / 2;
	for (Idx = 0; Idx < NUM_DOTS; ++Idx)
	{
		Angle = 2 * Pi * Idx / NUM_DOTS;
		Dot = Spawn(class'UIPanel', self).InitPanel(name("UR_Dot" $ Idx), class'UIUtilities_Controls'.const.MC_GenericPixel);
		Dot.SetSize(DOT_SIZE, DOT_SIZE);
		Dot.SetPosition(Radius * (1 + Sin(Angle)), Radius * (1 - Cos(Angle)));
		Dot.SetColor(class'UIUtilities_Colors'.const.NORMAL_HTML_COLOR);
		Dots.AddItem(Dot);
	}
	Turn();
	SetTimer(STEP_TIME, true, nameof(Turn));
	return self;
}

/// One step: each dot fainter the further it is behind the head.
simulated function Turn()
{
	local int Idx, Behind;

	if (!bIsVisible)
		return;
	Head = (Head + 1) % NUM_DOTS;
	for (Idx = 0; Idx < NUM_DOTS; ++Idx)
	{
		Behind = (Head - Idx + NUM_DOTS) % NUM_DOTS;
		Dots[Idx].SetAlpha(Max(MIN_ALPHA, 100 - Behind * 14));
	}
}

defaultproperties
{
	bIsNavigable = false
}
