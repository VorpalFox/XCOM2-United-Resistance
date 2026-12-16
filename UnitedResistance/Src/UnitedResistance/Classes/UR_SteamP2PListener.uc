//---------------------------------------------------------------------------------------
//  FILE:    UR_SteamP2PListener.uc
//  PURPOSE: #108: on every screen, a UR_SteamP2P on the current map while a Steam session is hosted or joined.
//---------------------------------------------------------------------------------------

class UR_SteamP2PListener extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	class'UR_SteamP2P'.static.Ensure();
}

defaultproperties
{
	ScreenClass = none // every screen
}
