local _, ns = ...

local Util = ns.Util
local str, num, call, positive = Util.str, Util.num, Util.call, Util.positive

-- Where the character is. Sent rarely, because each time shows the strip: when the zone or subzone is another
-- one, with the coordinates at that moment, and not for every step in between.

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

local last -- what was read, and its key

-- The same for two places that differ in the coordinates alone.
local function keyOf(data)
	local inside = data.instance or {}
	return table.concat({ data.map or "", data.zone or "", data.subzone or "", inside.id or "", inside.type or "" }, "\n")
end

ns.Collect.register({
	id = "place",
	events = {
		"ZONE_CHANGED",
		"ZONE_CHANGED_INDOORS",
		"ZONE_CHANGED_NEW_AREA",
	},
	quiet = true,
	rest = 30,
	collect = function(isFresh)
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
		if not next(data) then
			return nil
		end
		local key = keyOf(data)
		if isFresh or not last or last.key ~= key then
			last = { key = key, data = data }
		end
		return last.data
	end,
})
