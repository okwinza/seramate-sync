local _, ns = ...

-- Collects sections that changed, saves them, and plays them on the strip.
local Sync = {
	FRAME_SECONDS = 0.3, -- how long a frame stays up; readers sample about every 0.1 s
	PASSES = 3, -- how often a changed section is shown, as nothing confirms it was read
	DEBOUNCE_SECONDS = 1, -- events come in bursts
	RESEND_SECONDS = 300, -- lets a reader that started late catch up
	HISTORY = 100, -- entries kept for sections that save a list
}
ns.Sync = Sync

local Util, Json, Codec, Collect = ns.Util, ns.Json, ns.Codec, ns.Collect

local db, guid, session, messageId
local dirty = {}
local current = {} -- section id -> { json, rev, at }
local problems = {} -- section id -> why the last collect gave nothing
local queue = {} -- { id, frames, index, passes }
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
		item.index = 1
		item.passes = item.passes - 1
		table.remove(queue, 1)
		if item.passes > 0 then
			queue[#queue + 1] = item
		end
	end
end

local function play()
	if playTicker or #queue == 0 or not db.settings.strip or isBlocked() then
		return
	end
	playTicker = C_Timer.NewTicker(Sync.FRAME_SECONDS, playNext)
	playNext()
end

local function enqueue(id, passes)
	for i = #queue, 1, -1 do
		if queue[i].id == id then
			table.remove(queue, i)
		end
	end
	local entry = current[id]
	local message = string.format(
		'{"v":%d,"session":"%s","section":"%s","rev":%d,"at":%d,"guid":"%s","data":%s}',
		Codec.VERSION, session, id, entry.rev, entry.at, guid, entry.json)
	messageId = (messageId + 1) % 65536
	local frames = Codec.frames(messageId, message)
	if frames then
		queue[#queue + 1] = { id = id, frames = frames, index = 1, passes = passes }
	else
		problems[id] = "too large for the strip"
	end
end

-- Keeps the newest entries, one per key. A later version of the last entry replaces it.
local function saveHistory(id, key, entry)
	local list = db.characters[guid][id] or {}
	db.characters[guid][id] = list
	entry.key = key
	if list[#list] and list[#list].key == key then
		list[#list] = entry
	else
		list[#list + 1] = entry
	end
	while #list > Sync.HISTORY do
		table.remove(list, 1)
	end
end

local function update(id)
	local section = Collect.sections[id]
	local ok, data = pcall(section.collect)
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
	if last and last.json == json then
		return
	end
	local entry = { session = session, rev = last and last.rev + 1 or 1, at = time(), json = json }
	current[id] = entry
	if section.history then
		saveHistory(id, data[section.history], entry)
	else
		db.characters[guid][id] = entry
	end
	if db.settings.strip and not section.saveOnly then
		enqueue(id, Sync.PASSES)
	end
end

local function flush()
	flushTimer = nil
	if isBlocked() then
		return
	end
	for _, id in ipairs(Collect.order) do
		if dirty[id] then
			dirty[id] = nil
			update(id)
		end
	end
	play()
end

local function schedule()
	if not flushTimer and next(dirty) then
		flushTimer = C_Timer.NewTimer(Sync.DEBOUNCE_SECONDS, flush)
	end
end

function Sync.mark(id)
	dirty[id] = true
	schedule()
end

-- Asks for everything again, server-side data included.
function Sync.markAll()
	for _, id in ipairs(Collect.order) do
		Util.call(Collect.sections[id].request)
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

-- For PLAYER_LEAVING_WORLD, which also comes before logout and /reload. A match can't be read again
-- later, so its entry is saved now. Other sections wait: the client may already be unloading what they
-- read, and the next login collects them anyway.
function Sync.leaveWorld()
	for _, id in ipairs(Collect.order) do
		if Collect.sections[id].history and dirty[id] then
			dirty[id] = nil
			update(id)
		end
	end
	Sync.setInWorld(false)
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
		if current[id] and not queued[id] and not Collect.sections[id].saveOnly then
			enqueue(id, 1)
		end
	end
	play()
end

function Sync.setStrip(enabled)
	db.settings.strip = enabled
	if enabled then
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
	db.characters = db.characters or {}
	guid = UnitGUID("player")
	db.characters[guid] = db.characters[guid] or {}
	session = string.format("%04x%04x", math.random(0, 65535), math.random(0, 65535))
	messageId = math.random(0, 65535)
	C_Timer.NewTicker(Sync.RESEND_SECONDS, function()
		for problem in pairs(problems) do
			Sync.mark(problem)
		end
		Sync.resend()
	end)
end
