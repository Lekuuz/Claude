--!strict
-- Fish Toss! RARITY CONFIG + ROLLING. One place for every rarity number.
-- The server rolls catches with Rarity.roll(); the client shows odds from the SAME math
-- (Rarity.fishProbability), so the "1:N" on screen is the real chance of that exact catch.
--
-- How a catch is rolled (server):
--   1. Tier: every tier above Common has a real chance of 1/odds per catch (Rare and better are
--      multiplied by luck). Common gets whatever is left. Tiers with no fish in the zone get 0 and
--      their share also goes to Common.
--   2. Fish: inside the tier, fish of that zone are weighted by 1 / fish.chance (Config.FISH).
--   3. Variant: Rainbow (1 / RAINBOW_ODDS), else Gold (1 / GOLD_ODDS, only for tiers with gold = true).

export type Tier = {
	name: string,
	order: number,
	odds: number, -- "1 in odds" chance per catch before luck (Common: leftover, see above)
	color: Color3,
	valueMult: number, -- extra sell/income multiplier on top of each fish's own value
	gold: boolean, -- can this tier roll a gold version?
	reveal: number, -- feeding frenzy + bite length in seconds (before the odds counter)
	shake: number, -- frenzy screen-shake strength 0..1
	count: number, -- seconds the 1:N counter takes to count up
	sound: string, -- reveal sound (Audio API asset)
	pitch: number,
}

export type Roll = {
	fishId: string,
	tier: string,
	variant: string?, -- nil | "Gold" | "Rainbow"
	probability: number, -- real chance of exactly this fish + variant
	odds: number, -- 1 / probability
}

local Rarity = {}

-- TIERS (lowest -> highest) -------------------------------------------------------------
Rarity.TIERS = {
	{ name = "Common", order = 1, odds = 2, color = Color3.fromRGB(200, 200, 200), valueMult = 1, gold = true,
		reveal = 2.0, shake = 0.15, count = 0.6, sound = "rbxasset://sounds/electronicpingshort.wav", pitch = 1 },
	{ name = "Uncommon", order = 2, odds = 6, color = Color3.fromRGB(110, 230, 110), valueMult = 1, gold = false,
		reveal = 2.3, shake = 0.25, count = 0.8, sound = "rbxasset://sounds/electronicpingshort.wav", pitch = 1.2 },
	{ name = "Rare", order = 3, odds = 40, color = Color3.fromRGB(80, 170, 255), valueMult = 1, gold = true,
		reveal = 2.8, shake = 0.4, count = 1.1, sound = "rbxasset://sounds/victory.wav", pitch = 1.3 },
	{ name = "Epic", order = 4, odds = 900, color = Color3.fromRGB(190, 100, 255), valueMult = 1, gold = true,
		reveal = 3.4, shake = 0.6, count = 1.5, sound = "rbxasset://sounds/victory.wav", pitch = 1.1 },
	{ name = "Legendary", order = 5, odds = 40000, color = Color3.fromRGB(255, 200, 40), valueMult = 1, gold = true,
		reveal = 4.2, shake = 0.8, count = 2.0, sound = "rbxasset://sounds/victory.wav", pitch = 0.95 },
	{ name = "Mythic", order = 6, odds = 469695, color = Color3.fromRGB(255, 70, 160), valueMult = 1, gold = true,
		reveal = 5.4, shake = 1.0, count = 2.6, sound = "rbxasset://sounds/victory.wav", pitch = 0.8 },
	-- the game's existing SECRET fish (Rubber Duck King, Cosmic Whale, Neon Kraken) sit above Mythic
	{ name = "Secret", order = 7, odds = 2000000, color = Color3.fromRGB(80, 255, 240), valueMult = 1, gold = true,
		reveal = 5.4, shake = 1.0, count = 2.8, sound = "rbxasset://sounds/victory.wav", pitch = 0.7 },
} :: { Tier }

Rarity.BY_NAME = {} :: { [string]: Tier }
for _, t in Rarity.TIERS do
	Rarity.BY_NAME[t.name] = t
end

-- VARIANTS -------------------------------------------------------------------------------
Rarity.GOLD_ODDS = 25 -- 1 in 25 catches (tiers with gold = true)
Rarity.RAINBOW_ODDS = 10000 -- 1 in 10,000 catches, any tier, rolled first
Rarity.GOLD_VALUE_MULT = 5
Rarity.RAINBOW_VALUE_MULT = 25
Rarity.GOLD_COLOR = Color3.fromRGB(255, 205, 60)
Rarity.GOLD_EXTRA_REVEAL = 0.9 -- extra cutscene seconds
Rarity.RAINBOW_EXTRA_REVEAL = 2.0
Rarity.GOLD_SOUND = "rbxassetid://101396758527961" -- cha-ching
Rarity.RAINBOW_SOUND = "rbxasset://sounds/victory.wav"

-- LUCK -----------------------------------------------------------------------------------
Rarity.LUCK_FROM_ORDER = 3 -- luck (zone, Catch Luck, Lucky Fish pass, rain) boosts Rare and better
Rarity.MAX_NON_COMMON = 0.95 -- if luck pushes the non-common total above this, all of them scale down

-- CUTSCENE TIMING --------------------------------------------------------------------------
Rarity.SKIP_AFTER = 1.0 -- tap to skip after this many seconds
Rarity.HOLD_AFTER_COUNT = 0.9 -- seconds the finished card stays up
Rarity.INTRO_TIME = 0.5 -- bait sinks, the school rushes in
Rarity.OUTRO_TIME = 0.35

-- frenzy + bite time for a tier/variant (before the counter)
function Rarity.revealTime(tierName: string, variant: string?): number
	local t = Rarity.BY_NAME[tierName]
	local r = if t then t.reveal else 1.5
	if variant == "Rainbow" then
		r += Rarity.RAINBOW_EXTRA_REVEAL
	elseif variant == "Gold" then
		r += Rarity.GOLD_EXTRA_REVEAL
	end
	return r
end

function Rarity.countTime(tierName: string, variant: string?): number
	local t = Rarity.BY_NAME[tierName]
	local c = if t then t.count else 1
	if variant then
		c += 0.6
	end
	return c
end

-- whole catch cutscene length when it is NOT skipped (the server waits this long at most)
function Rarity.cutsceneLength(tierName: string, variant: string?): number
	return Rarity.INTRO_TIME + Rarity.revealTime(tierName, variant) + Rarity.countTime(tierName, variant) + Rarity.HOLD_AFTER_COUNT + Rarity.OUTRO_TIME
end

------------------------------------------------------------------------------------------
local function config(): any
	return require(script.Parent.Config) :: any
end

function Rarity.valueMult(tierName: string, variant: string?): number
	local t = Rarity.BY_NAME[tierName]
	local m = if t then t.valueMult else 1
	if variant == "Rainbow" then
		m *= Rarity.RAINBOW_VALUE_MULT
	elseif variant == "Gold" then
		m *= Rarity.GOLD_VALUE_MULT
	end
	return m
end

-- slot storage key: "FishId" or "FishId@Gold" / "FishId@Rainbow"
function Rarity.key(fishId: string, variant: string?): string
	return if variant then fishId .. "@" .. variant else fishId
end

function Rarity.parseKey(key: string): (string, string?)
	local id, v = string.match(key, "^([^@]+)@(%a+)$")
	if id and (v == "Gold" or v == "Rainbow") then
		return id, v
	end
	return key, nil
end

function Rarity.isVariant(v: any): boolean
	return v == "Gold" or v == "Rainbow"
end

function Rarity.displayName(fishName: string, variant: string?): string
	return if variant then variant .. " " .. fishName else fishName
end

-- fish of a tier that can bite in this zone, with their weights
local function zonePool(zone: number, tierName: string): ({ any }, number)
	local list, total = {}, 0
	for _, f in config().FISH do
		if f.rarity == tierName and zone >= f.minZone and zone <= f.maxZone then
			local w = 1 / f.chance
			table.insert(list, { id = f.id, w = w })
			total += w
		end
	end
	return list, total
end

-- real chance of each tier for one catch in this zone with this luck
function Rarity.tierProbabilities(zone: number, luck: number): { [string]: number }
	local probs: { [string]: number } = {}
	local sum = 0
	for _, t in Rarity.TIERS do
		if t.name ~= "Common" then
			local _, w = zonePool(zone, t.name)
			local p = 0
			if w > 0 then
				p = (if t.order >= Rarity.LUCK_FROM_ORDER then luck else 1) / t.odds
			end
			probs[t.name] = p
			sum += p
		end
	end
	if sum > Rarity.MAX_NON_COMMON then
		local k = Rarity.MAX_NON_COMMON / sum
		for n, p in probs do
			probs[n] = p * k
		end
		sum = Rarity.MAX_NON_COMMON
	end
	probs.Common = 1 - sum
	return probs
end

function Rarity.variantProbability(tierName: string, variant: string?): number
	local pR = 1 / Rarity.RAINBOW_ODDS
	local t = Rarity.BY_NAME[tierName]
	local pG = if t and t.gold then (1 - pR) / Rarity.GOLD_ODDS else 0
	if variant == "Rainbow" then
		return pR
	elseif variant == "Gold" then
		return pG
	end
	return 1 - pR - pG
end

-- real chance of catching exactly this fish (+ variant) in this zone with this luck
function Rarity.fishProbability(fishId: string, variant: string?, zone: number, luck: number): number
	local f = config().FISH_BY_ID[fishId]
	if not f then
		return 0
	end
	-- forced / out-of-zone fish (debug, daily rewards): use the fish's own first zone
	if zone < f.minZone or zone > f.maxZone then
		zone = f.minZone
	end
	local pTier = Rarity.tierProbabilities(zone, luck)[f.rarity] or 0
	local _, total = zonePool(zone, f.rarity)
	local pFish = if total > 0 then pTier * (1 / f.chance) / total else 0
	return pFish * Rarity.variantProbability(f.rarity, variant)
end

local function pickWeighted(rng: Random, list: { any }, total: number): string?
	local r = rng:NextNumber() * total
	for _, e in list do
		r -= e.w
		if r <= 0 then
			return e.id
		end
	end
	return if #list > 0 then list[#list].id else nil
end

function Rarity.rollTier(rng: Random, zone: number, luck: number): string
	local probs = Rarity.tierProbabilities(zone, luck)
	local r = rng:NextNumber()
	-- rarest first so tiny chances are not lost to float rounding
	for i = #Rarity.TIERS, 2, -1 do
		local n = Rarity.TIERS[i].name
		r -= probs[n]
		if r < 0 then
			return n
		end
	end
	return "Common"
end

function Rarity.rollVariant(rng: Random, tierName: string): string?
	if rng:NextNumber() < 1 / Rarity.RAINBOW_ODDS then
		return "Rainbow"
	end
	local t = Rarity.BY_NAME[tierName]
	if t and t.gold and rng:NextNumber() < 1 / Rarity.GOLD_ODDS then
		return "Gold"
	end
	return nil
end

-- force = { tier = "Mythic", variant = "Gold" | "Rainbow" | "None" } (Studio debug only)
function Rarity.roll(rng: Random, zone: number, luck: number, force: { tier: string?, variant: string? }?): Roll
	local tierName = if force and force.tier and Rarity.BY_NAME[force.tier] then force.tier else Rarity.rollTier(rng, zone, luck)
	local list, total = zonePool(zone, tierName)
	local fishZone = zone
	if #list == 0 then
		-- forced tier that has no fish in this zone: take any fish of that tier
		for _, f in config().FISH do
			if f.rarity == tierName then
				table.insert(list, { id = f.id, w = 1 / f.chance })
				total += 1 / f.chance
			end
		end
		fishZone = -1
	end
	local fishId = pickWeighted(rng, list, total) or "PebbleGuppy"
	local variant: string?
	if force and force.variant then
		variant = if Rarity.isVariant(force.variant) then force.variant else nil
	else
		variant = Rarity.rollVariant(rng, tierName)
	end
	local p = Rarity.fishProbability(fishId, variant, if fishZone == -1 then 0 else zone, luck)
	return {
		fishId = fishId,
		tier = tierName,
		variant = variant,
		probability = p,
		odds = if p > 0 then 1 / p else math.huge,
	}
end

-- 1:N text with thousands separators ("1:469,695", "1:1.44")
function Rarity.formatOdds(n: number): string
	if n ~= n or n == math.huge then
		return "1:\u{221E}"
	end
	if n < 10 then
		local s = string.format("%.2f", n):gsub("0+$", ""):gsub("%.$", "")
		return "1:" .. s
	end
	local s = tostring(math.floor(n + 0.5))
	return "1:" .. (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

-- Monte-Carlo check of the tier + variant odds (run in Studio on the server)
function Rarity.simulate(n: number, zone: number, luck: number): string
	local rng = Random.new()
	local counts: { [string]: number } = {}
	local gold, rainbow = 0, 0
	for i = 1, n do
		local tier = Rarity.rollTier(rng, zone, luck)
		counts[tier] = (counts[tier] or 0) + 1
		local v = Rarity.rollVariant(rng, tier)
		if v == "Gold" then
			gold += 1
		elseif v == "Rainbow" then
			rainbow += 1
		end
		if i % 100000 == 0 then
			task.wait()
		end
	end
	local probs = Rarity.tierProbabilities(zone, luck)
	local lines = { string.format("[Rarity] %d rolls, zone %d, luck %.2f", n, zone, luck) }
	local pGoldTotal = 0
	for _, t in Rarity.TIERS do
		local c = counts[t.name] or 0
		local expected = probs[t.name]
		pGoldTotal += expected * Rarity.variantProbability(t.name, "Gold")
		table.insert(lines, string.format("  %-9s expected %-12s observed %-12s (%d hits)", t.name,
			if expected > 0 then Rarity.formatOdds(1 / expected) else "none here",
			if c > 0 then Rarity.formatOdds(n / c) else "0 hits", c))
	end
	table.insert(lines, string.format("  %-9s expected %-12s observed %-12s (%d hits)", "Gold", Rarity.formatOdds(1 / pGoldTotal), if gold > 0 then Rarity.formatOdds(n / gold) else "0 hits", gold))
	table.insert(lines, string.format("  %-9s expected %-12s observed %-12s (%d hits)", "Rainbow", Rarity.formatOdds(Rarity.RAINBOW_ODDS), if rainbow > 0 then Rarity.formatOdds(n / rainbow) else "0 hits", rainbow))
	return table.concat(lines, "\n")
end

return Rarity
