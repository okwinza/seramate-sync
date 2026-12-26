local _, ns = ...

local Util = ns.Util
local positive = Util.positive

-- Bracket indices as in Blizzard's CONQUEST_BRACKET_INDEXES. `solo` brackets are rated per spec, and it
-- names where their most played spec comes from.
local BRACKETS = {
	{ key = "2v2", index = 1 },
	{ key = "3v3", index = 2 },
	{ key = "rbg", index = 4 },
	{
		key = "shuffle", index = 7, rounds = true,
		solo = { api = "GetPersonalRatedSoloShuffleSpecStats", unit = "Rounds" },
	},
	{ key = "blitz", index = 9, solo = { api = "GetPersonalRatedBGBlitzSpecStats", unit = "Games" } },
}

local NO_SPEC = 0

-- Spec the client's rated data belongs to, nil until the server has sent any. Before that every
-- rating reads as zero, and after a spec change the solo ratings are still the old spec's.
local ratedSpec

local function currentSpec()
	return Util.specialization() or NO_SPEC
end

local function requestRated()
	Util.call(RequestRatedInfo)
end

local function tableOf(...)
	local value = Util.plain((Util.call(...)))
	return type(value) == "table" and value or nil
end

local function mostPlayed(source)
	local stats = tableOf(C_PvP[source.api])
	if not stats then
		return nil
	end
	local function period(prefix)
		local spec = positive(stats[prefix .. "MostPlayedSpecID"])
		return spec and { spec = spec, played = Util.num(stats[prefix .. "MostPlayedSpec" .. source.unit]) }
	end
	return { season = period("season"), week = period("weekly") }
end

local function collectBracket(bracket, spec)
	local rating, seasonBest, weekBest, seasonPlayed, seasonWon, weekPlayed, weekWon, lastWeekBest,
		wonToday, tier, rank, seasonRounds, seasonRoundsWon, weekRounds, weekRoundsWon
		= Util.call(GetPersonalRatedInfo, bracket.index)
	rating = Util.num(rating)
	if not rating then
		return nil
	end

	tier = Util.num(tier)
	local tierInfo = tier and tableOf(C_PvP.GetPvpTierInfo, tier)
	local data = {
		rating = rating,
		tier = tier,
		tierEnum = tierInfo and Util.num(tierInfo.pvpTierEnum),
		rank = positive(rank),
		lastWeekBest = Util.num(lastWeekBest),
		wonToday = Util.bool(wonToday),
		season = { best = Util.num(seasonBest), played = Util.num(seasonPlayed), won = Util.num(seasonWon) },
		week = { best = Util.num(weekBest), played = Util.num(weekPlayed), won = Util.num(weekWon) },
	}
	if bracket.rounds then
		data.season.rounds, data.season.roundsWon = Util.num(seasonRounds), Util.num(seasonRoundsWon)
		data.week.rounds, data.week.roundsWon = Util.num(weekRounds), Util.num(weekRoundsWon)
	end
	if bracket.solo then
		data.spec = positive(spec)
		data.mostPlayed = mostPlayed(bracket.solo)
	end
	return data
end

local function currency(id)
	local info = tableOf(C_CurrencyInfo.GetCurrencyInfo, id)
	if not info then
		return {}
	end
	return {
		amount = Util.num(info.quantity),
		earned = Util.num(info.totalEarned),
		cap = positive(info.maxQuantity),
		weekEarned = Util.num(info.quantityEarnedThisWeek),
		weekCap = positive(info.maxWeeklyQuantity),
	}
end

local function collect()
	local spec = currentSpec()
	if ratedSpec ~= spec then
		return nil
	end

	local brackets = {}
	for _, bracket in ipairs(BRACKETS) do
		brackets[bracket.key] = collectBracket(bracket, spec)
	end

	local honor = currency(Constants.CurrencyConsts.HONOR_CURRENCY_ID)
	honor.level = Util.num(Util.call(UnitHonorLevel, "player"))
	honor.progress = Util.num(Util.call(UnitHonor, "player"))
	honor.progressMax = Util.num(Util.call(UnitHonorMax, "player"))

	return {
		season = Util.num(Util.call(GetCurrentArenaSeason)),
		displaySeason = Util.num(Util.call(C_PvP.GetUIDisplaySeason)),
		brackets = brackets,
		honor = honor,
		conquest = currency(Constants.CurrencyConsts.CONQUEST_CURRENCY_ID),
		warMode = Util.bool(Util.call(C_PvP.IsWarModeDesired)),
	}
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PVP_RATED_STATS_UPDATE")
frame:RegisterEvent("PVP_MATCH_COMPLETE")
frame:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
frame:SetScript("OnEvent", function(_, event)
	if event == "PVP_RATED_STATS_UPDATE" then
		ratedSpec = currentSpec()
	elseif event == "PVP_MATCH_COMPLETE" or ratedSpec ~= currentSpec() then
		requestRated()
	end
end)

ns.Collect.register({
	id = "pvp",
	saveOnly = true,
	events = {
		"PVP_RATED_STATS_UPDATE",
		"ARENA_SEASON_WORLD_STATE",
		"CURRENCY_DISPLAY_UPDATE",
		"HONOR_LEVEL_UPDATE",
		"WAR_MODE_STATUS_UPDATE",
	},
	units = {
		HONOR_XP_UPDATE = { "player" },
	},
	request = requestRated,
	collect = collect,
})
