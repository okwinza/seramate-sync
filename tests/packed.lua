-- Holds the packed messages against tests/small.strip, a copy of what the desktop app's reader is tested with
-- (src-tauri/crates/live/tests in its repo).
return function(t)
	local ns, eq = t.ns, t.eq
	local want = {}
	for line in io.lines("tests/small.strip") do
		want[#want + 1] = line
	end
	local ME = "Player-1403-0A1B2C3D"
	local function drawn(id, section, at, whose, data)
		local out = {}
		for i, bytes in ipairs(ns.Codec.frames(id, ns.Packed.message(section, at, whose, data))) do
			out[i] = table.concat(ns.Codec.cells(bytes))
		end
		return table.concat(out, "\n")
	end

	local function character(name, realm, loadout)
		return { guid = ME, name = name, realm = realm, region = "EU", level = 90, spec = 256, heroTalent = 20,
			loadout = loadout, pvpTalents = ns.Json.array({ 3498, 5570 }) }
	end
	eq("character", drawn(65535, "character", 1766600000, ME, character("Seraphitá", "Zerstörte Öde",
		"CAQAAAAAAAAAAAAAAAAAAAAAAADAjBGNzYmlxsYmZmxYMMDzYGAAAAAAAAAAwsNzMzMDz2ADYDsAYGmZbzMGDz")), want[1])
	eq("place", drawn(0, "place", 1766600060, ME,
		{ map = 2339, x = 45.7, y = 30, zone = "Dornogal", subzone = "The Forgegrounds" }), want[2])
	eq("instance", drawn(1, "place", 1766600120, ME,
		{ zone = "Награнд", instance = { id = 1505, type = "arena", name = "Арена Награнда" } }), want[3])
	eq("the longest names in one picture", drawn(2, "character", 1766600000, ME,
		character("Абвгдежзийкл", "Свежеватель Душ", ("AbZ9+/"):rep(20))), want[4])
	eq("what can't be packed stays as it is", drawn(3, "character", 1766600180, "Player-0003-0A1B2C3D",
		{ name = "Ann", realm = "Kazzak", region = "EU", level = 9, class = "MAGE", loadout = ("no code, "):rep(40) }),
		want[5] .. "\n" .. want[6])

	-- A field without a number would get lost without a word.
	local function check(section, start)
		local known, count = { guid = true }, 0 -- that one comes with every message
		for _, field in ipairs(ns.Packed.SECTIONS[section][2]) do
			known[field[1]] = true
		end
		local file = assert(io.open("Collect/" .. section .. ".lua"))
		local source = file:read("*a")
		file:close()
		for field in source:match(start .. " {(.-)\n\t+}\n"):gmatch("\n\t+(%w+) = ") do
			count = count + 1
			t.check(section .. " has a number for " .. field, known[field])
		end
		t.check("fields of " .. section .. " found", count > 5)
	end
	check("character", "\n\treturn")
	check("place", "local data =")
end
