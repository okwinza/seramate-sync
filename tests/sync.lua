-- Drives the real scheduler and event wiring against a fake clock and client.
return function(t)
	local ns = t.ns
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
	SeramateSyncDB = nil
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

	local gear, rating, requests = { ilvl = 1 }, nil, 0
	ns.Collect.register({
		id = "gear", events = { "GONE_EVENT", "GEAR" }, units = { UNIT_GEAR = { "pet", "player" } },
		collect = function() return gear end,
	})
	ns.Collect.register({
		id = "pvp", events = { "RATED" },
		request = function() requests = requests + 1 end,
		collect = function() return rating and { rating = rating } end,
	})
	local game = nil
	ns.Collect.register({ id = "match", events = { "MATCH" }, history = "endedAt", collect = function() return game end })
	local bags = { items = 1 }
	ns.Collect.register({ id = "bags", events = { "BAGS" }, saveOnly = true, collect = function() return bags end })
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

	-- Message text of a single-frame message.
	local function text(bytes)
		local chars = {}
		for i = ns.Codec.HEADER + 1, #bytes - ns.Codec.TRAILER do
			chars[#chars + 1] = string.char(bytes[i])
		end
		return table.concat(chars)
	end

	fire("PLAYER_LOGIN")
	fire("PLAYER_ENTERING_WORLD")
	t.eq("asks the server for ratings", requests, 1)
	t.eq("nothing before the debounce", #shown, 0)
	advance(20)
	t.eq("three passes of the one section with data", #shown, ns.Sync.PASSES)
	t.check("message envelope", text(shown[1]):match(
		'^{"v":1,"session":"%x+","section":"gear","rev":1,"at":1766600000,"guid":"Player%-1%-AB","data":{"ilvl":1}}$'))
	t.check("strip is hidden afterwards", hidden > 0)
	local saved = SeramateSyncDB.characters["Player-1-AB"]
	t.eq("saved for the fallback", saved.gear.json, '{"ilvl":1}')
	t.eq("missing data isn't saved", saved.pvp, nil)
	t.eq("a save-only section is saved", saved.bags.json, '{"items":1}')

	shown = {}
	bags = { items = 2 }
	fire("BAGS")
	advance(20)
	t.eq("and its changes too", saved.bags.json, '{"items":2}')
	t.eq("but never shown", #shown, 0)

	shown = {}
	rating = 2400
	fire("RATED")
	advance(20)
	t.eq("sent once the data arrives", #shown, ns.Sync.PASSES)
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
	t.eq("sent after the match", #shown, ns.Sync.PASSES)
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
	t.eq("the rest follows after combat", #shown, ns.Sync.PASSES)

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

	shown = {}
	advance(ns.Sync.RESEND_SECONDS)
	t.eq("periodic resend, one pass each", #shown, 2)

	shown = {}
	gear = { blob = ("x"):rep(3000) }
	fire("GEAR")
	advance(20)
	t.eq("long message uses several frames", #shown, 3 * ns.Sync.PASSES)
	t.eq("part 2 of 3", shown[2][7] .. "/" .. shown[2][8], "2/3")

	for ended = 1, ns.Sync.HISTORY + 2 do
		game = { endedAt = ended }
		fire("MATCH")
		advance(2)
	end
	game = { endedAt = ns.Sync.HISTORY + 2, late = true }
	fire("MATCH")
	advance(20)
	t.eq("history is capped", #saved.match, ns.Sync.HISTORY)
	t.eq("oldest entries go first", saved.match[1].key, 3)
	t.eq("a late update replaces its entry", saved.match[#saved.match].json, '{"endedAt":102,"late":true}')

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
	t.eq("a match is saved before leaving", saved.match[#saved.match].key, 500)
	advance(20)
	t.eq("nothing plays on a loading screen", #shown, 0)
	t.eq("nothing else is read there", saved.gear.json, '{"ilvl":7}')
	fire("PLAYER_ENTERING_WORLD")
	advance(20)
	t.eq("both follow afterwards", #shown, 2 * ns.Sync.PASSES)
	t.eq("saved afterwards", saved.gear.json, '{"ilvl":8}')

	rating = nil
	fire("RATED")
	advance(2)
	rating = 2500
	advance(ns.Sync.RESEND_SECONDS + 2)
	t.eq("missing data is tried again without an event", saved.pvp.json, '{"rating":2500}')
	advance(20)

	shown, requests, gear = {}, 0, { ilvl = 9 }
	SlashCmdList.SERAMATESYNC("now")
	advance(30)
	t.eq("now asks the server", requests, 1)
	t.eq("now reads everything", saved.gear.json, '{"ilvl":9}')

	SlashCmdList.SERAMATESYNC(" off ")
	shown = {}
	gear = { ilvl = 4 }
	fire("GEAR")
	advance(ns.Sync.RESEND_SECONDS * 2)
	t.eq("strip off", #shown, 0)
	t.eq("still saved with the strip off", saved.gear.json, '{"ilvl":4}')

	SlashCmdList.SERAMATESYNC("on")
	advance(20)
	t.eq("on sends the current state", #shown, 3)

	local oldSession = saved.gear.session
	SeramateSyncDB.settings.strip = false
	ns.Sync.init()
	t.eq("saved data survives a login", SeramateSyncDB.characters["Player-1-AB"].gear.json, '{"ilvl":4}')
	t.eq("settings survive a login", SeramateSyncDB.settings.strip, false)
	gear = { ilvl = 10 }
	fire("GEAR")
	advance(2)
	t.check("each login has its own session", saved.gear.session ~= oldSession)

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
