return function(t)
	local ns, eq, check = t.ns, t.eq, t.check

	local saved = {}
	local function stub(name, value)
		saved[#saved + 1] = { name, rawget(_G, name) }
		_G[name] = value
	end

	local SECRET = setmetatable({}, { __tostring = function() return "SECRET" end })
	stub("issecretvalue", function(value) return value == SECRET end)

	local fire
	stub("CreateFrame", function()
		local frame = {}
		function frame:RegisterEvent() end
		function frame:RegisterUnitEvent() end
		function frame:SetScript(_, fn)
			fire = function(event, ...) fn(self, event, ...) end
		end
		return frame
	end)

	local specIndex, specIds = 1, { 71, 72 }
	stub("C_SpecializationInfo", {
		GetSpecialization = function() return specIndex end,
		GetSpecializationInfo = function(index) return specIds[index], "Localised" end,
	})

	local requests, rated = 0, {}
	stub("RequestRatedInfo", function() requests = requests + 1 end)
	stub("GetPersonalRatedInfo", function(index)
		if rated[index] then
			return unpack(rated[index])
		end
		return 0, 0, 0, 0, 0, 0, 0, 0, false, nil, nil, 0, 0, 0, 0
	end)
	stub("GetCurrentArenaSeason", function() return 41 end)
	stub("UnitHonor", function() return 1200 end)
	stub("UnitHonorMax", function() return 8800 end)
	stub("Constants", { CurrencyConsts = { HONOR_CURRENCY_ID = 1792, CONQUEST_CURRENCY_ID = 1602 } })
	stub("C_CurrencyInfo", {
		GetCurrencyInfo = function(id)
			if id == 1602 then
				return { quantity = 300, totalEarned = 1100, maxQuantity = 2750,
					quantityEarnedThisWeek = 550, maxWeeklyQuantity = 0 }
			end
			return { quantity = 5000, totalEarned = 0, maxQuantity = 15000 }
		end,
	})
	stub("C_PvP", {
		GetPvpTierInfo = function(id) return { pvpTierEnum = id - 100, name = "Localised" } end,
		GetPersonalRatedSoloShuffleSpecStats = function()
			return { weeklyMostPlayedSpecID = 0, weeklyMostPlayedSpecRounds = 0,
				seasonMostPlayedSpecID = 72, seasonMostPlayedSpecRounds = 60 }
		end,
		GetPersonalRatedBGBlitzSpecStats = function() return nil end,
		GetUIDisplaySeason = function() return 2 end,
		IsWarModeDesired = function() return true end,
	})

	local units, home, instance, raid = {}, false, false, false
	local HOME, INSTANCE = 1, 2
	stub("LE_PARTY_CATEGORY_HOME", HOME)
	stub("LE_PARTY_CATEGORY_INSTANCE", INSTANCE)
	stub("UNKNOWNOBJECT", "Unknown")
	stub("IsInRaid", function(category) return category == HOME and raid end)
	stub("IsInGroup", function(category)
		if category == HOME then
			return home
		end
		return instance
	end)
	local function field(name, name2)
		return function(unit)
			local data = units[unit]
			if data then
				return data[name], name2 and data[name2]
			end
		end
	end
	stub("UnitExists", function(unit) return units[unit] ~= nil end)
	stub("UnitGUID", field("guid"))
	stub("UnitFullName", field("name", "realm"))
	stub("UnitClass", function(unit) return "Localised", units[unit].class, 1 end)
	stub("UnitRace", function(unit) return "Localised", units[unit].race, 2 end)
	stub("UnitLevel", field("level"))
	stub("UnitFactionGroup", function() return "Horde", "Localised" end)
	stub("UnitGroupRolesAssigned", field("role"))
	stub("UnitHonorLevel", function() return 77 end)
	stub("UnitIsGroupLeader", function(unit, category) return category == HOME and unit == "party1" end)
	stub("UnitIsConnected", function() return true end)
	stub("GetNormalizedRealmName", function() return "TarrenMill" end)

	assert(loadfile("Collect/pvp.lua"))("SeramateSync", ns)
	assert(loadfile("Collect/party.lua"))("SeramateSync", ns)
	local pvp, party = ns.Collect.sections.pvp, ns.Collect.sections.party

	eq("pvp is nil before the server answered", pvp.collect(), nil)
	pvp.request()
	eq("request asks the server", requests, 1)
	eq("pvp is nil while the answer is pending", pvp.collect(), nil)

	fire("PVP_RATED_STATS_UPDATE")
	local data = pvp.collect()
	eq("a character without games exports a zero rating", data and data.brackets["2v2"].rating, 0)

	for index, rating in pairs({ [1] = 1502, [2] = 1803, [4] = 1204, [7] = 2107, [9] = 1909 }) do
		rated[index] = { rating, rating + 50, rating + 10, 40, 22, 8, 5, rating - 30, true, 103, 12, 60, 33, 18, 10 }
	end
	data = pvp.collect()
	local brackets = data.brackets
	eq("2v2", brackets["2v2"].rating, 1502)
	eq("3v3", brackets["3v3"].rating, 1803)
	eq("rbg", brackets.rbg.rating, 1204)
	eq("shuffle", brackets.shuffle.rating, 2107)
	eq("blitz", brackets.blitz.rating, 1909)
	eq("season best", brackets["3v3"].season.best, 1853)
	eq("season played", brackets["3v3"].season.played, 40)
	eq("season won", brackets["3v3"].season.won, 22)
	eq("week best", brackets["3v3"].week.best, 1813)
	eq("week played", brackets["3v3"].week.played, 8)
	eq("week won", brackets["3v3"].week.won, 5)
	eq("last week's best", brackets["3v3"].lastWeekBest, 1773)
	eq("won today", brackets["3v3"].wonToday, true)
	eq("tier id", brackets["3v3"].tier, 103)
	eq("tier enum", brackets["3v3"].tierEnum, 3)
	eq("rank", brackets["3v3"].rank, 12)
	eq("shuffle season rounds", brackets.shuffle.season.rounds, 60)
	eq("shuffle week rounds won", brackets.shuffle.week.roundsWon, 10)
	eq("no rounds outside shuffle", brackets.blitz.season.rounds, nil)
	eq("shuffle carries the spec", brackets.shuffle.spec, 71)
	eq("blitz carries the spec", brackets.blitz.spec, 71)
	eq("3v3 has no spec", brackets["3v3"].spec, nil)
	eq("most played spec", brackets.shuffle.mostPlayed.season.spec, 72)
	eq("no most played spec this week", brackets.shuffle.mostPlayed.week, nil)
	eq("season", data.season, 41)
	eq("honor level", data.honor.level, 77)
	eq("honor", data.honor.amount, 5000)
	eq("conquest earned", data.conquest.earned, 1100)
	eq("conquest cap", data.conquest.cap, 2750)
	eq("no weekly conquest cap", data.conquest.weekCap, nil)
	eq("war mode", data.warMode, true)
	check("no localised text", not ns.Json.encode(data):find("Localised"))

	rated[1][1] = SECRET
	eq("a secret rating drops its bracket", pvp.collect().brackets["2v2"], nil)
	eq("the other brackets stay", pvp.collect().brackets["3v3"].rating, 1803)

	requests = 0
	fire("PVP_MATCH_COMPLETE", 0, 100)
	eq("new ratings are requested after a match", requests, 1)
	requests = 0
	fire("PLAYER_SPECIALIZATION_CHANGED", "player")
	eq("same spec asks nothing", requests, 0)
	specIndex = 2
	eq("old spec's ratings are not exported for the new one", pvp.collect(), nil)
	fire("PLAYER_SPECIALIZATION_CHANGED", "player")
	eq("a new spec asks the server", requests, 1)
	eq("still waiting for the new spec's ratings", pvp.collect(), nil)
	fire("PVP_RATED_STATS_UPDATE")
	eq("new spec's shuffle", pvp.collect().brackets.shuffle.spec, 72)

	units.player = { guid = "Player-1-BB", name = "Me", class = "WARRIOR", race = "Orc", level = 90, role = "DAMAGER" }
	eq("solo", party.collect().kind, "none")
	eq("solo has no members", party.collect().members, nil)

	home = true
	units.party1 = { guid = "Player-2-AA", name = "Healer", realm = "Kazzak", class = "PRIEST", race = "Troll",
		level = 90, role = "HEALER" }
	units.party2 = { guid = "Player-1-CC", name = "Unknown", level = 0, role = "NONE" }
	local group = party.collect()
	eq("party", group.kind, "party")
	eq("party size", #group.members, 3)
	local me, loading, healer = unpack(group.members)
	eq("sorted by guid, first", me.guid, "Player-1-BB")
	eq("sorted by guid, last", healer.guid, "Player-2-AA")
	eq("own realm filled in", me.realm, "TarrenMill")
	eq("other realm kept", healer.realm, "Kazzak")
	eq("class token", healer.class, "PRIEST")
	eq("race token", healer.race, "Troll")
	eq("faction token", healer.faction, "Horde")
	eq("role", healer.role, "HEALER")
	eq("leader", healer.leader, true)
	eq("not the leader", me.leader, false)
	eq("player flagged", me.me, true)
	eq("placeholder name dropped", loading.name, nil)
	eq("no realm without a name", loading.realm, nil)
	eq("unknown level dropped", loading.level, nil)
	eq("no role", loading.role, nil)

	local before = ns.Json.encode(group)
	units.party1, units.party2 = units.party2, units.party1
	stub("UnitIsGroupLeader", function(unit) return unit == "party2" end)
	eq("equal parties encode equally", ns.Json.encode(party.collect()), before)

	units.party2.name, units.party2.realm = "Healer", SECRET
	healer = party.collect().members[3]
	eq("secret realm is not taken for ours", healer.realm, nil)
	eq("name stays", healer.name, "Healer")
	units.party2.name = SECRET
	eq("secret name dropped", party.collect().members[3].name, nil)
	units.party2.guid, units.party1.guid = SECRET, SECRET
	eq("members without a guid still sort", #party.collect().members, 3)

	instance = true
	eq("instance group is not collected", party.collect(), nil)
	raid = true
	local raidData = party.collect()
	eq("raid", raidData.kind, "raid")
	eq("raid has no members", raidData.members, nil)

	for i = #saved, 1, -1 do
		_G[saved[i][1]] = saved[i][2]
	end
end
