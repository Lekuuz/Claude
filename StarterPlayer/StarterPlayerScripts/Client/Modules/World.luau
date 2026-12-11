--!strict
-- Client-side world life: fish swimming in the sea, floating fish on base slots, slot prompt
-- visibility (own base vs. stealing), the Lucky Rain visuals and the Low Graphics mode.
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)
local State = require(script.Parent.State)

local player = Players.LocalPlayer
local World = {}

local folder: Folder
local lowGraphics = false

------------------------------------------------------------------ fish swimming in the sea
type Swimmer = { model: Model, pos: Vector3, dir: Vector3, target: Vector3, speed: number, phase: number }
local swimmers: { Swimmer } = {}
local SWIM_COUNT, SWIM_COUNT_LOW = 30, 10
local swimPool: { string } = {}
for _, f in Config.FISH do
	if Config.RARITIES[f.rarity].order <= 3 then
		for _ = 1, (if f.rarity == "Common" then 3 elseif f.rarity == "Uncommon" then 2 else 1) do
			table.insert(swimPool, f.id)
		end
	end
end

local rng = Random.new()
local function randomWaterPoint(nearZ: number?): Vector3
	local seaEnd = Config.MAX_DISTANCE_M * Config.STUDS_PER_METER
	local z = if nearZ then math.clamp(nearZ + rng:NextNumber(-40, 40), 8, seaEnd) else rng:NextNumber(8, seaEnd)
	local floor = Config.seabedY(z / Config.STUDS_PER_METER)
	local y = rng:NextNumber(floor + 2, math.max(floor + 2.5, -1.5))
	local hw = Config.WATER_HALF_WIDTH - 5
	return Vector3.new(rng:NextNumber(-hw, hw), y, z)
end

local function spawnSwimmer()
	local id = swimPool[rng:NextInteger(1, #swimPool)]
	local m = Models.buildFish(id)
	m:ScaleTo(rng:NextNumber(0.8, 1.3))
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
		end
	end
	local pos = randomWaterPoint(nil)
	m:PivotTo(CFrame.new(pos))
	m.Parent = folder
	table.insert(swimmers, { model = m, pos = pos, dir = Vector3.new(0, 0, 1), target = randomWaterPoint(pos.Z), speed = rng:NextNumber(3, 7), phase = rng:NextNumber(0, 6) })
end

local function setSwimCount(n: number)
	while #swimmers > n do
		local s = table.remove(swimmers) :: Swimmer
		s.model:Destroy()
	end
	while #swimmers < n do
		spawnSwimmer()
	end
end

local function updateSwimmers(dt: number)
	local camPos = workspace.CurrentCamera.CFrame.Position
	local t = os.clock()
	for _, s in swimmers do
		local to = s.target - s.pos
		if to.Magnitude < 3 then
			s.target = randomWaterPoint(s.pos.Z)
		else
			s.dir = s.dir:Lerp(to.Unit, math.min(1, dt * 1.5)).Unit
			s.pos += s.dir * s.speed * dt
		end
		-- only move the model when it is close enough to be seen
		if (s.pos - camPos).Magnitude < 260 then
			local wiggle = CFrame.Angles(0, math.sin(t * 6 + s.phase) * 0.15, 0)
			s.model:PivotTo(CFrame.lookAt(s.pos, s.pos + s.dir) * wiggle)
		end
	end
end

------------------------------------------------------------------ fish floating on base slots
local function updateSlotFish()
	local t = os.clock()
	for _, m in CollectionService:GetTagged("SlotFish") do
		if m:IsA("Model") and m.PrimaryPart then
			local home = m:GetAttribute("Home") :: Vector3?
			if not home then
				home = m:GetPivot().Position
				m:SetAttribute("Home", home)
			end
			local k = (m:GetAttribute("Slot") :: number? or 1) * 1.7
			local a = t * 0.9 + k
			local off = Vector3.new(math.cos(a) * 0.7, math.sin(t * 2.2 + k) * 0.45, math.sin(a) * 0.7)
			local p = (home :: Vector3) + off
			-- swim in a little circle, facing the way it moves
			local ahead = (home :: Vector3) + Vector3.new(math.cos(a + 0.3) * 0.7, off.Y, math.sin(a + 0.3) * 0.7)
			m:PivotTo(CFrame.lookAt(p, ahead) * CFrame.Angles(0, math.sin(t * 7 + k) * 0.18, 0))
		end
	end
end

------------------------------------------------------------------ slot prompts: owner sees Place / Pick up, thieves see Steal
local function updatePrompts()
	local myBase = player:GetAttribute("Base")
	local d = State.data
	local canSteal = d ~= nil and d.passes ~= nil and d.passes.StealFish == true
	local bases = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Bases")
	for _, pad in CollectionService:GetTagged("SlotPad") do
		local baseIdx = pad:GetAttribute("Base")
		local mine = baseIdx == myBase
		local unlocked = pad:GetAttribute("Unlocked") == true
		local filled = pad:GetAttribute("Filled") == true
		local base = bases and bases:FindFirstChild("Base" .. tostring(baseIdx))
		local owned = base ~= nil and base:GetAttribute("OwnerUserId") ~= nil
		local op = pad:FindFirstChild("OwnerPrompt", true) :: ProximityPrompt?
		local sp = pad:FindFirstChild("StealPrompt", true) :: ProximityPrompt?
		if op then
			op.Enabled = mine and unlocked
		end
		if sp then
			sp.Enabled = (not mine) and unlocked and filled and owned and canSteal
		end
	end
end

------------------------------------------------------------------ Lucky Rain visuals
local rainPart: Part
local rainEmitter: ParticleEmitter
local rainOn = false
local saved: { [string]: any } = {}

local function buildRain()
	rainPart = Instance.new("Part")
	rainPart.Name = "RainEmitter"
	rainPart.Anchored = true
	rainPart.CanCollide = false
	rainPart.CanQuery = false
	rainPart.CanTouch = false
	rainPart.Transparency = 1
	rainPart.Size = Vector3.new(160, 1, 160)
	rainPart.Parent = folder
	rainEmitter = Instance.new("ParticleEmitter")
	rainEmitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	rainEmitter.Color = ColorSequence.new(Color3.fromRGB(190, 225, 255))
	rainEmitter.Size = NumberSequence.new(0.35)
	rainEmitter.Squash = NumberSequence.new(3) -- stretched into thin streaks
	rainEmitter.Transparency = NumberSequence.new(0.1)
	rainEmitter.Lifetime = NumberRange.new(1, 1.3)
	rainEmitter.Speed = NumberRange.new(80, 95)
	rainEmitter.EmissionDirection = Enum.NormalId.Bottom
	rainEmitter.Rate = 0
	rainEmitter.LightEmission = 0.4
	rainEmitter.Parent = rainPart
end

local function setRain(on: boolean)
	if on == rainOn then
		return
	end
	rainOn = on
	local cc = Lighting:FindFirstChild("CartoonCC") :: ColorCorrectionEffect?
	local atm = Lighting:FindFirstChildOfClass("Atmosphere")
	local info = TweenInfo.new(3)
	if on then
		saved.Brightness = Lighting.Brightness
		saved.Ambient = Lighting.OutdoorAmbient
		TweenService:Create(Lighting, info, { Brightness = saved.Brightness * 0.6, OutdoorAmbient = Color3.fromRGB(120, 130, 160) }):Play()
		if cc then
			saved.Tint = cc.TintColor
			TweenService:Create(cc, info, { TintColor = Color3.fromRGB(205, 220, 255) }):Play()
		end
		if atm then
			saved.Density = atm.Density
			TweenService:Create(atm, info, { Density = 0.35 }):Play()
		end
		for _, c in CollectionService:GetTagged("Cloud") do
			if c:IsA("BasePart") then
				TweenService:Create(c, info, { Color = Color3.fromRGB(170, 175, 190) }):Play()
			end
		end
		rainEmitter.Rate = if lowGraphics then 250 else 700
	else
		if saved.Brightness then
			TweenService:Create(Lighting, info, { Brightness = saved.Brightness, OutdoorAmbient = saved.Ambient }):Play()
		end
		if cc and saved.Tint then
			TweenService:Create(cc, info, { TintColor = saved.Tint }):Play()
		end
		if atm and saved.Density then
			TweenService:Create(atm, info, { Density = saved.Density }):Play()
		end
		for _, c in CollectionService:GetTagged("Cloud") do
			if c:IsA("BasePart") then
				TweenService:Create(c, info, { Color = Color3.new(1, 1, 1) }):Play()
			end
		end
		rainEmitter.Rate = 0
	end
end

------------------------------------------------------------------ Low Graphics mode (plain colours, fewer effects)
local originalColors: { [BasePart]: Color3 } = {}
------------------------------------------------------------------ swaying seaweed / kelp / anemones
-- Only plants close to the camera move (cheap), at 30 fps, and not at all in Low Graphics.
type SwayItem = { model: Model, base: CFrame, amp: number, phase: number }
local swayItems: { SwayItem } = {}
local SWAY_RADIUS, SWAY_MAX = 75, 70
local swayAcc = 0
local function collectSway()
	for _, m in CollectionService:GetTagged("Sway") do
		if m:IsA("Model") then
			table.insert(swayItems, { model = m, base = m:GetPivot(), amp = (m:GetAttribute("SwayAmp") :: number?) or 0.05, phase = math.random() * 6.28 })
		end
	end
end
local function updateSway(dt: number, camPos: Vector3)
	if lowGraphics then
		return
	end
	swayAcc += dt
	if swayAcc < 1 / 30 then
		return
	end
	swayAcc = 0
	if camPos.Y > 30 then
		return -- camera is up on land, the plants are too far to notice
	end
	local t = os.clock()
	local moved = 0
	for _, s in swayItems do
		local p = s.base.Position
		if math.abs(p.Z - camPos.Z) < SWAY_RADIUS and (p - camPos).Magnitude < SWAY_RADIUS then
			local a = math.sin(t * 1.3 + s.phase) * s.amp
			local b = math.cos(t * 0.9 + s.phase) * s.amp * 0.6
			s.model:PivotTo(s.base * CFrame.Angles(b, 0, a))
			moved += 1
			if moved >= SWAY_MAX then
				break
			end
		end
	end
end

------------------------------------------------------------------ low graphics: hide small details
local detailStore: { [Instance]: Instance } = {}
local function setDetails(show: boolean)
	if show then
		for p, parent in detailStore do
			p.Parent = parent
		end
		table.clear(detailStore)
	else
		for _, p in CollectionService:GetTagged("Detail") do
			if p.Parent then
				detailStore[p] = p.Parent
				p.Parent = nil
			end
		end
	end
end

function World.setLowGraphics(on: boolean)
	if on == lowGraphics then
		return
	end
	lowGraphics = on
	for _, p in CollectionService:GetTagged("Checker") do
		if p:IsA("BasePart") then
			if on then
				originalColors[p] = p.Color
				local fam = p:GetAttribute("Family") :: string?
				local plainColor = (fam and Config.PLAIN[fam]) or p.Color
				-- keep the "deeper = darker" look in low graphics too
				local dark = p:GetAttribute("DepthDark") :: number?
				p.Color = if dark then plainColor:Lerp(Config.DEEP_STONE_COLOR, dark) else plainColor
			elseif originalColors[p] then
				p.Color = originalColors[p]
			end
		end
	end
	if not on then
		table.clear(originalColors)
	end
	local map = workspace:FindFirstChild("Map")
	if map then
		for _, d in map:GetDescendants() do
			if d:IsA("ParticleEmitter") or d:IsA("PointLight") then
				d.Enabled = not on
			end
		end
	end
	for _, e in Lighting:GetChildren() do
		if e:IsA("BloomEffect") or e:IsA("SunRaysEffect") or e:IsA("DepthOfFieldEffect") then
			e.Enabled = not on
		end
	end
	for _, c in CollectionService:GetTagged("Cloud") do
		if c:IsA("BasePart") then
			c.LocalTransparencyModifier = if on then 1 else 0
		end
	end
	setSwimCount(if on then SWIM_COUNT_LOW else SWIM_COUNT)
	setDetails(not on)
	if rainOn then
		rainEmitter.Rate = if on then 150 else 450
	end
end

------------------------------------------------------------------ golden zone gates
-- Each zone you can't reach yet has a see-through golden wall underwater (only you see yours).
-- It opens with a sparkle when a Throw Power upgrade lets you reach that zone.
local gates: { [number]: Model } = {}
local GOLD = Config.COLORS.gateGold
local function buildGate(i: number): Model
	local z = Config.ZONES[i]
	local zPos = z.startM * Config.STUDS_PER_METER
	local floor = Config.seabedY(z.startM + 0.5) - 2
	-- shallow zones: the gate rises out of the water so the sign (name + metres) always fits
	local top = math.max(Config.WATER_LEVEL - 0.6, floor + 24)
	local h = top - floor
	local width = Config.WATER_HALF_WIDTH * 2
	local m = Instance.new("Model")
	m.Name = "ZoneGate" .. i
	local function part(size: Vector3, cf: CFrame, transp: number, mat: Enum.Material): Part
		local p = Instance.new("Part")
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Size = size
		p.CFrame = cf
		p.Color = GOLD
		p.Material = mat
		p.Transparency = transp
		p:SetAttribute("BaseTransparency", transp)
		p.Parent = m
		return p
	end
	local pane = part(Vector3.new(width, h, 0.4), CFrame.new(0, floor + h / 2, zPos), 0.78, Enum.Material.Neon)
	pane.Name = "Pane"
	-- golden lattice: vertical bars + horizontal rails
	for x = -width / 2 + 4, width / 2 - 4, 8 do
		part(Vector3.new(0.5, h, 0.6), CFrame.new(x, floor + h / 2, zPos), 0.35, Enum.Material.Metal)
	end
	for y = floor + 6, top - 1, 10 do
		part(Vector3.new(width, 0.5, 0.6), CFrame.new(0, y, zPos), 0.35, Enum.Material.Metal)
	end
	-- lock sign on both sides
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local sg = Instance.new("SurfaceGui")
		sg.Face = face
		sg.LightInfluence = 0
		sg.PixelsPerStud = 12
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.AnchorPoint = Vector2.new(0.5, 0)
		l.Position = UDim2.new(0.5, 0, 0, 24)
		l.Size = UDim2.new(0.9, 0, 0, 200)
		l.Font = Enum.Font.FredokaOne
		l.TextScaled = false
		l.TextSize = 84
		l.TextWrapped = true
		l.RichText = true
		l.TextColor3 = Color3.fromRGB(255, 245, 200)
		l.Text = string.format("%s\n<font size=\"64\">%d m</font>\n<font size=\"40\">Upgrade Strength to get here</font>", z.name, z.startM)
		local st = Instance.new("UIStroke")
		st.Thickness = 4
		st.Color = Color3.fromRGB(120, 70, 0)
		st.Parent = l
		l.Parent = sg
		sg.Parent = pane
	end
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(GOLD)
	sparkle.LightEmission = 1
	sparkle.Size = NumberSequence.new(0.6, 0)
	sparkle.Lifetime = NumberRange.new(1.5, 2.5)
	sparkle.Rate = if lowGraphics then 2 else 6
	sparkle.Speed = NumberRange.new(0.5, 1.5)
	sparkle.SpreadAngle = Vector2.new(180, 180)
	sparkle.Parent = pane
	m.Parent = folder
	return m
end

local function openGate(i: number)
	local m = gates[i]
	gates[i] = nil
	if not m then
		return
	end
	local pane = m:FindFirstChild("Pane") :: BasePart?
	if pane then
		local e = pane:FindFirstChildOfClass("ParticleEmitter")
		if e then
			e.Rate = 0
			e.Speed = NumberRange.new(6, 14)
			e:Emit(60)
		end
	end
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			TweenService:Create(p, TweenInfo.new(1.2, Enum.EasingStyle.Quad), { Transparency = 1 }):Play()
		elseif p:IsA("SurfaceGui") then
			p.Enabled = false
		end
	end
	task.delay(2.6, function()
		m:Destroy()
	end)
end

local function updateGates(data: any)
	if not data or not data.maxDistance then
		return
	end
	-- only the next few locked zones get a gate: nobody sees 40 gates down the channel, and it
	-- keeps the part count low
	local shown = 0
	for i = 2, #Config.ZONES do
		local locked = Config.ZONES[i].startM > data.maxDistance
		if locked then
			shown += 1
		end
		local want = locked and shown <= 4
		if want and not gates[i] then
			gates[i] = buildGate(i)
		elseif not want and gates[i] then
			if locked then
				gates[i]:Destroy()
				gates[i] = nil
			else
				openGate(i)
			end
		end
	end
end

function World.isLowGraphics(): boolean
	return lowGraphics
end

function World.init()
	folder = Instance.new("Folder")
	folder.Name = "WorldLife"
	folder.Parent = workspace
	buildRain()
	setSwimCount(SWIM_COUNT)
	State.onChanged(updateGates)
	collectSway()
	local acc = 0
	RunService.RenderStepped:Connect(function(dt)
		updateSwimmers(dt)
		updateSlotFish()
		local cam = workspace.CurrentCamera.CFrame.Position
		updateSway(dt, cam)
		rainPart.Position = cam + Vector3.new(0, 45, 0)
		-- Hide a base sign when the camera is right next to it, so it never blocks the view
		local bases = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Bases")
		if bases then
			for _, b in bases:GetChildren() do
				local anchor = b:FindFirstChild("SignAnchor") :: BasePart?
				local sign = anchor and anchor:FindFirstChild("OwnerSign") :: BillboardGui?
				if anchor and sign then
					sign.Enabled = (anchor.Position - cam).Magnitude > 16
				end
			end
		end
		acc += dt
		if acc > 0.5 then
			acc = 0
			updatePrompts()
			setRain(workspace:GetAttribute("EventActive") == true)
		end
	end)
end

return World
