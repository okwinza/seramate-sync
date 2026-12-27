local _, ns = ...

local Sync, Collect, Logging, Util = ns.Sync, ns.Collect, ns.Logging, ns.Util

local unknownEvents = {}

-- An event this client doesn't know raises an error, which must not take the other events down.
local function register(frame, method, event, unit)
	if not pcall(frame[method], frame, event, unit) then
		unknownEvents[#unknownEvents + 1] = event
	end
end

-- One frame per section and unit: sections can watch the same event for different units, and how many
-- units one RegisterUnitEvent call takes isn't documented.
local function watch(section)
	local frames = {}
	local function frameFor(key)
		if not frames[key] then
			frames[key] = CreateFrame("Frame")
			frames[key]:SetScript("OnEvent", function()
				Sync.mark(section.id)
			end)
		end
		return frames[key]
	end

	for _, event in ipairs(section.events or {}) do
		register(frameFor(""), "RegisterEvent", event)
	end
	for event, units in pairs(section.units or {}) do
		for _, unit in ipairs(units) do
			register(frameFor(unit), "RegisterUnitEvent", event, unit)
		end
	end
end

local handlers = {}

function handlers.PLAYER_LOGIN()
	Sync.init()
	for _, id in ipairs(Collect.order) do
		watch(Collect.sections[id])
	end
end

function handlers.PLAYER_ENTERING_WORLD()
	Sync.setInWorld(true)
	Sync.markAll()
	Logging.update()
end

function handlers.PLAYER_LEAVING_WORLD()
	Sync.setInWorld(false)
end

-- InCombatLockdown may still be false here.
handlers.PLAYER_REGEN_DISABLED = Sync.pause
handlers.PLAYER_REGEN_ENABLED = Sync.recheck
handlers.ADDON_RESTRICTION_STATE_CHANGED = Sync.restrictionChanged

local frame = CreateFrame("Frame")
for event in pairs(handlers) do
	register(frame, "RegisterEvent", event)
end
frame:SetScript("OnEvent", function(_, event, ...)
	handlers[event](...)
end)

SLASH_SERAMATESYNC1 = "/ssync"
SlashCmdList.SERAMATESYNC = function(input)
	local command = strtrim(input):lower()
	if command == "on" or command == "off" then
		Sync.setStrip(command == "on")
		Util.print("strip " .. command)
	elseif command == "now" then
		Sync.markAll()
		Sync.resend()
		Util.print("reading everything again; " .. Sync.status()[1])
	elseif command == "log on" or command == "log off" then
		Logging.setEnabled(command == "log on")
		Util.print(Logging.status())
	elseif command == "" then
		for _, line in ipairs(Sync.status()) do
			Util.print(line)
		end
		Util.print(Logging.status())
		if #unknownEvents > 0 then
			Util.print("events this client doesn't have: " .. table.concat(unknownEvents, ", "))
		end
	else
		Util.print("/ssync shows status, /ssync now sends everything again, /ssync on|off toggles the strip, "
			.. "/ssync log on|off toggles the combat log in arenas")
	end
end
