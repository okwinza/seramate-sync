-- The strip on a stub screen, read back by position and color, plus the codec's framing.
-- Unpacks bits on its own: reusing Codec.cells here would hide its bugs.

local CELL, COLUMNS, MAX_ROWS = 4, 160, 2

local STUBBED = { "CreateFrame", "GetPhysicalScreenSize" }

return function(t)
	local ns, eq, check = t.ns, t.eq, t.check
	local Codec = ns.Codec

	local saved = {}
	for _, name in ipairs(STUBBED) do
		saved[name] = _G[name]
	end

	local frames, textures = {}, {}
	local recolored = 0
	local screenHeight = 1440

	local function region(kind)
		local self = { kind = kind, shown = true }
		function self:Show() self.shown = true end
		function self:Hide() self.shown = false end
		function self:SetSize(w, h) self.w, self.h = w, h end
		function self:SetPoint(...) self.point = { n = select("#", ...), ... } end
		return self
	end

	function CreateFrame(kind, _, parent)
		local self = region(kind)
		self.parent, self.events, self.scale = parent, {}, 1
		function self:SetScale(scale) self.scale = scale end
		function self:SetIgnoreParentScale() end
		function self:SetFrameStrata(strata) self.strata = strata end
		function self:SetFrameLevel(level) self.level = level end
		function self:EnableMouse(enabled) self.mouse = enabled end
		function self:RegisterEvent(event) self.events[event] = true end
		function self:SetScript(name, fn) self[name] = fn end
		function self:CreateTexture()
			local texture = region("Texture")
			function texture:SetSnapToPixelGrid(snap) self.snap = snap end
			function texture:SetTexelSnappingBias(bias) self.bias = bias end
			function texture:SetColorTexture(r, g, b, a)
				self.color = { r, g, b, a }
				recolored = recolored + 1
			end
			textures[#textures + 1] = texture
			return texture
		end
		frames[#frames + 1] = self
		return self
	end

	function GetPhysicalScreenSize()
		return 2560, screenHeight
	end

	-- What a reader would sample: { [row] = { [column] = "101" } }, plus the number of rows lit.
	local function screen()
		local cells, rows, broken = {}, 0, 0
		for _, texture in ipairs(textures) do
			if texture.shown then
				local column, row = texture.point[4] / CELL, -texture.point[5] / CELL
				local color = texture.color
				if texture.w ~= CELL or texture.h ~= CELL or texture.snap ~= false or color[4] ~= 1
					or texture.point[1] ~= "TOPLEFT" or texture.point[2] ~= frames[1]
					or column % 1 ~= 0 or row % 1 ~= 0 or column >= COLUMNS
					or (cells[row] and cells[row][column]) then
					broken = broken + 1
				end
				cells[row] = cells[row] or {}
				cells[row][column] = color[1] .. color[2] .. color[3]
				rows = math.max(rows, row + 1)
			end
		end
		return cells, rows, broken
	end

	-- The first count bytes on screen, and whether every later cell is black.
	local function readBack(count)
		local cells, rows, broken = screen()
		local bits = {}
		for row = 0, rows - 1 do
			for column = 0, COLUMNS - 1 do
				bits[#bits + 1] = cells[row] and cells[row][column] or "???"
			end
		end
		bits = table.concat(bits)
		local bytes = {}
		for i = 1, count do
			bytes[i] = tonumber(bits:sub(i * 8 - 7, i * 8), 2) or -1
		end
		return table.concat(bytes, ","), not bits:sub(count * 8 + 1):find("[^0]"), rows, broken
	end

	assert(loadfile("Core/strip.lua"))("SeramateSync", ns)
	local Strip = ns.Strip

	Strip.hide()
	eq("hiding before first use creates nothing", #frames, 0)

	-- Every byte value, so every cell color and bit alignment occurs.
	local everyByte = {}
	for i = 0, 255 do
		everyByte[#everyByte + 1] = string.char(i)
	end
	local long = Codec.frame(258, 1, 1, table.concat(everyByte):rep(5))
	Strip.show(long)
	local got, black, rows, broken = readBack(#long)
	eq("long frame reads back", got, table.concat(long, ","))
	check("rest of the last row is black", black)
	eq("long frame rows", rows, math.ceil(#long * 8 / 3 / COLUMNS))
	eq("misplaced cells", broken, 0)

	local frame = frames[1]
	check("strip shown", frame.shown)
	eq("no parent", frame.parent, nil)
	eq("anchored to the screen corner", frame.point[1] .. tostring(frame.point[2]) .. frame.point[3]
		.. frame.point[4] .. frame.point[5], "TOPLEFTnilTOPLEFT00")
	eq("takes no mouse input", frame.mouse, false)
	eq("strata", frame.strata, "TOOLTIP")
	eq("one unit is one pixel", frame.scale * screenHeight / 768, 1)

	local count = #textures
	recolored = 0
	Strip.show(long)
	eq("same frame recolors nothing", recolored, 0)

	local short = Codec.frame(259, 1, 1, "short")
	Strip.show(short)
	got, black, rows = readBack(#short)
	eq("short frame reads back", got, table.concat(short, ","))
	check("short frame leaves no stale cells", black)
	eq("short frame rows", rows, 1)

	Strip.show(long)
	got = readBack(#long)
	eq("long frame reads back after a short one", got, table.concat(long, ","))
	eq("textures are reused", #textures, count)

	screenHeight = screenHeight - 360
	Strip.show(long)
	eq("follows a resized window", frame.scale, 768 / screenHeight)

	Strip.hide()
	check("strip hidden", not frame.shown)
	Strip.show(short)
	check("strip shown again", frame.shown)
	eq("one frame in total", #frames, 1)

	-- Codec

	local function checksum(text)
		return string.format("%02X%02X%02X%02X", Codec.checksum({ text:byte(1, -1) }, 1, #text))
	end
	eq("Adler-32", checksum("Wikipedia"), "11E60398")

	local message = ("0123456789"):rep(25) -- 250 bytes
	local parts = Codec.frames(0x1234, message)
	eq("parts", #parts, 3)
	local joined, sizes = "", {}
	for i, bytes in ipairs(parts) do
		local size = bytes[9] * 256 + bytes[10]
		sizes[i] = size
		eq("header of part " .. i, table.concat(bytes, ",", 1, 8), "199,83,1,1,18,52," .. i .. ",3")
		eq("length of part " .. i, #bytes, 10 + size + 4)
		eq("checksum of part " .. i, table.concat(bytes, ",", #bytes - 3),
			table.concat({ Codec.checksum(bytes, 3, 10 + size) }, ","))
		for k = 11, 10 + size do
			joined = joined .. string.char(bytes[k])
		end
	end
	eq("part sizes", table.concat(sizes, ","), "106,106,38")
	check("parts join to the message", joined == message)
	eq("exact fit stays one part", #Codec.frames(1, ("x"):rep(106)), 1)
	eq("one byte more makes two", #Codec.frames(1, ("x"):rep(107)), 2)
	eq("longest message", #Codec.frames(1, ("x"):rep(106 * 255)), 255)
	eq("too long", Codec.frames(1, ("x"):rep(106 * 255 + 1)), nil)
	eq("a full frame fills the strip and no more",
		#Codec.cells(Codec.frame(1, 1, 1, ("x"):rep(Codec.MAX_PAYLOAD))), COLUMNS * MAX_ROWS)
	eq("which is 8 pixels tall", Strip.MAX_ROWS * Strip.CELL, 8)

	for _, name in ipairs(STUBBED) do
		_G[name] = saved[name]
	end
end
