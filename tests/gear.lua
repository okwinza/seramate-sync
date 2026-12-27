return function(t)
	local ns, eq, check = t.ns, t.eq, t.check
	local Json = ns.Json

	-- Any use of a secret raises an error, as in the client.
	local function forbidden()
		error("secret value used")
	end
	local SECRET = setmetatable({}, {
		__index = forbidden, __newindex = forbidden, __concat = forbidden, __add = forbidden,
		__sub = forbidden, __mul = forbidden, __lt = forbidden, __le = forbidden, __call = forbidden,
	})

	local saved = {}
	local function stub(name, value)
		if not saved[name] then
			saved[name] = { value = rawget(_G, name) }
		end
		rawset(_G, name, value)
	end
	local function returns(...)
		local values, n = { ... }, select("#", ...)
		return function()
			return unpack(values, 1, n)
		end
	end

	local function gear()
		t.load("Collect/gear.lua")
		local section = ns.Collect.sections.gear
		local collect = section.collect

		local worn, requested = {}, {}
		local function wear(slot, itemString, cached)
			worn[slot] = {
				id = tonumber(itemString:match("item:(%d+)")),
				link = "|cnIQ4:|H" .. itemString .. "|h[Some: Name]|h|r",
				cached = cached ~= false,
			}
		end
		local function at(field)
			return function(location)
				return worn[location.slot][field]
			end
		end
		stub("ItemLocation", { CreateFromEquipmentSlot = function(_, slot) return { slot = slot } end })
		stub("C_Item", {
			DoesItemExist = function(location) return worn[location.slot] ~= nil end,
			GetItemID = at("id"),
			GetItemLink = at("link"),
			IsItemDataCached = at("cached"),
			GetCurrentItemLevel = returns(285),
			RequestLoadItemDataByID = function(id) requested[#requested + 1] = id end,
		})
		eq("nothing worn", Json.encode(collect()), "{}")

		local HEAD = "item:212072:7961:213743::::::90:64::35:3:10421:9633:8902:1:28:2462:::::"
		wear(16, "item:222440::::::::90:64")
		wear(1, HEAD)
		local data = collect()
		eq("worn slots, without level and spec", Json.encode(data), '{"1":{"ilvl":285,'
			.. '"item":"212072:7961:213743:::::::::35:3:10421:9633:8902:1:28:2462"},"16":{"ilvl":285,"item":"222440"}}')
		wear(16, "item:222440::::::::90:63")
		eq("another spec changes nothing", Json.encode(collect()), Json.encode(data))

		wear(2, "item:5", false)
		wear(3, "item:6")
		worn[3].link = nil
		eq("not sent while items load", collect(), nil)
		eq("every missing item is requested", table.concat(requested, ","), "5,6")
		for _ = 1, 10 do
			collect()
		end
		eq("requests for an item that never loads stop", #requested, 6)
		section.request()
		collect()
		eq("a refresh asks again", #requested, 8)
		wear(2, "item:5")
		wear(3, "item:6")
		local function count()
			local n = 0
			for _ in pairs(collect() or {}) do
				n = n + 1
			end
			return n
		end
		eq("sent once loaded", count(), 4)

		C_Item.GetCurrentItemLevel = returns(SECRET)
		eq("a secret item level costs only itself", Json.encode(collect()["2"]), '{"item":"5"}')

		worn[2].link = SECRET
		eq("a secret link is not an empty slot", collect(), nil)
		wear(2, "item:5")
		local exists = C_Item.DoesItemExist
		C_Item.DoesItemExist = returns(SECRET)
		eq("a secret answer is not an empty slot", collect(), nil)
		C_Item.DoesItemExist = exists
		stub("C_Item", nil)
		eq("a missing item API is not empty gear", collect(), nil)

		stub("C_Item", {
			DoesItemExist = exists, GetItemID = at("id"), GetItemLink = at("link"),
			IsItemDataCached = at("cached"), GetCurrentItemLevel = returns(285),
		})
		-- What the strip needs for a full set with this many bonuses on each item.
		local function measure(name, bonuses, tail)
			worn = {}
			local ids = {}
			for i = 1, bonuses do
				ids[i] = 12000 + i
			end
			for slot = 1, 17 do
				wear(slot, "item:" .. 212000 + slot .. ":7961:213743::::::90:64::35:" .. bonuses .. ":"
					.. table.concat(ids, ":") .. tail)
			end
			local json = Json.encode(collect())
			check("no crafter in " .. name, not json:find("Player", 1, true))
			local frames = ns.Codec.frames(1, string.rep("x", #json + 130))
			print(string.format("gear, %s: %d bytes, %d frames", name, #json, #frames))
			return #frames
		end
		check("a usual set is short", measure("usual set", 5, ":1:28:2462:::::") <= 2)
		check("a worst case fits", measure("worst case", 16,
			":6:28:2462:29:32:30:36:40:2251:45:211296:46:222584::::Player-1403-0A1B2C3D:7961") <= 4)
	end

	stub("issecretvalue", function(value)
		return rawequal(value, SECRET)
	end)
	local ok, problem = pcall(gear)
	for name, entry in pairs(saved) do
		rawset(_G, name, entry.value)
	end
	check("suite ran: " .. tostring(problem), ok)
end
