std = "lua51"
max_line_length = false
codes = true

globals = { "SeramateSyncDB", "SLASH_SERAMATESYNC1", "SlashCmdList" }

-- Game functions the addon uses.
read_globals = {
	"C_CVar", "C_ClassTalents", "C_CreatureInfo", "C_Item", "C_Map", "C_PvP", "C_RestrictedActions", "C_SpecializationInfo",
	"C_Timer", "C_Traits", "CreateFrame", "Enum", "GetBattlefieldArenaFaction", "GetBuildInfo",
	"GetCurrentRegionName", "GetCurrentTitle", "GetGuildInfo", "GetInstanceInfo", "GetLocale",
	"GetLootSpecialization", "GetNormalizedRealmName", "GetNumBattlefieldScores", "GetPhysicalScreenSize",
	"GetRealZoneText", "GetRealmName", "GetSpecializationInfoForClassID", "GetSubZoneText", "InCombatLockdown", "IsArenaSkirmish", "IsInGuild",
	"IsInInstance", "ItemLocation", "LoggingCombat", "RequestBattlefieldScoreData", "UnitClass", "UnitFactionGroup",
	"UnitFullName", "UnitGUID", "UnitLevel", "UnitRace", "UnitSex", "issecretvalue", "strtrim", "time",
}
