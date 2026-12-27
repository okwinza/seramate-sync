return function(t)
	local ns, eq = t.ns, t.eq
	local names = { "C_Map", "GetRealZoneText", "GetSubZoneText", "GetInstanceInfo", "issecretvalue" }
	local before = {}
	for _, name in ipairs(names) do
		before[name] = _G[name]
	end

	local SECRET = setmetatable({}, { __index = function() error("secret value used") end })
	issecretvalue = function(value) return rawequal(value, SECRET) end

	local position = { x = 0.45678, y = 0.30012 }
	local where = { "Khaz Algar", "none", 0, "", 0, 0, false, 2552 }
	C_Map = {
		GetBestMapForUnit = function(unit) return unit == "player" and 2339 or nil end,
		GetPlayerMapPosition = function(map, unit) return map == 2339 and unit == "player" and position or nil end,
	}
	GetRealZoneText = function() return "Dornogal" end
	GetSubZoneText = function() return "The Forgegrounds" end
	GetInstanceInfo = function() return unpack(where) end

	t.load("Collect/place.lua")
	local section = ns.Collect.sections.place
	local function read()
		local data = section.collect()
		return data and ns.Json.encode(data)
	end

	local OPEN = '{"map":2339,"subzone":"The Forgegrounds","x":45.7,"y":30,"zone":"Dornogal"}'
	eq("open world", read(), OPEN)
	print("place: " .. read())

	where = { "Nagrand Arena", "arena", 0, "", 0, 0, false, 1505 }
	position = nil
	GetSubZoneText = function() return "" end
	eq("instance without a position", read(),
		'{"instance":{"id":1505,"name":"Nagrand Arena","type":"arena"},"map":2339,"zone":"Dornogal"}')

	where = { "Khaz Algar", "none", 0, "", 0, 0, false, 2552 }
	position = { x = 0, y = 0 }
	eq("0, 0 means unknown", read(), '{"map":2339,"zone":"Dornogal"}')
	position = { x = 0, y = 0.5 }
	eq("the edge of a map is a place", read(), '{"map":2339,"x":0,"y":50,"zone":"Dornogal"}')
	position = { x = SECRET, y = 0.5 }
	eq("a secret coordinate drops both", read(), '{"map":2339,"zone":"Dornogal"}')
	position = SECRET
	eq("a secret position too", read(), '{"map":2339,"zone":"Dornogal"}')

	C_Map = nil
	eq("a missing map API costs only its fields", read(), '{"zone":"Dornogal"}')
	GetRealZoneText, GetInstanceInfo = nil, nil
	eq("nothing known yet", read(), nil)

	for _, name in ipairs(names) do
		_G[name] = before[name]
	end
end
