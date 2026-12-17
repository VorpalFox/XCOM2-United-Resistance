//---------------------------------------------------------------------------------------
//  FILE:    UR_ImmediateEventListenerTemplate.uc
//  PURPOSE: An event listener template whose events are heard at once (ELD_Immediate), inside the game state that
//           triggers them, still open to changes. The game's own template only registers ELD_OnStateSubmitted (the
//           Highlander's CHEventListenerTemplate does both, but the mod does not need the Highlander).
//---------------------------------------------------------------------------------------

class UR_ImmediateEventListenerTemplate extends X2EventListenerTemplate;

function RegisterForEvents()
{
	local X2EventManager EventManager;
	local X2EventListenerTemplate_EventCallbackPair EventPair;
	local Object SelfObject;

	EventManager = `XEVENTMGR;
	SelfObject = self;
	foreach EventsToRegister(EventPair)
	{
		if (EventPair.Callback != none)
			EventManager.RegisterForEvent(SelfObject, EventPair.EventName, EventPair.Callback, ELD_Immediate);
	}
}
