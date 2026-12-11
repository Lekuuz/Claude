--!strict
-- Player data persistence. Key = "User_<UserId>" (RTBF-friendly), UpdateAsync with retries.
-- Version 2: fish live in a carried bag and on base slots. Version-1 saves are migrated in reconcile().
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Rarity = require(ReplicatedStorage.Shared.Rarity)

export type BagFish = { id: string, v: number, g: string? } -- v = sell value fixed when caught, g = "Gold" | "Rainbow"
export type PlayerData = {
	version: number,
	money: number,
	totalEarned: number,
	bestDistance: number,
	catches: number,
	totalThrows: number,
	skills: { [string]: number },
	foods: { [string]: boolean },
	index: { [string]: number },
	boosts: { [string]: number }, -- boost id -> os.time() expiry
	bag: { BagFish },
	bagLevel: number,
	baseLevel: number,
	slots: { string }, -- fish key per slot ("FishId" or "FishId@Gold" / "FishId@Rainbow"), "" = empty
	settings: { [string]: boolean },
	tutorialDone: boolean,
	streakDay: number, -- last claimed daily day (0 = none yet, 1..7)
	lastClaim: number, -- os.time() of the last daily claim
}

local DataService = {}
local DATA_VERSION = 2
local MAX_SLOTS = Config.slotCount(#Config.SLOT_ROWS_BY_LEVEL)

local store: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.DATASTORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[DataService] DataStore unavailable (enable Studio API access to test saving):", result)
	end
end

local MAX_RETRIES = 4

local function keyFor(userId: number): string
	return "User_" .. tostring(userId)
end

local function emptySlots(): { string }
	local s = {}
	for i = 1, MAX_SLOTS do
		s[i] = ""
	end
	return s
end

local function defaultSettings(): { [string]: boolean }
	local t = {}
	for _, st in Config.SETTINGS do
		t[st.key] = st.default
	end
	return t
end

function DataService.defaultData(): PlayerData
	local skills = {}
	for _, s in Config.SKILLS do
		skills[s.id] = 0
	end
	local slots = emptySlots()
	slots[1] = "PebbleGuppy" -- a first fish so the base already earns a little
	return {
		version = DATA_VERSION,
		money = 0,
		totalEarned = 0,
		bestDistance = 0,
		catches = 0,
		totalThrows = 0,
		skills = skills,
		foods = { Carrot = true },
		index = {},
		boosts = {},
		bag = {},
		bagLevel = 1,
		baseLevel = 1,
		slots = slots,
		settings = defaultSettings(),
		tutorialDone = false,
		streakDay = 0,
		lastClaim = 0,
	}
end

-- fill in anything missing from older saves, migrate v1 -> v2 and drop invalid values
local function reconcile(raw: any): PlayerData
	local d = DataService.defaultData()
	if type(raw) ~= "table" then
		return d
	end
	local function num(v: any, default: number): number
		return if type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then v else default
	end
	local oldVersion = num(raw.version, 1)
	-- players who already played before the tutorial existed skip it
	d.tutorialDone = raw.tutorialDone == true or num(raw.catches, 0) > 0
	d.streakDay = math.clamp(math.floor(num(raw.streakDay, 0)), 0, #Config.DAILY_REWARDS)
	d.lastClaim = math.max(0, num(raw.lastClaim, 0))
	d.money = math.max(0, num(raw.money, 0))
	d.totalEarned = math.max(d.money, num(raw.totalEarned, 0))
	d.bestDistance = math.max(0, num(raw.bestDistance, 0))
	d.catches = math.max(0, num(raw.catches, 0))
	d.totalThrows = math.max(0, num(raw.totalThrows, 0))
	if type(raw.skills) == "table" then
		for _, s in Config.SKILLS do
			d.skills[s.id] = math.clamp(math.floor(num(raw.skills[s.id], 0)), 0, s.maxLevel)
		end
	end
	if type(raw.foods) == "table" then
		for id, v in raw.foods do
			if Config.FOOD_BY_ID[id] and v == true then
				d.foods[id] = true
			end
		end
	end
	if type(raw.index) == "table" then
		for id, n in raw.index do
			if Config.FISH_BY_ID[id] then
				d.index[id] = math.max(0, math.floor(num(n, 0)))
			end
		end
	end
	if type(raw.boosts) == "table" then
		for id, t in raw.boosts do
			if Config.BOOST_BY_ID[id] then
				d.boosts[id] = num(t, 0)
			end
		end
	end

	if oldVersion < 2 then
		-- v1 had a "cash" bucket (pond income) and a list of owned pets with petSlots.
		d.money += math.max(0, num(raw.cash, 0))
		local petSlots = num(raw.petSlots, 4)
		d.baseLevel = if petSlots >= 7 then 3 elseif petSlots >= 5 then 2 else 1
		local pets = {}
		if type(raw.pets) == "table" then
			for _, id in raw.pets do
				if type(id) == "string" and Config.FISH_BY_ID[id] then
					table.insert(pets, id)
				end
			end
		end
		table.insert(pets, "SunnyMinnow") -- old starters were implicit
		table.sort(pets, function(a, b)
			return Config.FISH_BY_ID[a].income > Config.FISH_BY_ID[b].income
		end)
		d.slots = emptySlots()
		local slotCount = Config.slotCount(d.baseLevel)
		for i, id in pets do
			if i <= slotCount then
				d.slots[i] = id
			else
				d.money += Config.FISH_BY_ID[id].value -- no room: refund the fish at its sell value
			end
		end
		if d.slots[1] == "" then
			d.slots[1] = "PebbleGuppy"
		end
		return d
	end

	d.bagLevel = math.clamp(math.floor(num(raw.bagLevel, 1)), 1, #Config.BAG_SIZES)
	d.baseLevel = math.clamp(math.floor(num(raw.baseLevel, 1)), 1, #Config.SLOT_ROWS_BY_LEVEL)
	if type(raw.slots) == "table" then
		for i = 1, MAX_SLOTS do
			local key = raw.slots[i]
			local ok = false
			if type(key) == "string" then
				local id = Rarity.parseKey(key)
				ok = Config.FISH_BY_ID[id] ~= nil
			end
			d.slots[i] = if ok then key else ""
		end
	end
	if type(raw.bag) == "table" then
		for _, e in raw.bag do
			if type(e) == "table" and type(e.id) == "string" and Config.FISH_BY_ID[e.id] then
				table.insert(d.bag, { id = e.id, v = math.max(1, math.floor(num(e.v, Config.FISH_BY_ID[e.id].value))), g = if Rarity.isVariant(e.g) then e.g else nil })
			end
			if #d.bag >= Config.BAG_PASS_SIZE then
				break
			end
		end
	end
	if type(raw.settings) == "table" then
		for _, st in Config.SETTINGS do
			local v = raw.settings[st.key]
			if type(v) == "boolean" then
				d.settings[st.key] = v
			end
		end
	end
	return d
end
DataService.reconcile = reconcile

-- returns data, loadedOk. When loadedOk is false the session must NOT save (protects existing saves).
function DataService.load(userId: number): (PlayerData, boolean)
	local ds = store
	if not ds then
		return DataService.defaultData(), false
	end
	for attempt = 1, MAX_RETRIES do
		local ok, result = pcall(function()
			return ds:GetAsync(keyFor(userId))
		end)
		if ok then
			return reconcile(result), true
		end
		warn(string.format("[DataService] load attempt %d failed for %d: %s", attempt, userId, tostring(result)))
		task.wait(attempt * 1.5)
	end
	return DataService.defaultData(), false
end

function DataService.save(userId: number, data: PlayerData): boolean
	local ds = store
	if not ds then
		return false
	end
	local payload = table.clone(data) :: any
	payload.version = DATA_VERSION
	for attempt = 1, MAX_RETRIES do
		local ok, err = pcall(function()
			ds:UpdateAsync(keyFor(userId), function(_old: any)
				return payload, { userId }
			end)
		end)
		if ok then
			return true
		end
		warn(string.format("[DataService] save attempt %d failed for %d: %s", attempt, userId, tostring(err)))
		task.wait(attempt * 1.5)
	end
	return false
end

-- GLOBAL LEADERBOARD (OrderedDataStore, key = tostring(UserId), value = total money earned)
local ordered: OrderedDataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetOrderedDataStore(Config.LEADERBOARD_STORE)
	end)
	if ok then
		ordered = result
	end
end

function DataService.writeScore(userId: number, score: number)
	local ods = ordered
	if not ods then
		return
	end
	pcall(function()
		ods:SetAsync(tostring(userId), math.floor(score), { userId })
	end)
end

function DataService.topScores(n: number): { { userId: number, score: number } }?
	local ods = ordered
	if not ods then
		return nil
	end
	local ok, pages = pcall(function()
		return ods:GetSortedAsync(false, n)
	end)
	if not ok then
		return nil
	end
	local out = {}
	for _, e in (pages :: DataStorePages):GetCurrentPage() do
		table.insert(out, { userId = tonumber(e.key) or 0, score = e.value })
	end
	return out
end

return DataService
