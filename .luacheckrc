std = "lua51"
max_line_length = false
codes = true

globals = { "SeramateSyncDB", "SLASH_SERAMATESYNC1", "SlashCmdList" }

-- Game functions the addon uses.
read_globals = {
	"C_ClassTalents", "C_CreatureInfo", "C_CurrencyInfo", "C_Item", "C_PvP", "C_RestrictedActions", "C_SpecializationInfo",
	"C_Timer", "C_Traits", "Constants", "CreateFrame", "Enum", "GetAverageItemLevel",
	"GetBuildInfo", "GetCurrentArenaSeason", "GetCurrentRegionName", "GetCurrentTitle", "GetGuildInfo",
	"GetLocale", "GetLootSpecialization", "GetNormalizedRealmName", "GetPersonalRatedInfo",
	"GetPhysicalScreenSize", "GetRealmName", "InCombatLockdown", "IsInGroup", "IsInGuild", "IsInRaid",
	"ItemLocation", "LE_PARTY_CATEGORY_HOME", "LE_PARTY_CATEGORY_INSTANCE", "RequestRatedInfo",
	"GetBattlefieldArenaFaction", "GetInstanceInfo", "GetNumBattlefieldScores",
	"GetSpecializationInfoForClassID", "IsArenaSkirmish", "RequestBattlefieldScoreData", "UNKNOWNOBJECT", "UnitClass", "UnitExists", "UnitFactionGroup", "UnitFullName", "UnitGUID",
	"UnitGroupRolesAssigned", "UnitHonor", "UnitHonorLevel", "UnitHonorMax", "UnitIsConnected",
	"UnitIsGroupLeader", "UnitLevel", "UnitRace", "UnitSex", "issecretvalue", "strtrim", "time",
}
