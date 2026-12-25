local _, ns = ...

-- Turns the combat log on in arenas, so the desktop app has a file to read, and off again outside.
local Logging = {}
ns.Logging = Logging

local Util = ns.Util

local function isLogging()
	return Util.plain(Util.call(LoggingCombat)) and true or false
end

local function inArena()
	local _, kind = Util.call(IsInInstance)
	return Util.str(kind) == "arena"
end

local function isAdvanced()
	return Util.plain(Util.call(C_CVar.GetCVarBool, "advancedCombatLogging")) and true or false
end

-- Without it the log has no positions or health, and nothing can add them later. The setting asks the
-- server for that data, so turn it on at login and not only once an arena has begun.
local function turnAdvancedOn()
	if not isAdvanced() then
		Util.call(C_CVar.SetCVar, "advancedCombatLogging", "1")
	end
end

-- Only when the game didn't let us turn it on.
local function advancedNote()
	if isAdvanced() then
		return ""
	end
	return ". Advanced Combat Logging is off, turn it on in Options > Network for full match data"
end

local function start()
	if isLogging() then
		return -- by the player or another addon, so it isn't ours to stop
	end
	Util.call(LoggingCombat, true)
	if isLogging() then
		-- Saved, because the game keeps logging through a /reload.
		SeramateSyncDB.startedLog = true
		Util.print("combat log on" .. advancedNote())
	else
		Util.print("couldn't turn the combat log on, try /combatlog")
	end
end

local function stop()
	if not SeramateSyncDB.startedLog then
		return
	end
	if isLogging() then
		Util.call(LoggingCombat, false)
		if isLogging() then
			return -- still ours, so the next loading screen tries again
		end
		Util.print("combat log off")
	end
	SeramateSyncDB.startedLog = nil
end

-- Settings saved before this existed don't have the field, and it is on by default.
local function isEnabled()
	return SeramateSyncDB.settings.arenaLog ~= false
end

-- Call after every loading screen, once saved variables are ready.
function Logging.update()
	if isEnabled() then
		turnAdvancedOn()
	end
	if isEnabled() and inArena() then
		start()
	else
		stop()
	end
end

function Logging.setEnabled(enabled)
	SeramateSyncDB.settings.arenaLog = enabled
	Logging.update()
end

-- Line for the status command.
function Logging.status()
	return "arena combat log " .. (isEnabled() and "on" or "off")
		.. (isLogging() and ", logging now" or ", not logging now") .. advancedNote()
end
