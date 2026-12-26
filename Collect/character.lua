local _, ns = ...

local Util, Json = ns.Util, ns.Json
local str, num, bool, call, positive = Util.str, Util.num, Util.bool, Util.call, Util.positive

-- Who the player is and how the character is set up. Primary and secondary stats are left out on
-- purpose: buffs and procs move them, so they would resend this whole section all the time.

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

-- Averages come as long fractions; two decimals are enough and hide rounding noise.
local function round(value)
	value = num(value)
	return value and math.floor(value * 100 + 0.5) / 100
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

	local _, class, classId = call(UnitClass, "player")
	local _, race, raceId = call(UnitRace, "player")
	local spec, role = Util.specialization()
	local version, build, _, interface = call(GetBuildInfo)

	return {
		guid = guid,
		name = name,
		realm = str(call(GetRealmName)),
		realmNormalized = str(call(GetNormalizedRealmName)),
		region = str(call(GetCurrentRegionName)),
		class = str(class),
		classId = num(classId),
		race = str(race),
		raceId = num(raceId),
		sex = num(call(UnitSex, "player")),
		faction = str((call(UnitFactionGroup, "player"))),
		level = num(call(UnitLevel, "player")),
		spec = spec,
		role = role,
		lootSpec = positive(call(GetLootSpecialization)),
		heroTalent = positive(call(ClassTalents.GetActiveHeroTalentSpec)),
		loadout = loadout(ClassTalents, Traits),
		pvpTalents = pvpTalents(Spec),
		-- The name loads after login, so inGuild without a guild means "not known yet".
		inGuild = bool(call(IsInGuild)),
		guild = str((call(GetGuildInfo, "player"))),
		title = positive(call(GetCurrentTitle)),
		client = {
			version = str(version),
			build = str(build),
			interface = num(interface),
			locale = str(call(GetLocale)),
		},
	}
end

ns.Collect.register({
	id = "character",
	events = {
		"PLAYER_LEVEL_CHANGED",
		"NEUTRAL_FACTION_SELECT_RESULT",
		"ACTIVE_PLAYER_SPECIALIZATION_CHANGED",
		"PLAYER_LOOT_SPEC_UPDATED",
		"PLAYER_TALENT_UPDATE",
		"PLAYER_PVP_TALENT_UPDATE",
		"TRAIT_CONFIG_LIST_UPDATED",
		"TRAIT_CONFIG_UPDATED",
		"ACTIVE_COMBAT_CONFIG_CHANGED",
		"PLAYER_GUILD_UPDATE",
		"KNOWN_TITLES_UPDATE",
	},
	units = {
		PLAYER_SPECIALIZATION_CHANGED = { "player" },
		-- Also fires when the player picks another title.
		UNIT_NAME_UPDATE = { "player" },
	},
	collect = collect,
})

-- On its own, because gear swaps and loot change it, and that shouldn't put the character on the strip.
ns.Collect.register({
	id = "itemLevel",
	saveOnly = true,
	events = { "PLAYER_AVG_ITEM_LEVEL_UPDATE" },
	collect = function()
		local overall, equipped, pvp = call(GetAverageItemLevel)
		local data = { overall = round(overall), equipped = round(equipped), pvp = round(pvp) }
		return next(data) and data
	end,
})
