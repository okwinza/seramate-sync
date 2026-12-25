std = "lua51"
max_line_length = false
codes = true

globals = { "SeramateSyncDB", "SLASH_SERAMATESYNC1", "SlashCmdList" }

-- Game functions the addon uses.
read_globals = {
	"C_CVar", "C_ClassTalents", "C_CreatureInfo", "C_CurrencyInfo", "C_Item", "C_PvP", "C_RestrictedActions",
	"C_SpecializationInfo", "C_Timer", "C_Traits", "Constants", "CreateFrame", "Enum", "GetAverageItemLevel",
	"GetBattlefieldArenaFaction", "GetBuildInfo", "GetCurrentArenaSeason", "GetCurrentRegionName",
	"GetCurrentTitle", "GetGuildInfo", "GetInstanceInfo", "GetLocale", "GetLootSpecialization",
	"GetNormalizedRealmName", "GetNumBattlefieldScores", "GetPersonalRatedInfo", "GetPhysicalScreenSize",
	"GetRealmName", "GetSpecializationInfoForClassID", "InCombatLockdown", "IsArenaSkirmish", "IsInGroup",
	"IsInGuild", "IsInInstance", "IsInRaid", "ItemLocation", "LE_PARTY_CATEGORY_HOME",
	"LE_PARTY_CATEGORY_INSTANCE", "LoggingCombat", "RequestBattlefieldScoreData", "RequestRatedInfo",
	"UNKNOWNOBJECT", "UnitClass", "UnitExists", "UnitFactionGroup", "UnitFullName", "UnitGUID",
	"UnitGroupRolesAssigned", "UnitHonor", "UnitHonorLevel", "UnitHonorMax", "UnitIsConnected",
	"UnitIsGroupLeader", "UnitLevel", "UnitRace", "UnitSex", "issecretvalue", "strtrim", "time",
}
