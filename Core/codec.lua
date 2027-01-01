local _, ns = ...

-- Turns a message into frames of colored cells. No WoW APIs, so it runs in tests.
-- The format is specified in docs/PROTOCOL.md; change both together.
--
-- The 3-bit cell packing follows the wow-ai codec, Copyright (c) 2026 chelinho139, MIT
-- (https://github.com/chelinho139/wow-ai); see THIRD_PARTY.txt.
local Codec = {}
ns.Codec = Codec

Codec.MAGIC = { 0xC7, 0x53 }
Codec.VERSION = 2
Codec.KIND_DATA = 1
Codec.HEADER = 10
Codec.TRAILER = 4
Codec.MAX_PAYLOAD = 226 -- with header and trailer exactly the strip's eight rows
Codec.MAX_PARTS = 255

local floor = math.floor

local function u16(n)
	return floor(n / 256) % 256, n % 256
end

-- Adler-32 over bytes[from..to], as four big-endian bytes.
function Codec.checksum(bytes, from, to)
	local a, b = 1, 0
	for i = from, to do
		a = (a + bytes[i]) % 65521
		b = (b + a) % 65521
	end
	local b1, b2 = u16(b)
	local a1, a2 = u16(a)
	return b1, b2, a1, a2
end

local function append(bytes, ...)
	for i = 1, select("#", ...) do
		bytes[#bytes + 1] = (select(i, ...))
	end
end

function Codec.frame(id, part, parts, payload)
	local bytes = { Codec.MAGIC[1], Codec.MAGIC[2], Codec.VERSION, Codec.KIND_DATA }
	append(bytes, u16(id))
	append(bytes, part, parts)
	append(bytes, u16(#payload))
	for i = 1, #payload do
		bytes[#bytes + 1] = payload:byte(i)
	end
	append(bytes, Codec.checksum(bytes, 3, #bytes))
	return bytes
end

-- Splits a message into frames, or returns nil when it is too long for the part counter.
function Codec.frames(id, message)
	local parts = math.max(1, math.ceil(#message / Codec.MAX_PAYLOAD))
	if parts > Codec.MAX_PARTS then
		return nil
	end
	local frames = {}
	for part = 1, parts do
		local from = (part - 1) * Codec.MAX_PAYLOAD + 1
		frames[part] = Codec.frame(id, part, parts, message:sub(from, from + Codec.MAX_PAYLOAD - 1))
	end
	return frames
end

-- Packs bytes MSB-first into 3-bit cells (0..7), padding the last one with zero bits.
function Codec.cells(bytes)
	local cells = {}
	local acc, bits = 0, 0
	for i = 1, #bytes do
		acc = acc * 256 + bytes[i]
		bits = bits + 8
		while bits >= 3 do
			bits = bits - 3
			local unit = 2 ^ bits
			cells[#cells + 1] = floor(acc / unit)
			acc = acc % unit
		end
	end
	if bits > 0 then
		cells[#cells + 1] = acc * 2 ^ (3 - bits)
	end
	return cells
end

-- Each channel lit or not. The strip decides how bright, and the app tells the two apart by its first cells.
function Codec.color(cell)
	return floor(cell / 4) % 2, floor(cell / 2) % 2, cell % 2
end
