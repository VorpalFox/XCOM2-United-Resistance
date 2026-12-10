//---------------------------------------------------------------------------------------
//  FILE:    UR_ScreenCapture.uc
//  PURPOSE: Bug reports: a picture of what the player sees, taken when REPORT A BUG is clicked and sent with the
//           game's history (UR_ReportSender, the report's 4th section). Nothing is written on the player's disk.
//
//           The engine gives the script no way to read the screen itself, and the console's "shot" writes a file the
//           mod cannot read. The game's photobooth does it another way: a scene capture renders the 3D scene into a
//           texture, then X2Photobooth.StartReadingPixels copies the texture's pixels into X2Photobooth.PixelData,
//           readable from the script. Here the same, from the player's camera. The capture sees the 3D scene only: no
//           interface (neither the report form nor the HUD).
//---------------------------------------------------------------------------------------

class UR_ScreenCapture extends Actor;

const WIDTH = 1920;
const TIMEOUT = 5.0;

enum EURCaptureState
{
	eURCapture_Rendering,
	eURCapture_Reading,
	eURCapture_Done,
	eURCapture_Failed
};

var SceneCapture2DComponent Capture;
var TextureRenderTarget2D Target;
var X2Photobooth Reader;
var EURCaptureState CaptureState;
var array<Color> Pixels;
var int SizeX, SizeY;
var float StartTime;
var string FailReason;

/// Renders the player's view into a texture (OnCaptured once rendered).
function Start()
{
	local PlayerController PC;
	local LocalPlayer Player;
	local Vector2D ViewSize;
	local vector ViewLocation;
	local rotator ViewRotation;

	StartTime = WorldInfo.RealTimeSeconds;
	PC = GetALocalPlayerController();
	Player = PC != none ? LocalPlayer(PC.Player) : none;
	if (Player == none || Player.ViewportClient == none)
	{
		Fail("no local player");
		return;
	}
	Player.ViewportClient.GetViewportSize(ViewSize);
	SizeX = WIDTH;
	SizeY = ViewSize.X > 0 ? int(WIDTH * ViewSize.Y / ViewSize.X) : WIDTH * 9 / 16;
	PC.GetPlayerViewPoint(ViewLocation, ViewRotation);

	// (as the photobooth's final poster: X2Photobooth.InitializeTextures)
	Target = class'TextureRenderTarget2D'.static.Create(SizeX, SizeY, PF_A8R8G8B8, MakeLinearColor(0, 0, 0, 1), false, false, true, self);
	Target.SRGB = false;
	Capture.SetCaptureParameters(Target, PC.GetFOVAngle(), Capture.NearPlane, Capture.FarPlane);
	Capture.SetView(ViewLocation, ViewRotation);
	Capture.OnCaptureFinished = OnCaptured;
	Capture.SetEnabled(true);
	class'UR_Log'.static.Add("ScreenCapture: rendering " $ SizeX $ "x" $ SizeY $ " (viewport " $ int(ViewSize.X) $ "x" $ int(ViewSize.Y) $ ", FOV " $ PC.GetFOVAngle() $ ")");
}

function OnCaptured(TextureRenderTarget2D RenderTarget)
{
	Capture.SetEnabled(false);
	if (CaptureState != eURCapture_Rendering)
		return;
	// The pixels' reader: the game's photobooth (StartReadingPixels is its own native function)
	Reader = class'X2Photobooth'.static.GetPhotobooth();
	if (Reader == none)
	{
		Fail("no photobooth to read the pixels");
		return;
	}
	Reader.StartReadingPixels(RenderTarget);
	CaptureState = eURCapture_Reading;
}

event Tick(float DeltaTime)
{
	super.Tick(DeltaTime);
	if (CaptureState == eURCapture_Reading && Reader.ReadingPixelsComplete())
	{
		Pixels = Reader.PixelData;
		Reader.PixelData.Length = 0;
		if (Pixels.Length != SizeX * SizeY)
		{
			Fail(Pixels.Length $ " pixels read, " $ SizeX * SizeY $ " expected");
			return;
		}
		CaptureState = eURCapture_Done;
		class'UR_Log'.static.Add("ScreenCapture: " $ SizeX $ "x" $ SizeY $ " read in " $ int((WorldInfo.RealTimeSeconds - StartTime) * 1000) $ " ms");
		return;
	}
	if ((CaptureState == eURCapture_Rendering || CaptureState == eURCapture_Reading) && WorldInfo.RealTimeSeconds - StartTime > TIMEOUT)
		Fail(CaptureState == eURCapture_Rendering ? "not rendered" : "pixels not read");
}

function Fail(string Reason)
{
	if (Capture != none)
		Capture.SetEnabled(false);
	CaptureState = eURCapture_Failed;
	FailReason = Reason;
	Pixels.Length = 0;
	class'UR_Log'.static.Add("ScreenCapture: failed, " $ Reason);
}

/// Still on its way (the report waits for it).
function bool IsPending()
{
	return CaptureState == eURCapture_Rendering || CaptureState == eURCapture_Reading;
}

/// For the report's summary.
function string Describe()
{
	switch (CaptureState)
	{
	case eURCapture_Done:
		return SizeX $ "x" $ SizeY;
	case eURCapture_Failed:
		return "failed: " $ FailReason;
	default:
		return "pending";
	}
}

defaultproperties
{
	// (as the photobooth's final poster: X2Photobooth's SceneCapture2DComponent1, without its photobooth settings)
	Begin Object Class=SceneCapture2DComponent Name=SceneCapture2DComponent0
		bSkipUpdateIfOwnerOccluded = false
		MaxUpdateDist = 0.0
		MaxStreamingUpdateDist = 0.0
		bUpdateMatrices = false
		bEnabled = false
		RenderChannels = (MainScene = true, SecondaryScene = true)
		FrameRate = 0
		m_nRenders = 1
		NearPlane = 10
		FarPlane = 0
		ViewMode = SceneCapView_Lit
		bEnableAmbient = true
		bEnableSSReflections = true
		bEnablePostProcess = true
		bEnableSSAO = true
		bEnableFog = true
		ClearColor = (R = 0, G = 0, B = 0, A = 255)
		bUseMainScenePostProcessSettings = true
	End Object
	Capture = SceneCapture2DComponent0
	Components.Add(SceneCapture2DComponent0)

	bHidden = true
	bAlwaysTick = true
}
