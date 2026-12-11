--!strict
-- Client-only visual effects: pooled splashes, underwater look per zone, light rays, plankton, shake.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")

local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)
local Settings = require(script.Parent.Settings)

local Effects = {}

local fxFolder: Folder
local splashPool: { Model } = {}
local splashNext = 1
local underwaterCC: ColorCorrectionEffect
local underwaterBlur: BlurEffect
local rays: { Part } = {}
local planktonPart: Part
local plankton: ParticleEmitter
local isUnder = false
local currentZone = 0
local shakeAmp = 0
local defaultFogEnd = 100000
local avgDt = 1 / 60
local MAX_BURST_PARTICLES = 60 -- hard cap per burst, before the quality scale

local function newPart(name: string, size: Vector3, color: Color3, mat: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = mat or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

local function tween(o: Instance, t: number, props: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?)
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

-- one splash = ripple ring + crown of blocks + droplets. 4 pooled copies.
local function buildSplash(): Model
	local m = Instance.new("Model")
	m.Name = "Splash"
	local ring = newPart("Ring", Vector3.new(0.3, 2, 2), Color3.new(1, 1, 1))
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 1
	ring.Parent = m
	local ring2 = ring:Clone()
	ring2.Name = "Ring2"
	ring2.Parent = m
	for i = 1, 8 do
		local c = newPart("Crown", Vector3.new(0.7, 1.6, 0.7), Color3.fromRGB(200, 245, 255))
		c.Transparency = 1
		c:SetAttribute("Angle", i / 8 * math.pi * 2)
		c.Parent = m
	end
	local emitterPart = newPart("Emitter", Vector3.new(1, 1, 1), Color3.new(1, 1, 1))
	emitterPart.Transparency = 1
	emitterPart.Parent = m
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "Drops"
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(Color3.fromRGB(220, 250, 255))
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0.2) })
	pe.Lifetime = NumberRange.new(0.6, 0.9)
	pe.Speed = NumberRange.new(14, 22)
	pe.SpreadAngle = Vector2.new(35, 35)
	pe.Acceleration = Vector3.new(0, -50, 0)
	pe.EmissionDirection = Enum.NormalId.Top
	pe.Rate = 0
	pe.Parent = emitterPart
	m.Parent = fxFolder
	return m
end

function Effects.init()
	fxFolder = Instance.new("Folder")
	fxFolder.Name = "ClientFX"
	fxFolder.Parent = workspace
	for _ = 1, 4 do
		table.insert(splashPool, buildSplash())
	end
	underwaterCC = Instance.new("ColorCorrectionEffect")
	underwaterCC.Name = "UnderwaterCC"
	underwaterCC.Enabled = false
	underwaterCC.Parent = Lighting
	underwaterBlur = Instance.new("BlurEffect")
	underwaterBlur.Name = "UnderwaterBlur"
	underwaterBlur.Size = 0
	underwaterBlur.Parent = Lighting
	defaultFogEnd = Lighting.FogEnd
	-- light rays (6 pooled slanted beams)
	for i = 1, 6 do
		local r = newPart("LightRay", Vector3.new(3, 60, 0.2), Color3.fromRGB(230, 255, 255), Enum.Material.Neon)
		r.Transparency = 1
		r.Parent = fxFolder
		rays[i] = r
	end
	planktonPart = newPart("Plankton", Vector3.new(40, 20, 40), Color3.new(1, 1, 1))
	planktonPart.Transparency = 1
	planktonPart.Parent = fxFolder
	plankton = Instance.new("ParticleEmitter")
	plankton.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	plankton.Size = NumberSequence.new(0.25)
	plankton.Lifetime = NumberRange.new(3, 5)
	plankton.Speed = NumberRange.new(0.3, 1)
	plankton.SpreadAngle = Vector2.new(180, 180)
	plankton.LightEmission = 1
	plankton.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.2), NumberSequenceKeypoint.new(1, 1) })
	plankton.Shape = Enum.ParticleEmitterShape.Box
	plankton.Rate = 0
	plankton.Parent = planktonPart

	-- world idle animations (client-side, cheap)
	local bobbers: { [Model]: CFrame } = {}
	for _, m in CollectionService:GetTagged("Bobbing") do
		if m:IsA("Model") then
			bobbers[m] = m:GetPivot()
		end
	end
	local keepers = {}
	for _, npc in CollectionService:GetTagged("Shopkeeper") do
		local arm = npc:FindFirstChild("WaveArm") :: BasePart?
		if arm then
			local shoulder = arm:GetAttribute("Shoulder") :: Vector3
			table.insert(keepers, { arm = arm, pivot = CFrame.new(shoulder), offset = CFrame.new(shoulder):ToObjectSpace(arm.CFrame) })
		end
	end
	local pulses = CollectionService:GetTagged("Pulse")
	local clouds: { [BasePart]: CFrame } = {}
	for _, c in CollectionService:GetTagged("Cloud") do
		if c:IsA("BasePart") then
			clouds[c] = c.CFrame
		end
	end
	RunService.Heartbeat:Connect(function()
		local t = os.clock()
		for m, cf in bobbers do
			m:PivotTo(cf * CFrame.new(0, math.sin(t * 2) * 0.5, 0) * CFrame.Angles(0, 0, math.sin(t * 1.3) * 0.03))
		end
		for _, k in keepers do
			-- wave: arm raised, swinging side to side
			local wave = math.rad(150) + math.sin(t * 6) * math.rad(25)
			local phase = (t % 6)
			local amount = if phase < 2.5 then math.sin(math.min(1, phase / 0.3) * math.pi / 2) else math.max(0, 1 - (phase - 2.5) / 0.3)
			k.arm.CFrame = k.pivot * CFrame.Angles(0, 0, wave * amount) * k.offset
		end
		for _, p in pulses do
			if p:IsA("BasePart") then
				p.Transparency = 0.3 + (math.sin(t * 3) + 1) * 0.2
			end
		end
		for c, cf in clouds do
			c.CFrame = cf + Vector3.new(math.sin(t * 0.05 + cf.Position.Z) * 12, 0, 0)
		end
	end)

	-- floating orbs in the deepest zone bob gently
	local orbs = CollectionService:GetTagged("FloatingOrb")
	local base: { [BasePart]: CFrame } = {}
	for _, o in orbs do
		if o:IsA("BasePart") then
			base[o] = o.CFrame
		end
	end
	-- RAINBOW variant fish: cycle colors on every tagged model (world, base slots, ViewportFrames)
	RunService.RenderStepped:Connect(function()
		local t = os.clock() * 0.35
		for _, m in CollectionService:GetTagged("RainbowFish") do
			for _, p in m:GetDescendants() do
				if p:IsA("BasePart") then
					local off = p:GetAttribute("HueOffset")
					if type(off) == "number" then
						p.Color = Color3.fromHSV((t + off) % 1, 0.75, 1)
						if Models.syncStuds then
							Models.syncStuds(p) -- rainbow studs too
						end
					end
				end
			end
		end
	end)

	RunService.RenderStepped:Connect(function(dt)
		avgDt += (dt - avgDt) * 0.05
		local cam = workspace.CurrentCamera
		local t = os.clock()
		local under = cam.CFrame.Position.Y < Config.WATER_LEVEL - 0.4
		if under ~= isUnder then
			isUnder = under
			Effects.setUnderwater(under)
		end
		if isUnder then
			local pos = cam.CFrame.Position
			planktonPart.CFrame = CFrame.new(pos + cam.CFrame.LookVector * 15)
			for i, r in rays do
				local a = i * 1.7
				local p = Vector3.new(pos.X + math.sin(a) * 14, -26, pos.Z + 10 + math.cos(a) * 16)
				r.CFrame = CFrame.new(p) * CFrame.Angles(0, a, math.rad(18 + math.sin(t * 0.6 + i) * 4))
			end
		end
		if #orbs > 0 and cam.CFrame.Position.Z > Config.ZONES[7].startM * Config.STUDS_PER_METER - 120 then
			for o, cf in base do
				o.CFrame = cf * CFrame.new(0, math.sin(t + cf.Position.X) * 1.5, 0) * CFrame.Angles(0, t * 0.5, 0)
			end
		end
	end)
end

function Effects.folder(): Folder
	return fxFolder
end

-- 0.3 .. 1: lower when the frame rate drops (phones) or Low graphics is on. Particle counts,
-- trail rates and extra parts are multiplied by this.
function Effects.quality(): number
	local fps = 1 / math.max(avgDt, 1 / 240)
	local q = math.clamp((fps - 24) / (55 - 24), 0.3, 1)
	if Settings.get("low") then
		q = math.min(q, 0.45)
	end
	return q
end

-- number of particles scaled by quality and capped
function Effects.count(n: number): number
	return math.max(1, math.floor(math.min(n, MAX_BURST_PARTICLES) * Effects.quality()))
end

-- one-shot sparkle burst at a world position (pooled emitter part, cleaned up automatically)
function Effects.burst(pos: Vector3, color: Color3, amount: number, speed: number?)
	local p = newPart("Burst", Vector3.one, color)
	p.Transparency = 1
	p.CFrame = CFrame.new(pos)
	p.Parent = fxFolder
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	pe.LightEmission = 1
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.1), NumberSequenceKeypoint.new(1, 0) })
	pe.Lifetime = NumberRange.new(0.5, 1)
	pe.Speed = NumberRange.new((speed or 14) * 0.5, speed or 14)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Drag = 3
	pe.Rate = 0
	pe.Parent = p
	pe:Emit(Effects.count(amount))
	task.delay(1.2, function()
		p:Destroy()
	end)
end

function Effects.shake(amount: number)
	if not Settings.get("shake") then
		return
	end
	shakeAmp = math.max(shakeAmp, amount)
end

-- called by the camera controller after it sets the camera each frame
function Effects.shakeOffset(dt: number): CFrame
	if shakeAmp < 0.01 then
		return CFrame.identity
	end
	local t = os.clock()
	local off = Vector3.new(math.noise(t * 25, 1), math.noise(t * 25, 2), 0) * shakeAmp * 2
	shakeAmp *= math.exp(-dt * 7)
	return CFrame.new(off) * CFrame.Angles(0, 0, math.noise(t * 20, 3) * shakeAmp * 0.03)
end

-- ring of ripples + crown + droplets, scaled by throw power
function Effects.splash(pos: Vector3, power: number)
	local m = splashPool[splashNext]
	splashNext = splashNext % #splashPool + 1
	local y = Config.WATER_LEVEL + 0.1
	local scale = 0.7 + power * 0.8
	local ring = m:FindFirstChild("Ring") :: Part
	local ring2 = m:FindFirstChild("Ring2") :: Part
	for i, r in { ring, ring2 } do
		r.CFrame = CFrame.new(pos.X, y, pos.Z) * CFrame.Angles(0, 0, math.rad(90))
		r.Size = Vector3.new(0.2, 2, 2)
		r.Transparency = 0.15
		local d = (i - 1) * 0.18
		task.delay(d, function()
			tween(r, 0.9, { Size = Vector3.new(0.2, 16 * scale - d * 20, 16 * scale - d * 20), Transparency = 1 })
		end)
	end
	for _, c in m:GetChildren() do
		if c.Name == "Crown" and c:IsA("BasePart") then
			local a = c:GetAttribute("Angle") :: number
			local dir = Vector3.new(math.cos(a), 0, math.sin(a))
			c.Size = Vector3.new(0.6, 1.2, 0.6) * scale
			c.CFrame = CFrame.new(Vector3.new(pos.X, y, pos.Z) + dir * 0.8)
			c.Transparency = 0.1
			local up = tween(c, 0.22, { CFrame = CFrame.new(Vector3.new(pos.X, y + 3 * scale, pos.Z) + dir * 2.2 * scale) * CFrame.Angles(0, a, 0.4) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			up.Completed:Once(function()
				tween(c, 0.35, { CFrame = CFrame.new(Vector3.new(pos.X, y - 0.5, pos.Z) + dir * 3.2 * scale), Transparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			end)
		end
	end
	local ep = m:FindFirstChild("Emitter") :: Part
	ep.CFrame = CFrame.new(pos.X, y, pos.Z)
	local drops = ep:FindFirstChild("Drops") :: ParticleEmitter
	drops:Emit(math.floor(6 + power * 8))
end

function Effects.setZone(zoneIdx: number)
	if zoneIdx == currentZone then
		return
	end
	currentZone = zoneIdx
	local z = Config.ZONES[zoneIdx]
	tween(underwaterCC, 0.8, {
		TintColor = z.waterColor,
		Brightness = z.brightness,
		Saturation = z.saturation,
		Contrast = 0.05 + math.min(zoneIdx, 10) * 0.02,
	})
	plankton.Rate = z.particleRate
	plankton.Color = ColorSequence.new(z.accent, Color3.new(1, 1, 1))
	for _, r in rays do
		r.Color = z.waterColor:Lerp(Color3.new(1, 1, 1), 0.6)
	end
	if isUnder then
		Effects.applyFog(zoneIdx)
	end
end

function Effects.applyFog(zoneIdx: number)
	local z = Config.ZONES[math.max(zoneIdx, 1)]
	-- deeper = darker fog, but neon stages stay bright and colorful
	local depthStep = math.min(zoneIdx, 7)
	local darken = if z.neon then 0.2 else 0.35 + depthStep * 0.05
	Lighting.FogColor = z.waterColor:Lerp(Color3.fromRGB(20, 30, 70), darken)
	Lighting.FogStart = 10
	Lighting.FogEnd = if z.neon then 150 else 170 - depthStep * 8
end

function Effects.setUnderwater(under: boolean)
	underwaterCC.Enabled = under
	if under then
		Effects.applyFog(math.max(currentZone, 1))
		underwaterBlur.Size = 2
		for _, r in rays do
			r.Transparency = 0.86
		end
		plankton.Enabled = true
	else
		Lighting.FogEnd = defaultFogEnd
		Lighting.FogStart = 0
		underwaterBlur.Size = 0
		for _, r in rays do
			r.Transparency = 1
		end
		plankton.Enabled = false
	end
end

function Effects.isUnderwater(): boolean
	return isUnder
end

-- 3D coin burst (small gold cubes) at a world position
function Effects.coinBurst(pos: Vector3, count: number)
	for i = 1, count do
		local c = newPart("Coin", Vector3.new(0.7, 0.7, 0.2), Color3.fromRGB(255, 210, 40), Enum.Material.Neon)
		c.CFrame = CFrame.new(pos)
		c.Parent = fxFolder
		local a = i / count * math.pi * 2
		local target = pos + Vector3.new(math.cos(a) * 4, 3 + (i % 3), math.sin(a) * 4)
		tween(c, 0.4, { CFrame = CFrame.new(target) * CFrame.Angles(0, a * 3, 0) }, Enum.EasingStyle.Quad)
		task.delay(0.4, function()
			tween(c, 0.3, { CFrame = CFrame.new(target + Vector3.new(0, -2, 0)), Transparency = 1 })
		end)
		task.delay(0.75, function()
			c:Destroy()
		end)
	end
end

return Effects
