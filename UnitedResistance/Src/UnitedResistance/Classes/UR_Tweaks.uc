//---------------------------------------------------------------------------------------
//  FILE:    UR_Tweaks.uc
//  PURPOSE: The mod's optional gameplay tweaks, each switched on or off by the host for its sessions (UR_UITweaks,
//           from the TWEAKS button of the main menu's co-op box while hosting): every tweak on by default.
//           - Pair Programming (#111, UR_HackAssist): +1 hacking after each hack, the Specialists' help, and its GTS
//             unlock (off: hidden from the GTS; already bought, it does nothing);
//           - cross-player bonds (#112, UR_CrossPlayerBonds): faster cohesion between two players' soldiers, and the
//             cohesion lost when a soldier is given.
//           What a tweak already gave stays (hacking points, cohesion): off, it only stops giving.
//           The host's choice rules (its rules run there): kept in its settings (UR_Settings.DisabledTweaks), sent to
//           every player with the roster and at each change (CMD_TWEAKS), read by the clients for what they show
//           (the hacking screen's chance, the give screen's warning). Solo: the player's own settings.
//---------------------------------------------------------------------------------------

class UR_Tweaks extends Object;

const TWEAK_PAIR_PROGRAMMING = 0;
const TWEAK_CROSS_BONDS = 1;
const NUM_TWEAKS = 2;

const CMD_TWEAKS = "UR_Tweaks"; // H -> C (all): string the tweaks switched off (their keys, comma separated)

var localized array<string> m_strNames;        // by TWEAK_...
var localized array<string> m_strDescriptions; // by TWEAK_...

/// The key kept in the settings (stable: not the localized name).
static function string KeyOf(int Tweak)
{
	switch (Tweak)
	{
	case TWEAK_PAIR_PROGRAMMING: return "PairProgramming";
	case TWEAK_CROSS_BONDS: return "CrossPlayerBonds";
	}
	return "";
}

/// On for this game: the host's choice for a client in a session, else this game's own.
static function bool IsOn(int Tweak)
{
	local UR_NetSpike Spike;
	local array<string> Off;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	ParseStringIntoArray((Spike != none && class'UR_NetSpike'.static.GetRole() == "client") ? Spike.HostDisabledTweaks : class'UR_Settings'.default.DisabledTweaks,
		Off, ",", true);
	return Off.Find(KeyOf(Tweak)) == INDEX_NONE;
}

/// Host or solo: switched on or off, kept, applied (the GTS's list) and sent to the players.
static function SetOn(int Tweak, bool bOn)
{
	local array<string> Off;
	local string Text;
	local int Idx;

	ParseStringIntoArray(class'UR_Settings'.default.DisabledTweaks, Off, ",", true);
	Off.RemoveItem(KeyOf(Tweak));
	if (!bOn)
		Off.AddItem(KeyOf(Tweak));
	for (Idx = 0; Idx < Off.Length; ++Idx)
		Text $= (Idx == 0 ? "" : ",") $ Off[Idx];
	class'UR_Settings'.static.SetDisabledTweaks(Text);
	class'UR_Log'.static.Add("Tweaks: " $ KeyOf(Tweak) $ (bOn ? " on" : " off") $ " ('" $ Text $ "')");
	ApplyAcademy();
	if (class'UR_NetSpike'.static.GetRole() == "host")
		SendTweaks();
}

/// The mod's GTS unlocks in the GTS's list or not, as the tweaks are (read by the GTS screen when it opens).
static function ApplyAcademy()
{
	local array<X2DataTemplate> Templates;
	local X2DataTemplate Template;
	local X2FacilityTemplate Facility;
	local bool bOn;

	bOn = IsOn(TWEAK_PAIR_PROGRAMMING);
	class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindDataTemplateAllDifficulties('OfficerTrainingSchool', Templates);
	foreach Templates(Template)
	{
		Facility = X2FacilityTemplate(Template);
		if (Facility == none)
			continue;
		Facility.SoldierUnlockTemplates.RemoveItem(class'UR_HackAssist'.const.PAIR_PROGRAMMING);
		if (bOn)
			Facility.SoldierUnlockTemplates.AddItem(class'UR_HackAssist'.const.PAIR_PROGRAMMING);
	}
}

/// Host: the tweaks to every player (with the roster: on every arrival and change of the players; and at each change).
static function SendTweaks()
{
	local array<byte> Params;

	class'UR_Players'.static.AddString(class'UR_Settings'.default.DisabledTweaks, Params);
	class'UR_Players'.static.SendToSlot(class'UR_Players'.const.ALL_SLOTS, CMD_TWEAKS, Params);
}

static function ReceiveTweaks(array<byte> Params)
{
	local UR_NetSpike Spike;
	local string Off;

	Spike = class'X2DownloadableContentInfo_UnitedResistance'.static.FindNetSpike();
	if (Spike == none)
		return;
	Off = class'UR_Players'.static.GetString(Params);
	if (Off != Spike.HostDisabledTweaks)
		class'UR_Log'.static.Add("Tweaks: the host's tweaks switched off now '" $ Off $ "'");
	Spike.HostDisabledTweaks = Off;
	ApplyAcademy();
}
