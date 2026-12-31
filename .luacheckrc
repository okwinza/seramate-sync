std = "lua51"
max_line_length = false
codes = true

globals = { "SeramateSyncDB", "SLASH_SERAMATESYNC1", "SlashCmdList" }

-- Game functions the addon uses.
read_globals = {
	"C_CVar", "C_ClassTalents", "C_CreatureInfo", "C_Map", "C_PvP", "C_RestrictedActions", "C_SpecializationInfo",
	"C_Timer", "C_Traits", "CreateFrame", "Enum", "GetBattlefieldArenaFaction", "GetCurrentRegionName",
	"GetInstanceInfo", "GetNumBattlefieldScores", "GetPhysicalScreenSize", "GetRealZoneText", "GetRealmName",
	"GetSpecializationInfoForClassID", "GetSubZoneText", "InCombatLockdown", "IsArenaSkirmish", "IsInInstance",
	"LoggingCombat", "RequestBattlefieldScoreData", "UnitClass", "UnitFullName", "UnitGUID", "UnitLevel",
	"issecretvalue", "strtrim", "time",
}
