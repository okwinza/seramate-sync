local _, ns = ...

local Util, Json = ns.Util, ns.Json
local str, num, bool, call = Util.str, Util.num, Util.bool, Util.call

-- 4 is the shirt and 19 the tabard. 18, the old ranged slot, is unused.
local SLOTS = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 19 }
local MAX_GEMS = 4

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

local function gems(Item, itemString)
	local out = {}
	for i = 1, MAX_GEMS do
		local id = num(call(Item.GetItemGemID, itemString, i))
		if id and id > 0 then
			out[#out + 1] = id
		end
	end
	return #out > 0 and out or nil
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

	local enchant = tonumber(itemString:match("^item:%d+:(%d+)"))
	return {
		slot = slot,
		id = id,
		item = itemString,
		itemLevel = num(call(Item.GetCurrentItemLevel, location)),
		quality = num(call(Item.GetItemQuality, location)),
		enchant = enchant and enchant > 0 and enchant or nil,
		gems = gems(Item, itemString),
	}
end

local function collect()
	local Item = C_Item
	if not Item or not ItemLocation then
		return nil
	end
	-- Go through all slots even after a miss, so everything missing is requested at once.
	local out, complete = Json.array(), true
	for _, slot in ipairs(SLOTS) do
		local entry, empty = readSlot(Item, slot)
		if entry then
			out[#out + 1] = entry
		elseif not empty then
			complete = false
		end
	end
	return complete and out or nil
end

ns.Collect.register({
	id = "equipment",
	saveOnly = true,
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
