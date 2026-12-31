local _, ns = ...

local Util, Json = ns.Util, ns.Json
local str, num, bool, call, positive = Util.str, Util.num, Util.bool, Util.call, Util.positive

-- Who the player is and how the character is set up. Only what the desktop app or its server reads: every
-- 60 bytes are another row of the strip, and every other thing that can change shows it once more.

local savedConfig, savedLoadout

-- While the player is trying out talents, the last applied build is the true one.
local function loadout(ClassTalents, Traits)
	local config = num(call(ClassTalents.GetActiveConfigID))
	if not config then
		return nil
	end
	if config ~= savedConfig then
		savedConfig, savedLoadout = config, nil
	end
	if bool(call(Traits.ConfigHasStagedChanges, config)) ~= true then
		savedLoadout = str(call(Traits.GenerateImportString, config))
	end
	return savedLoadout
end

local function pvpTalents(Spec)
	local ids = Util.plain(call(Spec.GetAllSelectedPvpTalentIDs))
	if type(ids) ~= "table" then
		return nil
	end
	local out = Json.array()
	for i = 1, #ids do
		out[#out + 1] = num(ids[i])
	end
	-- Slot order carries no meaning, and sorting keeps equal choices equal.
	table.sort(out)
	return out
end

local function collect()
	-- A whole namespace can go missing too, not just a function in it.
	local Spec = C_SpecializationInfo or {}
	local ClassTalents = C_ClassTalents or {}
	local Traits = C_Traits or {}

	local guid = str(call(UnitGUID, "player"))
	local name = str((call(UnitFullName, "player")))
	if not guid or not name then
		return nil
	end

	local spec = Util.specialization()
	local _, class = call(UnitClass, "player")

	return {
		guid = guid,
		name = name,
		realm = str(call(GetRealmName)),
		region = str(call(GetCurrentRegionName)),
		-- A spec says it too, but new characters have none.
		class = not spec and str(class) or nil,
		level = num(call(UnitLevel, "player")),
		spec = spec,
		heroTalent = positive(call(ClassTalents.GetActiveHeroTalentSpec)),
		loadout = loadout(ClassTalents, Traits),
		pvpTalents = pvpTalents(Spec),
	}
end

ns.Collect.register({
	id = "character",
	events = {
		"PLAYER_LEVEL_CHANGED",
		"ACTIVE_PLAYER_SPECIALIZATION_CHANGED",
		"PLAYER_TALENT_UPDATE",
		"PLAYER_PVP_TALENT_UPDATE",
		"TRAIT_CONFIG_LIST_UPDATED",
		"TRAIT_CONFIG_UPDATED",
		"ACTIVE_COMBAT_CONFIG_CHANGED",
	},
	units = {
		PLAYER_SPECIALIZATION_CHANGED = { "player" },
	},
	collect = collect,
})
