local _, ns = ...

-- Registry of sections. A section is one self-contained piece of state, sent whole on every change.
--   id       section name on the wire
--   events   events after which it may have changed
--   units    optional { EVENT = { "player", ... } } for unit events
--   rest     optional; seconds between two sends. A change in between waits, and then the newest state is sent
--   quiet    optional; true shows a change once and not again a minute later, and repeats it after loading
--            screens instead of every few minutes. For what changes often or is long
--   collect  returns a table for Json.encode, or nil while the data isn't available yet. Its argument is true
--            when a quiet section is sent in any case, so it may as well be read anew
-- Everything goes on the strip, so only add what the desktop app needs live, and keep it small.
-- Sections are only collected outside combat and PvP matches (see sync.lua).
local Collect = { sections = {}, order = {} }
ns.Collect = Collect

function Collect.register(section)
	assert(type(section.id) == "string" and type(section.collect) == "function")
	Collect.sections[section.id] = section
	Collect.order[#Collect.order + 1] = section.id
end
