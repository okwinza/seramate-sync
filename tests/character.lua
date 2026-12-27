return function(t)
	local ns, eq, check = t.ns, t.eq, t.check
	local Json = ns.Json

	-- Any use of a secret raises an error, as in the client.
	local function forbidden()
		error("secret value used")
	end
	local SECRET = setmetatable({}, {
		__index = forbidden, __newindex = forbidden, __concat = forbidden, __add = forbidden,
		__sub = forbidden, __mul = forbidden, __lt = forbidden, __le = forbidden, __call = forbidden,
	})

	local saved = {}
	local function stub(name, value)
		if not saved[name] then
			saved[name] = { value = rawget(_G, name) }
		end
		rawset(_G, name, value)
	end
	local function returns(...)
		local values, n = { ... }, select("#", ...)
		return function()
			return unpack(values, 1, n)
		end
	end

	local function character()
		assert(loadfile("Collect/character.lua"))("SeramateSync", ns)
		local collect = ns.Collect.sections.character.collect

		local staged = false
		local build = "BUILD-A"
		stub("UnitGUID", returns("Player-1-A"))
		stub("UnitFullName", returns("Лёд", "Realm"))
		stub("UnitClass", returns("Magier", "MAGE", 8))
		stub("UnitRace", returns("Mensch", "Human", 1))
		stub("UnitSex", returns(2))
		stub("UnitFactionGroup", returns("Alliance", "Allianz"))
		stub("UnitLevel", returns(90))
		stub("GetRealmName", returns("Twisting Nether"))
		stub("GetNormalizedRealmName", returns("TwistingNether"))
		stub("GetCurrentRegionName", returns("EU"))
		stub("GetLootSpecialization", returns(0))
		stub("GetBuildInfo", returns("12.1.7", "70000", "Dec 1 2026", 120107))
		stub("GetLocale", returns("deDE"))
		stub("GetCurrentTitle", returns(0))
		stub("IsInGuild", returns(true))
		stub("GetGuildInfo", returns(nil))
		stub("C_SpecializationInfo", {
			GetSpecialization = returns(3),
			GetSpecializationInfo = function(index)
				return index == 3 and 64, "Frost", "", 1, "DAMAGER"
			end,
			GetAllSelectedPvpTalentIDs = returns({ 30, 10, 20 }),
		})
		stub("C_ClassTalents", { GetActiveConfigID = returns(77), GetActiveHeroTalentSpec = returns(40) })
		stub("C_Traits", {
			ConfigHasStagedChanges = function()
				return staged
			end,
			GenerateImportString = function(config)
				return config == 77 and build
			end,
		})

		local data = collect()
		eq("spec id", data.spec, 64)
		eq("role", data.role, "DAMAGER")
		eq("class token, not the localised name", data.class, "MAGE")
		eq("PvP talents are sorted", Json.encode(data.pvpTalents), "[10,20,30]")
		eq("loot spec 0 means none", data.lootSpec, nil)
		eq("title 0 means none", data.title, nil)
		check("guild name still loading", data.inGuild == true and data.guild == nil)
		eq("loadout", data.loadout, "BUILD-A")

		staged, build = true, "BUILD-B"
		eq("unapplied talents are ignored", collect().loadout, "BUILD-A")
		staged = false
		eq("applied talents are sent", collect().loadout, "BUILD-B")

		stub("GetRealmName", nil)
		stub("UnitLevel", error)
		stub("C_SpecializationInfo", nil)
		stub("C_Traits", {})
		data = collect()
		check("a missing API costs only its field", data.realm == nil and data.level == nil and data.spec == nil
			and data.pvpTalents == nil and data.loadout == nil and data.class == "MAGE" and data.heroTalent == 40)

		stub("UnitSex", returns(SECRET))
		stub("GetCurrentTitle", returns(SECRET))
		stub("UnitClass", returns(SECRET, "MAGE", SECRET))
		data = collect()
		check("secret values are dropped", data.sex == nil and data.title == nil and data.classId == nil
			and data.class == "MAGE")

		stub("UnitGUID", returns(SECRET))
		eq("no section without a GUID", collect(), nil)
	end

	stub("issecretvalue", function(value)
		return rawequal(value, SECRET)
	end)
	local okCharacter, characterError = pcall(character)
	for name, entry in pairs(saved) do
		rawset(_G, name, entry.value)
	end
	check("character suite ran: " .. tostring(characterError), okCharacter)
end
