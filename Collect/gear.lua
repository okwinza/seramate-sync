local _, ns = ...

local Util = ns.Util
local str, num, bool, call = Util.str, Util.num, Util.bool, Util.call

-- What the character wears, as short as possible: the longer the message, the taller the strip.

-- Without 4, the shirt, and 19, the tabard.
local SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17 }

-- Every answer to a load request triggers another collect, so an item that never loads would
-- keep that going forever without a limit.
local MAX_REQUESTS = 3
local requests = {} -- item id -> requests since it last loaded

local function requestItem(Item, id)
	local count = requests[id] or 0
	if count < MAX_REQUESTS then
		requests[id] = count + 1
		call(Item.RequestLoadItemDataByID, id)
	end
end

-- The item string without "item:", trailing colons, and what doesn't describe the item: its unique id, the
-- player's level and spec (they would send everything again when the spec changes), and who crafted it.
local function shorten(itemString)
	local parts = {}
	for part in (itemString .. ":"):gmatch("(.-):") do
		parts[#parts + 1] = part:find("^Player%-") and "" or part
	end
	for i = 9, math.min(11, #parts) do
		parts[i] = ""
	end
	return (table.concat(parts, ":", 2):gsub(":+$", ""))
end

-- Returns an entry, or nil plus whether the slot is known to be empty.
local function readSlot(Item, slot)
	local location = call(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)
	local exists = bool(call(Item.DoesItemExist, location))
	if exists == false then
		return nil, true
	end
	local id = exists and num(call(Item.GetItemID, location))
	if not id then
		return nil, false
	end

	local link = str(call(Item.GetItemLink, location))
	local itemString = link and link:match("|H(item:.-)|h")
	if not itemString or bool(call(Item.IsItemDataCached, location)) == false then
		requestItem(Item, id)
		return nil, false
	end
	requests[id] = nil

	return { ilvl = num(call(Item.GetCurrentItemLevel, location)), item = shorten(itemString) }
end

local function collect()
	local Item = C_Item
	if not Item or not ItemLocation then
		return nil
	end
	-- Go through all slots even after a miss, so everything missing is requested at once.
	local out, complete = {}, true
	for _, slot in ipairs(SLOTS) do
		local entry, empty = readSlot(Item, slot)
		if entry then
			out[tostring(slot)] = entry
		elseif not empty then
			complete = false
		end
	end
	return complete and out or nil
end

ns.Collect.register({
	id = "gear",
	quiet = true,
	rest = 30, -- swapping a set takes several events
	events = {
		"PLAYER_EQUIPMENT_CHANGED",
		"ITEM_DATA_LOAD_RESULT",
		-- The client doesn't document which event follows an enchant, gem or upgrade on a worn item.
		"ITEM_CHANGED",
		"ENCHANT_SPELL_COMPLETED",
		"SOCKET_INFO_SUCCESS",
		"ITEM_UPGRADE_MASTER_UPDATE",
	},
	units = {
		UNIT_INVENTORY_CHANGED = { "player" },
	},
	request = function()
		requests = {}
	end,
	collect = collect,
})
