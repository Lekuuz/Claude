--!strict
-- Blocky pixel-cartoon models for fish and food, built from parts.
-- Every model: anchored, non-colliding parts, PrimaryPart = "Body"/"Core". Fish face -Z (LookVector).
local Config = require(script.Parent.Config)

local Models = {}

local SPARKLE_TEX = "rbxasset://textures/particles/sparkles_main.dds"

local function P(model: Model, name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

local function eyes(m: Model, s: number, x: number, y: number, z: number, big: number?)
	local e = (big or 0.55) * s
	for _, side in { -1, 1 } do
		P(m, "Eye", Vector3.new(0.12 * s, e, e), CFrame.new(side * x * s, y * s, z * s), Color3.new(1, 1, 1))
		P(m, "Pupil", Vector3.new(0.14 * s, e * 0.5, e * 0.5), CFrame.new(side * (x + 0.02) * s, y * s, (z - 0.06) * s), Color3.fromRGB(20, 20, 30))
	end
end

function Models.addSparkle(parent: BasePart, color: Color3, rate: number?)
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "Sparkle"
	pe.Texture = SPARKLE_TEX
	pe.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	pe.LightEmission = 1
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
	pe.Lifetime = NumberRange.new(0.6, 1)
	pe.Rate = rate or 6
	pe.Speed = NumberRange.new(1, 2)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Parent = parent
end

-- builds around the origin, then the caller pivots it into place
function Models.buildFish(fishId: string): Model
	local f = Config.FISH_BY_ID[fishId]
	assert(f, "unknown fish " .. tostring(fishId))
	local s = f.size
	local m = Instance.new("Model")
	m.Name = f.id
	local body: Part
	local glowMat = if f.glow then Enum.Material.Neon else Enum.Material.SmoothPlastic
	if f.shape == "puffer" then
		body = P(m, "Body", Vector3.new(2.4, 2.2, 2.4) * s, CFrame.new(), f.body)
		for _, d in { Vector3.xAxis, -Vector3.xAxis, Vector3.yAxis, -Vector3.yAxis, Vector3.zAxis } do
			for k = -1, 1, 2 do
				local off = d * 1.25 * s + (if math.abs(d.Y) > 0 then Vector3.new(k * 0.6 * s, 0, 0) else Vector3.new(0, k * 0.6 * s, 0))
				P(m, "Spike", Vector3.new(0.35, 0.35, 0.35) * s, CFrame.new(off), f.fin)
			end
		end
		eyes(m, s, 1.2, 0.4, -0.8, 0.7)
		P(m, "Mouth", Vector3.new(0.6, 0.3, 0.1) * s, CFrame.new(0, -0.2 * s, -1.22 * s), Color3.fromRGB(200, 60, 60))
		P(m, "Tail", Vector3.new(0.25, 1.1, 0.8) * s, CFrame.new(0, 0, 1.55 * s), f.fin)
	elseif f.shape == "jelly" then
		body = P(m, "Body", Vector3.new(2.4, 1.6, 2.4) * s, CFrame.new(), f.body, Enum.Material.Neon)
		body.Transparency = 0.25
		P(m, "Cap", Vector3.new(1.6, 0.6, 1.6) * s, CFrame.new(0, 1.05 * s, 0), f.body:Lerp(Color3.new(1, 1, 1), 0.4), Enum.Material.Neon).Transparency = 0.2
		for i = 0, 3 do
			local a = i * math.pi / 2 + math.pi / 4
			P(m, if i == 0 then "Tail" else "Tentacle", Vector3.new(0.3, 2.2, 0.3) * s, CFrame.new(math.cos(a) * 0.7 * s, -1.8 * s, math.sin(a) * 0.7 * s), f.fin, Enum.Material.Neon)
		end
		eyes(m, s, 0.7, 0.1, -1.21, 0.4)
	elseif f.shape == "shark" then
		body = P(m, "Body", Vector3.new(2.2, 1.9, 5.6) * s, CFrame.new(), f.body)
		P(m, "Belly", Vector3.new(2.0, 0.6, 5.0) * s, CFrame.new(0, -0.75 * s, -0.1 * s), f.fin)
		P(m, "Snout", Vector3.new(1.8, 1.4, 1.2) * s, CFrame.new(0, 0.1 * s, -3.2 * s), f.body)
		P(m, "Dorsal", Vector3.new(0.3, 1.6, 1.4) * s, CFrame.new(0, 1.6 * s, 0.2 * s) * CFrame.Angles(math.rad(-25), 0, 0), f.body:Lerp(Color3.new(0, 0, 0), 0.15))
		P(m, "Tail", Vector3.new(0.3, 2.6, 1.2) * s, CFrame.new(0, 0.3 * s, 3.3 * s) * CFrame.Angles(math.rad(-20), 0, 0), f.body:Lerp(Color3.new(0, 0, 0), 0.15), glowMat)
		for _, side in { -1, 1 } do
			P(m, "SideFin", Vector3.new(1.6, 0.25, 0.9) * s, CFrame.new(side * 1.5 * s, -0.6 * s, -0.6 * s) * CFrame.Angles(0, 0, side * math.rad(-25)), f.body)
		end
		for t = -2, 2 do
			P(m, "Tooth", Vector3.new(0.22, 0.3, 0.1) * s, CFrame.new(t * 0.32 * s, -0.35 * s, -3.82 * s), Color3.new(1, 1, 1))
		end
		eyes(m, s, 0.92, 0.35, -3.1, 0.45)
		if f.stripe then
			P(m, "Stripe", Vector3.new(2.25, 1.95, 0.5) * s, CFrame.new(0, 0, -0.8 * s), f.stripe, Enum.Material.Neon)
			P(m, "Stripe", Vector3.new(2.25, 1.95, 0.5) * s, CFrame.new(0, 0, 1.2 * s), f.stripe, Enum.Material.Neon)
		end
	elseif f.shape == "angler" then
		body = P(m, "Body", Vector3.new(2.4, 2.0, 2.8) * s, CFrame.new(), f.body)
		P(m, "Jaw", Vector3.new(2.2, 0.6, 1.0) * s, CFrame.new(0, -0.9 * s, -1.3 * s), f.body:Lerp(Color3.new(0, 0, 0), 0.2))
		for t = -2, 2 do
			P(m, "Tooth", Vector3.new(0.2, 0.35, 0.1) * s, CFrame.new(t * 0.4 * s, -0.45 * s, -1.45 * s), Color3.new(1, 1, 1))
		end
		P(m, "Stalk", Vector3.new(0.15, 0.15, 1.8) * s, CFrame.new(0, 1.5 * s, -1.4 * s) * CFrame.Angles(math.rad(30), 0, 0), f.fin)
		local bulb = P(m, "Lure", Vector3.new(0.6, 0.6, 0.6) * s, CFrame.new(0, 1.9 * s, -2.3 * s), Color3.fromRGB(255, 255, 150), Enum.Material.Neon)
		local light = Instance.new("PointLight")
		light.Color = bulb.Color
		light.Range = 10
		light.Brightness = 2
		light.Parent = bulb
		P(m, "Tail", Vector3.new(0.25, 1.4, 1.0) * s, CFrame.new(0, 0, 1.8 * s), f.fin, Enum.Material.Neon)
		eyes(m, s, 1.21, 0.5, -0.9, 0.45)
	else
		body = P(m, "Body", Vector3.new(1.4, 1.5, 2.8) * s, CFrame.new(), f.body)
		P(m, "Head", Vector3.new(1.2, 1.2, 0.7) * s, CFrame.new(0, -0.05 * s, -1.6 * s), f.body:Lerp(Color3.new(1, 1, 1), 0.15))
		P(m, "Tail", Vector3.new(0.25, 1.5, 1.1) * s, CFrame.new(0, 0, 1.9 * s), f.fin, glowMat)
		P(m, "Dorsal", Vector3.new(0.2, 0.7, 1.4) * s, CFrame.new(0, 1.05 * s, 0.1 * s), f.fin, glowMat)
		for _, side in { -1, 1 } do
			P(m, "SideFin", Vector3.new(0.5, 0.2, 0.7) * s, CFrame.new(side * 0.85 * s, -0.3 * s, -0.4 * s) * CFrame.Angles(0, 0, side * math.rad(-30)), f.fin)
		end
		if f.stripe then
			P(m, "Stripe", Vector3.new(1.45, 1.55, 0.35) * s, CFrame.new(0, 0, -0.6 * s), f.stripe)
			P(m, "Stripe", Vector3.new(1.45, 1.55, 0.35) * s, CFrame.new(0, 0, 0.6 * s), f.stripe)
		end
		eyes(m, s, 0.62, 0.15, -1.75, 0.45)
	end
	if f.glow and f.shape ~= "angler" then
		local l = Instance.new("PointLight")
		l.Color = f.body
		l.Range = 8
		l.Brightness = 1.2
		l.Parent = body
	end
	if f.sparkle then
		Models.addSparkle(body, Config.RARITIES[f.rarity].color, 8)
	end
	m.PrimaryPart = body
	m:SetAttribute("FishId", f.id)
	return m
end

function Models.buildFood(foodId: string): Model
	local f = Config.FOOD_BY_ID[foodId]
	assert(f, "unknown food " .. tostring(foodId))
	local m = Instance.new("Model")
	m.Name = "Food_" .. f.id
	local mat = if f.rare then Enum.Material.Neon else Enum.Material.SmoothPlastic
	local core: Part
	if f.shape == "carrot" then
		core = P(m, "Core", Vector3.new(0.9, 0.9, 0.9), CFrame.new(), f.color, mat)
		P(m, "Mid", Vector3.new(0.65, 0.7, 0.65), CFrame.new(0, -0.75, 0), f.color, mat)
		P(m, "Tip", Vector3.new(0.35, 0.6, 0.35), CFrame.new(0, -1.3, 0), f.color, mat)
		P(m, "Leaf", Vector3.new(0.25, 0.8, 0.25), CFrame.new(-0.2, 0.8, 0), Color3.fromRGB(80, 210, 70))
		P(m, "Leaf", Vector3.new(0.25, 0.9, 0.25), CFrame.new(0.2, 0.85, 0), Color3.fromRGB(60, 190, 60))
	elseif f.shape == "bread" then
		core = P(m, "Core", Vector3.new(1.4, 0.8, 1.0), CFrame.new(), f.color)
		P(m, "Crust", Vector3.new(1.45, 0.35, 1.05), CFrame.new(0, 0.5, 0), Color3.fromRGB(190, 120, 60))
	elseif f.shape == "worm" then
		core = P(m, "Core", Vector3.new(0.45, 0.45, 0.45), CFrame.new(), f.color)
		for i = 1, 4 do
			P(m, "Seg", Vector3.new(0.42, 0.42, 0.42), CFrame.new(math.sin(i) * 0.3, 0, i * 0.42), f.color:Lerp(Color3.new(1, 1, 1), (i % 2) * 0.15))
		end
	elseif f.shape == "corn" then
		core = P(m, "Core", Vector3.new(0.8, 1.6, 0.8), CFrame.new(), f.color)
		P(m, "Husk", Vector3.new(0.85, 0.6, 0.3), CFrame.new(0, -0.6, 0.35), Color3.fromRGB(110, 200, 80))
		P(m, "Husk", Vector3.new(0.3, 0.6, 0.85), CFrame.new(0.35, -0.6, 0), Color3.fromRGB(90, 180, 70))
	elseif f.shape == "cheese" then
		local w = Instance.new("WedgePart")
		w.Name = "Core"
		w.Anchored = true
		w.CanCollide = false
		w.CanQuery = false
		w.CanTouch = false
		w.Size = Vector3.new(1.0, 0.9, 1.4)
		w.Color = f.color
		w.Material = Enum.Material.SmoothPlastic
		w.Parent = m
		P(m, "Hole", Vector3.new(1.02, 0.22, 0.22), CFrame.new(0, -0.15, 0.3), Color3.fromRGB(230, 170, 40))
		m.PrimaryPart = w
		m:SetAttribute("FoodId", f.id)
		return m
	else -- pellet
		core = P(m, "Core", Vector3.new(0.7, 0.7, 0.7), CFrame.new(), f.color)
		P(m, "Bit", Vector3.new(0.45, 0.45, 0.45), CFrame.new(0.45, 0.2, 0.1), f.color:Lerp(Color3.new(1, 1, 1), 0.2))
		P(m, "Bit", Vector3.new(0.4, 0.4, 0.4), CFrame.new(-0.35, -0.2, 0.3), f.color:Lerp(Color3.new(0, 0, 0), 0.15))
	end
	if f.rare then
		Models.addSparkle(core, f.color, 14)
		local l = Instance.new("PointLight")
		l.Color = f.color
		l.Range = 10
		l.Brightness = 2
		l.Parent = core
	end
	m.PrimaryPart = core
	m:SetAttribute("FoodId", f.id)
	return m
end

-- GOLD / RAINBOW variants ----------------------------------------------------------------
-- Gold: shiny gold foil + gold sparkles + glow. Rainbow: the model gets the "RainbowFish" tag and
-- every client cycles its colors (Effects animates all tagged models, also inside ViewportFrames).
local KEEP = { Eye = true, Pupil = true, Tooth = true, Mouth = true }
function Models.applyVariant(m: Model, variant: string?)
	if variant ~= "Gold" and variant ~= "Rainbow" then
		return
	end
	m:SetAttribute("Variant", variant)
	local body = m.PrimaryPart
	local i = 0
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") and not KEEP[p.Name] then
			i += 1
			if variant == "Gold" then
				local _, _, v = p.Color:ToHSV()
				p.Color = Color3.fromRGB(255, 196, 40):Lerp(Color3.fromRGB(255, 240, 150), math.clamp(v - 0.5, 0, 0.5))
				p.Material = Enum.Material.Foil
				p.Reflectance = 0.25
			else
				p:SetAttribute("HueOffset", (i * 0.13) % 1)
				p.Material = if p.Name == "Body" then Enum.Material.SmoothPlastic else Enum.Material.Neon
			end
		end
	end
	if body then
		local old = body:FindFirstChild("Sparkle")
		if old then
			old:Destroy()
		end
		Models.addSparkle(body, if variant == "Gold" then Color3.fromRGB(255, 215, 60) else Color3.fromRGB(255, 120, 255), 14)
		local l = body:FindFirstChildOfClass("PointLight") or Instance.new("PointLight")
		l.Color = if variant == "Gold" then Color3.fromRGB(255, 210, 80) else Color3.fromRGB(255, 150, 255)
		l.Range = 12
		l.Brightness = 2
		l.Parent = body
	end
	if variant == "Rainbow" then
		m:AddTag("RainbowFish")
	end
end

-- fish model for a bag entry / slot key (handles "Id@Gold")
function Models.buildFishVariant(fishId: string, variant: string?): Model
	local m = Models.buildFish(fishId)
	Models.applyVariant(m, variant)
	return m
end

-- scale a whole model (used for tiny pets)
function Models.scale(m: Model, k: number)
	m:ScaleTo(k)
end

return Models
