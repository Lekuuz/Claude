--!strict
-- Client fish: shore pets swimming in their pools, ambient fish around the food with simple AI,
-- and the scripted arrive / catch / miss animations. All fish models are pooled.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)

type FishState = {
	model: Model,
	id: string,
	pos: Vector3,
	vel: Vector3,
	target: Vector3,
	nextWander: number,
	orbit: number,
	phase: number,
	speed: number,
	scripted: boolean,
	scatterUntil: number,
	scatterDir: Vector3,
}

local FishSim = {}

local folder: Folder
local pool: { [string]: { Model } } = {}
local tailOffsets: { [Model]: CFrame } = {}
local ambient: { FishState } = {}
local sceneCenter: Vector3? = nil
local sceneZone = 1
local foodPosFn: (() -> Vector3?)? = nil
local rng = Random.new()
local HIDDEN = CFrame.new(0, -500, 0)

local function tailOf(m: Model): BasePart?
	return m:FindFirstChild("Tail") :: BasePart?
end

local function cacheTail(m: Model)
	local body = m.PrimaryPart
	local tail = tailOf(m)
	if body and tail and not tailOffsets[m] then
		tailOffsets[m] = body.CFrame:ToObjectSpace(tail.CFrame)
	end
end

-- place a fish and wag its tail (the idle swim animation)
function FishSim.pose(m: Model, cf: CFrame, wag: number)
	m:PivotTo(cf)
	local off = tailOffsets[m]
	local tail = tailOf(m)
	local body = m.PrimaryPart
	-- rigged fish are animated by FishAnim (tail, fins, body wave)
	if off and tail and body and not m:HasTag("AnimFish") then
		tail.CFrame = body.CFrame * off * CFrame.Angles(0, math.sin(wag) * 0.45, 0)
	end
end

function FishSim.get(id: string): Model
	local list = pool[id]
	if list and #list > 0 then
		local m = table.remove(list) :: Model
		return m
	end
	local m = Models.buildFish(id)
	cacheTail(m)
	m.Parent = folder
	return m
end

function FishSim.release(m: Model)
	local id = m:GetAttribute("FishId") :: string
	m:PivotTo(HIDDEN)
	pool[id] = pool[id] or {}
	table.insert(pool[id], m)
end

local function zoneFishPool(zoneIdx: number): { string }
	local list = {}
	for _, f in Config.FISH do
		if zoneIdx >= f.minZone and zoneIdx <= f.maxZone then
			-- rarer fish show up less in the ambient crowd
			local copies = math.max(1, 6 - Config.RARITIES[f.rarity].order)
			for _ = 1, copies do
				table.insert(list, f.id)
			end
		end
	end
	return list
end

local function clampWater(p: Vector3): Vector3
	local distM = math.max(0, (p.Z - Config.SHORE_Z) / Config.STUDS_PER_METER)
	local floorY = Config.seabedY(distM) + 1.5
	local hw = Config.WATER_HALF_WIDTH - 3
	return Vector3.new(math.clamp(p.X, -hw, hw), math.clamp(p.Y, floorY, Config.WATER_LEVEL - 1.5), math.max(p.Z, 4))
end

-- used by the catch cutscene
FishSim.clampWater = clampWater

function FishSim.crowdIds(zoneIdx: number): { string }
	return zoneFishPool(zoneIdx)
end

-- non-pooled models (gold / rainbow winners) need their tail cached before FishSim.pose wags it
function FishSim.prepare(m: Model)
	cacheTail(m)
	m.Destroying:Once(function()
		tailOffsets[m] = nil
	end)
end

-- spawn ambient fish around a point (capped per zone)
function FishSim.startScene(center: Vector3, zoneIdx: number)
	FishSim.endScene()
	sceneCenter = center
	sceneZone = zoneIdx
	local ids = zoneFishPool(zoneIdx)
	local count = Config.ZONES[zoneIdx].ambientFish
	for i = 1, count do
		local id = ids[rng:NextInteger(1, #ids)]
		local m = FishSim.get(id)
		local a = rng:NextNumber(0, math.pi * 2)
		local pos = clampWater(center + Vector3.new(math.cos(a) * rng:NextNumber(10, 26), rng:NextNumber(-14, -2), math.sin(a) * rng:NextNumber(10, 26)))
		table.insert(ambient, {
			model = m,
			id = id,
			pos = pos,
			vel = Vector3.new(math.cos(a), 0, math.sin(a)),
			target = pos,
			nextWander = 0,
			orbit = rng:NextNumber(0, math.pi * 2),
			phase = rng:NextNumber(0, 10),
			speed = rng:NextNumber(5, 8) / Config.FISH_BY_ID[id].size ^ 0.3,
			scripted = false,
			scatterUntil = 0,
			scatterDir = Vector3.zero,
		})
	end
end

function FishSim.endScene()
	for _, s in ambient do
		FishSim.release(s.model)
	end
	table.clear(ambient)
	sceneCenter = nil
	foodPosFn = nil
end

function FishSim.setFood(fn: (() -> Vector3?)?)
	foodPosFn = fn
end

-- fish dart away from a splash, then get curious again
function FishSim.scatter(pos: Vector3)
	local now = os.clock()
	for _, s in ambient do
		local d = s.pos - pos
		if d.Magnitude < 30 then
			s.scatterUntil = now + 0.9
			s.scatterDir = (Vector3.new(d.X, -math.abs(d.Y) - 2, d.Z)).Unit
		end
	end
end

local function updateAmbient(dt: number)
	local now = os.clock()
	local food = if foodPosFn then foodPosFn() else nil
	for _, s in ambient do
		if s.scripted then
			continue
		end
		local desired: Vector3
		local speed = s.speed
		if now < s.scatterUntil then
			desired = s.scatterDir
			speed *= 2.6
		elseif food and (food - s.pos).Magnitude < 40 and food.Y < Config.WATER_LEVEL - 1 then
			-- attracted to the bait: circle it at a polite distance
			s.orbit += dt * 0.8
			local r = 5 + (s.phase % 3)
			local goal = food + Vector3.new(math.cos(s.orbit) * r, math.sin(s.orbit * 1.3) * 1.5, math.sin(s.orbit) * r)
			local d = goal - s.pos
			desired = if d.Magnitude > 0.1 then d.Unit else s.vel
			speed *= math.clamp(d.Magnitude / 4, 0.5, 1.6)
		else
			if now > s.nextWander or (s.target - s.pos).Magnitude < 2 then
				local c = sceneCenter or s.pos
				s.target = clampWater(c + Vector3.new(rng:NextNumber(-24, 24), rng:NextNumber(-12, 0), rng:NextNumber(-24, 24)))
				s.nextWander = now + rng:NextNumber(2, 5)
			end
			local d = s.target - s.pos
			desired = if d.Magnitude > 0.1 then d.Unit else s.vel
		end
		s.vel = s.vel:Lerp(desired * speed, math.min(1, dt * 2.5))
		s.pos = clampWater(s.pos + s.vel * dt)
		s.phase += dt * (6 + s.vel.Magnitude)
		local look = if s.vel.Magnitude > 0.05 then s.vel else Vector3.zAxis
		FishSim.pose(s.model, CFrame.lookAt(s.pos, s.pos + look), s.phase)
	end
end

-- shore pets: swim in circles in their pools
local function updatePets()
	local t = os.clock()
	for _, m in CollectionService:GetTagged("ShorePet") do
		if not m:IsA("Model") or not m.Parent then
			continue
		end
		local spot = m.Parent.Parent
		local anchor = spot and spot:FindFirstChild("PetAnchor") :: BasePart?
		if not anchor then
			continue
		end
		if not tailOffsets[m] then
			cacheTail(m)
		end
		local i = (m:GetAttribute("PetIndex") or 1) :: number
		local n = (m:GetAttribute("PetCount") or 1) :: number
		local a = t * 0.7 + i / n * math.pi * 2
		local r = 1.6 + (i % 2) * 0.6
		local p = anchor.Position + Vector3.new(math.cos(a) * r * 1.2, math.sin(t * 2 + i) * 0.25 + 0.3, math.sin(a) * r)
		local tangent = Vector3.new(-math.sin(a), 0, math.cos(a))
		FishSim.pose(m, CFrame.lookAt(p, p - tangent), t * 9 + i)
	end
end

function FishSim.init()
	folder = Instance.new("Folder")
	folder.Name = "ClientFish"
	folder.Parent = workspace
	CollectionService:GetInstanceRemovedSignal("ShorePet"):Connect(function(m)
		tailOffsets[m :: Model] = nil
	end)
	RunService.RenderStepped:Connect(function(dt)
		updateAmbient(dt)
		updatePets()
	end)
end

-- smooth move helper used by the scripted animations
local function animate(duration: number, step: (number) -> ())
	local start = os.clock()
	while true do
		local a = math.clamp((os.clock() - start) / duration, 0, 1)
		step(a)
		if a >= 1 then
			break
		end
		RunService.RenderStepped:Wait()
	end
end

local function ease(a: number): number
	return a * a * (3 - 2 * a)
end

-- A fish swims in and reaches the food exactly `arriveIn` seconds from now, then plays the
-- arrive animation (quick turn, bite, small hop). onBite fires at the bite. Yields; returns the model.
function FishSim.arrive(fishId: string, getFood: () -> Vector3, arriveIn: number, onBite: () -> ()): Model
	local m = FishSim.get(fishId)
	local size = Config.FISH_BY_ID[fishId].size
	local side = if rng:NextNumber() < 0.5 then -1 else 1
	local swimTime = math.clamp(arriveIn, 0.6, 2.2)
	local waitTime = arriveIn - swimTime
	local phase = 0
	local function startPos(): Vector3
		return getFood() + Vector3.new(side * 26, 3, 12)
	end
	if waitTime > 0 then
		FishSim.pose(m, CFrame.new(startPos()), 0)
		task.wait(waitTime)
	end
	local from = startPos()
	local bite = 1.6 * size
	local last = from
	animate(swimTime, function(a)
		local food = getFood()
		local goal = food + (from - food).Unit * bite
		local e = ease(a)
		local p = from:Lerp(goal, e) + Vector3.new(0, math.sin(a * math.pi) * 2, 0)
		phase += 0.5
		local dir = p - last
		last = p
		FishSim.pose(m, CFrame.lookAt(p, if dir.Magnitude > 0.01 then p + dir else food), phase)
	end)
	-- ARRIVE: quick turn
	local food = getFood()
	local here = last
	animate(0.3, function(a)
		local cf = CFrame.lookAt(here, food) * CFrame.Angles(0, (1 - ease(a)) * math.pi * 2, 0)
		FishSim.pose(m, cf, phase + a * 6)
	end)
	-- bite-like lunge
	animate(0.28, function(a)
		local lunge = math.sin(a * math.pi) * bite * 0.9
		local look = (food - here).Unit
		FishSim.pose(m, CFrame.lookAt(here + look * lunge, food + look), phase + a * 10)
		if a >= 0.5 and onBite then
			local fn = onBite
			onBite = nil :: any
			fn()
		end
	end)
	-- small happy hop
	animate(0.32, function(a)
		local hop = math.sin(a * math.pi) * 1.6
		FishSim.pose(m, CFrame.lookAt(here + Vector3.new(0, hop, 0), food + Vector3.new(0, hop, 0)) * CFrame.Angles(math.sin(a * math.pi) * 0.5, 0, 0), phase + a * 12)
	end)
	return m
end

-- CATCH: yanked up out of the water, then flies back toward the player. Yields for `duration`.
function FishSim.catchFly(m: Model, toPos: Vector3, duration: number)
	local from = m:GetPivot().Position
	local surface = Vector3.new(from.X, Config.WATER_LEVEL + 4, from.Z)
	local upTime = duration * 0.35
	animate(upTime, function(a)
		local e = a * a
		local p = from:Lerp(surface, e)
		FishSim.pose(m, CFrame.new(p) * CFrame.Angles(math.rad(-80), a * 6, 0), a * 30)
	end)
	local flyTime = duration - upTime
	local dist = (toPos - surface).Magnitude
	local h = 10 + dist * 0.12
	animate(flyTime, function(a)
		local p = surface:Lerp(toPos, a) + Vector3.new(0, math.sin(a * math.pi) * h, 0)
		local scale = 1 - a * 0.4
		FishSim.pose(m, CFrame.new(p) * CFrame.Angles(a * 12, a * 8, 0), a * 40)
		_ = scale
	end)
end

-- MISS: a fish approaches, sniffs, then darts off
function FishSim.miss(zoneIdx: number, getFood: () -> Vector3, arriveIn: number)
	local ids = zoneFishPool(zoneIdx)
	local id = ids[rng:NextInteger(1, #ids)]
	local m = FishSim.get(id)
	local side = if rng:NextNumber() < 0.5 then -1 else 1
	local swimTime = math.clamp(arriveIn, 0.6, 2)
	local waitTime = arriveIn - swimTime
	if waitTime > 0 then
		FishSim.pose(m, CFrame.new(getFood() + Vector3.new(side * 26, 3, 12)), 0)
		task.wait(waitTime)
	end
	local from = getFood() + Vector3.new(side * 26, 3, 12)
	local near = Vector3.zero
	animate(swimTime, function(a)
		local food = getFood()
		near = food + (from - food).Unit * 4
		local p = from:Lerp(near, ease(a))
		FishSim.pose(m, CFrame.lookAt(p, food), a * 20)
	end)
	-- turn away and leave
	local away = near + Vector3.new(side * 30, -4, 20)
	animate(0.9, function(a)
		local p = near:Lerp(away, a * a)
		FishSim.pose(m, CFrame.lookAt(p, away), 20 + a * 30)
	end)
	FishSim.release(m)
end

return FishSim
