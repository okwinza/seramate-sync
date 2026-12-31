local _, ns = ...

-- Draws one frame of bytes as colored cells in the window's top-left corner, where the desktop app
-- reads them. Geometry is specified in docs/PROTOCOL.md; change both together.
--
-- Derived from the wow-ai pixel strip, Copyright (c) 2026 chelinho139, MIT
-- (https://github.com/chelinho139/wow-ai); see THIRD_PARTY.txt.
local Strip = {}
ns.Strip = Strip

Strip.CELL = 4
Strip.COLUMNS = 160
Strip.MAX_ROWS = 2 -- readers take up to 24, but then players notice

local strip
local textures = {}
local drawn = {} -- cell value each texture was last colored with
local visible = 0

-- The UI is 768 units tall at scale 1, so this makes one unit one physical pixel.
local function applyScale()
	local _, height = GetPhysicalScreenSize()
	if height and height > 0 then
		strip:SetScale(768 / height)
	end
end

-- No parent, so nothing moves, fades or hides the strip: Alt-Z and movies hide UIParent, a display
-- notch shifts it down, and cinematics letterbox WorldFrame.
local function ensureStrip()
	if strip then
		return
	end
	strip = CreateFrame("Frame", nil, nil)
	strip:Hide()
	strip:SetIgnoreParentScale(true)
	strip:SetFrameStrata("TOOLTIP")
	strip:SetFrameLevel(10000) -- the highest level, above every tooltip
	strip:EnableMouse(false)
	strip:SetPoint("TOPLEFT", nil, "TOPLEFT", 0, 0)
	strip:SetSize(Strip.COLUMNS * Strip.CELL, Strip.MAX_ROWS * Strip.CELL)
end

local function createCell(i)
	local texture = strip:CreateTexture(nil, "OVERLAY")
	-- Cells already sit on whole pixels; snapping could only push rounding errors to a full pixel.
	texture:SetSnapToPixelGrid(false)
	texture:SetTexelSnappingBias(0)
	texture:SetSize(Strip.CELL, Strip.CELL)
	local column = (i - 1) % Strip.COLUMNS
	local row = math.floor((i - 1) / Strip.COLUMNS)
	texture:SetPoint("TOPLEFT", strip, "TOPLEFT", column * Strip.CELL, -row * Strip.CELL)
	textures[i] = texture
	return texture
end

-- bytes: one frame from Codec.frame.
function Strip.show(bytes)
	ensureStrip()
	applyScale() -- every time, as the window may have been resized

	local cells = ns.Codec.cells(bytes)
	local total = math.ceil(#cells / Strip.COLUMNS) * Strip.COLUMNS
	for i = 1, total do
		local texture = textures[i] or createCell(i)
		local cell = cells[i] or 0
		if drawn[i] ~= cell then
			local r, g, b = ns.Codec.color(cell)
			texture:SetColorTexture(r, g, b, 1)
			drawn[i] = cell
		end
		if i > visible then
			texture:Show()
		end
	end
	for i = total + 1, visible do
		textures[i]:Hide()
	end
	visible = total
	strip:Show()
end

function Strip.hide()
	if strip then
		strip:Hide()
	end
end
