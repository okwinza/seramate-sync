local _, ns = ...

-- Writes a message as short as it goes: CBOR (RFC 8949) with numbers for names. What they mean is specified in
-- docs/PROTOCOL.md; change both together, and never give a number another meaning.
local Packed = {}
ns.Packed = Packed

local floor, char = math.floor, string.char

local function big(n, size)
	local out = {}
	for i = size, 1, -1 do
		out[i] = char(n % 256)
		n = floor(n / 256)
	end
	return table.concat(out)
end

-- The kinds of CBOR used here.
local NUMBER, BYTES, TEXT, LIST, MAP = 0, 2, 3, 4, 5

local function head(kind, n)
	kind = kind * 32
	if n < 24 then
		return char(kind + n)
	elseif n < 256 then
		return char(kind + 24, n)
	elseif n < 65536 then
		return char(kind + 25) .. big(n, 2)
	end
	return char(kind + 26) .. big(n, 4)
end

local function number(n)
	return head(NUMBER, n)
end

local function text(s)
	return head(TEXT, #s) .. s
end

local function bytes(s)
	return head(BYTES, #s) .. s
end

local function numbers(list)
	local out = {}
	for i, n in ipairs(list) do
		out[i] = number(n)
	end
	return head(LIST, #list) .. table.concat(out)
end

-- The app knows them in tenths.
local function tenths(n)
	return number(floor(n * 10 + 0.5))
end

-- "Player-1403-0A1B2C3D" as 8 bytes. Whatever wouldn't come back the same stays text.
local function guid(s)
	local realm, id = s:match("^Player%-(%d+)%-(%x+)$")
	if realm and s == string.format("Player-%d-%08X", tonumber(realm), tonumber(id, 16)) then
		return bytes(big(tonumber(realm), 4) .. big(tonumber(id, 16), 4))
	end
	return text(s)
end

-- A talent code has 6 bits a letter. How many letters comes first, as the last byte may be only half used.
local LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function code(s)
	if #s > 255 or s:find("[^%w+/]") then
		return text(s)
	end
	local out, acc, bits = { char(#s) }, 0, 0
	for letter in s:gmatch(".") do
		acc, bits = acc * 64 + LETTERS:find(letter, 1, true) - 1, bits + 6
		if bits >= 8 then
			bits = bits - 8
			out[#out + 1] = char(floor(acc / 2 ^ bits))
			acc = acc % 2 ^ bits
		end
	end
	if bits > 0 then
		out[#out + 1] = char(acc * 2 ^ (8 - bits))
	end
	return bytes(table.concat(out))
end

-- In the order of their numbers, so that equal data gives equal bytes.
local function map(fields, data)
	local out, count = {}, 0
	for i, field in ipairs(fields) do
		local value = data[field[1]]
		if value ~= nil then
			count = count + 1
			out[count] = number(i) .. field[2](value)
		end
	end
	return head(MAP, count) .. table.concat(out)
end

local INSTANCE = { { "id", number }, { "type", text }, { "name", text } }

local SECTIONS = {
	character = { 1, {
		{ "name", text }, { "realm", text }, { "region", text }, { "level", number }, { "spec", number },
		{ "heroTalent", number }, { "loadout", code }, { "pvpTalents", numbers }, { "class", text },
	} },
	place = { 2, {
		{ "map", number }, { "x", tenths }, { "y", tenths }, { "zone", text }, { "subzone", text },
		{ "instance", function(data) return map(INSTANCE, data) end },
	} },
}
Packed.SECTIONS = SECTIONS

-- section: "character" or "place". at: Unix seconds. whose: GUID of the character playing.
function Packed.message(section, at, whose, data)
	local id, fields = unpack(SECTIONS[section])
	return head(LIST, 4) .. number(id) .. number(at) .. guid(whose) .. map(fields, data)
end
