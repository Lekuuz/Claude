--!strict
-- Fish Toss! server. The client only sends intent; bases, throws, bag, slots, money, selling,
-- stealing, events and gamepasses are all decided and validated here.
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)
local Rarity = require(ReplicatedStorage.Shared.Rarity)
local DataService = require(ServerScriptService.DataService)

type PlayerData = DataService.PlayerData
type Session = {
	data: PlayerData,
	loaded: boolean,
	base: number,
	busyUntil: number,
	throwId: number,
	lastAction: number,
	lastSteal: number,
	earnedStat: IntValue?,
	chargeStart: number?, -- server time the throw button went down (hold to charge)
	lastThrowAt: number,
	pendingCommit: { id: number, fn: () -> (), earliest: number }?, -- catch waiting for the client's cutscene
	force: { tier: string?, variant: string? }?, -- Studio-only debug: next catches use this
}

-- REMOTES ------------------------------------------------------------------
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
local function remote(name: string): RemoteEvent
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = remotes
	return r
end
local ChargeRequest = remote("ChargeStart") -- C->S {t = server time the button went down}
local ThrowRequest = remote("Throw") -- C->S {t = server time of the release, auto = bool}
local ThrowDone = remote("ThrowDone") -- C->S (throwId): cutscene finished / skipped -> commit the catch now
local ThrowResult = remote("ThrowResult") -- S->owner
local ThrowVisual = remote("ThrowVisual") -- S->others
local UpgradeRequest = remote("Upgrade") -- C->S (skillId)
local BuyRequest = remote("Buy") -- C->S (category, id)
local SellRequest = remote("Sell") -- C->S
local SlotRequest = remote("Slot") -- C->S ("place", bagIndex) | ("pickup", slotIndex)
local SettingsRequest = remote("Settings") -- C->S {music, low}
local HoldRequest = remote("Hold") -- C->S (bagIndex) | (0 = put away)
local TeleportRequest = remote("Teleport") -- C->S ("Sell" | "Shop")
local DailyRequest = remote("Daily") -- C->S ("claim")
local TutorialRequest = remote("Tutorial") -- C->S ("done")
local DataSync = remote("DataSync") -- S->owner
local Notify = remote("Notify") -- S->client(s)
local ActionResult = remote("ActionResult") -- S->owner
remotes.Parent = ReplicatedStorage

local sessions: { [Player]: Session } = {}
local baseOwners: { [number]: Player? } = {}
local rng = Random.new()

local map = workspace:WaitForChild("Map")
-- bigger spawn area: stretch the Studio-built plateau before anything reads base positions
-- (never allowed to stop the server: if it is missing or fails, the map just stays as built)
do
	local ml = ServerScriptService:FindFirstChild("MapLayout")
	if ml then
		local ok, err = pcall(function()
			require(ml).apply(map)
		end)
		if not ok then
			warn("[GameServer] MapLayout failed, keeping the Studio layout:", err)
		end
	else
		warn("[GameServer] MapLayout ModuleScript not found in ServerScriptService - spawn area not enlarged")
	end
end
local basesFolder = map:WaitForChild("Bases")
local MAX_SLOTS = Config.slotCount(#Config.SLOT_ROWS_BY_LEVEL)

local function getBase(index: number): Model
	return basesFolder:WaitForChild("Base" .. index) :: Model
end

-- GAMEPASSES / STATS -------------------------------------------------------------
local function hasPass(player: Player, key: string): boolean
	return player:GetAttribute("GP_" .. key) == true
end

local function boostActive(d: PlayerData, id: string): boolean
	return (d.boosts[id] or 0) > os.time()
end

local function eventActive(): boolean
	return workspace:GetAttribute("EventActive") == true
end

local function bagCapacity(player: Player, d: PlayerData): number
	if hasPass(player, "Bag50") then
		return math.max(Config.BAG_PASS_SIZE, Config.BAG_SIZES[d.bagLevel])
	end
	return Config.BAG_SIZES[d.bagLevel]
end

local function slotCount(d: PlayerData): number
	return Config.slotCount(d.baseLevel)
end

local function moneyPerSec(player: Player, d: PlayerData): number
	local total = 0
	for i = 1, slotCount(d) do
		local key = d.slots[i]
		if key ~= "" then
			local id, variant = Rarity.parseKey(key)
			local f = Config.FISH_BY_ID[id]
			total += f.income * Rarity.valueMult(f.rarity, variant)
		end
	end
	if hasPass(player, "Money2x") then
		total *= Config.GP_MONEY_MULT
	end
	return math.floor(total * 10 + 0.5) / 10
end

local function maxDistance(player: Player, d: PlayerData): number
	local m = Config.maxDistance(d.skills.ThrowPower)
	if boostActive(d, "MegaArm") then
		m *= Config.MEGA_ARM_MULT
	end
	if hasPass(player, "Power2x") then
		m *= Config.GP_POWER_MULT
	end
	return m
end

local function fishLuck(player: Player, d: PlayerData, zone: number): number
	local luck = Config.ZONE_LUCK[zone] * (1 + Config.CATCH_LUCK_RARE_PER_LEVEL * d.skills.CatchLuck)
	if hasPass(player, "LuckyFish") then
		luck *= Config.GP_LUCKY_RARE_MULT
	end
	if eventActive() then
		luck *= Config.EVENT_LUCK
	end
	return luck
end

local function addMoney(s: Session, amount: number)
	s.data.money += amount
	s.data.totalEarned += amount
end

-- BASE SIGN + VIP ------------------------------------------------------------------
local function signCard(index: number): Frame?
	local base = getBase(index)
	local anchor = base:FindFirstChild("SignAnchor")
	local bb = anchor and anchor:FindFirstChild("OwnerSign")
	return bb and bb:FindFirstChild("Card") :: Frame?
end

local function setSign(index: number, player: Player?, mps: number?)
	local card = signCard(index)
	if not card then
		return
	end
	local head = card:FindFirstChild("Headshot") :: ImageLabel
	local name = card:FindFirstChild("OwnerName") :: TextLabel
	local income = card:FindFirstChild("Income") :: TextLabel
	if player then
		head.Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", math.max(1, player.UserId))
		name.Text = player.DisplayName
		income.Text = string.format("$%s/s", tostring(mps or 0))
	else
		head.Image = ""
		name.Text = "Free base"
		income.Text = "Waiting for a player..."
	end
end

local function setVipStatue(index: number, on: boolean)
	local statue = getBase(index):FindFirstChild("VIPStatue")
	if statue then
		for _, p in statue:GetDescendants() do
			if p:IsA("BasePart") then
				p.Transparency = if on then 0 else 1
			end
		end
	end
end

local function applyVipTag(player: Player)
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not head then
		return
	end
	local old = head:FindFirstChild("VIPTag")
	if old then
		old:Destroy()
	end
	if not hasPass(player, "VIP") then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "VIPTag"
	bb.Size = UDim2.fromOffset(180, 34)
	bb.StudsOffset = Vector3.new(0, 2.6, 0)
	bb.LightInfluence = 0
	bb.MaxDistance = 120
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = Color3.fromRGB(255, 215, 40)
	l.Text = "👑 VIP · " .. player.DisplayName
	local st = Instance.new("UIStroke")
	st.Color = Color3.fromRGB(120, 70, 0)
	st.Thickness = 2
	st.Parent = l
	l.Parent = bb
	bb.Parent = head
end

-- BASE LEVEL (fence size) + SLOT FISH ------------------------------------------------
local function setPartsVisible(root: Instance, on: boolean)
	for _, p in root:GetDescendants() do
		if p:IsA("BasePart") then
			p.Transparency = if on then (p:GetAttribute("BaseTransparency") or 0) :: number else 1
			p.CanCollide = on and p:GetAttribute("NoCollide") ~= true
			p.CanQuery = on
		end
	end
end

local function slotPad(index: number, slot: number): BasePart?
	local slots = getBase(index):FindFirstChild("Slots")
	return slots and slots:FindFirstChild("Slot" .. slot) :: BasePart?
end

local function applyBaseLevel(index: number, level: number)
	local base = getBase(index)
	local fences = base:FindFirstChild("Fences")
	if fences then
		for l = 1, #Config.SLOT_ROWS_BY_LEVEL do
			local f = fences:FindFirstChild("Fence" .. l)
			if f then
				setPartsVisible(f, l == level)
			end
		end
	end
	local unlocked = Config.slotCount(level)
	for i = 1, MAX_SLOTS do
		local pad = slotPad(index, i)
		if pad then
			local on = i <= unlocked
			pad:SetAttribute("Unlocked", on)
			setPartsVisible(pad, on)
			pad.Transparency = if on then 0 else 1
			pad.CanCollide = false
			for _, pr in pad:GetDescendants() do
				if pr:IsA("ProximityPrompt") then
					pr.Enabled = on
				end
			end
		end
	end
end

local function clearSlotFish(index: number)
	local old = getBase(index):FindFirstChild("SlotFish")
	if old then
		old:Destroy()
	end
end

local function updatePrompts(index: number, d: PlayerData?)
	local unlocked = if d then slotCount(d) else Config.slotCount(1)
	for i = 1, MAX_SLOTS do
		local pad = slotPad(index, i)
		if pad then
			local filled = d ~= nil and d.slots[i] ~= ""
			local owner = pad:FindFirstChild("OwnerPrompt", true) :: ProximityPrompt?
			local steal = pad:FindFirstChild("StealPrompt", true) :: ProximityPrompt?
			if owner then
				owner.Enabled = d ~= nil and i <= unlocked
				owner.ActionText = if filled then "Pick up" else "Place best fish"
				owner.ObjectText = if filled then Config.FISH_BY_ID[d.slots[i]].name else "Empty slot"
			end
			if steal then
				steal.Enabled = filled and i <= unlocked
				steal.ObjectText = if filled then Config.FISH_BY_ID[d.slots[i]].name else ""
			end
			pad:SetAttribute("Filled", filled)
		end
	end
end

local function refreshSlots(player: Player)
	local s = sessions[player]
	if not s then
		return
	end
	local d = s.data
	clearSlotFish(s.base)
	local base = getBase(s.base)
	local folder = Instance.new("Folder")
	folder.Name = "SlotFish"
	for i = 1, slotCount(d) do
		local key = d.slots[i]
		local pad = slotPad(s.base, i)
		if key ~= "" and pad then
			local id, variant = Rarity.parseKey(key)
			local f = Config.FISH_BY_ID[id]
			local m = Models.buildFishVariant(id, variant)
			m:ScaleTo(math.clamp(2.2 / (f.size * 2.2), 0.35, 0.9))
			m:PivotTo(CFrame.new(pad.Position + Vector3.new(0, 3, 0)))
			m:SetAttribute("Slot", i)
			m:SetAttribute("HomeY", pad.Position.Y + 3)
			m:AddTag("SlotFish")
			for _, p in m:GetDescendants() do
				if p:IsA("BasePart") then
					p.Anchored = true
					p.CanCollide = false
					p.CanQuery = false
					p.CastShadow = false
				end
			end
			-- floating name tag
			local bb = Instance.new("BillboardGui")
			bb.Size = UDim2.fromOffset(140, 40)
			bb.StudsOffset = Vector3.new(0, 2.4, 0)
			bb.MaxDistance = 45
			bb.LightInfluence = 0
			local l = Instance.new("TextLabel")
			l.BackgroundTransparency = 1
			l.Size = UDim2.fromScale(1, 1)
			l.Font = Enum.Font.FredokaOne
			l.TextScaled = true
			l.RichText = true
			l.TextColor3 = if variant == "Gold" then Rarity.GOLD_COLOR else Config.RARITIES[f.rarity].color
			local inc = math.floor(f.income * Rarity.valueMult(f.rarity, variant) * 10 + 0.5) / 10
			l.Text = string.format("%s\n<font color=\"#9CFF8C\">+$%s/s</font>", Rarity.displayName(f.name, variant), tostring(inc))
			local st = Instance.new("UIStroke")
			st.Thickness = 2
			st.Parent = l
			l.Parent = bb
			bb.Parent = m.PrimaryPart
			m.Parent = folder
		end
	end
	folder.Parent = base
	updatePrompts(s.base, d)
end

-- HOLD A FISH (flex) ----------------------------------------------------------
-- The fish stays in the bag; holding only shows it in your hands. Rarer = bigger.
local held: { [Player]: { id: string, variant: string?, model: Model? } } = {}
local holdConns: { [Player]: RBXScriptConnection } = {}

local function bagHas(d, id: string): boolean
	for _, e in d.bag do
		if e.id == id then
			return true
		end
	end
	return false
end

local function attachHeld(player: Player)
	local h = held[player]
	if not h then
		return
	end
	if h.model then
		h.model:Destroy()
		h.model = nil
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local f = Config.FISH_BY_ID[h.id]
	local m = Models.buildFishVariant(h.id, h.variant)
	local ext = m:GetExtentsSize()
	local longest = math.max(ext.X, ext.Y, ext.Z, 0.1)
	local target = math.min(Config.HOLD_SIZE_BY_RARITY[f.rarity] or 2, Config.HOLD_MAX_SIZE)
	m:ScaleTo(m:GetScale() * target / longest)
	ext = m:GetExtentsSize()
	local offset: CFrame
	if target >= Config.HOLD_OVERHEAD_FROM then
		-- big trophy fish: lifted above the head
		offset = CFrame.new(0, 3 + ext.Y / 2, 0) * CFrame.Angles(0, math.rad(90), 0)
	else
		-- small fish: held in front of the chest
		offset = CFrame.new(0, 0.6, -1.2 - ext.Z / 2) * CFrame.Angles(0, math.rad(90), 0)
	end
	m:PivotTo(root.CFrame * offset)
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = false
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.Massless = true
			p.CastShadow = false
			local w = Instance.new("WeldConstraint")
			w.Part0 = root
			w.Part1 = p
			w.Parent = p
		end
	end
	-- show-off tag
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(200, 50)
	bb.StudsOffsetWorldSpace = Vector3.new(0, ext.Y / 2 + 1.5, 0)
	bb.MaxDistance = 90
	bb.LightInfluence = 0
	bb.AlwaysOnTop = false
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.RichText = true
	l.TextColor3 = if h.variant == "Gold" then Rarity.GOLD_COLOR else Config.RARITIES[f.rarity].color
	l.Text = string.format("%s\n<font size=\"14\">%s · %s</font>", Rarity.displayName(f.name, h.variant), f.rarity:upper(), Rarity.formatOdds(Rarity.BY_NAME[f.rarity].odds))
	local st = Instance.new("UIStroke")
	st.Thickness = 2
	st.Parent = l
	l.Parent = bb
	bb.Parent = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart")
	m.Name = "HeldFish"
	m.Parent = char
	h.model = m
end

local function clearHeld(player: Player)
	local h = held[player]
	if h and h.model then
		h.model:Destroy()
	end
	held[player] = nil
	player:SetAttribute("HeldFish", "")
end

local function holdFish(player: Player, bagIndex: number)
	local s = sessions[player]
	if not s then
		return
	end
	if bagIndex == 0 then
		clearHeld(player)
		return
	end
	local e = s.data.bag[bagIndex]
	if not e then
		return
	end
	clearHeld(player)
	held[player] = { id = e.id, variant = e.g, model = nil }
	player:SetAttribute("HeldFish", e.id)
	attachHeld(player)
	if not holdConns[player] then
		holdConns[player] = player.CharacterAdded:Connect(function(char)
			char:WaitForChild("HumanoidRootPart", 5)
			attachHeld(player)
		end)
	end
end

-- drop the held fish if it left the bag (sold, placed, stolen)
local function checkHeld(player: Player, d)
	local h = held[player]
	if h and not bagHas(d, h.id) then
		clearHeld(player)
	end
end

Players.PlayerRemoving:Connect(function(player)
	held[player] = nil
	if holdConns[player] then
		holdConns[player]:Disconnect()
		holdConns[player] = nil
	end
end)

local dailyState
-- DAILY STREAK -----------------------------------------------------------------------
-- returns which day is next, whether it can be claimed now and how long until it can
local function dailyNextDay(d): number
	local elapsed = os.time() - d.lastClaim
	if d.lastClaim == 0 or d.streakDay >= #Config.DAILY_REWARDS then
		return 1
	end
	if Config.DAILY_STREAK_RESET > 0 and elapsed >= Config.DAILY_STREAK_RESET then
		return 1
	end
	return d.streakDay + 1
end

dailyState = function(d)
	local left = if d.lastClaim == 0 then 0 else math.max(0, d.lastClaim + Config.DAILY_COOLDOWN - os.time())
	return { day = dailyNextDay(d), canClaim = left <= 0, secondsLeft = left, lastDay = d.streakDay }
end

-- SYNC -----------------------------------------------------------------------
local function syncPlayer(player: Player)
	local s = sessions[player]
	if not s then
		return
	end
	local d = s.data
	checkHeld(player, d)
	local mps = moneyPerSec(player, d)
	player:SetAttribute("Money", math.floor(d.money))
	player:SetAttribute("BestDistance", d.bestDistance)
	player:SetAttribute("Catches", d.catches)
	player:SetAttribute("MoneyPerSec", mps)
	player:SetAttribute("BagCount", #d.bag)
	player:SetAttribute("BagCap", bagCapacity(player, d))
	if s.earnedStat then
		s.earnedStat.Value = math.floor(d.totalEarned)
	end
	setSign(s.base, player, mps)
	local boosts = {}
	for id, t in d.boosts do
		local left = t - os.time()
		if left > 0 then
			boosts[id] = left
		end
	end
	local passes = {}
	for _, g in Config.GAMEPASSES do
		passes[g.key] = hasPass(player, g.key)
	end
	-- clients get plain fish ids in slots (+ the variant per slot separately)
	local slots, slotVariants = {}, {}
	for i = 1, slotCount(d) do
		local id, variant = Rarity.parseKey(d.slots[i])
		slots[i] = id
		slotVariants[i] = variant or ""
	end
	DataSync:FireClient(player, {
		money = math.floor(d.money),
		totalEarned = math.floor(d.totalEarned),
		bestDistance = d.bestDistance,
		catches = d.catches,
		skills = d.skills,
		foods = d.foods,
		index = d.index,
		boosts = boosts,
		moneyPerSec = mps,
		base = s.base,
		passes = passes,
		maxDistance = maxDistance(player, d),
		bag = d.bag,
		bagCap = bagCapacity(player, d),
		bagLevel = d.bagLevel,
		baseLevel = d.baseLevel,
		slots = slots,
		slotVariants = slotVariants,
		slotCount = slotCount(d),
		settings = d.settings,
		tutorialDone = d.tutorialDone,
		daily = dailyState(d),
	})
end

local function rateLimited(s: Session): boolean
	local now = os.clock()
	if now - s.lastAction < 0.15 then
		return true
	end
	s.lastAction = now
	return false
end

local function reply(player: Player, ok: boolean, kind: string, id: string, msg: string)
	ActionResult:FireClient(player, { ok = ok, kind = kind, id = id, msg = msg })
end

-- THROW --------------------------------------------------------------------
local function onOwnPlatform(player: Player, s: Session): boolean
	local character = player.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return false
	end
	-- one shared throw box for everyone (middle of the map, on the grass / water line)
	local platform = map:FindFirstChild("ThrowSpot")
	local zone = platform and platform:FindFirstChild("PlatformZone") :: BasePart?
	if not zone then
		return false
	end
	local rel = zone.CFrame:PointToObjectSpace(hrp.Position)
	local half = zone.Size / 2 + Vector3.new(1.5, 4, 1.5) -- small tolerance for latency
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

local function pickFood(d: PlayerData): string
	local total = 0
	local pool = {}
	for _, f in Config.FOODS do
		if d.foods[f.id] then
			local w = f.weight
			if f.rare then
				w *= 1 + Config.LUCKY_FOOD_PER_LEVEL * d.skills.LuckyFood
			end
			total += w
			table.insert(pool, { id = f.id, w = w })
		end
	end
	local r = rng:NextNumber() * total
	for _, e in pool do
		r -= e.w
		if r <= 0 then
			return e.id
		end
	end
	return "Carrot"
end

-- CATCH ROLL ------------------------------------------------------------------------
-- Tier, fish and gold/rainbow are all rolled here with the server's own RNG (Shared.Rarity).
-- Luck (zone, Catch Luck, Lucky Fish pass, rain) multiplies Rare and better.
local function forcedRoll(s: Session): { tier: string?, variant: string? }?
	if not RunService:IsStudio() then
		return nil
	end
	if s.force then
		return s.force
	end
	-- also settable from the Properties window while playing: workspace attributes
	local t = workspace:GetAttribute("DebugForceRarity")
	local v = workspace:GetAttribute("DebugForceVariant")
	if type(t) == "string" and Rarity.BY_NAME[t] then
		return { tier = t, variant = if type(v) == "string" and v ~= "" then v else nil }
	end
	return nil
end

-- HOLD TO CHARGE: press -> server remembers the press time; release -> power from the hold length
ChargeRequest.OnServerEvent:Connect(function(player: Player, payload: any)
	local s = sessions[player]
	if not s or type(payload) ~= "table" then
		return
	end
	local t = payload.t
	if type(t) ~= "number" or t ~= t then
		return
	end
	local serverNow = workspace:GetServerTimeNow()
	-- only recent presses: no claiming you started charging long ago
	s.chargeStart = math.clamp(t, serverNow - Config.CHARGE_TIME_TOLERANCE, serverNow)
end)

ThrowRequest.OnServerEvent:Connect(function(player: Player, payload: any)
	local s = sessions[player]
	if not s then
		return
	end
	local now = os.clock()
	if now < s.busyUntil or now - s.lastThrowAt < Config.THROW_COOLDOWN or type(payload) ~= "table" then
		return
	end
	local releaseTime = payload.t
	local auto = payload.auto == true
	if type(releaseTime) ~= "number" or releaseTime ~= releaseTime then
		return
	end
	if auto and not hasPass(player, "AutoThrow") then
		return
	end
	local d = s.data
	if #d.bag >= bagCapacity(player, d) then
		reply(player, false, "BagFull", "", "Your bag is full! Sell fish or put them in your base.")
		return
	end
	if not onOwnPlatform(player, s) then
		return
	end
	-- the power is recomputed from the press and release times (both server time), accepting only
	-- recent timestamps, so the client can't pick a value the bar never showed
	local power: number
	if auto then
		power = Config.AUTO_THROW_POWER
	else
		local start = s.chargeStart
		if not start then
			return
		end
		local serverNow = workspace:GetServerTimeNow()
		releaseTime = math.clamp(releaseTime, serverNow - Config.CHARGE_TIME_TOLERANCE, serverNow)
		local hold = releaseTime - start
		if hold < 0 or hold > Config.MAX_CHARGE_HOLD then
			s.chargeStart = nil
			return
		end
		power = Config.chargeAt(math.max(hold, Config.MIN_CHARGE_TIME))
	end
	s.chargeStart = nil
	power = math.clamp(power, Config.MIN_POWER, 1)

	local character = player.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return
	end

	local foodId = pickFood(d)
	local food = Config.FOOD_BY_ID[foodId]
	local baseDist = Config.distanceForPower(power, d.skills.ThrowPower)
	local spread = Config.spread(d.skills.AimControl)
	local dist = baseDist * food.distanceMult * (maxDistance(player, d) / Config.maxDistance(d.skills.ThrowPower))
	dist *= 1 + rng:NextNumber(-spread, spread)
	dist = math.clamp(math.floor(dist * 10 + 0.5) / 10, 1, Config.MAX_DISTANCE_M)

	local originX = math.clamp(hrp.Position.X, -Config.LANE_HALF_WIDTH, Config.LANE_HALF_WIDTH)
	local landX = math.clamp(originX + rng:NextNumber(-1, 1) * spread * 30, -Config.LANE_HALF_WIDTH, Config.LANE_HALF_WIDTH)
	local landZ = Config.SHORE_Z + dist * Config.STUDS_PER_METER
	local landing = Vector3.new(landX, Config.WATER_LEVEL, landZ)

	local zoneIdx = Config.zoneIndexAt(dist)
	local zone = Config.ZONES[zoneIdx]
	local seabed = Config.seabedY(dist)
	local restY = seabed + 0.8
	local sinkDepth = Config.WATER_LEVEL - restY
	local sinkTime = math.min(Config.SINK_TIME_CAP, sinkDepth / Config.sinkSpeed(d.skills.DepthDiver))

	local force = forcedRoll(s)
	local catchChance = zone.catchChance + Config.CATCH_LUCK_CHANCE_PER_LEVEL * d.skills.CatchLuck + food.catchMod
	if boostActive(d, "LuckyBait") then
		catchChance += Config.LUCKY_BAIT_BONUS
	end
	catchChance = math.min(0.99, catchChance)
	local caught = force ~= nil or rng:NextNumber() < catchChance
	local arriveDelay = rng:NextNumber(Config.ARRIVE_DELAY_MIN, Config.ARRIVE_DELAY_MAX)
		* math.max(0.35, 1 - Config.CATCH_LUCK_DELAY_REDUCTION * d.skills.CatchLuck)

	local flightTime = Config.flightTime(dist)
	local roll: Rarity.Roll? = nil
	local value = 0
	local totalTime: number
	if caught then
		roll = Rarity.roll(rng, zoneIdx, fishLuck(player, d, zoneIdx), force)
		local r = roll :: Rarity.Roll
		local fish = Config.FISH_BY_ID[r.fishId]
		local mult = zone.mult
			* (1 + Config.MONEY_BOOST_PER_LEVEL * d.skills.MoneyBoost)
			* food.moneyMult
			* (if boostActive(d, "Money2x") then 2 else 1)
			* (if hasPass(player, "Money2x") then Config.GP_MONEY_MULT else 1)
			* (1 + dist * Config.DISTANCE_MONEY_BONUS_PER_M)
			* Rarity.valueMult(r.tier, r.variant)
		value = math.max(1, math.floor(fish.value * mult))
		-- flight (+ slow motion) + freeze + full unboxing + fish flying back. The client usually
		-- reports earlier (ThrowDone) when the player skips the cutscene.
		totalTime = flightTime + 0.8 + 0.4 + Rarity.cutsceneLength(r.tier, r.variant) + Config.CATCH_ANIM_TIME + 0.5
	else
		totalTime = flightTime + 0.8 + math.max(arriveDelay, sinkTime) + Config.MISS_TAIL_TIME
	end

	s.throwId += 1
	local throwId = s.throwId
	s.lastThrowAt = now
	s.busyUntil = now + totalTime + 0.6
	local fishId = if roll then roll.fishId else nil
	local variant = if roll then roll.variant else nil
	local isNewFish = fishId ~= nil and (d.index[fishId :: string] or 0) == 0

	ThrowResult:FireClient(player, {
		id = throwId,
		foodId = foodId,
		power = power,
		distance = dist,
		landing = landing,
		zone = zoneIdx,
		seabedY = seabed,
		restY = restY,
		depthM = math.floor(sinkDepth / Config.STUDS_PER_METER * 10 + 0.5) / 10,
		sinkTime = sinkTime,
		flightTime = flightTime,
		arriveDelay = arriveDelay,
		caught = caught,
		fishId = fishId,
		tier = if roll then roll.tier else nil,
		variant = variant,
		odds = if roll then roll.odds else nil,
		money = value,
		isNewFish = isNewFish,
		isBest = dist > d.bestDistance,
		totalTime = totalTime,
		rain = eventActive(),
	})
	for _, other in Players:GetPlayers() do
		if other ~= player then
			ThrowVisual:FireClient(other, {
				userId = player.UserId,
				foodId = foodId,
				landing = landing,
				flightTime = flightTime,
				power = power,
				fishId = fishId,
				variant = variant,
				arriveDelay = arriveDelay,
				restY = restY,
				sinkTime = sinkTime,
			})
		end
	end

	-- the fish goes into the bag when the client's catch sequence finishes (or the timer runs out)
	local committed = false
	local function commit()
		if committed or sessions[player] ~= s then
			return
		end
		committed = true
		if s.pendingCommit and s.pendingCommit.id == throwId then
			s.pendingCommit = nil
		end
		d.totalThrows += 1
		if dist > d.bestDistance then
			d.bestDistance = dist
		end
		if roll then
			local r = roll :: Rarity.Roll
			d.catches += 1
			d.index[r.fishId] = (d.index[r.fishId] or 0) + 1
			if #d.bag < bagCapacity(player, d) then
				table.insert(d.bag, { id = r.fishId, v = value, g = r.variant })
			end
			local fish = Config.FISH_BY_ID[r.fishId]
			local order = Config.RARITIES[fish.rarity].order
			if order >= Config.SPECIAL_CATCH_ORDER or r.variant == "Rainbow" or (r.variant == "Gold" and order >= 3) then
				Notify:FireAllClients({
					kind = "rare",
					text = string.format("%s caught a %s %s! (%s)", player.DisplayName, fish.rarity:upper(), Rarity.displayName(fish.name, r.variant), Rarity.formatOdds(r.odds)),
					color = if r.variant == "Gold" then Rarity.GOLD_COLOR else Config.RARITIES[fish.rarity].color,
				})
			end
		end
		syncPlayer(player)
	end
	-- earliest moment a real client can be done: flight + splash freeze + the 1 s before skipping
	local earliest = now + (if roll then flightTime + 0.4 + Rarity.INTRO_TIME + Rarity.SKIP_AFTER else totalTime) - 0.5
	s.pendingCommit = { id = throwId, fn = commit, earliest = earliest }
	task.delay(totalTime, commit)
end)

ThrowDone.OnServerEvent:Connect(function(player: Player, throwId: any)
	local s = sessions[player]
	local p = s and s.pendingCommit
	if not s or not p or type(throwId) ~= "number" or p.id ~= throwId or os.clock() < p.earliest then
		return
	end
	p.fn()
	-- the client is done with its sequence: allow the next throw right away
	s.busyUntil = math.min(s.busyUntil, os.clock() + 0.2)
end)

-- SHOP / SKILLS -----------------------------------------------------------------
UpgradeRequest.OnServerEvent:Connect(function(player: Player, skillId: any)
	local s = sessions[player]
	if not s or rateLimited(s) or type(skillId) ~= "string" then
		return
	end
	local skill = Config.SKILL_BY_ID[skillId]
	if not skill then
		return
	end
	local d = s.data
	local lvl = d.skills[skillId]
	if lvl >= skill.maxLevel then
		reply(player, false, "skill", skillId, "Already max level!")
		return
	end
	local cost = Config.skillCost(skillId, lvl)
	if d.money < cost then
		reply(player, false, "skill", skillId, "Not enough money")
		return
	end
	d.money -= cost
	d.skills[skillId] = lvl + 1
	reply(player, true, "skill", skillId, string.format("%s is now level %d!", skill.name, lvl + 1))
	syncPlayer(player)
end)

BuyRequest.OnServerEvent:Connect(function(player: Player, category: any, id: any)
	local s = sessions[player]
	if not s or rateLimited(s) or type(category) ~= "string" or type(id) ~= "string" then
		return
	end
	local d = s.data
	if category == "Food" then
		local f = Config.FOOD_BY_ID[id]
		if not f or d.foods[id] then
			return
		end
		if d.bestDistance < f.unlockM then
			reply(player, false, category, id, string.format("Throw %d m first!", f.unlockM))
			return
		end
		if d.money < f.price then
			reply(player, false, category, id, "Not enough money")
			return
		end
		d.money -= f.price
		d.foods[id] = true
		reply(player, true, category, id, f.name .. " added to your food pool!")
	elseif category == "Bag" then
		local nextLevel = d.bagLevel + 1
		if nextLevel > #Config.BAG_SIZES then
			reply(player, false, category, id, "Your bag is already the biggest!")
			return
		end
		local price = Config.BAG_PRICES[nextLevel]
		if d.money < price then
			reply(player, false, category, id, "Not enough money")
			return
		end
		d.money -= price
		d.bagLevel = nextLevel
		reply(player, true, category, id, string.format("Bag upgraded! You can carry %d fish.", Config.BAG_SIZES[nextLevel]))
	elseif category == "Base" then
		local nextLevel = d.baseLevel + 1
		if nextLevel > #Config.SLOT_ROWS_BY_LEVEL then
			reply(player, false, category, id, "Your base is already max size!")
			return
		end
		local price = Config.BASE_UPGRADE_PRICES[nextLevel - 1]
		if d.money < price then
			reply(player, false, category, id, "Not enough money")
			return
		end
		d.money -= price
		d.baseLevel = nextLevel
		applyBaseLevel(s.base, nextLevel)
		refreshSlots(player)
		reply(player, true, category, id, string.format("Base upgraded! %d fish slots now.", Config.slotCount(nextLevel)))
	elseif category == "Boost" then
		local b = Config.BOOST_BY_ID[id]
		if not b then
			return
		end
		if d.money < b.price then
			reply(player, false, category, id, "Not enough money")
			return
		end
		d.money -= b.price
		d.boosts[id] = math.max(d.boosts[id] or 0, os.time()) + b.duration
		reply(player, true, category, id, b.name .. " activated!")
	else
		return
	end
	syncPlayer(player)
end)

-- SELL (everything in the bag) ----------------------------------------------------------
local function sell(player: Player)
	local s = sessions[player]
	if not s or rateLimited(s) then
		return
	end
	local d = s.data
	if #d.bag == 0 then
		reply(player, false, "Sell", "", "Your bag is empty - go catch some fish!")
		return
	end
	local amount = 0
	for _, e in d.bag do
		amount += e.v
	end
	local count = #d.bag
	d.bag = {}
	addMoney(s, amount)
	reply(player, true, "Sell", tostring(amount), string.format("Sold %d fish for $%d!", count, amount))
	syncPlayer(player)
end
SellRequest.OnServerEvent:Connect(sell)
local sellPrompt = map:WaitForChild("SellBooth"):FindFirstChild("SellPrompt", true) :: ProximityPrompt?
if sellPrompt then
	sellPrompt.Triggered:Connect(sell)
end

-- SLOTS: place / pick up / steal -----------------------------------------------------
local function bestBagIndex(d: PlayerData): number?
	local best, bestIncome = nil, -1
	for i, e in d.bag do
		local f = Config.FISH_BY_ID[e.id]
		local inc = f.income * Rarity.valueMult(f.rarity, e.g)
		if inc > bestIncome then
			best, bestIncome = i, inc
		end
	end
	return best
end

local function placeFish(player: Player, bagIndex: number, slot: number?)
	local s = sessions[player]
	if not s then
		return
	end
	local d = s.data
	local e = d.bag[bagIndex]
	if not e then
		return
	end
	local target = slot
	if target == nil then
		for i = 1, slotCount(d) do
			if d.slots[i] == "" then
				target = i
				break
			end
		end
	end
	if not target or target > slotCount(d) or d.slots[target] ~= "" then
		reply(player, false, "Slot", "", "No free slot! Upgrade your base for more.")
		return
	end
	table.remove(d.bag, bagIndex)
	d.slots[target] = Rarity.key(e.id, e.g)
	reply(player, true, "Slot", e.id, Rarity.displayName(Config.FISH_BY_ID[e.id].name, e.g) .. " is now earning money in your base!")
	refreshSlots(player)
	syncPlayer(player)
end

local function pickupFish(player: Player, slot: number)
	local s = sessions[player]
	if not s then
		return
	end
	local d = s.data
	local key = d.slots[slot]
	if slot > slotCount(d) or not key or key == "" then
		return
	end
	if #d.bag >= bagCapacity(player, d) then
		reply(player, false, "Slot", "", "Your bag is full!")
		return
	end
	local id, variant = Rarity.parseKey(key)
	local f = Config.FISH_BY_ID[id]
	d.slots[slot] = ""
	table.insert(d.bag, { id = id, v = math.floor(f.value * Rarity.valueMult(f.rarity, variant)), g = variant })
	reply(player, true, "Pickup", id, Rarity.displayName(f.name, variant) .. " is back in your bag.")
	refreshSlots(player)
	syncPlayer(player)
end

SlotRequest.OnServerEvent:Connect(function(player: Player, action: any, n: any)
	local s = sessions[player]
	if not s or rateLimited(s) or type(n) ~= "number" or n ~= n then
		return
	end
	n = math.floor(n)
	if action == "place" then
		placeFish(player, n, nil)
	elseif action == "pickup" then
		pickupFish(player, n)
	end
end)

local function playerNear(player: Player, pos: Vector3, maxDist: number): boolean
	local c = player.Character
	local hrp = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
	return hrp ~= nil and (hrp.Position - pos).Magnitude <= maxDist
end

local function steal(thief: Player, baseIndex: number, slot: number)
	local ts = sessions[thief]
	local owner = baseOwners[baseIndex]
	if not ts or not owner or owner == thief then
		return
	end
	local os_ = sessions[owner]
	if not os_ then
		return
	end
	if not hasPass(thief, "StealFish") then
		reply(thief, false, "Steal", "", "You need the Fish Thief gamepass to steal!")
		return
	end
	local now = os.clock()
	if now - ts.lastSteal < Config.STEAL_COOLDOWN then
		reply(thief, false, "Steal", "", string.format("Your thief tools need %d more seconds.", math.ceil(Config.STEAL_COOLDOWN - (now - ts.lastSteal))))
		return
	end
	local pad = slotPad(baseIndex, slot)
	local key = os_.data.slots[slot]
	if not pad or not key or key == "" or slot > slotCount(os_.data) then
		return
	end
	if not playerNear(thief, pad.Position, Config.STEAL_MAX_DISTANCE) then
		return
	end
	if #ts.data.bag >= bagCapacity(thief, ts.data) then
		reply(thief, false, "Steal", "", "Your bag is full!")
		return
	end
	ts.lastSteal = now
	local id, variant = Rarity.parseKey(key)
	local sf = Config.FISH_BY_ID[id]
	os_.data.slots[slot] = ""
	table.insert(ts.data.bag, { id = id, v = math.floor(sf.value * Rarity.valueMult(sf.rarity, variant)), g = variant })
	local name = Rarity.displayName(sf.name, variant)
	reply(thief, true, "Steal", id, "You stole a " .. name .. "! Sneaky!")
	Notify:FireClient(owner, { kind = "steal", text = thief.DisplayName .. " stole your " .. name .. "!", color = Color3.fromRGB(255, 90, 90) })
	refreshSlots(owner)
	syncPlayer(owner)
	syncPlayer(thief)
end

for b = 1, #Config.BASES do
	for i = 1, MAX_SLOTS do
		local pad = slotPad(b, i)
		if pad then
			local ownerPrompt = pad:FindFirstChild("OwnerPrompt", true) :: ProximityPrompt?
			local stealPrompt = pad:FindFirstChild("StealPrompt", true) :: ProximityPrompt?
			if ownerPrompt then
				ownerPrompt.Triggered:Connect(function(player)
					local s = sessions[player]
					if not s or s.base ~= b or rateLimited(s) then
						return
					end
					if s.data.slots[i] ~= "" then
						pickupFish(player, i)
					else
						local best = bestBagIndex(s.data)
						if best then
							placeFish(player, best, i)
						else
							reply(player, false, "Slot", "", "Your bag is empty - catch a fish first!")
						end
					end
				end)
			end
			if stealPrompt then
				stealPrompt.Triggered:Connect(function(player)
					steal(player, b, i)
				end)
			end
		end
	end
end

-- SETTINGS -------------------------------------------------------------------------
-- TELEPORT BUTTONS (Sell / Shop) -------------------------------------------------------
local lastTeleport: { [Player]: number } = {}
TeleportRequest.OnServerEvent:Connect(function(player: Player, where: any)
	if where ~= "Sell" and where ~= "Shop" then
		return
	end
	local now = os.clock()
	if now - (lastTeleport[player] or 0) < Config.TELEPORT_COOLDOWN then
		return
	end
	lastTeleport[player] = now
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local booth = map:FindFirstChild(if where == "Sell" then "SellBooth" else "ShopBooth") :: Model?
	if not root or not booth then
		return
	end
	local p = booth:GetPivot().Position
	local target = Vector3.new(p.X, Config.GROUND_Y + 3.5, p.Z + Config.TELEPORT_IN_FRONT)
	char:PivotTo(CFrame.lookAt(target, Vector3.new(p.X, target.Y, p.Z)))
end)

-- DAILY STREAK CLAIM -----------------------------------------------------------------------
local function randomFishOf(rarity: string): string?
	local list = {}
	for _, f in Config.FISH do
		if f.rarity == rarity then
			table.insert(list, f.id)
		end
	end
	return if #list > 0 then list[rng:NextInteger(1, #list)] else nil
end

DailyRequest.OnServerEvent:Connect(function(player: Player, action: any)
	local s = sessions[player]
	if not s or action ~= "claim" or rateLimited(s) then
		return
	end
	local d = s.data
	local st = dailyState(d)
	if not st.canClaim then
		reply(player, false, "Daily", "", "Come back later for your next daily reward!")
		return
	end
	local reward = Config.DAILY_REWARDS[st.day]
	local msg = ""
	local fishId = ""
	if reward.kind == "money" then
		addMoney(s, reward.amount)
		msg = string.format("Day %d reward: $%d!", st.day, reward.amount)
	elseif reward.kind == "strength" then
		local skill = Config.SKILL_BY_ID.ThrowPower
		local room = skill.maxLevel - d.skills.ThrowPower
		local give = math.min(room, reward.amount)
		d.skills.ThrowPower += give
		if give < reward.amount then
			addMoney(s, (reward.amount - give) * 5000) -- already maxed: money instead
		end
		msg = string.format("Day %d reward: +%d Strength!", st.day, reward.amount)
	elseif reward.kind == "fish" then
		fishId = randomFishOf(reward.rarity) or "PebbleGuppy"
		local f = Config.FISH_BY_ID[fishId]
		d.index[fishId] = (d.index[fishId] or 0) + 1
		if #d.bag < bagCapacity(player, d) then
			table.insert(d.bag, { id = fishId, v = f.value })
			msg = string.format("Day %d reward: %s %s! It's in your bag.", st.day, f.rarity, f.name)
		else
			local placed = false
			for i = 1, slotCount(d) do
				if d.slots[i] == "" then
					d.slots[i] = fishId
					placed = true
					break
				end
			end
			if placed then
				refreshSlots(player)
				msg = string.format("Day %d reward: %s %s! Bag full, so it went to your base.", st.day, f.rarity, f.name)
			else
				addMoney(s, f.value)
				msg = string.format("Day %d reward: %s %s sold for $%d (bag and base full).", st.day, f.rarity, f.name, f.value)
			end
		end
	end
	d.streakDay = st.day
	d.lastClaim = os.time()
	reply(player, true, "Daily", fishId, msg)
	syncPlayer(player)
end)

-- TUTORIAL -------------------------------------------------------------------------------
TutorialRequest.OnServerEvent:Connect(function(player: Player, action: any)
	local s = sessions[player]
	if not s or action ~= "done" or s.data.tutorialDone then
		return
	end
	s.data.tutorialDone = true
	addMoney(s, Config.TUTORIAL_REWARD)
	reply(player, true, "Tutorial", "", string.format("Tutorial complete! +$%d", Config.TUTORIAL_REWARD))
	syncPlayer(player)
end)

HoldRequest.OnServerEvent:Connect(function(player: Player, bagIndex: any)
	local s = sessions[player]
	if not s or type(bagIndex) ~= "number" or bagIndex ~= bagIndex or rateLimited(s) then
		return
	end
	holdFish(player, math.floor(bagIndex))
end)

SettingsRequest.OnServerEvent:Connect(function(player: Player, payload: any)
	local s = sessions[player]
	if not s or type(payload) ~= "table" then
		return
	end
	for _, st in Config.SETTINGS do
		local v = payload[st.key]
		if type(v) == "boolean" then
			s.data.settings[st.key] = v
		end
	end
end)

-- GAMEPASS OWNERSHIP --------------------------------------------------------------
local function applyPasses(player: Player)
	local s = sessions[player]
	if not s then
		return
	end
	setVipStatue(s.base, hasPass(player, "VIP"))
	applyVipTag(player)
	refreshSlots(player)
	syncPlayer(player)
end

local function loadPasses(player: Player)
	for _, g in Config.GAMEPASSES do
		if g.id ~= 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, g.id)
			end)
			if ok and owns then
				player:SetAttribute("GP_" .. g.key, true)
			end
		end
	end
end

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, purchased: boolean)
	if not purchased then
		return
	end
	for _, g in Config.GAMEPASSES do
		if g.id ~= 0 and g.id == passId then
			player:SetAttribute("GP_" .. g.key, true)
			reply(player, true, "Gamepass", g.key, g.name .. " unlocked! Thank you!")
			applyPasses(player)
		end
	end
end)

-- PLAYERS / BASES ------------------------------------------------------------------
local function spawnCFrame(index: number): CFrame
	local sp = getBase(index):FindFirstChild("SpawnPoint") :: BasePart
	local p = sp.Position + Vector3.new(0, 3, 0)
	return CFrame.lookAt(p, p + Vector3.new(0, 0, 10))
end

local function onCharacter(player: Player, character: Model)
	local s = sessions[player]
	if not s then
		return
	end
	local hrp = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if hrp then
		task.wait()
		character:PivotTo(spawnCFrame(s.base))
	end
	character:WaitForChild("Head", 10)
	applyVipTag(player)
end

-- claims the first free base atomically (no yields between the check and the claim)
local function claimBase(player: Player): number?
	for i = 1, Config.MAX_PLAYERS do
		if baseOwners[i] == nil then
			baseOwners[i] = player
			return i
		end
	end
	return nil
end

local function resetBase(index: number)
	clearSlotFish(index)
	setSign(index, nil)
	setVipStatue(index, false)
	applyBaseLevel(index, 1)
	updatePrompts(index, nil)
	getBase(index):SetAttribute("OwnerUserId", nil)
end

local function onPlayerAdded(player: Player)
	local index = claimBase(player)
	if not index then
		player:Kick("This shore is full (5 players). Please join another server!")
		return
	end
	player:SetAttribute("Base", index)
	getBase(index):SetAttribute("OwnerUserId", player.UserId)
	setSign(index, player, 0)

	local data, loaded = DataService.load(player.UserId)
	if not player.Parent then
		baseOwners[index] = nil
		resetBase(index)
		return
	end
	local stats = Instance.new("Folder")
	stats.Name = "leaderstats"
	local earned = Instance.new("IntValue")
	earned.Name = "Earned"
	earned.Value = math.floor(data.totalEarned)
	earned.Parent = stats
	stats.Parent = player
	sessions[player] = {
		data = data,
		loaded = loaded,
		base = index,
		busyUntil = 0,
		throwId = 0,
		lastAction = 0,
		lastSteal = -math.huge,
		earnedStat = earned,
		chargeStart = nil,
		lastThrowAt = -math.huge,
		pendingCommit = nil,
		force = nil,
	}
	if not loaded then
		Notify:FireClient(player, { kind = "info", text = "Saving is off in this session (DataStore unavailable).", color = Color3.fromRGB(255, 170, 60) })
	end
	loadPasses(player)
	applyBaseLevel(index, data.baseLevel)
	player:SetAttribute("DataLoaded", true)
	player.CharacterAdded:Connect(function(c)
		onCharacter(player, c)
	end)
	if player.Character then
		task.spawn(onCharacter, player, player.Character)
	end
	applyPasses(player)
end

-- saves in progress (BindToClose waits for all of them) and a per-player lock so a leave-save and
-- a shutdown-save / autosave never write the same key at the same time
local savesInFlight = 0
local saving: { [number]: boolean } = {}

local function saveData(userId: number, data)
	while saving[userId] do
		task.wait(0.1) -- the newer save goes after the one already running
	end
	saving[userId] = true
	savesInFlight += 1
	local ok, err = pcall(function()
		DataService.save(userId, data)
		DataService.writeScore(userId, data.totalEarned)
	end)
	if not ok then
		warn("[GameServer] save failed for", userId, err)
	end
	savesInFlight -= 1
	saving[userId] = nil
end

local function saveSession(player: Player)
	local s = sessions[player]
	if s and s.loaded then
		saveData(player.UserId, s.data)
	end
end

local function onPlayerRemoving(player: Player)
	local s = sessions[player]
	local index = if s then s.base else nil
	if not index then
		for i, p in baseOwners do
			if p == player then
				index = i
			end
		end
	end
	if index then
		resetBase(index)
		baseOwners[index] = nil
	end
	if s then
		-- a catch still waiting for the client's cutscene is put in the bag before saving, so leaving
		-- mid-catch never loses the fish
		local p = s.pendingCommit
		if p then
			pcall(p.fn)
		end
		sessions[player] = nil
		if s.loaded then
			saveData(player.UserId, s.data)
		end
	end
end

for i = 1, #Config.BASES do
	resetBase(i)
end
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, p in Players:GetPlayers() do
	task.spawn(onPlayerAdded, p)
end

game:BindToClose(function()
	for player, s in sessions do
		local p = s.pendingCommit
		if p then
			pcall(p.fn)
		end
		task.spawn(saveSession, player)
	end
	-- wait until every save (including leave-saves already running) is done; Roblox allows ~30 s
	task.wait(0.2)
	local t0 = os.clock()
	while savesInFlight > 0 and os.clock() - t0 < 25 do
		task.wait(0.25)
	end
end)

-- passive income from fish on base slots -> straight into money
task.spawn(function()
	while true do
		task.wait(1)
		for player, s in sessions do
			local mps = moneyPerSec(player, s.data)
			if mps > 0 then
				addMoney(s, mps)
				player:SetAttribute("Money", math.floor(s.data.money))
			end
		end
	end
end)

-- light resync so the money counter on the client keeps up with income
task.spawn(function()
	while true do
		task.wait(5)
		for player in sessions do
			syncPlayer(player)
		end
	end
end)

-- autosave
task.spawn(function()
	while true do
		task.wait(Config.AUTOSAVE_INTERVAL)
		for player in sessions do
			task.spawn(saveSession, player)
		end
	end
end)

-- RAIN EVENT: every 5-15 min it rains for a while; everyone gets 1.5x luck ------------------
task.spawn(function()
	local function scheduleNext()
		workspace:SetAttribute("EventActive", false)
		workspace:SetAttribute("NextEventAt", workspace:GetServerTimeNow() + rng:NextInteger(Config.EVENT_MIN_GAP, Config.EVENT_MAX_GAP))
	end
	scheduleNext()
	while true do
		task.wait(1)
		local now = workspace:GetServerTimeNow()
		if not eventActive() and now >= (workspace:GetAttribute("NextEventAt") :: number) then
			workspace:SetAttribute("EventEndsAt", now + Config.EVENT_DURATION)
			workspace:SetAttribute("EventActive", true)
			Notify:FireAllClients({ kind = "event", text = "🌧️ LUCKY RAIN! 1.5x luck for everyone!", color = Color3.fromRGB(120, 200, 255) })
		elseif eventActive() and now >= (workspace:GetAttribute("EventEndsAt") :: number) then
			scheduleNext()
			Notify:FireAllClients({ kind = "info", text = "The Lucky Rain stopped. Next one soon!", color = Color3.fromRGB(200, 220, 255) })
		end
	end
end)

-- GLOBAL LEADERBOARD board in the plaza ----------------------------------------------
local nameCache: { [number]: string } = {}
local function nameFor(userId: number): string
	if nameCache[userId] then
		return nameCache[userId]
	end
	local p = Players:GetPlayerByUserId(userId)
	if p then
		nameCache[userId] = p.DisplayName
		return p.DisplayName
	end
	local ok, n = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	local name = if ok and n then n else "Player"
	nameCache[userId] = name
	return name
end

local function fmt(n: number): string
	if n >= 1e9 then
		return string.format("%.1fB", n / 1e9)
	elseif n >= 1e6 then
		return string.format("%.1fM", n / 1e6)
	elseif n >= 1e3 then
		return string.format("%.1fK", n / 1e3)
	end
	return tostring(math.floor(n))
end

task.spawn(function()
	local board = map:WaitForChild("Leaderboard", 10)
	local list = board and board:FindFirstChild("Rows", true)
	local sub = board and board:FindFirstChild("Subtitle", true) :: TextLabel?
	if not list then
		return
	end
	while true do
		for player, s in sessions do
			if s.loaded then
				task.spawn(DataService.writeScore, player.UserId, s.data.totalEarned)
			end
		end
		local top = DataService.topScores(Config.LEADERBOARD_SIZE)
		if sub then
			sub.Text = if top then "Most money earned - all servers" else "Most money earned - this server (publish for global)"
		end
		if not top then
			top = {}
			for player, s in sessions do
				table.insert(top, { userId = player.UserId, score = s.data.totalEarned })
			end
			table.sort(top, function(a, b)
				return a.score > b.score
			end)
		end
		for i = 1, Config.LEADERBOARD_SIZE do
			local row = list:FindFirstChild("Row" .. i)
			if row then
				local e = top[i]
				local nameLabel = row:FindFirstChild("Name") :: TextLabel
				local scoreLabel = row:FindFirstChild("Score") :: TextLabel
				nameLabel.Text = if e then nameFor(e.userId) else "---"
				scoreLabel.Text = if e then "$" .. fmt(e.score) else ""
			end
		end
		task.wait(Config.LEADERBOARD_REFRESH)
	end
end)

-- STUDIO-ONLY DEBUG ------------------------------------------------------------------
-- Chat:  /force Mythic          next catches are Mythic (also: Common .. Secret)
--        /force Epic gold       forced tier + Gold (or rainbow / none)
--        /force off             back to normal rolls
--        /simodds [zone] [luck] roll 1,000,000 times and print observed odds per tier
-- Or set workspace attributes DebugForceRarity / DebugForceVariant while playing.
if RunService:IsStudio() then
	local function runSim(zone: number, luck: number)
		print(Rarity.simulate(1000000, zone, luck))
	end
	local function command(alias: string, handler: (Player, { string }) -> ())
		local c = Instance.new("TextChatCommand")
		c.Name = "Debug_" .. alias
		c.PrimaryAlias = "/" .. alias
		c.Parent = TextChatService
		c.Triggered:Connect(function(source: TextSource, text: string)
			local player = Players:GetPlayerByUserId(source.UserId)
			if not player then
				return
			end
			local args = string.split(text, " ")
			table.remove(args, 1)
			handler(player, args)
		end)
	end
	command("force", function(player, args)
		local s = sessions[player]
		if not s then
			return
		end
		local t = args[1] and (args[1]:sub(1, 1):upper() .. args[1]:sub(2):lower()) or ""
		if t == "Off" or t == "" then
			s.force = nil
			Notify:FireClient(player, { kind = "info", text = "[Debug] forced rarity off", color = Color3.fromRGB(200, 220, 255) })
			return
		end
		if not Rarity.BY_NAME[t] then
			Notify:FireClient(player, { kind = "info", text = "[Debug] unknown tier " .. t, color = Color3.fromRGB(255, 120, 120) })
			return
		end
		local v = args[2] and args[2]:lower() or ""
		local variant = if v == "gold" then "Gold" elseif v == "rainbow" then "Rainbow" elseif v == "none" then "None" else nil
		s.force = { tier = t, variant = variant }
		Notify:FireClient(player, { kind = "info", text = string.format("[Debug] next catches: %s %s", t, variant or "(variant rolled)"), color = Color3.fromRGB(200, 220, 255) })
	end)
	command("simodds", function(_player, args)
		runSim(math.clamp(tonumber(args[1]) or 1, 1, #Config.ZONES), tonumber(args[2]) or 1)
	end)
	workspace:SetAttribute("DebugForceRarity", "")
	workspace:SetAttribute("DebugForceVariant", "")
end

-- boosts expiring -> resync so HUD timers stay right
task.spawn(function()
	while true do
		task.wait(5)
		for player, s in sessions do
			for _, t in s.data.boosts do
				if t <= os.time() and t > os.time() - 6 then
					syncPlayer(player)
					break
				end
			end
		end
	end
end)
