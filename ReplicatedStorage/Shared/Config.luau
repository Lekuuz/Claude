--!strict
-- Fish Toss! — ALL balance numbers live here. Change values here only.

export type Zone = {
	index: number,
	name: string,
	startM: number, -- distance (m) from the shoreline where this zone begins
	depth: number, -- seabed depth (studs below surface) at zone start
	mult: number, -- money multiplier
	catchChance: number, -- base chance a fish takes the food
	ambientFish: number, -- max ambient fish shown around the food (client)
	waterColor: Color3, -- underwater color-correction tint
	brightness: number,
	saturation: number,
	particleRate: number, -- glowing plankton particles
	accent: Color3, -- UI + decoration accent
	floorMaterial: Enum.Material,
	floorColor: Color3,
	neon: boolean?,
}

export type Fish = {
	id: string,
	name: string,
	rarity: string,
	chance: number, -- base odds: 1 in <chance>
	minZone: number,
	maxZone: number,
	value: number, -- base sell price
	income: number, -- money/s while it sits on a slot in your base
	size: number,
	shape: string, -- "fish" | "puffer" | "jelly" | "angler" | "shark"
	body: Color3,
	fin: Color3,
	stripe: Color3?,
	-- blocky "fish" shape only (see Shared.Models BREEDS): body plan + pattern + extra colours
	breed: string?, -- trout | salmon | minnow | round | carp | tang | bass | koi | catfish | pike
	pattern: string?, -- any of: stripe spots bands patches (default: the breed's)
	belly: Color3?,
	spot: Color3?,
	glow: boolean,
	sparkle: boolean,
	starter: boolean,
}

export type Food = {
	id: string,
	name: string,
	color: Color3,
	shape: string,
	distanceMult: number,
	catchMod: number,
	moneyMult: number,
	weight: number,
	rare: boolean,
	price: number,
	unlockM: number, -- best distance needed before it shows up in the shop
	bonusText: string,
}

export type Skill = {
	id: string,
	name: string,
	icon: string,
	desc: string,
	maxLevel: number,
	baseCost: number,
	growth: number,
	color: Color3,
}

export type Boost = {
	id: string,
	name: string,
	desc: string,
	price: number,
	duration: number,
	icon: string,
	color: Color3,
}

local Config = {}

-- WORLD ------------------------------------------------------------------
Config.STUDS_PER_METER = 4 -- 1 m of throw distance = 4 studs in the world
Config.SHORE_Z = 0 -- shoreline (distance 0 m). The sea extends toward +Z
Config.WATER_LEVEL = 0
Config.LANE_HALF_WIDTH = 20 -- landing X is clamped inside this (narrow, long sea channel)
Config.WATER_HALF_WIDTH = 32
Config.MAX_DISTANCE_M = 990 -- hard cap (end of the map, end of the last cosmic zone)
Config.MAX_PLAYERS = 5
-- BASES -------------------------------------------------------------------
-- The shore is a raised grass plateau (GROUND_Y) above the water: you throw from up high.
-- Layout front -> back: cliff edge (z -8) | shared walkway | 5 fenced bases | plaza with booths | back wall.
Config.GROUND_Y = 8 -- top of the shore grass (water is at 0)
Config.CLIFF_EDGE_Z = -8 -- front edge of the plateau (cliff down to the beach)
Config.BASE_FRONT_Z = -34 -- front fence of every base (walkway is between this and the cliff edge)
Config.BASE_HALF_WIDTH = 9
Config.BASE_BACK_Z_BY_LEVEL = { -52, -62, -72 } -- fence grows backwards with each base upgrade
Config.THROW_BOX_SIZE = Vector3.new(12, 1, 8) -- the ONE shared 1x2 throw box (Workspace.Map.ThrowSpot)
Config.THROW_BOX_POS = Vector3.new(0, 8, -6) -- middle of the map, on the grass / water line (a little pier)
Config.PLAY_BARRIER_Z = -8.5 -- invisible wall: players stay behind the cliff edge
Config.SHORE_HALF_WIDTH = 80
Config.SHORE_BACK_Z = -96 -- straight back wall
Config.SELL_BOOTH_POS = Vector3.new(-30, 8, -84)
Config.SHOP_BOOTH_POS = Vector3.new(30, 8, -84)
Config.LEADERBOARD_POS = Vector3.new(0, 8, -93)
Config.BASES = {
	{ x = -64 },
	{ x = -32 },
	{ x = 0 },
	{ x = 32 },
	{ x = 64 },
}
-- fish slots (green pads) inside a base: 2 columns, rows going back. Rows unlock with base level.
Config.SLOT_COLUMNS_X = { -5, 5 }
Config.SLOT_ROWS_Z = { -39, -44, -49, -54, -59, -64, -69 }
Config.SLOT_ROWS_BY_LEVEL = { 3, 5, 7 } -- level 1: 6 slots, level 2: 10 slots, level 3: 14 slots
Config.BASE_UPGRADE_PRICES = { 7500, 85000 } -- price to reach level 2, level 3
function Config.slotCount(level: number): number
	return Config.SLOT_ROWS_BY_LEVEL[math.clamp(level, 1, #Config.SLOT_ROWS_BY_LEVEL)] * #Config.SLOT_COLUMNS_X
end

-- SPAWN AREA SIZE ---------------------------------------------------------------
-- The numbers above describe the map as it is built in Studio. At server start
-- ServerScriptService.MapLayout stretches the whole spawn plateau (everything behind the cliff
-- edge) by these factors: bases move further apart and get wider / deeper, the walkway, plaza,
-- booths, leaderboard and walls move out with them. Slot pads, signs, statues and other props keep
-- their size, so every base has the SAME number of slots, just with much more room between them.
-- ENABLED = false -> the map stays exactly as built in Studio.
Config.SPAWN_LAYOUT = {
	ENABLED = true,
	SCALE_X = 1.6, -- sideways (base spacing, base width, plateau width)
	SCALE_Z = 1.5, -- depth (walkway, base depth, plaza), measured back from the cliff edge
	ANCHOR_Z = Config.CLIFF_EDGE_Z, -- this line stays put (the cliff / throw area don't move)
}

-- where a point of the Studio-built spawn area ends up after MapLayout has stretched it
function Config.spawnPoint(p: Vector3): Vector3
	local L = Config.SPAWN_LAYOUT
	if not L.ENABLED then
		return p
	end
	local z = if p.Z < L.ANCHOR_Z then L.ANCHOR_Z + (p.Z - L.ANCHOR_Z) * L.SCALE_Z else p.Z
	return Vector3.new(p.X * L.SCALE_X, p.Y, z)
end

Config.SPOTS = {}
for i, b in Config.BASES do
	Config.SPOTS[i] = Config.spawnPoint(Vector3.new(b.x, Config.GROUND_Y, -37))
end

-- BAG (fish you carry until you sell them or put them in your base) ----------------
Config.BAG_SIZES = { 3, 5, 10, 15, 20, 30 } -- level 1 = 3 (start)
Config.BAG_PRICES = { 0, 150, 1200, 6000, 22000, 80000 }
Config.BAG_PASS_SIZE = 50 -- "Huge Bag" gamepass

-- STEALING (needs the Fish Thief gamepass) -----------------------------------------
Config.STEAL_HOLD_TIME = 3 -- seconds to hold the prompt
Config.STEAL_COOLDOWN = 120 -- seconds between steals per thief
Config.STEAL_MAX_DISTANCE = 14

-- RAIN EVENT ---------------------------------------------------------------------
Config.EVENT_MIN_GAP = 300 -- next event starts 5..15 min after the last one
Config.EVENT_MAX_GAP = 900
Config.EVENT_DURATION = 150
Config.EVENT_LUCK = 1.5 -- luck multiplier while it rains
Config.EVENT_NAME = "Lucky Rain"

-- GLOBAL LEADERBOARD -------------------------------------------------------------
Config.LEADERBOARD_STORE = "FishToss_TotalEarned_v1" -- OrderedDataStore (key = tostring(UserId))
Config.LEADERBOARD_REFRESH = 90
Config.LEADERBOARD_SIZE = 10

-- CHECKER STYLE (all colors of the pattern work) ----------------------------
-- several shades per material so the checker looks lively; PLAIN_* are used by Low Graphics mode
Config.PALETTE = {
	grass = { Color3.fromRGB(126, 222, 64), Color3.fromRGB(98, 196, 52), Color3.fromRGB(146, 230, 80), Color3.fromRGB(84, 178, 58) },
	dirt = { Color3.fromRGB(182, 124, 72), Color3.fromRGB(146, 88, 44), Color3.fromRGB(196, 140, 84), Color3.fromRGB(126, 76, 40) },
	stone = { Color3.fromRGB(150, 156, 170), Color3.fromRGB(118, 124, 140), Color3.fromRGB(168, 172, 184), Color3.fromRGB(102, 108, 124) },
	sand = { Color3.fromRGB(250, 228, 160), Color3.fromRGB(236, 206, 132), Color3.fromRGB(246, 218, 150) },
}
Config.PLAIN = {
	grass = Color3.fromRGB(110, 205, 60),
	dirt = Color3.fromRGB(160, 106, 58),
	stone = Color3.fromRGB(135, 140, 155),
	sand = Color3.fromRGB(242, 218, 148),
	platform = Color3.fromRGB(255, 190, 60),
}
Config.COLORS = {
	grassA = Color3.fromRGB(120, 220, 60), -- bright lime
	grassB = Color3.fromRGB(90, 190, 50), -- slightly darker green
	slotPad = Color3.fromRGB(90, 225, 110), -- green fish slot pads
	slotPadLocked = Color3.fromRGB(150, 160, 150),
	gateGold = Color3.fromRGB(255, 200, 60), -- locked-zone golden walls underwater
	dirtA = Color3.fromRGB(176, 120, 70), -- lighter brown
	dirtB = Color3.fromRGB(140, 82, 40), -- darker, more saturated brown
	sandA = Color3.fromRGB(250, 228, 160),
	sandB = Color3.fromRGB(235, 205, 130),
	platformA = Color3.fromRGB(255, 170, 40), -- orange
	platformB = Color3.fromRGB(255, 215, 70), -- yellow
	fenceWood = Color3.fromRGB(170, 110, 60),
	fenceWoodDark = Color3.fromRGB(130, 82, 45),
	leafA = Color3.fromRGB(80, 200, 70),
	leafB = Color3.fromRGB(60, 170, 55),
	trunk = Color3.fromRGB(130, 85, 45),
}
Config.WALL_CUBE = 4 -- cube size of the checkered cliff faces
Config.GROUND_TILE = 8 -- tile size on big flat ground
Config.PLOT_TILE = 4 -- tile size inside bases

-- OLD TAP METER (kept for reference; throws now use hold-to-charge, see Config.chargeAt) ---
-- The meter swings 0 -> 1 -> 0 using server time, so client and server agree on its value.
Config.METER_PERIOD = 2.0 -- seconds for a full up-and-down swing
Config.TAP_TIME_TOLERANCE = 0.35 -- max age (s) of the tap timestamp the server accepts
function Config.meterAt(serverTime: number): number
	local p = (serverTime % Config.METER_PERIOD) / Config.METER_PERIOD
	local tri = if p < 0.5 then p * 2 else (1 - p) * 2
	return math.clamp(tri, 0, 1)
end

-- GAMEPASSES -------------------------------------------------------------------
-- !!! PASTE YOUR REAL GAMEPASS IDS HERE (Creator Dashboard > your game > Monetization > Passes).
-- 0 = not set up yet: the shop shows the item but buying is disabled.
Config.GAMEPASSES = {
	{ key = "Money2x", id = 0, name = "2x Money", desc = "Double sell money + income", price = 199, icon = "💰", color = Color3.fromRGB(255, 200, 40) },
	{ key = "Power2x", id = 0, name = "2x Throw Power", desc = "Throw 40% farther, always", price = 249, icon = "💪", color = Color3.fromRGB(255, 90, 70) },
	{ key = "LuckyFish", id = 0, name = "Lucky Fish", desc = "2x luck for rare fish", price = 299, icon = "🍀", color = Color3.fromRGB(90, 220, 110) },
	{ key = "AutoThrow", id = 0, name = "Auto Throw", desc = "Throws for you at max power", price = 149, icon = "🤖", color = Color3.fromRGB(80, 170, 255) },
	{ key = "VIP", id = 0, name = "VIP", desc = "Golden name tag + golden base statue", price = 399, icon = "👑", color = Color3.fromRGB(255, 215, 0) },
	{ key = "Bag50", id = 0, name = "Huge Bag", desc = "Carry 50 fish at once!", price = 229, icon = "🎒", color = Color3.fromRGB(60, 200, 230) },
	{ key = "StealFish", id = 0, name = "Fish Thief", desc = "Sneak into bases & steal fish", price = 349, icon = "🦹", color = Color3.fromRGB(150, 90, 230) },
}
Config.GAMEPASS_BY_KEY = {}
for _, g in Config.GAMEPASSES do
	Config.GAMEPASS_BY_KEY[g.key] = g
end
Config.GP_MONEY_MULT = 2
Config.GP_POWER_MULT = 1.4
Config.GP_LUCKY_RARE_MULT = 2 -- weight multiplier for Rare and above
Config.AUTO_THROW_POWER = 0.97

-- THROW ------------------------------------------------------------------
-- HOLD TO CHARGE: the bar fills while you hold, bounces at the top, and you release to throw.
-- Power is a function of how long you held, measured in server time on both sides.
Config.CHARGE_TIME = 1.1 -- seconds for the meter to go bottom -> top (then it bounces)
Config.MIN_CHARGE_TIME = 0.12
Config.MAX_CHARGE_HOLD = 12 -- holding longer than this cancels the charge
Config.CHARGE_TIME_TOLERANCE = 0.4 -- max age (s) of a press/release timestamp the server accepts
Config.THROW_COOLDOWN = 0.6 -- seconds between throws on top of the throw sequence itself
function Config.chargeAt(holdSeconds: number): number
	local leg = math.max(0, holdSeconds) / Config.CHARGE_TIME
	local p = leg % 2
	local tri = if p <= 1 then p else 2 - p
	return math.clamp(tri, 0, 1)
end
Config.MIN_POWER = 0.08
Config.BASE_MAX_DISTANCE_M = 20 -- max throw at Throw Power level 0
Config.DISTANCE_PER_POWER_LEVEL_M = 10
Config.BASE_SPREAD = 0.14 -- +/- fraction of distance at Aim Control 0
Config.SPREAD_REDUCTION_PER_LEVEL = 0.085
Config.BASE_SINK_SPEED = 10 -- studs/s
Config.SINK_SPEED_PER_LEVEL = 3.5
Config.SINK_TIME_CAP = 6
Config.ARRIVE_DELAY_MIN = 1.2
Config.ARRIVE_DELAY_MAX = 3.2
Config.CATCH_LUCK_DELAY_REDUCTION = 0.055 -- per level
Config.CATCH_LUCK_CHANCE_PER_LEVEL = 0.025
Config.CATCH_LUCK_RARE_PER_LEVEL = 0.06 -- +6% fish luck per Catch Luck level
Config.MONEY_BOOST_PER_LEVEL = 0.15
Config.LUCKY_FOOD_PER_LEVEL = 0.35 -- rare food weight multiplier per level
Config.DISTANCE_MONEY_BONUS_PER_M = 0.005 -- +0.5% sell value per meter thrown
Config.ARRIVE_ANIM_TIME = 0.9
Config.CATCH_ANIM_TIME = 1.3
Config.MISS_TAIL_TIME = 1.0

-- flight time grows with distance so long throws feel long
function Config.flightTime(distanceM: number): number
	return 0.85 + math.sqrt(distanceM) * 0.22
end

-- arc apex height (studs) for a throw of the given distance
function Config.arcHeight(distanceM: number): number
	return 6 + distanceM * 0.55
end

-- ZONES -------------------------------------------------------------------
-- Zone starts: 0, 20, 40, 60 (early zones come fast), then 85, 115, 150, then one every 20 m
-- up to zone 48 at 970 m. Zones 18-48 are generated below from four biomes.
-- luck = how much the zone multiplies your chance at rare fish
Config.ZONE_LUCK = { 1, 1.6, 2.5, 4, 6, 9, 14, 18, 23, 29, 36, 44, 53, 63, 75, 88, 100 }
Config.ZONES = {
	{ index = 1, name = "Sunny Shallows", startM = 0, depth = 8, mult = 1, catchChance = 0.95, ambientFish = 4,
		waterColor = Color3.fromRGB(170, 240, 255), brightness = 0.05, saturation = 0.15, particleRate = 0,
		accent = Color3.fromRGB(255, 220, 120), floorMaterial = Enum.Material.Sand, floorColor = Color3.fromRGB(246, 221, 150) },
	{ index = 2, name = "Seagrass Meadow", startM = 20, depth = 10, mult = 1.3, catchChance = 0.92, ambientFish = 6,
		waterColor = Color3.fromRGB(150, 255, 215), brightness = 0.07, saturation = 0.25, particleRate = 2,
		accent = Color3.fromRGB(120, 230, 110), floorMaterial = Enum.Material.Ground, floorColor = Color3.fromRGB(214, 200, 130) },
	{ index = 3, name = "Glowleaf Garden", startM = 40, depth = 12, mult = 1.7, catchChance = 0.9, ambientFish = 7,
		waterColor = Color3.fromRGB(150, 230, 255), brightness = 0.05, saturation = 0.35, particleRate = 5,
		accent = Color3.fromRGB(90, 255, 200), floorMaterial = Enum.Material.Mud, floorColor = Color3.fromRGB(110, 160, 120) },
	{ index = 4, name = "Rainbow Reef", startM = 60, depth = 14, mult = 2.2, catchChance = 0.88, ambientFish = 9,
		waterColor = Color3.fromRGB(190, 210, 255), brightness = 0.06, saturation = 0.5, particleRate = 8,
		accent = Color3.fromRGB(255, 120, 200), floorMaterial = Enum.Material.Limestone, floorColor = Color3.fromRGB(255, 190, 200) },
	{ index = 5, name = "Twilight Trench", startM = 85, depth = 16, mult = 2.8, catchChance = 0.86, ambientFish = 10,
		waterColor = Color3.fromRGB(150, 150, 255), brightness = 0.02, saturation = 0.55, particleRate = 12,
		accent = Color3.fromRGB(160, 120, 255), floorMaterial = Enum.Material.Basalt, floorColor = Color3.fromRGB(90, 70, 150) },
	{ index = 6, name = "Abyssal Lights", startM = 115, depth = 18, mult = 3.5, catchChance = 0.84, ambientFish = 11,
		waterColor = Color3.fromRGB(110, 140, 255), brightness = 0.04, saturation = 0.65, particleRate = 16,
		accent = Color3.fromRGB(60, 220, 255), floorMaterial = Enum.Material.Slate, floorColor = Color3.fromRGB(40, 60, 120) },
	{ index = 7, name = "Mythic Rift", startM = 150, depth = 20, mult = 4.5, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(220, 130, 255), brightness = 0.08, saturation = 0.8, particleRate = 22,
		accent = Color3.fromRGB(255, 90, 255), floorMaterial = Enum.Material.CrackedLava, floorColor = Color3.fromRGB(120, 40, 160) },
	-- NEON STAGES (8-17): glowing trees, neon colors, best luck in the game
	{ index = 8, name = "Glowstick Grotto", startM = 170, depth = 22, mult = 5, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(120, 255, 200), brightness = 0.1, saturation = 0.9, particleRate = 26,
		accent = Color3.fromRGB(60, 255, 170), floorMaterial = Enum.Material.Rock, floorColor = Color3.fromRGB(30, 60, 70), neon = true },
	{ index = 9, name = "Neon Kelp Forest", startM = 190, depth = 24, mult = 5.5, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(150, 255, 140), brightness = 0.1, saturation = 0.9, particleRate = 26,
		accent = Color3.fromRGB(120, 255, 60), floorMaterial = Enum.Material.Asphalt, floorColor = Color3.fromRGB(25, 55, 40), neon = true },
	{ index = 10, name = "Electric Lagoon", startM = 210, depth = 26, mult = 6, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(120, 210, 255), brightness = 0.1, saturation = 0.9, particleRate = 26,
		accent = Color3.fromRGB(40, 230, 255), floorMaterial = Enum.Material.Pavement, floorColor = Color3.fromRGB(20, 40, 80), neon = true },
	{ index = 11, name = "Laser Lights", startM = 230, depth = 28, mult = 6.6, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(255, 150, 210), brightness = 0.1, saturation = 0.9, particleRate = 26,
		accent = Color3.fromRGB(255, 60, 140), floorMaterial = Enum.Material.Cobblestone, floorColor = Color3.fromRGB(60, 20, 60), neon = true },
	{ index = 12, name = "Candy Glow Caves", startM = 250, depth = 30, mult = 7.2, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(255, 170, 240), brightness = 0.1, saturation = 0.9, particleRate = 26,
		accent = Color3.fromRGB(255, 120, 255), floorMaterial = Enum.Material.Salt, floorColor = Color3.fromRGB(70, 30, 90), neon = true },
	{ index = 13, name = "Plasma Plains", startM = 270, depth = 32, mult = 7.9, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(190, 150, 255), brightness = 0.1, saturation = 0.9, particleRate = 26,
		accent = Color3.fromRGB(180, 80, 255), floorMaterial = Enum.Material.Glacier, floorColor = Color3.fromRGB(45, 25, 100), neon = true },
	{ index = 14, name = "Starlight Shelf", startM = 290, depth = 34, mult = 8.6, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(170, 190, 255), brightness = 0.1, saturation = 0.9, particleRate = 26,
		accent = Color3.fromRGB(255, 250, 140), floorMaterial = Enum.Material.Concrete, floorColor = Color3.fromRGB(25, 25, 70), neon = true },
	{ index = 15, name = "Aurora Abyss", startM = 310, depth = 36, mult = 9.4, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(140, 255, 230), brightness = 0.1, saturation = 0.9, particleRate = 26,
		accent = Color3.fromRGB(120, 255, 200), floorMaterial = Enum.Material.Ice, floorColor = Color3.fromRGB(15, 50, 70), neon = true },
	{ index = 16, name = "Hyper Prism Hollow", startM = 330, depth = 38, mult = 10.2, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(255, 170, 255), brightness = 0.1, saturation = 0.9, particleRate = 26,
		accent = Color3.fromRGB(255, 255, 90), floorMaterial = Enum.Material.Sandstone, floorColor = Color3.fromRGB(50, 20, 80), neon = true },
	{ index = 17, name = "Neon Heart of the Sea", startM = 350, depth = 40, mult = 11, catchChance = 0.82, ambientFish = 12,
		waterColor = Color3.fromRGB(255, 140, 210), brightness = 0.1, saturation = 0.9, particleRate = 26,
		accent = Color3.fromRGB(255, 60, 120), floorMaterial = Enum.Material.Snow, floorColor = Color3.fromRGB(70, 10, 50), neon = true },
} :: { Zone }
-- ZONES 18-48: four biomes after the neon stages. Each biome has its own seabed material
-- (a default terrain material no earlier zone uses, tinted with SetMaterialColor) and a list of
-- names; colours shift a little from zone to zone inside a biome.
Config.BIOMES = {
	{ name = "Frozen", floorMaterial = Enum.Material.LeafyGrass, floorColor = Color3.fromRGB(196, 226, 245),
		water = { Color3.fromRGB(170, 225, 255), Color3.fromRGB(205, 240, 255) }, accent = { Color3.fromRGB(150, 230, 255), Color3.fromRGB(235, 250, 255) },
		decor = { 2, 3, 15 }, rockColor = Color3.fromRGB(205, 230, 250), crystalColor = Color3.fromRGB(140, 220, 255),
		names = { "Frosty Shoals", "Icicle Arches", "Snowglobe Bay", "Glacier Gardens", "Polar Lights", "Frozen Shipwreck", "Crystal Floe", "Blizzard Basin" } },
	{ name = "Volcanic", floorMaterial = Enum.Material.Brick, floorColor = Color3.fromRGB(70, 34, 30),
		water = { Color3.fromRGB(255, 170, 120), Color3.fromRGB(255, 120, 90) }, accent = { Color3.fromRGB(255, 140, 40), Color3.fromRGB(255, 70, 40) },
		decor = { 5, 7, 11 }, rockColor = Color3.fromRGB(60, 40, 40), crystalColor = Color3.fromRGB(255, 120, 30),
		names = { "Ember Reef", "Magma Vents", "Obsidian Rift", "Cinder Kelp", "Lava Lamp Lagoon", "Sulfur Springs", "Dragon's Hearth", "Molten Core" } },
	{ name = "Ruins", floorMaterial = Enum.Material.Grass, floorColor = Color3.fromRGB(196, 168, 104),
		water = { Color3.fromRGB(150, 235, 200), Color3.fromRGB(200, 230, 150) }, accent = { Color3.fromRGB(255, 215, 90), Color3.fromRGB(120, 230, 160) },
		decor = { 4, 6, 9 }, rockColor = Color3.fromRGB(190, 170, 130), crystalColor = Color3.fromRGB(255, 210, 70),
		names = { "Sunken Temple", "Jade Ruins", "Golden Pyramid", "Lost Library", "Pirate Cove", "Treasure Trench", "Clockwork Depths", "Kraken Bones" } },
	{ name = "Cosmic", floorMaterial = Enum.Material.WoodPlanks, floorColor = Color3.fromRGB(26, 20, 60),
		water = { Color3.fromRGB(160, 140, 255), Color3.fromRGB(110, 170, 255) }, accent = { Color3.fromRGB(200, 150, 255), Color3.fromRGB(120, 255, 240) },
		decor = { 12, 14, 16 }, rockColor = Color3.fromRGB(40, 30, 80), crystalColor = Color3.fromRGB(190, 120, 255),
		names = { "Starfall Sea", "Nebula Drift", "Moonbeam Basin", "Comet Trail", "Galaxy Gulf", "Black Hole Bay", "Edge of the Universe" } },
}
do
	local k = #Config.ZONES
	for b, biome in Config.BIOMES do
		local count = #biome.names
		for j, name in biome.names do
			k += 1
			local t = (j - 1) / math.max(1, count - 1)
			table.insert(Config.ZONES, {
				index = k,
				name = name,
				biome = b,
				startM = 150 + 20 * (k - 7),
				depth = 42 + math.floor((k - 18) * 0.6),
				mult = math.floor(11 * 1.07 ^ (k - 17) * 10 + 0.5) / 10,
				catchChance = 0.82,
				ambientFish = 12,
				waterColor = biome.water[1]:Lerp(biome.water[2], t),
				brightness = if biome.name == "Cosmic" then 0.04 else 0.08,
				saturation = 0.8,
				particleRate = 22,
				accent = biome.accent[1]:Lerp(biome.accent[2], t),
				floorMaterial = biome.floorMaterial,
				floorColor = biome.floorColor,
				neon = biome.name == "Cosmic" or biome.name == "Volcanic",
			} :: any)
			Config.ZONE_LUCK[k] = math.floor(100 * 1.08 ^ (k - 17))
		end
	end
end
Config.END_DEPTH = 61 -- the sea only gets a little deeper further out
Config.FINE_CHECKER_TEXTURE = "rbxassetid://75756099806278" -- 4x4 white/grey checker on every block (MaterialService.FineChecker)
Config.FINE_CHECKER_STUDS = 4 -- one texture tile per 4-stud block = 1-stud squares
Config.DEEP_STONE_COLOR = Color3.fromRGB(14, 18, 40) -- underwater stone fades to this with depth
Config.DEEP_STONE_MAX = 0.82 -- how dark the deepest stone gets (0..1)
Config.DEEP_STONE_RANGE = 44 -- studs below the surface where max darkness is reached

function Config.zoneIndexAt(distanceM: number): number
	local idx = 1
	for i, z in Config.ZONES do
		if distanceM >= z.startM then
			idx = i
		end
	end
	return idx
end

-- Seabed depth (studs) at a distance: flat-ish inside a zone, then a clear ledge
-- drop in the last 25% of the zone so boundaries are easy to see.
function Config.floorDepthAt(distanceM: number): number
	local zones = Config.ZONES
	local i = Config.zoneIndexAt(distanceM)
	local z = zones[i]
	local nextStart = if zones[i + 1] then zones[i + 1].startM else Config.MAX_DISTANCE_M + 10
	local nextDepth = if zones[i + 1] then zones[i + 1].depth else Config.END_DEPTH
	local span = nextStart - z.startM
	local t = math.clamp((distanceM - z.startM) / span, 0, 1)
	-- 25% of the drop happens gently over the first 75% of the zone, the other 75% is a ledge
	local gentle = 0.25 * math.min(t, 0.75) / 0.75
	local ledge = 0
	if t > 0.75 then
		local u = (t - 0.75) / 0.25
		ledge = u * u * (3 - 2 * u) * 0.75
	end
	local depth = z.depth + (nextDepth - z.depth) * (gentle + ledge)
	-- near the shore ramp up from the beach
	if distanceM < 4 then
		depth = math.max(2, depth * (distanceM / 4))
	end
	return depth
end

-- Y of the seabed surface at a distance, matching how the terrain was built (4-stud voxels)
function Config.seabedY(distanceM: number): number
	local z = distanceM * Config.STUDS_PER_METER
	local stripM = (math.floor(z / 4) * 4 + 2) / Config.STUDS_PER_METER
	local d = Config.floorDepthAt(stripM)
	return -math.max(4, math.floor(d / 4 + 0.5) * 4)
end

-- RARITY -----------------------------------------------------------------
-- Tier odds, colors, gold/rainbow chances and cutscene timing live in Shared.Rarity.
local Rarity = require(script.Parent.Rarity)
Config.RARITIES = {} :: { [string]: { order: number, color: Color3 } }
for _, t in Rarity.TIERS do
	Config.RARITIES[t.name] = { order = t.order, color = t.color }
end
-- catches at or above this rarity order get the big special catch animation
Config.SPECIAL_CATCH_ORDER = 4

-- FISH -------------------------------------------------------------------
local function c(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

Config.FISH = {
	-- chance = weight of the fish INSIDE its rarity tier (weight 1/chance). The tier itself is rolled with
	-- the odds in Shared.Rarity; zone luck, rain and passes multiply the chance of Rare and better.
	-- COMMON
	{ id = "PebbleGuppy", name = "Pebble Guppy", rarity = "Common", chance = 2, minZone = 1, maxZone = 3, value = 3, income = 0.1,
		size = 0.8, shape = "fish", breed = "minnow", body = c(120, 170, 220), fin = c(255, 230, 90), glow = false, sparkle = false, starter = true },
	{ id = "SunnyMinnow", name = "Sunny Minnow", rarity = "Common", chance = 3, minZone = 1, maxZone = 3, value = 4, income = 0.2,
		size = 0.75, shape = "fish", breed = "minnow", body = c(255, 210, 60), fin = c(255, 140, 40), glow = false, sparkle = false, starter = true },
	{ id = "BubbleGoby", name = "Bubble Goby", rarity = "Common", chance = 3, minZone = 1, maxZone = 4, value = 5, income = 0.2,
		size = 0.85, shape = "fish", breed = "round", pattern = "spots", body = c(255, 160, 200), fin = c(255, 255, 255), glow = false, sparkle = false, starter = true },
	{ id = "PuddlePerch", name = "Puddle Perch", rarity = "Common", chance = 4, minZone = 1, maxZone = 4, value = 6, income = 0.2,
		size = 0.9, shape = "fish", breed = "bass", pattern = "bands", body = c(110, 210, 90), fin = c(200, 255, 120), stripe = c(60, 140, 50), glow = false, sparkle = false, starter = true },
	{ id = "SandySnapper", name = "Sandy Snapper", rarity = "Common", chance = 2, minZone = 3, maxZone = 5, value = 9, income = 0.4,
		size = 0.95, shape = "fish", breed = "bass", body = c(236, 196, 130), fin = c(200, 140, 80), glow = false, sparkle = false, starter = false },
	{ id = "MossyCarp", name = "Mossy Carp", rarity = "Common", chance = 3, minZone = 4, maxZone = 17, value = 14, income = 0.6,
		size = 1.05, shape = "fish", breed = "carp", body = c(90, 150, 80), fin = c(170, 210, 110), stripe = c(60, 110, 60), glow = false, sparkle = false, starter = false },
	{ id = "InkyTetra", name = "Inky Tetra", rarity = "Common", chance = 2, minZone = 5, maxZone = 17, value = 22, income = 0.8,
		size = 0.85, shape = "fish", breed = "minnow", body = c(60, 60, 110), fin = c(90, 200, 255), stripe = c(120, 240, 255), glow = true, sparkle = false, starter = false },
	-- new blocky breeds (Shared.Models BREEDS)
	{ id = "BrookTrout", name = "Brook Trout", rarity = "Common", chance = 2, minZone = 1, maxZone = 5, value = 7, income = 0.3,
		size = 0.95, shape = "fish", breed = "trout", body = c(140, 175, 85), fin = c(160, 190, 95), stripe = c(222, 112, 100), belly = c(238, 228, 196), spot = c(40, 48, 32), glow = false, sparkle = false, starter = true },
	{ id = "MudCatfish", name = "Mud Catfish", rarity = "Common", chance = 3, minZone = 3, maxZone = 17, value = 16, income = 0.7,
		size = 1.0, shape = "fish", breed = "catfish", body = c(120, 100, 80), fin = c(95, 78, 62), belly = c(220, 205, 175), spot = c(70, 55, 45), glow = false, sparkle = false, starter = false },
	-- UNCOMMON
	{ id = "BlueDarter", name = "Blue Darter", rarity = "Uncommon", chance = 8, minZone = 1, maxZone = 5, value = 15, income = 0.6,
		size = 0.9, shape = "fish", breed = "minnow", body = c(40, 120, 255), fin = c(120, 220, 255), glow = false, sparkle = false, starter = false },
	{ id = "ClownBuddy", name = "Clown Buddy", rarity = "Uncommon", chance = 10, minZone = 2, maxZone = 6, value = 24, income = 1,
		size = 1.0, shape = "fish", breed = "round", body = c(255, 120, 20), fin = c(255, 255, 255), stripe = c(255, 255, 255), glow = false, sparkle = false, starter = false },
	{ id = "BananaTang", name = "Banana Tang", rarity = "Uncommon", chance = 12, minZone = 2, maxZone = 17, value = 30, income = 1.2,
		size = 1.0, shape = "fish", breed = "tang", pattern = "stripe", body = c(255, 235, 50), fin = c(255, 200, 30), glow = false, sparkle = false, starter = false },
	{ id = "StripeyBass", name = "Stripey Bass", rarity = "Uncommon", chance = 15, minZone = 3, maxZone = 17, value = 40, income = 1.6,
		size = 1.1, shape = "fish", breed = "bass", pattern = "bands", body = c(170, 200, 230), fin = c(90, 120, 160), stripe = c(60, 80, 120), glow = false, sparkle = false, starter = false },
	{ id = "SilverSalmon", name = "Silver Salmon", rarity = "Uncommon", chance = 10, minZone = 2, maxZone = 17, value = 34, income = 1.4,
		size = 1.15, shape = "fish", breed = "salmon", body = c(120, 150, 180), fin = c(100, 125, 150), stripe = c(240, 140, 150), belly = c(235, 240, 245), spot = c(45, 60, 80), glow = false, sparkle = false, starter = false },
	{ id = "LavaPerch", name = "Lava Perch", rarity = "Uncommon", chance = 14, minZone = 3, maxZone = 17, value = 38, income = 1.5,
		size = 1.0, shape = "fish", breed = "bass", pattern = "bands", body = c(255, 110, 40), fin = c(255, 210, 60), stripe = c(120, 30, 20), glow = false, sparkle = false, starter = false },
	-- RARE
	{ id = "PuffyPuffer", name = "Puffy Puffer", rarity = "Rare", chance = 60, minZone = 2, maxZone = 17, value = 80, income = 3.2,
		size = 1.2, shape = "puffer", body = c(250, 230, 120), fin = c(255, 170, 60), glow = false, sparkle = false, starter = false },
	{ id = "GlowJelly", name = "Glow Jelly", rarity = "Rare", chance = 90, minZone = 3, maxZone = 17, value = 120, income = 4.8,
		size = 1.2, shape = "jelly", body = c(130, 255, 240), fin = c(255, 140, 255), glow = true, sparkle = false, starter = false },
	{ id = "BerryBlowfish", name = "Berry Blowfish", rarity = "Rare", chance = 120, minZone = 3, maxZone = 17, value = 150, income = 6,
		size = 1.2, shape = "puffer", body = c(200, 60, 150), fin = c(255, 140, 210), glow = false, sparkle = false, starter = false },
	{ id = "SpottedPike", name = "Spotted Pike", rarity = "Rare", chance = 80, minZone = 3, maxZone = 17, value = 130, income = 5.2,
		size = 1.2, shape = "fish", breed = "pike", body = c(95, 140, 70), fin = c(150, 120, 60), belly = c(230, 230, 190), spot = c(225, 230, 170), glow = false, sparkle = false, starter = false },
	{ id = "RubyTrout", name = "Ruby Trout", rarity = "Rare", chance = 100, minZone = 4, maxZone = 17, value = 160, income = 6.4,
		size = 1.25, shape = "fish", breed = "trout", body = c(150, 60, 90), fin = c(220, 120, 160), stripe = c(255, 160, 200), spot = c(60, 20, 40), glow = false, sparkle = false, starter = false },
	{ id = "TigerKoi", name = "Tiger Koi", rarity = "Rare", chance = 140, minZone = 4, maxZone = 17, value = 190, income = 7.6,
		size = 1.3, shape = "fish", breed = "koi", body = c(250, 248, 240), fin = c(255, 230, 220), stripe = c(240, 90, 30), glow = false, sparkle = false, starter = false },
	-- EPIC
	{ id = "RainbowAngel", name = "Rainbow Angel", rarity = "Epic", chance = 250, minZone = 3, maxZone = 17, value = 400, income = 14,
		size = 1.3, shape = "fish", breed = "tang", body = c(255, 90, 180), fin = c(90, 200, 255), stripe = c(255, 240, 80), glow = false, sparkle = true, starter = false },
	{ id = "LanternLurker", name = "Lantern Lurker", rarity = "Epic", chance = 400, minZone = 4, maxZone = 17, value = 650, income = 22,
		size = 1.5, shape = "angler", body = c(70, 50, 130), fin = c(150, 110, 255), glow = true, sparkle = true, starter = false },
	{ id = "CottonCandyJelly", name = "Cotton Candy Jelly", rarity = "Epic", chance = 600, minZone = 4, maxZone = 17, value = 900, income = 30,
		size = 1.4, shape = "jelly", body = c(255, 180, 230), fin = c(170, 220, 255), glow = true, sparkle = true, starter = false },
	{ id = "KingSalmon", name = "King Salmon", rarity = "Epic", chance = 500, minZone = 5, maxZone = 17, value = 1100, income = 36,
		size = 1.7, shape = "fish", breed = "salmon", body = c(70, 90, 130), fin = c(200, 80, 90), stripe = c(255, 120, 120), belly = c(250, 220, 210), spot = c(25, 30, 50), glow = false, sparkle = true, starter = false },
	-- LEGENDARY
	{ id = "GoldenFin", name = "Golden Fin", rarity = "Legendary", chance = 2500, minZone = 4, maxZone = 17, value = 3000, income = 88,
		size = 1.5, shape = "fish", breed = "koi", pattern = "stripe", body = c(255, 205, 40), fin = c(255, 250, 190), glow = true, sparkle = true, starter = false },
	{ id = "FrostFang", name = "Frost Fang", rarity = "Legendary", chance = 5000, minZone = 5, maxZone = 17, value = 6000, income = 168,
		size = 2.0, shape = "shark", body = c(170, 230, 255), fin = c(255, 255, 255), glow = true, sparkle = true, starter = false },
	{ id = "SunsetKoi", name = "Sunset Koi", rarity = "Legendary", chance = 8000, minZone = 5, maxZone = 17, value = 9000, income = 240,
		size = 1.6, shape = "fish", breed = "koi", body = c(255, 120, 60), fin = c(255, 220, 120), stripe = c(255, 255, 255), glow = true, sparkle = true, starter = false },
	-- MYTHIC
	{ id = "MegaChomper", name = "Mega Chomper", rarity = "Mythic", chance = 40000, minZone = 5, maxZone = 17, value = 40000, income = 880,
		size = 2.6, shape = "shark", body = c(120, 140, 170), fin = c(230, 240, 255), glow = false, sparkle = true, starter = false },
	{ id = "GalaxyPuffer", name = "Galaxy Puffer", rarity = "Mythic", chance = 90000, minZone = 6, maxZone = 17, value = 80000, income = 1800,
		size = 1.8, shape = "puffer", body = c(70, 40, 140), fin = c(255, 120, 255), glow = true, sparkle = true, starter = false },
	{ id = "PrismLeviathan", name = "Prism Leviathan", rarity = "Mythic", chance = 150000, minZone = 6, maxZone = 17, value = 150000, income = 3200,
		size = 2.8, shape = "shark", body = c(255, 110, 255), fin = c(110, 255, 255), stripe = c(255, 255, 140), glow = true, sparkle = true, starter = false },
	-- SECRET (super rare, but possible!)
	{ id = "RubberDuckKing", name = "Rubber Duck King", rarity = "Secret", chance = 500000, minZone = 1, maxZone = 17, value = 800000, income = 14000,
		size = 1.6, shape = "puffer", body = c(255, 230, 40), fin = c(255, 140, 20), glow = true, sparkle = true, starter = false },
	{ id = "CosmicWhale", name = "Cosmic Whale", rarity = "Secret", chance = 1000000, minZone = 7, maxZone = 17, value = 1500000, income = 24000,
		size = 3.2, shape = "shark", body = c(30, 30, 90), fin = c(120, 220, 255), stripe = c(255, 255, 255), glow = true, sparkle = true, starter = false },
	{ id = "NeonTetra", name = "Neon Tetra", rarity = "Rare", chance = 70, minZone = 8, maxZone = 17, value = 240, income = 8,
		size = 1, shape = "fish", breed = "minnow", body = c(60, 255, 150), fin = c(40, 200, 255), stripe = c(255, 60, 200), glow = true, sparkle = false, starter = false },
	{ id = "LaserEel", name = "Laser Eel", rarity = "Epic", chance = 700, minZone = 9, maxZone = 17, value = 1800, income = 45,
		size = 1.6, shape = "shark", body = c(255, 40, 140), fin = c(255, 240, 80), stripe = c(80, 255, 255), glow = true, sparkle = false, starter = false },
	{ id = "GlowstickJelly", name = "Glowstick Jelly", rarity = "Epic", chance = 900, minZone = 10, maxZone = 17, value = 2600, income = 60,
		size = 1.4, shape = "jelly", body = c(120, 255, 60), fin = c(255, 120, 255), glow = true, sparkle = true, starter = false },
	{ id = "VoltPuffer", name = "Volt Puffer", rarity = "Legendary", chance = 12000, minZone = 12, maxZone = 17, value = 24000, income = 420,
		size = 1.8, shape = "puffer", body = c(60, 220, 255), fin = c(255, 255, 80), glow = true, sparkle = true, starter = false },
	{ id = "NeonDragonfish", name = "Neon Dragonfish", rarity = "Mythic", chance = 250000, minZone = 14, maxZone = 17, value = 350000, income = 5200,
		size = 2.6, shape = "angler", body = c(40, 20, 90), fin = c(255, 60, 220), stripe = c(60, 255, 200), glow = true, sparkle = true, starter = false },
	{ id = "NeonKraken", name = "Neon Kraken", rarity = "Secret", chance = 2000000, minZone = 16, maxZone = 17, value = 4000000, income = 52000,
		size = 3.4, shape = "puffer", body = c(255, 60, 200), fin = c(80, 255, 255), stripe = c(255, 255, 120), glow = true, sparkle = true, starter = false },
} :: { Fish }

-- PLAYER SETTINGS (saved per player; the Settings menu is built from this list) -------------
Config.SETTINGS = {
	{ key = "music", name = "Music", desc = "Background music", default = true },
	{ key = "sfx", name = "Sound effects", desc = "Splashes, coins and button sounds", default = true },
	{ key = "low", name = "Low graphics", desc = "Plain colors, fewer details (phones / slow PCs)", default = false },
	{ key = "tips", name = "Tips", desc = "Helpful tips in the top-left corner", default = true },
	{ key = "event", name = "Rain timer", desc = "Countdown to the next Lucky Rain", default = true },
	{ key = "zone", name = "Zone info", desc = "Zone name at the top of the screen", default = true },
	{ key = "results", name = "Throw results card", desc = "Show the card after every throw", default = true },
	{ key = "cinematic", name = "Catch cutscene", desc = "Feeding frenzy + reveal after a catch (off = skips after 1 s)", default = true },
	{ key = "shake", name = "Camera shake", desc = "Screen shake when the food splashes", default = true },
	{ key = "dailyPopup", name = "Daily reward popup", desc = "Open the daily rewards when you join", default = true },
}

-- DAILY STREAK (7 days, then back to day 1) ----------------------------------------------
-- kind: "money" (amount), "strength" (free Throw Power levels), "fish" (a fish of that rarity)
Config.DAILY_REWARDS = {
	{ kind = "money", amount = 250, label = "$250" },
	{ kind = "strength", amount = 1, label = "+1 Strength" },
	{ kind = "fish", rarity = "Uncommon", label = "Uncommon Fish" },
	{ kind = "money", amount = 2000, label = "$2,000" },
	{ kind = "strength", amount = 2, label = "+2 Strength" },
	{ kind = "fish", rarity = "Epic", label = "Epic Fish" },
	{ kind = "fish", rarity = "Legendary", label = "LEGENDARY Fish" },
}
Config.DAILY_COOLDOWN = 24 * 60 * 60 -- a new day unlocks every 24 hours
Config.DAILY_STREAK_RESET = 48 * 60 * 60 -- miss a whole day (48 h since last claim) -> back to day 1. 0 = never reset

-- HOTBAR ------------------------------------------------------------------------------------
Config.HOTBAR_SLOTS = 10 -- hotbar boxes shown at most; bigger bags open the backpack window

-- TELEPORT BUTTONS (top of the screen) ---------------------------------------------------
Config.WALK_SPEED = 16 -- normal walking speed (restored when leaving the throw box)
Config.TELEPORT_COOLDOWN = 2
Config.TELEPORT_IN_FRONT = 9 -- studs in front of the booth counter where you land

-- TUTORIAL ----------------------------------------------------------------------------------
Config.TUTORIAL_REWARD = 150 -- money for finishing the tutorial

-- HOLD A FISH (flex on friends) ------------------------------------------
-- Longest side of a held fish in studs. Rarer = bigger. Never bigger than a tree.
Config.HOLD_SIZE_BY_RARITY = {
	Common = 2.2,
	Uncommon = 3,
	Rare = 4.5,
	Epic = 6.5,
	Legendary = 9,
	Mythic = 12.5,
	Secret = 16,
} :: { [string]: number }
Config.HOLD_MAX_SIZE = 16 -- about the height of a tree on the map
Config.HOLD_OVERHEAD_FROM = 4 -- fish this big or bigger are lifted above the head

-- fish that reach the old last neon zone (17) keep appearing in every zone after it
for _, f in Config.FISH do
	if f.maxZone == 17 then
		f.maxZone = #Config.ZONES
	end
end

Config.FISH_BY_ID = {} :: { [string]: Fish }
for _, f in Config.FISH do
	Config.FISH_BY_ID[f.id] = f
end

-- FOOD -------------------------------------------------------------------
Config.FOODS = {
	{ id = "Carrot", name = "Carrot", color = c(255, 140, 30), shape = "carrot", distanceMult = 1, catchMod = 0, moneyMult = 1,
		weight = 100, rare = false, price = 0, unlockM = 0, bonusText = "Classic snack" },
	{ id = "Bread", name = "Bread", color = c(230, 180, 110), shape = "bread", distanceMult = 1, catchMod = 0.02, moneyMult = 1.1,
		weight = 85, rare = false, price = 300, unlockM = 8, bonusText = "+10% money" },
	{ id = "Worm", name = "Worm", color = c(255, 130, 170), shape = "worm", distanceMult = 1, catchMod = 0.08, moneyMult = 1,
		weight = 75, rare = false, price = 900, unlockM = 18, bonusText = "+8% catch" },
	{ id = "Corn", name = "Corn", color = c(255, 230, 60), shape = "corn", distanceMult = 1.06, catchMod = 0, moneyMult = 1,
		weight = 65, rare = false, price = 3000, unlockM = 28, bonusText = "+6% distance" },
	{ id = "Cheese", name = "Cheese", color = c(255, 210, 70), shape = "cheese", distanceMult = 1, catchMod = 0.03, moneyMult = 1.25,
		weight = 50, rare = false, price = 10000, unlockM = 42, bonusText = "+25% money" },
	{ id = "ShrimpPellet", name = "Shrimp Pellet", color = c(255, 100, 90), shape = "pellet", distanceMult = 1.04, catchMod = 0.12, moneyMult = 1.1,
		weight = 40, rare = false, price = 30000, unlockM = 60, bonusText = "+12% catch, +4% dist" },
	{ id = "GoldenCarrot", name = "Golden Carrot", color = c(255, 215, 0), shape = "carrot", distanceMult = 1.15, catchMod = 0.1, moneyMult = 2,
		weight = 6, rare = true, price = 100000, unlockM = 80, bonusText = "RARE! +15% dist, 2x money" },
} :: { Food }

Config.FOOD_BY_ID = {} :: { [string]: Food }
for _, f in Config.FOODS do
	Config.FOOD_BY_ID[f.id] = f
end

-- SKILLS -----------------------------------------------------------------
Config.SKILLS = {
	{ id = "ThrowPower", name = "Throw Power", icon = "💪", desc = "+10 m max distance", maxLevel = 97, baseCost = 80, growth = 1.55, color = c(255, 90, 70) },
	{ id = "AimControl", name = "Aim Control", icon = "🎯", desc = "Less random spread", maxLevel = 10, baseCost = 50, growth = 1.7, color = c(80, 180, 255) },
	{ id = "CatchLuck", name = "Catch Luck", icon = "🍀", desc = "+6% rare fish luck", maxLevel = 10, baseCost = 90, growth = 1.8, color = c(90, 220, 100) },
	{ id = "MoneyBoost", name = "Money Boost", icon = "💰", desc = "+15% sell money", maxLevel = 10, baseCost = 120, growth = 1.8, color = c(255, 205, 50) },
	{ id = "DepthDiver", name = "Depth Diver", icon = "🤿", desc = "Food sinks faster", maxLevel = 10, baseCost = 70, growth = 1.7, color = c(60, 120, 255) },
	{ id = "LuckyFood", name = "Lucky Food", icon = "✨", desc = "Rare food more often", maxLevel = 10, baseCost = 90, growth = 1.8, color = c(220, 120, 255) },
} :: { Skill }

Config.SKILL_BY_ID = {} :: { [string]: Skill }
for _, s in Config.SKILLS do
	Config.SKILL_BY_ID[s.id] = s
end

function Config.skillCost(skillId: string, level: number): number
	local s = Config.SKILL_BY_ID[skillId]
	if skillId == "ThrowPower" and level > 27 then
		-- after the neon zones each level costs 13 percent more than the one before
		return math.floor(s.baseCost * s.growth ^ 27 * 1.13 ^ (level - 27))
	end
	return math.floor(s.baseCost * s.growth ^ level)
end

-- derived stats
function Config.maxDistance(throwPowerLevel: number): number
	return Config.BASE_MAX_DISTANCE_M + Config.DISTANCE_PER_POWER_LEVEL_M * throwPowerLevel
end

function Config.spread(aimLevel: number): number
	return Config.BASE_SPREAD * math.max(0.1, 1 - Config.SPREAD_REDUCTION_PER_LEVEL * aimLevel)
end

function Config.sinkSpeed(depthLevel: number): number
	return Config.BASE_SINK_SPEED + Config.SINK_SPEED_PER_LEVEL * depthLevel
end

-- power 0..1 -> distance before food/boost multipliers (slight ease so top of meter matters)
function Config.distanceForPower(power: number, throwPowerLevel: number): number
	local p = math.clamp(power, 0, 1)
	return 3 + (Config.maxDistance(throwPowerLevel) - 3) * (p ^ 1.15)
end

-- BOOSTS -----------------------------------------------------------------
Config.BOOSTS = {
	{ id = "Money2x", name = "2x Money", desc = "Double sell money for 5 min", price = 600, duration = 300, icon = "💸", color = c(255, 210, 60) },
	{ id = "LuckyBait", name = "Lucky Bait", desc = "+15% catch chance for 5 min", price = 450, duration = 300, icon = "🍀", color = c(90, 230, 120) },
	{ id = "MegaArm", name = "Mega Arm", desc = "+15% throw distance for 3 min", price = 900, duration = 180, icon = "💪", color = c(255, 100, 80) },
} :: { Boost }
Config.BOOST_BY_ID = {} :: { [string]: Boost }
for _, b in Config.BOOSTS do
	Config.BOOST_BY_ID[b.id] = b
end
Config.LUCKY_BAIT_BONUS = 0.15
Config.MEGA_ARM_MULT = 1.15

-- AUDIO (swap any id here) ---------------------------------------------------
Config.MUSIC_ASSET = "rbxassetid://1839737699" -- "Softhearted" (APM, free) - chill loop
-- background playlist: the track changes every MUSIC_SWITCH_TIME seconds (free APM tracks)
Config.MUSIC_PLAYLIST = {
	"rbxassetid://1839737699", -- Softhearted
	"rbxassetid://9043824232", -- Happy Island
	"rbxassetid://1839864663", -- A Walk In The Park
	"rbxassetid://1836392401", -- Siesta
	"rbxassetid://1837777641", -- Lightly Magical
}
Config.MUSIC_EVENT = "rbxassetid://136687089974030" -- "Rainy Day Work Piano" plays during the rain event
Config.MUSIC_SWITCH_TIME = 300
Config.MUSIC_VOLUME = 0.35
Config.SFX = {
	Splash = "rbxasset://sounds/impact_water.mp3",
	Throw = "rbxasset://sounds/swoosh.wav",
	Catch = "rbxasset://sounds/electronicpingshort.wav",
	Rare = "rbxasset://sounds/victory.wav",
	Coin = "rbxasset://sounds/electronicpingshort.wav",
	Click = "rbxasset://sounds/clickfast.wav",
	Buy = "rbxasset://sounds/action_jump.mp3",
	Zone = "rbxasset://sounds/electronicpingshort.wav",
	Bubbles = "rbxasset://sounds/action_swim.mp3",
	ChaChing = "rbxassetid://101396758527961", -- "Cash Register Cha Ching" (free, Creator Store)
	NewFish = "rbxasset://sounds/victory.wav",
	Error = "rbxasset://sounds/electronicpingshort.wav", -- warnings (bag full, can't afford)
}

-- MISC -------------------------------------------------------------------
Config.TIPS = {
	"Tip: Hold to charge and let go when the bar is at the very top to throw farthest!",
	"Tip: Farther zones = much better luck for rare fish.",
	"Tip: Put fish on the green slots in your base to earn money every second!",
	"Tip: Bag full? Sell fish at the SELL booth behind the bases.",
	"Tip: When it rains, everyone gets 1.5x luck!",
	"Tip: Upgrade your base for more fish slots.",
	"Tip: Bigger bags = more fish per trip!",
}
Config.AUTOSAVE_INTERVAL = 60
Config.DATASTORE_NAME = "FishToss_PlayerData_v1"

return Config
