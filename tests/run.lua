-- Runs under plain Lua 5.1 from the repo root: lua tests/run.lua
-- Each suite gets its own namespace and stubs the game functions it needs.

local SUITES = { "core", "strip", "packed", "character", "match", "place", "logging", "sync" }

local passed, failed = 0, 0

for _, suite in ipairs(SUITES) do
	local ns = {}
	local function load(path)
		assert(loadfile(path))("SeramateSync", ns)
	end
	for _, name in ipairs({ "util", "json", "codec", "packed", "collect" }) do
		load("Core/" .. name .. ".lua")
	end

	local t = { ns = ns, load = load }
	function t.check(name, condition)
		if condition then
			passed = passed + 1
		else
			failed = failed + 1
			print("FAIL " .. suite .. ": " .. name)
		end
	end
	function t.eq(name, got, want)
		t.check(name .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")", got == want)
	end

	assert(loadfile("tests/" .. suite .. ".lua"))()(t)
end

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
