local _, ns = ...

-- JSON encoder. Keys are sorted, so equal data always encodes to equal bytes: sync.lua relies on
-- that to notice changes. Secret values are dropped.
local Json = {}
ns.Json = Json

local ARRAY = {}

-- Marks a table as an array, so an empty one encodes as [] and not {}.
function Json.array(t)
	return setmetatable(t or {}, ARRAY)
end

local ESCAPES = {
	['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
}

local function quote(s)
	return '"' .. s:gsub('[%c"\\]', function(c)
		return ESCAPES[c] or string.format("\\u%04x", c:byte())
	end) .. '"'
end

local function number(n)
	if n ~= n or n == math.huge or n == -math.huge then
		return nil
	end
	if n == math.floor(n) and math.abs(n) < 1e15 then
		return string.format("%.0f", n)
	end
	return string.format("%.10g", n)
end

local function isArray(t)
	return getmetatable(t) == ARRAY or #t > 0
end

local encode

local function encodeArray(t)
	local out = {}
	for i = 1, #t do
		out[i] = encode(t[i]) or "null"
	end
	return "[" .. table.concat(out, ",") .. "]"
end

local function encodeObject(t)
	local keys = {}
	for key in pairs(t) do
		if not ns.Util.isSecret(key) and (type(key) == "string" or type(key) == "number") then
			keys[#keys + 1] = key
		end
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)

	local out = {}
	for _, key in ipairs(keys) do
		local value = encode(t[key])
		if value then
			out[#out + 1] = quote(tostring(key)) .. ":" .. value
		end
	end
	return "{" .. table.concat(out, ",") .. "}"
end

function encode(value)
	if ns.Util.isSecret(value) then
		return nil
	end
	local kind = type(value)
	if kind == "string" then
		return quote(value)
	elseif kind == "number" then
		return number(value)
	elseif kind == "boolean" then
		return tostring(value)
	elseif kind == "table" then
		return isArray(value) and encodeArray(value) or encodeObject(value)
	end
	return nil
end

-- nil when the value can't be encoded.
Json.encode = encode
