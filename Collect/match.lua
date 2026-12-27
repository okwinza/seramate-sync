local _, ns = ...

local Util, Json = ns.Util, ns.Json
local str, num, call = Util.str, Util.num, Util.call

-- The scoreboard of the last finished match. The client only has it from PVP_MATCH_COMPLETE until the
-- player leaves, which can be a second later, so it is read right in the event and kept for collect.

local MAX_PLAYERS = 40 -- epic battlegrounds would hold up the strip for too long

-- Arena scoreboards are also saved, so that the app can check its own totals against them later.
local MAX_SAVED = 100 -- per character

local EVENTS = {
	"PVP_MATCH_COMPLETE",
	"UPDATE_BATTLEFIELD_SCORE",
	-- Scores are secret until the match restriction ends, which can come after the match does.
	"ADDON_RESTRICTION_STATE_CHANGED",
}

local open -- the finished match the player is still in: { endedAt, winner, duration }
local last -- what collect returns
local owner -- GUID of the character playing

local specIds

-- The scoreboard has only a spec's localized name, which in some languages depends on the sex.
local function specId(class, name)
	if not specIds then
		specIds = {}
		for classId = 1, 30 do
			local info = Util.plain(call(C_CreatureInfo.GetClassInfo, classId))
			for index = 1, info and num(call(C_SpecializationInfo.GetNumSpecializationsForClassID, classId)) or 0 do
				for sex = 2, 3 do
					local id, specName = call(GetSpecializationInfoForClassID, classId, index, sex)
					if num(id) and str(specName) then
						specIds[info.classFile .. ":" .. specName] = id
					end
				end
			end
		end
	end
	return specIds[class .. ":" .. name]
end

local function byId(a, b)
	return a.id < b.id
end

-- Mode-specific columns, such as rounds won in Solo Shuffle or flag captures.
local function readStats(stats)
	local out = Json.array()
	for _, stat in ipairs(Util.plain(stats) or {}) do
		local id, value = num(stat.pvpStatID), num(stat.pvpStatValue)
		if id and value then
			out[#out + 1] = { id = id, value = value }
		end
	end
	table.sort(out, byId)
	return #out > 0 and out or nil
end

-- nil while the scores are secret or missing.
local function readPlayer(index)
	local info = Util.plain(call(C_PvP.GetScoreInfo, index))
	local guid = info and str(info.guid)
	if not guid or not num(info.damageDone) then
		return nil
	end

	local name, realm = str(info.name), nil
	if name then
		name, realm = name:match("^([^-]+)%-?(.*)$")
		realm = str(realm) or str(call(GetNormalizedRealmName))
	end
	local class, specName = str(info.classToken), str(info.talentSpec)
	local spec = class and specName and specId(class, specName)

	return {
		guid = guid,
		name = name,
		realm = realm,
		class = class,
		spec = spec,
		specName = not spec and specName or nil,
		team = num(info.faction),
		honorLevel = num(info.honorLevel),
		damage = num(info.damageDone),
		healing = num(info.healingDone),
		killingBlows = num(info.killingBlows),
		honorableKills = num(info.honorableKills),
		deaths = num(info.deaths),
		rating = num(info.rating),
		ratingChange = num(info.ratingChange),
		mmrBefore = num(info.prematchMMR),
		mmrAfter = num(info.postmatchMMR),
		stats = readStats(info.stats),
	}
end

local function byGuid(a, b)
	return a.guid < b.guid
end

local function readPlayers()
	local count = num(call(GetNumBattlefieldScores)) or 0
	if count == 0 or count > MAX_PLAYERS then
		return nil
	end
	local players = Json.array()
	for index = 1, count do
		local player = readPlayer(index)
		if not player then
			return nil
		end
		players[index] = player
	end
	-- The list follows the column the player sorted by.
	table.sort(players, byGuid)
	return players
end

local function readTeams()
	local teams = Json.array()
	for team = 0, 1 do
		local info = Util.plain(call(C_PvP.GetTeamInfo, team))
		if info then
			teams[#teams + 1] = {
				team = team,
				rating = num(info.rating),
				ratingNew = num(info.ratingNew),
				mmr = num(info.ratingMMR),
			}
		end
	end
	return teams
end

local function is(fn)
	return Util.plain(call(fn)) and true or false
end

local function matchMode(players)
	-- Shuffle and blitz began as brawls, so ask for the rated modes first.
	if is(C_PvP.IsRatedSoloShuffle) then
		return "shuffle"
	elseif is(C_PvP.IsRatedSoloRBG) then
		return "blitz"
	elseif is(C_PvP.IsRatedBattleground) then
		return "rbg"
	elseif is(C_PvP.IsInBrawl) then
		return "brawl"
	elseif is(IsArenaSkirmish) then
		return "skirmish"
	elseif is(C_PvP.IsRatedArena) then
		-- Both rated sizes use the same maps, so count the larger team.
		local sizes, size = {}, 0
		for _, player in ipairs(players) do
			local team = player.team or 0
			sizes[team] = (sizes[team] or 0) + 1
			size = math.max(size, sizes[team])
		end
		return size .. "v" .. size
	end
	return is(C_PvP.IsArena) and "arena" or "battleground"
end

-- Unit GUIDs can be secret in a match, so it is asked for at login too.
local function readOwner()
	owner = owner or str(call(UnitGUID, "player"))
end

-- Straight into the saved variables: the strip may be off, and the player may leave at once.
local function save(match)
	readOwner()
	if not owner or not match.map or select(2, call(GetInstanceInfo)) ~= "arena" then
		return
	end
	local players = Json.array()
	for index, player in ipairs(match.players) do
		if not player.healing then
			return
		end
		players[index] = { guid = player.guid, spec = player.spec, damage = player.damage, healing = player.healing }
	end

	local db = SeramateSyncDB
	db.scoreboards = db.scoreboards or {}
	local saved = db.scoreboards[owner] or {}
	db.scoreboards[owner] = saved
	local entry = {
		key = match.endedAt,
		json = Json.encode({ endedAt = match.endedAt, map = match.map, players = players }),
	}
	if #saved > 0 and saved[#saved].key == entry.key then
		saved[#saved] = entry
		return
	end
	saved[#saved + 1] = entry
	while #saved > MAX_SAVED do
		table.remove(saved, 1)
	end
end

local function read()
	if not open or not is(C_PvP.IsMatchComplete) then
		return
	end
	local players = readPlayers()
	-- The faction tabs on the results screen shorten the list, so never go back to fewer players.
	if not players or (last and last.endedAt == open.endedAt and #players < #last.players) then
		return
	end
	last = {
		endedAt = open.endedAt,
		duration = open.duration,
		winner = open.winner,
		team = num(call(GetBattlefieldArenaFaction)),
		mode = matchMode(players),
		map = num((select(8, call(GetInstanceInfo)))),
		teams = readTeams(),
		players = players,
	}
	save(last)
end

local frame = CreateFrame("Frame")
for _, event in ipairs(EVENTS) do
	frame:RegisterEvent(event)
end
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_LEAVING_WORLD")
frame:SetScript("OnEvent", function(_, event, winner, duration)
	if event == "PLAYER_LOGIN" then
		readOwner()
		return
	elseif event == "PLAYER_LEAVING_WORLD" then
		open = nil
		return
	elseif event == "PVP_MATCH_COMPLETE" then
		open = { endedAt = time(), winner = num(winner), duration = num(duration) }
		-- Answered by UPDATE_BATTLEFIELD_SCORE, in case the client's copy is behind.
		call(RequestBattlefieldScoreData)
	end
	read()
end)

ns.Collect.register({
	id = "match",
	events = EVENTS,
	collect = function()
		return last
	end,
})
