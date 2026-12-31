-- Drives the real scheduler and event wiring against a fake clock and client.
return function(t)
	local ns = t.ns
	ns.Codec.MAX_PAYLOAD = 1400 -- most messages in one frame, which makes them easy to count
	local now, timers, frames = 0, {}, {}
	local combat, pvpMatch, dispatching = false, false, false
	local shown, hidden = {}, 0

	local function timer(seconds, fn, every)
		local handle = { at = now + seconds, fn = fn, every = every }
		function handle.Cancel()
			handle.dead = true
		end
		timers[#timers + 1] = handle
		return handle
	end

	local function advance(seconds)
		local target = now + seconds
		while true do
			local due
			for _, handle in ipairs(timers) do
				if not handle.dead and handle.at <= target + 1e-9 and (not due or handle.at < due.at) then
					due = handle
				end
			end
			if not due then
				break
			end
			now = due.at
			if due.every then
				due.at = now + due.every
			else
				due.dead = true
			end
			due.fn()
		end
		now = target
	end

	C_Timer = {
		NewTimer = function(seconds, fn) return timer(seconds, fn) end,
		NewTicker = function(seconds, fn) return timer(seconds, fn, seconds) end,
	}
	Enum = {
		AddOnRestrictionState = { Inactive = 0, Activating = 1, Active = 2 },
		AddOnRestrictionType = { Combat = 0, Encounter = 1, ChallengeMode = 2, PvPMatch = 3 },
	}
	C_RestrictedActions = {
		IsAddOnRestrictionActive = function(kind) return kind == 3 and pvpMatch and not dispatching end,
	}
	InCombatLockdown = function() return combat end
	UnitGUID = function() return "Player-1-AB" end
	time = function() return 1766600000 end
	strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
	SlashCmdList = {}
	-- As saved by a version that kept data.
	SeramateSyncDB = { v = 1, settings = { strip = true, arenaLog = true }, characters = { ["Player-1-AB"] = { gear = {} } },
		scoreboards = { ["Player-1-AB"] = { { key = 1, json = "{}" } } } }
	CreateFrame = function()
		local frame = { events = {} }
		function frame:RegisterEvent(event)
			assert(event ~= "GONE_EVENT", "unknown event")
			self.events[event] = true
		end
		function frame:RegisterUnitEvent(event, ...)
			self.events[event] = { ... }
		end
		function frame:SetScript(_, fn)
			self.fn = fn
		end
		frames[#frames + 1] = frame
		return frame
	end
	local function fire(event, unit, state)
		dispatching = event == "ADDON_RESTRICTION_STATE_CHANGED"
		for _, frame in ipairs(frames) do
			local filter = frame.events[event]
			if filter == true or (filter and filter[1] == unit) then
				frame.fn(frame, event, unit, state)
			end
		end
		dispatching = false
	end

	ns.Strip = {
		show = function(bytes) shown[#shown + 1] = bytes end,
		hide = function() hidden = hidden + 1 end,
	}

	local gear, rating = { ilvl = 1 }, nil
	ns.Collect.register({
		id = "gear", events = { "GONE_EVENT", "GEAR" }, units = { UNIT_GEAR = { "pet", "player" } },
		collect = function() return gear end,
	})
	ns.Collect.register({
		id = "pvp", events = { "RATED" },
		collect = function() return rating and { rating = rating } end,
	})
	local game = nil
	ns.Collect.register({ id = "match", events = { "MATCH" }, collect = function() return game end })
	ns.Collect.register({ id = "broken", collect = function() error("boom") end })

	local arena, logging = false, false
	IsInInstance = function() return arena, arena and "arena" or "none" end
	LoggingCombat = function(state)
		if state ~= nil then
			logging = state
		end
		return logging
	end
	C_CVar = { GetCVarBool = function() return true end }

	t.load("Core/sync.lua")
	t.load("Core/logging.lua")
	t.load("Core/init.lua")

	-- The second showing has a test of its own, and would only disturb the counts of the others.
	local AGAIN = ns.Sync.AGAIN_SECONDS
	ns.Sync.AGAIN_SECONDS = 1e9

	-- Message text of a single-frame message.
	local function text(bytes)
		local chars = {}
		for i = ns.Codec.HEADER + 1, #bytes - ns.Codec.TRAILER do
			chars[#chars + 1] = string.char(bytes[i])
		end
		return table.concat(chars)
	end

	-- Whether any frame since shown was emptied has this in it.
	local function played(part)
		for _, bytes in ipairs(shown) do
			if text(bytes):find(part, 1, true) then
				return true
			end
		end
		return false
	end

	fire("PLAYER_LOGIN")
	fire("PLAYER_ENTERING_WORLD")
	t.eq("nothing before the debounce", #shown, 0)
	advance(20)
	t.eq("once, the one section with data", #shown, 1)
	t.check("message envelope", text(shown[1]):match(
		'^{"v":1,"session":"%x+","section":"gear","rev":1,"at":1766600000,"guid":"Player%-1%-AB","data":{"ilvl":1}}$'))
	t.check("strip is hidden afterwards", hidden > 0)
	t.eq("data an older version saved is dropped", SeramateSyncDB.characters, nil)
	t.eq("saved scoreboards stay", #SeramateSyncDB.scoreboards["Player-1-AB"], 1)

	shown = {}
	rating = 2400
	fire("RATED")
	advance(20)
	t.eq("sent once the data arrives", #shown, 1)
	t.check("carries the rating", text(shown[1]):find('"rating":2400', 1, true))

	shown = {}
	fire("GEAR")
	fire("UNIT_GEAR", "target")
	advance(20)
	t.eq("unchanged data isn't sent", #shown, 0)

	shown = {}
	gear = { ilvl = 2 }
	pvpMatch = true
	fire("UNIT_GEAR", "player")
	advance(20)
	t.eq("nothing during a match", #shown, 0)
	pvpMatch = false
	fire("ADDON_RESTRICTION_STATE_CHANGED", 3, 0)
	advance(20)
	t.eq("sent after the match", #shown, 1)
	t.check("revision went up", text(shown[1]):find('"rev":2', 1, true))

	shown = {}
	gear = { ilvl = 3 }
	fire("GEAR")
	advance(1)
	t.eq("playing", #shown, 1)
	local hiddenBefore = hidden
	fire("PLAYER_REGEN_DISABLED")
	t.eq("combat hides the strip at once", hidden, hiddenBefore + 1)
	combat = true
	advance(20)
	t.eq("combat stops the strip", #shown, 1)
	combat = false
	fire("PLAYER_REGEN_ENABLED")
	advance(20)
	t.eq("the rest follows after combat", #shown, 1)

	shown = {}
	gear = { ilvl = 5 }
	fire("GEAR")
	advance(1)
	local before = hidden
	fire("ADDON_RESTRICTION_STATE_CHANGED", 3, 1)
	t.eq("a starting match hides the strip at once", hidden, before + 1)
	pvpMatch = true
	advance(20)
	t.eq("and keeps it hidden", #shown, 1)
	pvpMatch = false
	fire("ADDON_RESTRICTION_STATE_CHANGED", 3, 0)
	advance(20)

	shown, ns.Sync.AGAIN_SECONDS = {}, AGAIN
	gear = { ilvl = 5, set = 2 }
	fire("GEAR")
	advance(20)
	t.eq("a change is shown once", #shown, 1)
	gear = { ilvl = 5 }
	fire("GEAR")
	advance(20)
	t.eq("so is the next", #shown, 2)
	advance(AGAIN)
	t.eq("a minute later only the newest, once more", #shown, 3)
	t.eq("as the same message, so that a reader can fill gaps", table.concat(shown[3], ","), table.concat(shown[2], ","))
	SlashCmdList.SERAMATESYNC("off")
	SlashCmdList.SERAMATESYNC("on")
	gear = { ilvl = 5, set = 4 }
	fire("GEAR")
	advance(5)
	SlashCmdList.SERAMATESYNC("off")
	shown = {}
	advance(AGAIN)
	t.eq("not while the strip is off", #shown, 0)
	SlashCmdList.SERAMATESYNC("on")
	ns.Sync.AGAIN_SECONDS = 1e9
	advance(ns.Sync.RESEND_SECONDS - now % ns.Sync.RESEND_SECONDS + 5) -- past the next repeat

	shown = {}
	advance(ns.Sync.RESEND_SECONDS)
	t.eq("periodic resend, once each", #shown, 2)

	-- Registered this late, so that the counts above don't include it.
	local spot = 1
	local place = { id = "place", rest = 30, quiet = true, collect = function(isFresh) return { spot = spot, isFresh = isFresh } end }
	ns.Collect.register(place)
	shown = {}
	ns.Sync.mark("place")
	advance(5)
	t.eq("a quiet section is shown", #shown, 1)
	for step = 2, 5 do
		spot = step
		ns.Sync.mark("place")
		advance(5)
	end
	t.eq("changes wait while it rests", #shown, 1)
	advance(10)
	t.eq("then one of them is sent", #shown, 2)
	t.check("the newest", text(shown[2]):find('"spot":5', 1, true))
	gear = { ilvl = 6 }
	fire("GEAR")
	advance(5)
	t.eq("other sections don't wait for it", #shown, 3)
	spot = 6
	SlashCmdList.SERAMATESYNC("now")
	advance(5)
	t.check("now reads it without waiting, and anew", played('{"isFresh":true,"spot":6}'))

	advance(20)
	shown = {}
	advance(ns.Sync.RESEND_SECONDS)
	t.check("the periodic repeat leaves it out", #shown > 0 and not played('"spot"'))
	shown = {}
	fire("PLAYER_LEAVING_WORLD")
	fire("PLAYER_ENTERING_WORLD")
	advance(20)
	t.eq("a loading screen repeats it and nothing else", #shown, 1)
	t.check("as the same revision", text(shown[1]):find('"rev":3,', 1, true) and played('"spot":6'))
	SlashCmdList.SERAMATESYNC("off")
	SlashCmdList.SERAMATESYNC("on")
	advance(20)
	t.check("so does turning the strip on", played('"spot":6'))
	table.remove(ns.Collect.order)
	ns.Collect.sections.place = nil
	advance(ns.Sync.RESEND_SECONDS - now % ns.Sync.RESEND_SECONDS + 5) -- past the next repeat

	shown = {}
	gear = { blob = ("x"):rep(3000) }
	fire("GEAR")
	advance(20)
	t.eq("long message uses several frames", #shown, 3)
	t.eq("part 2 of 3", shown[2][7] .. "/" .. shown[2][8], "2/3")

	game = { endedAt = 400 }
	fire("MATCH")
	advance(20)

	t.check("a 0.1 s reader sees every frame", ns.Sync.FRAME_SECONDS >= 0.2)

	shown = {}
	gear = { blob = ("y"):rep(3000) } -- long enough to still play when the next one comes
	fire("GEAR")
	advance(1)
	gear = { ilvl = 7 }
	fire("GEAR")
	advance(20)
	local lastBytes, lastText = shown[#shown], text(shown[#shown])
	t.check("the newer revision plays last", lastText:find('"ilvl":7', 1, true))
	local stale, seenNew = false, false
	for _, bytes in ipairs(shown) do
		seenNew = seenNew or text(bytes) == lastText
		stale = stale or (seenNew and text(bytes) ~= lastText)
	end
	t.check("the replaced revision stops playing", not stale)
	t.check("each message has its own id",
		shown[1][5] * 256 + shown[1][6] ~= lastBytes[5] * 256 + lastBytes[6])

	shown = {}
	gear, game = { ilvl = 8 }, { endedAt = 500 }
	fire("GEAR")
	fire("MATCH")
	fire("PLAYER_LEAVING_WORLD")
	advance(20)
	t.eq("nothing plays on a loading screen", #shown, 0)
	fire("PLAYER_ENTERING_WORLD")
	advance(20)
	t.eq("both follow afterwards", #shown, 2)
	local after = text(shown[1]) .. text(shown[2])
	t.check("the match that just ended is one of them", after:find('"endedAt":500', 1, true))
	t.check("and the change is the other", after:find('"ilvl":8', 1, true))

	rating = nil
	fire("RATED")
	advance(2)
	rating, shown = 2500, {}
	advance(ns.Sync.RETRY_SECONDS + 20)
	t.check("missing data is tried again without an event", played('"rating":2500'))

	shown, gear = {}, { ilvl = 9 }
	SlashCmdList.SERAMATESYNC("now")
	advance(30)
	t.check("now reads everything", played('"ilvl":9'))

	SlashCmdList.SERAMATESYNC(" off ")
	shown = {}
	gear = { ilvl = 4 }
	fire("GEAR")
	advance(ns.Sync.RESEND_SECONDS * 2)
	t.eq("strip off", #shown, 0)

	SlashCmdList.SERAMATESYNC("on")
	advance(20)
	t.eq("on sends the current state", #shown, 3)
	t.check("changes made while it was off included", played('"ilvl":4'))

	local kept = {}
	for key in pairs(SeramateSyncDB) do
		kept[#kept + 1] = key
	end
	table.sort(kept)
	t.eq("only settings and scoreboards are saved", table.concat(kept, ","), "scoreboards,settings,v")

	local oldSession = text(shown[1]):match('"session":"(%x+)"')
	SeramateSyncDB.settings.strip = false
	ns.Sync.init()
	t.eq("settings survive a login", SeramateSyncDB.settings.strip, false)
	SlashCmdList.SERAMATESYNC("on")
	shown, gear = {}, { ilvl = 10 }
	fire("GEAR")
	advance(20)
	t.check("each login has its own session", oldSession and text(shown[#shown]):match('"session":"(%x+)"') ~= oldSession)

	local printed = {}
	local realPrint = print
	print = function() end
	arena = true
	fire("PLAYER_ENTERING_WORLD")
	t.eq("entering an arena starts the combat log", logging, true)
	SlashCmdList.SERAMATESYNC("log off")
	t.eq("the command stops it", logging, false)
	SlashCmdList.SERAMATESYNC("log on")
	t.eq("and starts it", logging, true)
	arena = false
	fire("PLAYER_ENTERING_WORLD")
	t.eq("leaving stops it", logging, false)
	print = function(line) printed[#printed + 1] = line end
	SlashCmdList.SERAMATESYNC("")
	print = realPrint
	t.check("status names unknown events", table.concat(printed):find("GONE_EVENT", 1, true))

	local status = table.concat(ns.Sync.status(), "\n")
	t.check("status names a failing section", status:find("boom", 1, true))
end
