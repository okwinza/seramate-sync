local _, ns = ...

-- Registry of sections. A section is one self-contained piece of state, sent whole on every change.
--   id       section name on the wire
--   events   events after which it may have changed
--   units    optional { EVENT = { "player", ... } } for unit events
--   request  optional; asks the server for data that arrives later through one of the events
--   collect  returns a table for Json.encode, or nil while the data isn't available yet
--   history  optional; name of the field that identifies one entry. Saves a list instead of the last state
--   saveOnly optional; true keeps it off the strip, for data the desktop app doesn't need live
-- Sections are only collected outside combat and PvP matches (see sync.lua).
local Collect = { sections = {}, order = {} }
ns.Collect = Collect

function Collect.register(section)
	assert(type(section.id) == "string" and type(section.collect) == "function")
	Collect.sections[section.id] = section
	Collect.order[#Collect.order + 1] = section.id
end
