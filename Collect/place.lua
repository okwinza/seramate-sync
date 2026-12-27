local _, ns = ...

local Util = ns.Util
local str, num, call, positive = Util.str, Util.num, Util.call, Util.positive

-- Where the character is. Read when the player stops and not while moving, and sent rarely: each time
-- shows the strip.

-- Percent of the map, as the game's own map addons show it.
local function percent(value)
	value = num(value)
	return value and math.floor(value * 1000 + 0.5) / 10
end

-- nil in instances, where the game gives no position.
local function coordinates(Map, map)
	local position = map and Util.plain(call(Map.GetPlayerMapPosition, map, "player"))
	if type(position) ~= "table" then
		return nil
	end
	local x, y = percent(position.x), percent(position.y)
	-- The corner of a map is what the game answers when it doesn't know.
	if not x or not y or (x == 0 and y == 0) then
		return nil
	end
	return x, y
end

local function instance()
	local name, kind, _, _, _, _, _, id = call(GetInstanceInfo)
	kind = str(kind)
	if not kind or kind == "none" then
		return nil
	end
	return { id = num(id), type = kind, name = str(name) }
end

ns.Collect.register({
	id = "place",
	events = {
		"ZONE_CHANGED",
		"ZONE_CHANGED_INDOORS",
		"ZONE_CHANGED_NEW_AREA",
		"PLAYER_STOPPED_MOVING",
	},
	quiet = true,
	rest = 30,
	collect = function()
		local Map = C_Map or {}
		local map = positive(call(Map.GetBestMapForUnit, "player"))
		local x, y = coordinates(Map, map)
		local data = {
			map = map,
			x = x,
			y = y,
			zone = str(call(GetRealZoneText)),
			subzone = str(call(GetSubZoneText)),
			instance = instance(),
		}
		return next(data) and data or nil
	end,
})
