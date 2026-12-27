return function(t)
	local ns = t.ns
	local saved = setmetatable({}, { __index = _G })
	local names = { "CreateFrame", "C_PvP", "C_CreatureInfo", "C_SpecializationInfo", "issecretvalue", "time",
		"GetSpecializationInfoForClassID", "GetNumBattlefieldScores", "GetNormalizedRealmName", "IsArenaSkirmish",
		"GetBattlefieldArenaFaction", "GetInstanceInfo", "RequestBattlefieldScoreData", "UnitGUID", "SeramateSyncDB" }
	local before = {}
	for _, name in ipairs(names) do
		before[name] = saved[name]
	end

	local frame = {}
	CreateFrame = function()
		function frame:RegisterEvent() end
		function frame:SetScript(_, fn) self.fn = fn end
		return frame
	end
	local function fire(event, ...)
		frame.fn(frame, event, ...)
	end

	local SECRET = {}
	local instance, player = "arena", "Player-1-AB"
	UnitGUID = function() return player end
	SeramateSyncDB = { v = 1, settings = {} }
	local function saved(guid)
		return SeramateSyncDB.scoreboards and SeramateSyncDB.scoreboards[guid or "Player-1-AB"] or {}
	end
	issecretvalue = function(value) return value == SECRET end
	local now, requests, complete, rated = 1000, 0, false, "arena"
	time = function() return now end
	RequestBattlefieldScoreData = function() requests = requests + 1 end
	GetNormalizedRealmName = function() return "TarrenMill" end
	IsArenaSkirmish = function() return false end
	GetBattlefieldArenaFaction = function() return 1 end
	GetInstanceInfo = function() return "Nagrand", instance, 0, "", 0, 0, false, 1505 end
	C_CreatureInfo = { GetClassInfo = function(id)
		return id == 8 and { className = "Mage", classFile = "MAGE", classID = 8 } or nil
	end }
	C_SpecializationInfo = { GetNumSpecializationsForClassID = function() return 1 end }
	GetSpecializationInfoForClassID = function(_, _, sex)
		return 64, sex == 3 and "FrostF" or "Frost"
	end

	local function score(guid, name, team, spec)
		return { guid = guid, name = name, faction = team, classToken = "MAGE", talentSpec = spec, damageDone = 5,
			healingDone = 6, killingBlows = 1, honorableKills = 1, deaths = 0, rating = 2400, ratingChange = -12,
			prematchMMR = 2450, postmatchMMR = 2440, honorLevel = 80,
			stats = { { pvpStatID = 9, pvpStatValue = 3 }, { pvpStatID = 2, pvpStatValue = 1 } } }
	end
	local scores = {
		score("P-4", "Dora-Kazzak", 1, "FrostF"), score("P-1", "Ann", 1, "Frost"),
		score("P-3", "Свен-Azjol-Nerub", 0, "Mystery"), score("P-2", "Bob-Kazzak", 0, "Frost"),
	}
	GetNumBattlefieldScores = function() return #scores end
	C_PvP = {
		GetScoreInfo = function(i) return scores[i] end,
		GetTeamInfo = function(team) return { name = "", size = 2, rating = 2400, ratingNew = 2388, ratingMMR = 2450 + team } end,
		IsMatchComplete = function() return complete end,
		IsRatedArena = function() return rated == "arena" end,
		IsInBrawl = function() return rated ~= "arena" end,
		IsRatedSoloShuffle = function() return rated == "shuffle" end,
	}

	t.load("Collect/match.lua")
	local section = ns.Collect.sections.match
	fire("PLAYER_LOGIN")
	player = SECRET

	fire("UPDATE_BATTLEFIELD_SCORE")
	t.eq("nothing before a match ends", section.collect(), nil)

	complete = true
	scores[2].damageDone = SECRET
	fire("PVP_MATCH_COMPLETE", 1, 245)
	t.eq("fresh scores are requested", requests, 1)
	t.eq("a partly secret scoreboard isn't used", section.collect(), nil)
	t.eq("nor saved", SeramateSyncDB.scoreboards, nil)

	scores[2].damageDone = 5
	scores[3].healingDone = SECRET
	fire("UPDATE_BATTLEFIELD_SCORE")
	t.eq("not saved while healing is secret", SeramateSyncDB.scoreboards, nil)
	scores[3].healingDone = 6
	now = 1003
	fire("ADDON_RESTRICTION_STATE_CHANGED", 3, 0)
	local match = section.collect()
	t.eq("read once the restriction ends", #match.players, 4)
	t.eq("keeps the time the match ended", match.endedAt, 1000)
	t.eq("duration", match.duration, 245)
	t.eq("winner", match.winner, 1)
	t.eq("own team", match.team, 1)
	t.eq("mode from team size", match.mode, "2v2")
	t.eq("map", match.map, 1505)
	t.eq("enemy team MMR", match.teams[2].mmr, 2451)
	local ann, bob, sven, dora = unpack(match.players)
	t.eq("sorted by guid", ann.guid .. bob.guid .. sven.guid .. dora.guid, "P-1P-2P-3P-4")
	t.eq("own realm filled in", ann.realm, "TarrenMill")
	t.eq("realm with a hyphen", sven.name .. "/" .. sven.realm, "Свен/Azjol-Nerub")
	t.eq("spec id", ann.spec, 64)
	t.eq("spec id from the female name", dora.spec, 64)
	t.eq("unknown spec keeps its name", sven.specName, "Mystery")
	t.eq("rating change", ann.ratingChange, -12)
	t.eq("MMR", ann.mmrBefore .. ">" .. ann.mmrAfter, "2450>2440")
	t.eq("stats sorted by id", ann.stats[1].id .. "=" .. ann.stats[1].value, "2=1")

	t.eq("saved under the character, with the unit secret by then", #saved(), 1)
	t.eq("saved key", saved()[1].key, 1000)
	t.eq("saved fields", saved()[1].json, '{"endedAt":1000,"map":1505,"players":['
		.. '{"damage":5,"guid":"P-1","healing":6,"spec":64},{"damage":5,"guid":"P-2","healing":6,"spec":64},'
		.. '{"damage":5,"guid":"P-3","healing":6},{"damage":5,"guid":"P-4","healing":6,"spec":64}]}')

	scores[2].damageDone = 7
	fire("UPDATE_BATTLEFIELD_SCORE")
	t.eq("a later reading replaces the entry", #saved(), 1)
	t.check("with its numbers", saved()[1].json:find('"damage":7,"guid":"P-1"', 1, true))

	local all = scores
	scores = { all[1], all[2] }
	fire("UPDATE_BATTLEFIELD_SCORE")
	t.eq("a faction tab doesn't drop players", #section.collect().players, 4)
	t.check("nor from the saved entry", saved()[1].json:find("P-4", 1, true))

	fire("PLAYER_LEAVING_WORLD")
	scores, match = all, section.collect()
	fire("UPDATE_BATTLEFIELD_SCORE")
	t.check("not read again after leaving", section.collect() == match)

	now, rated, scores = 2000, "shuffle", all
	fire("PVP_MATCH_COMPLETE", 0, 600)
	t.eq("the next match replaces it", section.collect().endedAt, 2000)
	t.eq("shuffle", section.collect().mode, "shuffle")

	t.eq("shuffle is saved after it", saved()[2].key, 2000)

	instance, now = "pvp", 3000
	fire("PVP_MATCH_COMPLETE", 0, 600)
	t.eq("a battleground is still read", section.collect().endedAt, 3000)
	t.eq("but not saved", #saved(), 2)

	instance = "arena"
	for at = 4001, 4100 do
		now = at
		fire("PVP_MATCH_COMPLETE", 0, 600)
	end
	t.eq("keeps 100 matches", #saved(), 100)
	t.eq("oldest first", saved()[1].key .. ">" .. saved()[100].key, "4001>4100")

	SeramateSyncDB.scoreboards["Player-1-CD"] = { { key = 1, json = "{}" } }
	now = 5000
	fire("PVP_MATCH_COMPLETE", 0, 600)
	t.eq("other characters keep theirs", #saved("Player-1-CD"), 1)

	local json = ns.Json.encode(section.collect())
	print(string.format("scoreboard: %d bytes for 4 players", #json))

	for _, name in ipairs(names) do
		_G[name] = before[name]
	end
end
