local _, ns = ...

local Util = {}
ns.Util = Util

-- Since 12.0 the client hands addons "secret" values in some contexts: comparing, indexing or
-- concatenating one raises an error. Everything read from the game goes through here first.
function Util.isSecret(value)
	return type(issecretvalue) == "function" and issecretvalue(value) == true
end

-- The value itself, or nil when it is secret.
function Util.plain(value)
	if Util.isSecret(value) then
		return nil
	end
	return value
end

-- A non-empty plain string, or nil.
function Util.str(value)
	value = Util.plain(value)
	if type(value) == "string" and value ~= "" then
		return value
	end
	return nil
end

-- A plain number, or nil.
function Util.num(value)
	value = Util.plain(value)
	return type(value) == "number" and value or nil
end

-- A number above zero, or nil: many APIs answer 0 for "none".
function Util.positive(value)
	value = Util.num(value)
	return value and value > 0 and value or nil
end

-- A plain boolean, or nil. Legacy APIs answer 1/nil, so pass those through `value and true or false`.
function Util.bool(value)
	value = Util.plain(value)
	if type(value) == "boolean" then
		return value
	end
	return nil
end

-- Calls fn if it exists and returns its results; a missing or failing API returns nothing, so one
-- renamed function costs a field and not the whole section.
local function results(ok, ...)
	if ok then
		return ...
	end
end

function Util.call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	return results(pcall(fn, ...))
end

-- Id and role of the player's specialization. New characters have none.
function Util.specialization()
	local Spec = C_SpecializationInfo or {}
	local index = Util.num(Util.call(Spec.GetSpecialization))
	if not index then
		return nil
	end
	local id, _, _, _, role = Util.call(Spec.GetSpecializationInfo, index)
	return Util.positive(id), Util.str(role)
end

function Util.print(message)
	print("|cff4fc3f7Seramate Sync|r " .. message)
end
