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

	local function character()
		assert(loadfile("Collect/character.lua"))("SeramateSync", ns)
		local collect = ns.Collect.sections.character.collect
		local itemLevel = ns.Collect.sections.itemLevel.collect

		local staged = false
		local build = "BUILD-A"
		stub("UnitGUID", returns("Player-1-A"))
		stub("UnitFullName", returns("Лёд", "Realm"))
		stub("UnitClass", returns("Magier", "MAGE", 8))
		stub("UnitRace", returns("Mensch", "Human", 1))
		stub("UnitSex", returns(2))
		stub("UnitFactionGroup", returns("Alliance", "Allianz"))
		stub("UnitLevel", returns(90))
		stub("GetRealmName", returns("Twisting Nether"))
		stub("GetNormalizedRealmName", returns("TwistingNether"))
		stub("GetCurrentRegionName", returns("EU"))
		stub("GetLootSpecialization", returns(0))
		stub("GetAverageItemLevel", returns(280.123456, 279.5, 298.0000001))
		stub("GetBuildInfo", returns("12.1.7", "70000", "Dec 1 2026", 120107))
		stub("GetLocale", returns("deDE"))
		stub("GetCurrentTitle", returns(0))
		stub("IsInGuild", returns(true))
		stub("GetGuildInfo", returns(nil))
		stub("C_SpecializationInfo", {
			GetSpecialization = returns(3),
			GetSpecializationInfo = function(index)
				return index == 3 and 64, "Frost", "", 1, "DAMAGER"
			end,
			GetAllSelectedPvpTalentIDs = returns({ 30, 10, 20 }),
		})
		stub("C_ClassTalents", { GetActiveConfigID = returns(77), GetActiveHeroTalentSpec = returns(40) })
		stub("C_Traits", {
			ConfigHasStagedChanges = function()
				return staged
			end,
			GenerateImportString = function(config)
				return config == 77 and build
			end,
		})

		local data = collect()
		eq("spec id", data.spec, 64)
		eq("role", data.role, "DAMAGER")
		eq("class token, not the localised name", data.class, "MAGE")
		eq("PvP talents are sorted", Json.encode(data.pvpTalents), "[10,20,30]")
		eq("item levels are rounded", Json.encode(itemLevel()), '{"equipped":279.5,"overall":280.12,"pvp":298}')
		check("gear can't change the character", not Json.encode(data):find("279.5", 1, true))
		local shown = {}
		for _, id in ipairs(ns.Collect.order) do
			shown[#shown + 1] = not ns.Collect.sections[id].saveOnly and id or nil
		end
		eq("only the character goes on the strip", table.concat(shown, ","), "character")
		eq("loot spec 0 means none", data.lootSpec, nil)
		eq("title 0 means none", data.title, nil)
		check("guild name still loading", data.inGuild == true and data.guild == nil)
		eq("loadout", data.loadout, "BUILD-A")

		staged, build = true, "BUILD-B"
		eq("unapplied talents are ignored", collect().loadout, "BUILD-A")
		staged = false
		eq("applied talents are sent", collect().loadout, "BUILD-B")

		stub("GetRealmName", nil)
		stub("UnitLevel", error)
		stub("C_SpecializationInfo", nil)
		stub("C_Traits", {})
		data = collect()
		check("a missing API costs only its field", data.realm == nil and data.level == nil and data.spec == nil
			and data.pvpTalents == nil and data.loadout == nil and data.class == "MAGE" and data.heroTalent == 40)

		stub("UnitSex", returns(SECRET))
		stub("GetAverageItemLevel", returns(SECRET, SECRET, 298))
		stub("GetCurrentTitle", returns(SECRET))
		stub("UnitClass", returns(SECRET, "MAGE", SECRET))
		data = collect()
		check("secret values are dropped", data.sex == nil and data.title == nil and data.classId == nil
			and data.class == "MAGE")
		eq("secret averages are dropped", Json.encode(itemLevel()), '{"pvp":298}')

		stub("UnitGUID", returns(SECRET))
		eq("no section without a GUID", collect(), nil)
	end

	local function equipment()
		assert(loadfile("Collect/equipment.lua"))("SeramateSync", ns)
		local section = ns.Collect.sections.equipment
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
			GetItemQuality = returns(4),
			GetItemGemID = function(itemString, index)
				local id = select(index + 3, strsplit(":", itemString))
				return tonumber(id)
			end,
			RequestLoadItemDataByID = function(id) requested[#requested + 1] = id end,
		})
		stub("strsplit", function(_, text)
			local out = {}
			for part in (text .. ":"):gmatch("(.-):") do
				out[#out + 1] = part
			end
			return unpack(out)
		end)

		eq("nothing worn", Json.encode(collect()), "[]")

		local HEAD = "item:212072:7961:213743::::::90:64::35:3:10421:9633:8902:1:28:2462:::::"
		wear(16, "item:222440::::::::90:64")
		wear(1, HEAD)
		local data = collect()
		eq("only worn slots are listed", #data, 2)
		eq("sorted by slot", data[1].slot .. "," .. data[2].slot, "1,16")
		eq("item string without color and name", data[1].item, HEAD)
		eq("enchant", data[1].enchant, 7961)
		eq("gems", Json.encode(data[1].gems), "[213743]")
		check("no enchant, no gems", data[2].enchant == nil and data[2].gems == nil)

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
		eq("sent once loaded", #collect(), 4)

		C_Item.GetItemQuality = nil
		C_Item.GetCurrentItemLevel = returns(SECRET)
		data = collect()
		check("missing or secret details cost only their field",
			#data == 4 and data[1].quality == nil and data[1].itemLevel == nil and data[1].id == 212072)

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
			IsItemDataCached = at("cached"), GetCurrentItemLevel = returns(285), GetItemQuality = returns(4),
			GetItemGemID = returns(213743),
		})
		worn = {}
		local bonuses = {}
		for i = 1, 16 do
			bonuses[i] = 12000 + i
		end
		for slot = 1, 17 do
			wear(slot, "item:" .. 212000 + slot .. ":7961:213743:213743:213743:213743:::90:64::35:16:"
				.. table.concat(bonuses, ":") .. ":6:28:2462:29:32:30:36:40:2251:45:211296:46:222584:"
				.. "240900:240900:240900:Player-1403-0A1B2C3D:7961")
		end
		local size = #Json.encode(collect())
		local frames = ns.Codec.frames(1, string.rep("x", size + 150))
		check("a full set fits the strip", frames ~= nil)
		print(string.format("worst-case equipment section: %d bytes, %d frames", size, #frames))
	end

	stub("issecretvalue", function(value)
		return rawequal(value, SECRET)
	end)
	local okCharacter, characterError = pcall(character)
	local okEquipment, equipmentError = pcall(equipment)
	for name, entry in pairs(saved) do
		rawset(_G, name, entry.value)
	end
	check("character suite ran: " .. tostring(characterError), okCharacter)
	check("equipment suite ran: " .. tostring(equipmentError), okEquipment)
end
