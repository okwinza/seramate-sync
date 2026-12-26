local _, ns = ...

local Util, Json = ns.Util, ns.Json

local UNITS = { "player", "party1", "party2", "party3", "party4" }

-- Names of members that haven't loaded yet read as a localised "Unknown".
local function memberName(value)
	value = Util.str(value)
	return value ~= UNKNOWNOBJECT and value or nil
end

-- Specs are missing on purpose: the game only gives them through an inspect.
local function collectMember(unit)
	local name, realm = Util.call(UnitFullName, unit)
	local _, class = Util.call(UnitClass, unit)
	local _, race, raceId = Util.call(UnitRace, unit)
	local level = Util.num(Util.call(UnitLevel, unit))
	local role = Util.str(Util.call(UnitGroupRolesAssigned, unit))

	name = memberName(name)
	-- No realm means the player's own. A secret one is unknown, not ours.
	if name and not Util.isSecret(realm) then
		realm = Util.str(realm) or Util.str(Util.call(GetNormalizedRealmName))
	end

	return {
		guid = Util.str(Util.call(UnitGUID, unit)),
		name = name,
		realm = name and Util.str(realm),
		class = Util.str(class),
		race = Util.str(race),
		raceId = Util.num(raceId),
		level = level and level > 0 and level or nil,
		faction = Util.str((Util.call(UnitFactionGroup, unit))),
		role = role ~= "NONE" and role or nil,
		honorLevel = Util.num(Util.call(UnitHonorLevel, unit)),
		leader = Util.bool(Util.call(UnitIsGroupLeader, unit, LE_PARTY_CATEGORY_HOME)),
		online = Util.bool(Util.call(UnitIsConnected, unit)),
		me = unit == "player" or nil,
	}
end

local function byGuid(a, b)
	if a.guid ~= b.guid then
		return (a.guid or "") < (b.guid or "")
	end
	return (a.name or "") < (b.name or "")
end

-- The home group is the one the player formed. In a match or a group finder dungeon the unit tokens
-- follow the instance group instead, so nothing is collected there and the last party stays.
local function collect()
	if Util.bool(Util.call(IsInRaid, LE_PARTY_CATEGORY_HOME)) then
		return { kind = "raid" }
	elseif Util.bool(Util.call(IsInGroup, LE_PARTY_CATEGORY_INSTANCE)) then
		return nil
	elseif not Util.bool(Util.call(IsInGroup, LE_PARTY_CATEGORY_HOME)) then
		return { kind = "none" }
	end

	local members = Json.array()
	for _, unit in ipairs(UNITS) do
		if Util.bool(Util.call(UnitExists, unit)) then
			members[#members + 1] = collectMember(unit)
		end
	end
	table.sort(members, byGuid)
	return { kind = "party", members = members }
end

local PARTY = { "party1", "party2", "party3", "party4" }

ns.Collect.register({
	id = "party",
	saveOnly = true,
	events = {
		"GROUP_ROSTER_UPDATE",
		"GROUP_LEFT",
		"PARTY_LEADER_CHANGED",
		"PLAYER_ROLES_ASSIGNED",
		"PARTY_MEMBER_ENABLE",
		"PARTY_MEMBER_DISABLE",
	},
	units = {
		UNIT_CONNECTION = PARTY,
		UNIT_NAME_UPDATE = PARTY,
		UNIT_LEVEL = UNITS,
	},
	collect = collect,
})
