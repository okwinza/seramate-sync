return function(t)
	local ns = t.ns
	local names = { "CreateFrame", "C_PvP", "C_CreatureInfo", "C_SpecializationInfo", "C_Timer", "issecretvalue", "time",
		"GetSpecializationInfoForClassID", "GetNumBattlefieldScores", "IsArenaSkirmish", "GetBattlefieldArenaFaction",
		"GetInstanceInfo", "RequestBattlefieldScoreData", "UnitGUID", "SeramateSyncDB" }
	local before = {}
	for _, name in ipairs(names) do
		before[name] = _G[name]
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

	-- The timer that tries again, run by hand.
	local ticker
	C_Timer = { NewTicker = function(_, fn, times)
		ticker = { fn = fn, left = times }
		function ticker.Cancel(self) self.left = 0 end
		return ticker
	end }
	local function tick()
		if ticker.left > 0 then
			ticker.left = ticker.left - 1
			ticker.fn()
		end
	end

	local SECRET = {}
	local instance, player = "arena", "P-1"
	UnitGUID = function() return player end
	SeramateSyncDB = { v = 1, settings = {} }
	local function saved(guid)
		return SeramateSyncDB.scoreboards and SeramateSyncDB.scoreboards[guid or "P-1"] or {}
	end
	local function newest()
		return saved()[#saved()].json
	end
	issecretvalue = function(value) return value == SECRET end
	local now, requests, complete, played = 1000, 0, false, "rated"
	time = function() return now end
	RequestBattlefieldScoreData = function() requests = requests + 1 end
	IsArenaSkirmish = function() return played == "skirmish" end
	GetBattlefieldArenaFaction = function() return 1 end
	GetInstanceInfo = function() return "Nagrand", instance, 0, "", 0, 0, false, 1505 end
	C_CreatureInfo = { GetClassInfo = function(id)
		return id == 8 and { className = "Mage", classFile = "MAGE", classID = 8 } or nil
	end }
	C_SpecializationInfo = { GetNumSpecializationsForClassID = function() return 1 end }
	GetSpecializationInfoForClassID = function(_, _, sex)
		return 64, sex == 3 and "FrostF" or "Frost"
	end

	local function score(guid, team, spec, more)
		local row = { guid = guid, name = "Ann-Kazzak", faction = team, classToken = "MAGE", talentSpec = spec, damageDone = 5,
			healingDone = 6, rating = 2400, ratingChange = -12, prematchMMR = 2450, postmatchMMR = 2440,
			stats = { { pvpStatID = 9, pvpStatValue = 3 } } }
		for key, value in pairs(more or {}) do
			row[key] = value
		end
		return row
	end
	local scores = { score("P-4", 1, "FrostF"), score("P-1", 1, "Frost"), score("P-3", 0, "Mystery"), score("P-2", 0, "Frost") }
	GetNumBattlefieldScores = function() return #scores end
	C_PvP = {
		GetScoreInfo = function(i) return scores[i] end,
		IsMatchComplete = function() return complete end,
		IsRatedArena = function() return played == "rated" or played == "skirmish" end,
		IsInBrawl = function() return played == "shuffle" or played == "brawl" end,
		IsRatedSoloShuffle = function() return played == "shuffle" end,
	}

	t.load("Collect/match.lua")
	t.eq("nothing of it is on the strip", #ns.Collect.order, 0)
	fire("PLAYER_LOGIN")
	player = SECRET

	fire("UPDATE_BATTLEFIELD_SCORE")
	t.eq("nothing before a match ends", SeramateSyncDB.scoreboards, nil)

	local all = scores
	complete, scores = true, { SECRET, SECRET, SECRET, SECRET }
	fire("PVP_MATCH_COMPLETE", 1, 245)
	t.eq("fresh scores are requested", requests, 1)
	fire("ADDON_RESTRICTION_STATE_CHANGED", 3, 0)
	tick()
	t.eq("a secret scoreboard isn't saved", SeramateSyncDB.scoreboards, nil)

	-- No event says so, but now it can be read.
	now, scores = 1003, all
	tick()
	t.eq("saved under the character, with the unit secret by then", #saved(), 1)
	t.eq("saved key", saved()[1].key, 1000)
	t.eq("saved whole, without names", newest(),
		'{"duration":245,"endedAt":1000,"map":1505,"mode":"2v2","players":['
		.. '{"damage":5,"guid":"P-1","healing":6,"rating":2400,"ratingChange":-12,"spec":64},'
		.. '{"damage":5,"guid":"P-2","healing":6,"rating":2400,"ratingChange":-12,"spec":64},'
		.. '{"damage":5,"guid":"P-3","healing":6,"rating":2400,"ratingChange":-12},'
		.. '{"damage":5,"guid":"P-4","healing":6,"rating":2400,"ratingChange":-12,"spec":64}],'
		.. '"rating":2400,"ratingChange":-12,"team":1,"winner":1}')
	t.eq("then it stops trying", ticker.left, 0)

	all[2].damageDone = 7
	fire("UPDATE_BATTLEFIELD_SCORE")
	t.eq("a later reading replaces the entry", #saved(), 1)
	t.check("with its numbers", newest():find('"damage":7,"guid":"P-1"', 1, true))

	scores = { all[1], all[2] }
	fire("UPDATE_BATTLEFIELD_SCORE")
	t.check("a faction tab doesn't drop players", newest():find("P-4", 1, true) and newest():find('"2v2"', 1, true))

	fire("PLAYER_LEAVING_WORLD")
	local old = newest()
	all[2].ratingChange, scores = 99, all
	fire("UPDATE_BATTLEFIELD_SCORE")
	t.eq("not read again after leaving", newest(), old)
	all[2].ratingChange = -12

	-- What can be read isn't lost for the sake of the rest.
	now, all[3].damageDone = 2000, SECRET
	fire("PVP_MATCH_COMPLETE", 0, 100)
	t.check("the rating doesn't wait for everyone's totals", newest():find('"players":[],"rating":2400,"ratingChange":-12', 1, true))
	t.check("still trying", ticker.left > 0)
	all[3].damageDone = 5
	tick()
	t.check("the totals follow", newest():find('"guid":"P-3"', 1, true) and newest():find('"2v2"', 1, true))
	t.eq("in the same entry", #saved(), 2)

	fire("PLAYER_LEAVING_WORLD")
	now, all[2].ratingChange = 2500, SECRET
	fire("PVP_MATCH_COMPLETE", 0, 100)
	t.check("totals are saved without the player's own rating", newest():find('"guid":"P-3"', 1, true)
		and not newest():find('],"rating"', 1, true))
	t.check("a secret number is left out of the row too",
		newest():find('"guid":"P-1","healing":6,"rating":2400,"spec":64', 1, true))
	all[2].ratingChange = 11
	fire("PLAYER_LEAVING_WORLD")
	t.check("the last look is as the player leaves", newest():find('"ratingChange":11', 1, true))
	t.eq("and it stops trying then", ticker.left, 0)

	now, played = 3000, "shuffle"
	fire("PVP_MATCH_COMPLETE", 0, 600)
	t.check("a shuffle has everyone's rounds",
		newest():find('"guid":"P-2","healing":6,"rating":2400,"ratingChange":-12,"rounds":3', 1, true)
		and newest():find('"mode":"shuffle"', 1, true))
	t.check("and no winner, which means nothing there", not newest():find("winner", 1, true)
		and not newest():find("team", 1, true))

	fire("PLAYER_LEAVING_WORLD")

	-- The rounds can come last, and stay once they are known.
	now = 3500
	for _, row in ipairs(all) do row.stats = SECRET end
	fire("PVP_MATCH_COMPLETE", 0, 600)
	t.check("still trying for the rounds", ticker.left > 0 and not newest():find("rounds", 1, true))
	for _, row in ipairs(all) do row.stats = { { pvpStatID = 9, pvpStatValue = 2 } } end
	tick()
	t.check("which then come", ticker.left == 0 and newest():find('"rounds":2', 1, true))
	local whole = newest()
	for _, row in ipairs(all) do row.stats = nil end
	played = "nothing the game remembers"
	fire("PLAYER_LEAVING_WORLD")
	t.eq("leaving takes nothing away", newest(), whole)

	-- Everyone's rating and change are their own, and are waited for like the rounds.
	fire("PLAYER_LEAVING_WORLD")
	now, played = 3700, "rated"
	all[3].rating, all[3].ratingChange = 2100, SECRET
	all[4].rating, all[4].ratingChange = nil, nil
	fire("PVP_MATCH_COMPLETE", 0, 100)
	t.check("still trying for the others' ratings", ticker.left > 0)
	t.check("what can be read of them is saved", newest():find('"guid":"P-3","healing":6,"rating":2100}', 1, true)
		and newest():find('"guid":"P-2","healing":6,"spec":64}', 1, true))
	all[3].ratingChange = 0
	all[4].rating, all[4].ratingChange = 1990, 14
	tick()
	t.check("and the rest follows", ticker.left == 0
		and newest():find('"guid":"P-3","healing":6,"rating":2100,"ratingChange":0', 1, true)
		and newest():find('"rating":1990,"ratingChange":14', 1, true))
	whole = newest()
	for _, row in ipairs(all) do
		if row.guid ~= "P-1" then
			row.rating, row.ratingChange = SECRET, nil
		end
	end
	fire("UPDATE_BATTLEFIELD_SCORE")
	t.eq("a later reading without them takes nothing away", newest(), whole)
	for _, row in ipairs(all) do row.rating, row.ratingChange = 2400, -12 end
	fire("PLAYER_LEAVING_WORLD")

	now, played = 4000, "skirmish"
	fire("PVP_MATCH_COMPLETE", 0, 600)
	t.check("a skirmish has no rating", newest():find('"skirmish"', 1, true) and not newest():find("rating", 1, true))

	local count = #saved()
	now = 4010
	fire("PVP_MATCH_COMPLETE", 0, 600)
	t.eq("the same match again is no other", #saved(), count)
	fire("PLAYER_LEAVING_WORLD")
	instance, now = "pvp", 5000
	fire("PVP_MATCH_COMPLETE", 0, 600)
	t.eq("battlegrounds aren't saved", #saved(), count)

	instance, played = "arena", "rated"
	for at = 6001, 6100 do
		fire("PLAYER_LEAVING_WORLD")
		now = at
		fire("PVP_MATCH_COMPLETE", 0, 600)
	end
	t.eq("keeps 100 matches", #saved(), 100)
	t.eq("oldest first", saved()[1].key .. ">" .. saved()[100].key, "6001>6100")

	SeramateSyncDB.scoreboards["P-9"] = { { key = 1, json = "{}" } }
	fire("PLAYER_LEAVING_WORLD")
	now = 7000
	fire("PVP_MATCH_COMPLETE", 0, 600)
	t.eq("other characters keep theirs", #saved("P-9"), 1)

	print(string.format("saved: %d bytes for 4 players", #newest()))

	for _, name in ipairs(names) do
		_G[name] = before[name]
	end
end
