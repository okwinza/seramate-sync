local _, ns = ...

local Util, Json = ns.Util, ns.Json
local str, num, call = Util.str, Util.num, Util.call

-- The arena match that just ended. It goes into the saved variables whole, as the game's scoreboard has it, and
-- the strip shows only what it did to the player's own rating.

local MAX_SAVED = 100 -- matches per character

-- The client only has the scoreboard from PVP_MATCH_COMPLETE until the player leaves, which can be a second later.
-- Until the match restriction ends the scores are secret, and nothing says when they become readable. So it is
-- read at each of these events, and in between as well.
local EVENTS = {
	"PVP_MATCH_COMPLETE",
	"UPDATE_BATTLEFIELD_SCORE",
	"ADDON_RESTRICTION_STATE_CHANGED",
}
local RETRY_SECONDS = 0.5
local RETRIES = 60

local open -- the finished match the player is still in, with what could be read of it so far
local retry -- timer that reads it again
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

-- In Solo Shuffle the only column of its own is the rounds won.
local function roundsWon(stats)
	local column = Util.plain((Util.plain(stats) or {})[1])
	return column and num(column.pvpStatValue)
end

-- A row of the scoreboard, without what is secret or missing. nil if nobody can say whose it is.
local function readRow(index)
	local info = Util.plain(call(C_PvP.GetScoreInfo, index))
	local guid = info and str(info.guid)
	if not guid then
		return nil
	end
	local class, specName = str(info.classToken), str(info.talentSpec)
	return {
		guid = guid,
		spec = class and specName and specId(class, specName),
		team = num(info.faction),
		damage = num(info.damageDone),
		healing = num(info.healingDone),
		rating = num(info.rating),
		ratingChange = num(info.ratingChange),
		rounds = roundsWon(info.stats),
	}
end

local function byGuid(a, b)
	return a.guid < b.guid
end

-- Every row that can be read, and whether that is everyone with their totals.
local function readRows()
	local count = num(call(GetNumBattlefieldScores)) or 0
	local rows, isWhole = {}, count > 0
	for index = 1, count do
		local row = readRow(index)
		rows[#rows + 1] = row
		isWhole = isWhole and row ~= nil and row.damage ~= nil and row.healing ~= nil
	end
	-- The list follows the column the player sorted by.
	table.sort(rows, byGuid)
	return rows, isWhole
end

local function is(fn)
	return Util.plain(call(fn)) and true or false
end

-- Both rated sizes use the same maps, so count the larger team.
local function teamSize(rows)
	local sizes, size = {}, 0
	for _, row in ipairs(rows) do
		local team = row.team or 0
		sizes[team] = (sizes[team] or 0) + 1
		size = math.max(size, sizes[team])
	end
	return size
end

-- What was played, and whether it was rated.
local function matchMode(rows, isWhole)
	-- Shuffle began as a brawl, so ask for it first.
	if is(C_PvP.IsRatedSoloShuffle) then
		return "shuffle", true
	elseif is(C_PvP.IsInBrawl) then
		return "brawl", false
	elseif is(IsArenaSkirmish) then
		return "skirmish", false
	elseif is(C_PvP.IsRatedArena) then
		local size = teamSize(rows)
		return isWhole and size .. "v" .. size or "arena", true
	end
	return "arena", false
end

-- Unit GUIDs can be secret in a match, so it is asked for at login too.
local function readOwner()
	owner = owner or str(call(UnitGUID, "player"))
end

local function ownRow(rows)
	for _, row in ipairs(rows) do
		if row.guid == owner then
			return row
		end
	end
	return nil
end

-- What the match did to the player's rating, or nil while that is secret.
local function ownRating(rows)
	local row = ownRow(rows)
	if row and row.rating and row.ratingChange then
		return { rating = row.rating, ratingChange = row.ratingChange }
	end
	return nil
end

local function savedPlayers(rows, mode)
	local players = Json.array()
	for index, row in ipairs(rows) do
		players[index] = {
			guid = row.guid,
			spec = row.spec,
			damage = row.damage,
			healing = row.healing,
			rounds = mode == "shuffle" and row.rounds or nil,
		}
	end
	return players
end

local function toSave(match)
	local isShuffle = match.mode == "shuffle"
	local own = match.isRated and match.own or {}
	return {
		endedAt = match.endedAt,
		duration = match.duration,
		map = match.map,
		mode = match.mode,
		-- In a shuffle the game's winner means nothing. The rounds do.
		winner = not isShuffle and match.winner or nil,
		team = not isShuffle and match.team or nil,
		rating = own.rating,
		ratingChange = own.ratingChange,
		players = savedPlayers(match.rows or {}, match.mode),
	}
end

-- Straight into the saved variables: the strip may be off, and the player may leave at once.
local function save(match)
	local db = SeramateSyncDB
	db.scoreboards = db.scoreboards or {}
	local saved = db.scoreboards[owner] or {}
	db.scoreboards[owner] = saved
	local entry = { key = match.endedAt, json = Json.encode(toSave(match)) }
	if #saved > 0 and saved[#saved].key == entry.key then
		saved[#saved] = entry
		return
	end
	saved[#saved + 1] = entry
	while #saved > MAX_SAVED do
		table.remove(saved, 1)
	end
end

local function show(match)
	local own = match.isRated and match.own or {}
	last = {
		endedAt = match.endedAt,
		players = Json.array({ { guid = owner, rating = own.rating, ratingChange = own.ratingChange } }),
	}
	ns.Sync.mark("match")
end

local function stopRetrying()
	if retry then
		retry:Cancel()
		retry = nil
	end
end

-- What an earlier reading knew stays, if this one lacks it.
local function keepKnown(rows, before)
	local known = {}
	for _, row in ipairs(before or {}) do
		known[row.guid] = row
	end
	for _, row in ipairs(rows) do
		local old = known[row.guid] or {}
		row.spec, row.rounds = row.spec or old.spec, row.rounds or old.rounds
	end
	return rows
end

-- As the player leaves, the game may have forgotten what was played, so that never gets less exact.
local function readMode(match, rows)
	local mode, isRated = matchMode(match.rows or rows, match.rows ~= nil)
	if not match.mode or (mode ~= "arena" and (isRated or not match.isRated)) then
		match.mode, match.isRated = mode, isRated
	end
	match.team = match.team or num(call(GetBattlefieldArenaFaction))
end

local function hasRounds(rows)
	for _, row in ipairs(rows) do
		if not row.rounds then
			return false
		end
	end
	return true
end

local function isDone(match)
	return match.rows and match.own and (match.mode ~= "shuffle" or hasRounds(match.rows))
end

local function read()
	readOwner()
	if not open or not owner or not is(C_PvP.IsMatchComplete) then
		return
	end
	local rows, isWhole = readRows()
	local own = ownRating(rows)
	-- The faction tabs on the results screen shorten the list, so never go back to fewer players.
	local isBetter = isWhole and not (open.rows and #rows < #open.rows)
	if not own and not isBetter then
		return
	end
	if isBetter then
		open.rows = keepKnown(rows, open.rows)
	end
	readMode(open, rows)
	open.own = own or open.own
	save(open)
	if open.own then
		show(open)
	end
	if isDone(open) then
		stopRetrying()
	end
end

local function matchEnded(winner, duration)
	if open then
		return -- the same one again: leaving it closes it
	end
	local _, kind, _, _, _, _, _, map = call(GetInstanceInfo)
	map = num(map)
	if str(kind) ~= "arena" or not map then
		return
	end
	open = { endedAt = time(), winner = num(winner), duration = num(duration), map = map }
	stopRetrying()
	retry = C_Timer.NewTicker(RETRY_SECONDS, read, RETRIES)
	-- Answered by UPDATE_BATTLEFIELD_SCORE, in case the client's copy is behind.
	call(RequestBattlefieldScoreData)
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
		read() -- the last chance
		stopRetrying()
		open = nil
		return
	elseif event == "PVP_MATCH_COMPLETE" then
		matchEnded(winner, duration)
	end
	read()
end)

ns.Collect.register({
	id = "match",
	collect = function()
		return last
	end,
})
