local _, ns = ...

-- Collects sections that changed and plays them on the strip.
local Sync = {
	FRAME_SECONDS = 0.2, -- how long a frame stays up; readers sample about every 0.1 s
	AGAIN_SECONDS = 60, -- a changed section is shown once more after this, as nothing confirms it was read
	DEBOUNCE_SECONDS = 1, -- events come in bursts
	RESEND_SECONDS = 900, -- lets a reader that started late catch up
	RETRY_SECONDS = 300, -- for what the game had no data for
}
ns.Sync = Sync

local Util, Json, Codec, Collect = ns.Util, ns.Json, ns.Codec, ns.Collect

local db, guid, session, messageId
local dirty = {}
local current = {} -- section id -> { json, rev, at, frames }
local problems = {} -- section id -> why the last collect gave nothing
local again = {} -- section id -> true to send it even if it is the same
local resting = {} -- section id -> timer that ends its rest
local repeats = {} -- section id -> timer that shows a change once more
local queue = {} -- { id, frames, index }
local flushTimer, playTicker
local inWorld = false

-- Combat, encounters, keystones and PvP matches: the client returns secret values, and a strip on
-- screen would be in the way. The restriction types come from Enum.AddOnRestrictionType.
local BLOCKING = { "Combat", "Encounter", "ChallengeMode", "PvPMatch" }

local function isBlocked()
	if not inWorld or InCombatLockdown() then
		return true
	end
	local types = Enum.AddOnRestrictionType
	for _, name in ipairs(BLOCKING) do
		if types and types[name] and Util.call(C_RestrictedActions.IsAddOnRestrictionActive, types[name]) then
			return true
		end
	end
	return false
end

local function stopPlaying()
	if playTicker then
		playTicker:Cancel()
		playTicker = nil
	end
	ns.Strip.hide()
end

Sync.pause = stopPlaying

local function playNext()
	if isBlocked() or #queue == 0 then
		stopPlaying()
		return
	end
	local item = queue[1]
	ns.Strip.show(item.frames[item.index])
	item.index = item.index + 1
	if item.index > #item.frames then
		table.remove(queue, 1)
	end
end

local function play()
	if playTicker or #queue == 0 or not db.settings.strip or isBlocked() then
		return
	end
	playTicker = C_Timer.NewTicker(Sync.FRAME_SECONDS, playNext)
	playNext()
end

local function enqueue(id)
	for i = #queue, 1, -1 do
		if queue[i].id == id then
			table.remove(queue, i)
		end
	end
	queue[#queue + 1] = { id = id, frames = current[id].frames, index = 1 }
end

-- Made once for each change: with the same message id a reader can fill in later what it missed the first time.
local function framesOf(id, entry)
	local message = string.format(
		'{"v":%d,"session":"%s","section":"%s","rev":%d,"at":%d,"guid":"%s","data":%s}',
		Codec.VERSION, session, id, entry.rev, entry.at, guid, entry.json)
	messageId = (messageId + 1) % 65536
	return Codec.frames(messageId, message)
end

local schedule

local function showOnceMore(id)
	if repeats[id] then
		repeats[id]:Cancel()
	end
	repeats[id] = C_Timer.NewTimer(Sync.AGAIN_SECONDS, function()
		repeats[id] = nil
		if db.settings.strip then
			enqueue(id)
			play()
		end
	end)
end

-- Changes wait until the rest is over.
local function rest(id, seconds)
	resting[id] = C_Timer.NewTimer(seconds, function()
		resting[id] = nil
		schedule()
	end)
end

local function update(id)
	local section = Collect.sections[id]
	local ok, data = pcall(section.collect, again[id])
	if not ok then
		problems[id] = tostring(data)
		return
	end
	if data == nil then
		problems[id] = "the game has no data for it right now"
		return
	end
	problems[id] = nil

	local json = Json.encode(data)
	local last = current[id]
	local isSame = last and last.json == json
	if isSame and not again[id] then
		return
	end
	again[id] = nil
	local entry = { rev = (last and last.rev or 0) + (isSame and 0 or 1), at = time(), json = json }
	entry.frames = framesOf(id, entry)
	if not entry.frames then
		problems[id] = "too large for the strip"
		return
	end
	current[id] = entry
	if db.settings.strip then
		enqueue(id)
		if not section.quiet then
			showOnceMore(id)
		end
		if section.rest then
			rest(id, section.rest)
		end
	end
end

local function flush()
	flushTimer = nil
	if isBlocked() then
		return
	end
	for _, id in ipairs(Collect.order) do
		if dirty[id] and not resting[id] then
			dirty[id] = nil
			update(id)
		end
	end
	play()
end

function schedule()
	if not flushTimer and next(dirty) then
		flushTimer = C_Timer.NewTimer(Sync.DEBOUNCE_SECONDS, flush)
	end
end

function Sync.mark(id)
	dirty[id] = true
	schedule()
end

-- Reads everything again, also what is resting.
function Sync.markAll()
	for _, id in ipairs(Collect.order) do
		if resting[id] then
			resting[id]:Cancel()
			resting[id] = nil
		end
		again[id] = Collect.sections[id].quiet
		dirty[id] = true
	end
	schedule()
end

-- Call when a restriction may have started or ended.
function Sync.recheck()
	if isBlocked() then
		stopPlaying()
	else
		schedule()
		play()
	end
end

-- kind and state are the arguments of ADDON_RESTRICTION_STATE_CHANGED. It fires before a restriction
-- starts, and until it is over IsAddOnRestrictionActive answers false, so look again afterwards.
function Sync.restrictionChanged(kind, state)
	if state ~= Enum.AddOnRestrictionState.Inactive then
		for _, name in ipairs(BLOCKING) do
			if Enum.AddOnRestrictionType[name] == kind then
				stopPlaying()
			end
		end
	end
	C_Timer.NewTimer(0, Sync.recheck)
end

function Sync.setInWorld(value)
	inWorld = value
	Sync.recheck()
end

function Sync.resend()
	if not db.settings.strip then
		return
	end
	local queued = {}
	for _, item in ipairs(queue) do
		queued[item.id] = true
	end
	for _, id in ipairs(Collect.order) do
		if current[id] and not queued[id] and not Collect.sections[id].quiet then
			enqueue(id)
		end
	end
	play()
end

function Sync.setStrip(enabled)
	db.settings.strip = enabled
	if enabled then
		Sync.markAll()
		Sync.resend()
	else
		queue = {}
		stopPlaying()
	end
end

-- Lines for the status command.
function Sync.status()
	local lines = {
		"strip " .. (db.settings.strip and "on" or "off")
			.. (isBlocked() and ", paused until combat or the match ends" or "")
			.. ", " .. #queue .. " queued",
	}
	for _, id in ipairs(Collect.order) do
		local entry = current[id]
		lines[#lines + 1] = id .. ": "
			.. (entry and string.format("%d bytes, revision %d", #entry.json, entry.rev) or "nothing yet")
			.. (problems[id] and " (" .. problems[id] .. ")" or "")
	end
	return lines
end

-- Needs saved variables and the player's GUID, so call it at PLAYER_LOGIN.
function Sync.init()
	if type(SeramateSyncDB) ~= "table" or SeramateSyncDB.v ~= 1 then
		SeramateSyncDB = { v = 1 }
	end
	db = SeramateSyncDB
	db.settings = db.settings or { strip = true }
	db.characters = nil -- data that versions before 0.2.0 saved
	guid = UnitGUID("player")
	session = string.format("%04x%04x", math.random(0, 65535), math.random(0, 65535))
	messageId = math.random(0, 65535)
	C_Timer.NewTicker(Sync.RESEND_SECONDS, Sync.resend)
	C_Timer.NewTicker(Sync.RETRY_SECONDS, function()
		for problem in pairs(problems) do
			Sync.mark(problem)
		end
	end)
end
