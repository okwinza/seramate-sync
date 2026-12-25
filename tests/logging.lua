-- Combat logging in arenas, against a client that remembers whether it is logging.
return function(t)
	local ns = t.ns
	local logging, kind, advanced, locked, broken = false, "none", true, false, false
	local printed = {}

	LoggingCombat = function(state)
		if state ~= nil and not broken then
			logging = state
		end
		return logging
	end
	IsInInstance = function() return kind ~= "none", kind end
	C_CVar = {
		GetCVarBool = function(name) return name == "advancedCombatLogging" and advanced end,
		SetCVar = function(name, value)
			if locked then
				return false
			end
			t.eq("changes only the advanced setting", name, "advancedCombatLogging")
			advanced = value == "1"
			return true
		end,
	}
	ns.Util.print = function(line) printed[#printed + 1] = line end

	-- As saved by a version without this feature.
	SeramateSyncDB = { v = 1, settings = { strip = true } }
	t.load("Core/logging.lua")
	local Logging = ns.Logging

	local function enter(where)
		kind = where
		Logging.update()
	end

	enter("none")
	t.eq("not in the open world", logging, false)
	enter("pvp")
	t.eq("not in battlegrounds", logging, false)
	t.eq("nothing said so far", #printed, 0)
	enter("arena")
	t.eq("on in an arena", logging, true)
	t.eq("says so", printed[1], "combat log on")
	enter("arena")
	t.eq("says so once", #printed, 1)
	enter("none")
	t.eq("off outside", logging, false)
	t.eq("says that too", printed[2], "combat log off")

	logging = true
	enter("arena")
	enter("none")
	t.eq("a log the player started keeps running", logging, true)
	t.eq("quietly", #printed, 2)
	logging = false

	enter("arena")
	t.load("Core/logging.lua") -- /reload: saved variables and the log survive, locals don't
	Logging = ns.Logging
	enter("arena")
	enter("none")
	t.eq("still stops its own log after a reload", logging, false)

	-- Quitting inside an arena leaves the mark, but the next start of the game isn't logging.
	SeramateSyncDB.startedLog = true
	enter("none")
	logging = true
	enter("raid")
	t.eq("an old mark doesn't stop the player's log", logging, true)
	logging = false

	enter("arena")
	broken = true
	enter("none")
	broken = false
	enter("none")
	t.eq("a stop that failed is tried again", logging, false)

	broken = true
	enter("arena")
	t.check("says when it can't start", printed[#printed]:find("couldn't", 1, true))
	t.eq("and doesn't claim the log", SeramateSyncDB.startedLog, nil)
	broken = false
	enter("none")

	local said = #printed
	advanced = false
	enter("none")
	t.eq("turns advanced logging on before any arena", advanced, true)
	t.eq("without a word", #printed, said)

	Logging.setEnabled(false)
	advanced = false
	enter("arena")
	t.eq("leaves the setting alone when switched off", advanced, false)
	enter("none")
	Logging.setEnabled(true)
	t.eq("switching it on turns advanced logging on too", advanced, true)

	advanced, locked = false, true -- the game refuses the change
	enter("arena")
	t.check("points out missing advanced logging", printed[#printed]:find("Advanced Combat Logging is off", 1, true))
	t.check("status shows it", Logging.status():find("on, logging now. Advanced", 1, true))
	Logging.setEnabled(false)
	t.eq("switching it off stops at once", logging, false)
	enter("arena")
	t.eq("and stays off", logging, false)
	Logging.setEnabled(true)
	t.eq("switching it on in an arena starts at once", logging, true)

	LoggingCombat, IsInInstance = nil, nil
	enter("none")
	t.eq("no error when the client lacks the functions", kind, "none")
end
