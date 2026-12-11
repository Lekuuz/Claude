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

-- STUD TEXTURE ---------------------------------------------------------------------------
-- Every fish wears the same stud texture as the UI panels (UIKit.STUD_TEXTURE). It is tinted with
-- the part's colour, so a green trout gets green studs, gold fish gold studs and rainbow fish
-- rainbow studs (Effects keeps the texture colour in step with the part).
Models.STUD_TEXTURE = "rbxassetid://78617852328385"
Models.STUD_TILE = 0.55 -- studs per texture tile on a size-1 fish (scaled fish are fixed up by FishAnim)

-- parts that keep their own look (no studs, never turned gold / rainbow)
local PLAIN = { Eye = true, EyeRim = true, Pupil = true, Glint = true, Tooth = true, Mouth = true, Lure = true }

local function studs(p: BasePart, tile: number)
	local faces = { Enum.NormalId.Top, Enum.NormalId.Left, Enum.NormalId.Right }
	-- front / back only when that face is big enough to be seen
	if p.Size.X * p.Size.Y >= 0.35 * tile * tile * 4 then
		table.insert(faces, Enum.NormalId.Front)
		table.insert(faces, Enum.NormalId.Back)
	end
	for _, face in faces do
		local t = Instance.new("Texture")
		t.Name = "Studs"
		t.Texture = Models.STUD_TEXTURE
		t.Face = face
		t.StudsPerTileU = tile
		t.StudsPerTileV = tile
		t.Color3 = p.Color
		t.Parent = p
	end
	p:SetAttribute("StudTile", tile)
end

-- keeps the stud tint equal to the part colour (gold / rainbow / zone recolours)
function Models.syncStuds(p: BasePart)
	for _, t in p:GetChildren() do
		if t:IsA("Texture") and t.Name == "Studs" then
			t.Color3 = p.Color
		end
	end
end

local function W(model: Model, name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material?): WedgePart
	local p = Instance.new("WedgePart")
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
	p.Parent = model
	return p
end

-- BREEDS ---------------------------------------------------------------------------------
-- Body plans for the blocky "fish" shape. Sizes are for a size-1 fish (Config fish.size scales
-- them). prof = body height from head (first) to tail (last) slice.
--   snout: wedge | blunt | long | jaw      dorsal: fin | tall | spiky | back | rear
--   tail: fork | round | long | fan       pattern (default for the breed): stripe / spots / bands / patches
type Breed = {
	len: number, h: number, w: number, prof: { number }, belly: number,
	snout: string, dorsal: string, tail: string, pattern: string,
	eye: number, whiskers: number?, adipose: boolean?, anal: string?,
}
Models.BREEDS = {
	trout = { len = 4.4, h = 1.95, w = 1.45, prof = { 0.8, 1, 0.97, 0.8, 0.52 }, belly = 0.36, snout = "wedge", dorsal = "fin", tail = "fork", pattern = "stripe spots", eye = 0.5, adipose = true },
	salmon = { len = 5.2, h = 1.75, w = 1.3, prof = { 0.7, 1, 0.95, 0.75, 0.45 }, belly = 0.42, snout = "jaw", dorsal = "fin", tail = "fork", pattern = "stripe spots", eye = 0.45, adipose = true },
	minnow = { len = 3.8, h = 1.15, w = 0.9, prof = { 0.8, 1, 0.95, 0.8, 0.55 }, belly = 0.4, snout = "blunt", dorsal = "fin", tail = "fork", pattern = "stripe", eye = 0.55 },
	round = { len = 3.6, h = 1.9, w = 1.4, prof = { 0.8, 1, 1, 0.85, 0.55 }, belly = 0.36, snout = "blunt", dorsal = "fin", tail = "round", pattern = "bands", eye = 0.6 },
	carp = { len = 4.4, h = 2.0, w = 1.5, prof = { 0.75, 1, 1, 0.85, 0.5 }, belly = 0.34, snout = "blunt", dorsal = "back", tail = "round", pattern = "spots", eye = 0.45, whiskers = 0.6 },
	tang = { len = 3.4, h = 2.6, w = 0.8, prof = { 0.62, 1, 1, 0.85, 0.45 }, belly = 0.3, snout = "wedge", dorsal = "tall", tail = "fan", pattern = "bands", eye = 0.5, anal = "tall" },
	bass = { len = 4.8, h = 1.9, w = 1.4, prof = { 0.85, 1, 0.95, 0.78, 0.5 }, belly = 0.36, snout = "jaw", dorsal = "spiky", tail = "fork", pattern = "stripe", eye = 0.5 },
	koi = { len = 5.0, h = 1.6, w = 1.3, prof = { 0.75, 1, 0.95, 0.78, 0.5 }, belly = 0.3, snout = "blunt", dorsal = "back", tail = "long", pattern = "patches", eye = 0.42, whiskers = 0.5 },
	catfish = { len = 5.4, h = 1.3, w = 1.6, prof = { 0.85, 1, 0.9, 0.7, 0.45 }, belly = 0.36, snout = "blunt", dorsal = "fin", tail = "round", pattern = "spots", eye = 0.35, whiskers = 1.4 },
	pike = { len = 6.2, h = 1.2, w = 1.0, prof = { 0.6, 0.9, 1, 0.9, 0.6 }, belly = 0.36, snout = "long", dorsal = "rear", tail = "fork", pattern = "spots", eye = 0.45 },
} :: { [string]: Breed }

-- marks a part for the swim animation (ReplicatedStorage.Shared.Models + client FishAnim).
-- All numbers are in the space of the Body part on an unscaled fish.
--   kind: bend (body wave) | tail | finL | finR | dorsal | whisker | tentacle
local function rig(body: BasePart, p: BasePart, kind: string, joint: Vector3?, bend: number?)
	p:SetAttribute("Rig", kind)
	p:SetAttribute("RigRest", body.CFrame:ToObjectSpace(p.CFrame))
	p:SetAttribute("RigJoint", body.CFrame:PointToObjectSpace(joint or p.Position))
	p:SetAttribute("RigBend", bend or 0)
end

local function seedOf(id: string): number
	local n = 0
	for i = 1, #id do
		n = (n * 31 + string.byte(id, i)) % 2147483647
	end
	return n
end

-- the blocky fish from the concept art: a chunky body made of slices (back colour over a pale
-- belly), sloped snout with a cream jaw and a mouth line, glossy eyes, side stripe and spots,
-- angled fins and a fan tail. Everything comes from the breed + the fish's own colours.
local function buildBreedFish(m: Model, f: any, s: number): Part
	local B = Models.BREEDS[f.breed or "trout"] or Models.BREEDS.trout
	local pattern = f.pattern or B.pattern
	local has = function(word: string): boolean
		return string.find(pattern, word, 1, true) ~= nil
	end
	local rng = Random.new(seedOf(f.id))
	local glowMat = if f.glow then Enum.Material.Neon else nil
	local back = f.body
	local bellyC = f.belly or back:Lerp(Color3.fromRGB(250, 240, 214), 0.7)
	local finC = f.fin
	local stripeC = f.stripe or back:Lerp(Color3.fromRGB(235, 110, 110), 0.6)
	local spotC = f.spot or back:Lerp(Color3.fromRGB(20, 25, 20), 0.65)
	local tile = Models.STUD_TILE * s
	local textured: { BasePart } = {}
	local function T(p: BasePart): BasePart
		table.insert(textured, p)
		return p
	end

	local L, H, Wd = B.len * s, B.h * s, B.w * s
	local n = #B.prof
	local Lb = L * 0.76 -- body; the rest is snout + tail
	local sl = Lb / n
	local zHead, zTail = -Lb / 2, Lb / 2
	local mid = math.ceil(n / 2)
	local function sliceH(i: number): number
		return H * B.prof[math.clamp(i, 1, n)]
	end
	local function sliceW(i: number): number
		return Wd * (0.72 + 0.28 * B.prof[math.clamp(i, 1, n)])
	end
	local function sliceZ(i: number): number
		return zHead + (i - 0.5) * sl
	end
	local function sliceAt(z: number): number
		return math.clamp(math.floor((z - zHead) / sl) + 1, 1, n)
	end
	-- body wave weight: 0 in the middle, 1 at the tail, a little counter-swing at the head
	local function bendAt(z: number): number
		return if z >= 0 then math.clamp(z / zTail, 0, 1) else math.clamp(z / zHead, 0, 1) * -0.35
	end

	-- 1) body slices -------------------------------------------------------------------
	local body: Part = nil :: any
	local parts: { { p: BasePart, z: number } } = {}
	for i = 1, n do
		local h, w, z = sliceH(i), sliceW(i), sliceZ(i)
		local bh = h * B.belly
		local top = T(P(m, if i == mid then "Body" else "Back", Vector3.new(w, h - bh, sl + 0.02), CFrame.new(0, -h / 2 + bh + (h - bh) / 2, z), back))
		local bel = T(P(m, "Belly", Vector3.new(w * 0.96, bh, sl + 0.02), CFrame.new(0, -h / 2 + bh / 2, z), bellyC))
		if i == mid then
			body = top :: any
		end
		table.insert(parts, { p = top, z = z })
		table.insert(parts, { p = bel, z = z })
	end

	local function add(p: BasePart, z: number?)
		table.insert(parts, { p = p, z = z or p.Position.Z })
		return p
	end

	-- 2) snout + jaw + mouth ----------------------------------------------------------------
	do
		local h1, w1 = sliceH(1), sliceW(1)
		local ls, hs = sl * 0.8, h1 * 0.62
		if B.snout == "blunt" then
			ls, hs = sl * 0.45, h1 * 0.78
		elseif B.snout == "long" then
			ls, hs = sl * 1.6, h1 * 0.45
		elseif B.snout == "jaw" then
			ls, hs = sl * 0.75, h1 * 0.66
		end
		local zs = zHead - ls / 2
		local y0 = -h1 / 2
		local jawH = hs * 0.42
		local jawDrop = if B.snout == "jaw" then 0.12 * s else 0
		local jawLen = if B.snout == "jaw" then ls * 1.12 else ls * 0.92
		-- upper snout (body colour) with a sloped top
		add(T(P(m, "Snout", Vector3.new(w1 * 0.82, hs - jawH, ls), CFrame.new(0, y0 + jawH + (hs - jawH) / 2, zs), back)))
		add(T(W(m, "SnoutTop", Vector3.new(w1 * 0.9, h1 - hs, ls), CFrame.new(0, y0 + hs + (h1 - hs) / 2, zs), back)))
		-- lower jaw (pale) and the mouth line between them
		add(T(P(m, "Jaw", Vector3.new(w1 * 0.78, jawH, jawLen), CFrame.new(0, y0 + jawH / 2 - jawDrop, zHead - jawLen / 2), bellyC)))
		add(P(m, "Mouth", Vector3.new(w1 * 0.88, 0.07 * s, ls * 0.75), CFrame.new(0, y0 + jawH - jawDrop * 0.5, zHead - ls * 0.42), Color3.fromRGB(45, 35, 35)))
		-- eyes: grey rim, glossy black eye, white glint (like the concept art)
		local e = B.eye * s
		local ex, ey, ez = w1 / 2, h1 * 0.12, zHead + sl * 0.42
		for _, side in { -1, 1 } do
			add(P(m, "EyeRim", Vector3.new(0.06 * s, e * 1.18, e * 1.18), CFrame.new(side * (ex + 0.02 * s), ey, ez), Color3.fromRGB(150, 150, 150)))
			local eye = add(P(m, "Eye", Vector3.new(0.1 * s, e, e), CFrame.new(side * (ex + 0.05 * s), ey, ez), Color3.fromRGB(18, 18, 24)))
			eye.Reflectance = 0.15
			add(P(m, "Glint", Vector3.new(0.12 * s, e * 0.3, e * 0.3), CFrame.new(side * (ex + 0.06 * s), ey + e * 0.18, ez - e * 0.18), Color3.new(1, 1, 1)))
		end
		-- whiskers (carp, koi, catfish)
		if B.whiskers then
			local wl = B.whiskers * s
			for _, side in { -1, 1 } do
				for k = 0, 1 do
					local root = Vector3.new(side * w1 * 0.38, y0 + jawH * (0.6 + k * 0.6), zHead - ls * 0.75)
					local dir = CFrame.Angles(math.rad(-20 - k * 15), -side * math.rad(35 + k * 20), 0)
					local cf = CFrame.new(root) * dir * CFrame.new(0, 0, -wl / 2)
					local wp = P(m, "Whisker", Vector3.new(0.08 * s, 0.08 * s, wl), cf, finC:Lerp(back, 0.5))
					table.insert(parts, { p = wp, z = root.Z, kind = "whisker", joint = root } :: any)
				end
			end
		end
	end

	-- 3) pattern ------------------------------------------------------------------------
	if has("stripe") then
		for i = 2, n do
			local h, w, z = sliceH(i), sliceW(i), sliceZ(i)
			local sh = h * (if i == n then 0.16 else 0.22)
			add(T(P(m, "Stripe", Vector3.new(w + 0.05 * s, sh, sl + 0.03), CFrame.new(0, -h / 2 + h * B.belly + sh * 0.4, z), stripeC, glowMat)))
		end
	end
	if has("bands") then
		for _, i in { 2, 4 } do
			if i <= n then
				local h, w, z = sliceH(i), sliceW(i), sliceZ(i)
				add(T(P(m, "Band", Vector3.new(w + 0.06 * s, h + 0.04 * s, sl * 0.38), CFrame.new(0, 0, z), stripeC, glowMat)))
			end
		end
	end
	if has("spots") then
		local count = if B.len > 5 then 6 else 4
		for _, side in { -1, 1 } do
			for k = 1, count do
				local z = zHead + sl * 0.9 + (Lb - sl * 1.4) * (k - 0.5) / count + rng:NextNumber(-0.15, 0.15) * sl
				local i = sliceAt(z)
				local h, w = sliceH(i), sliceW(i)
				local yMin = -h / 2 + h * B.belly + h * 0.22
				local yMax = h / 2 - h * 0.14
				local y = yMin + (yMax - yMin) * rng:NextNumber(0.1, 0.9)
				local sz = 0.2 * s * rng:NextNumber(0.85, 1.2)
				add(P(m, "Spot", Vector3.new(0.05 * s, sz, sz), CFrame.new(side * (w / 2 + 0.03 * s), y, z), spotC))
			end
		end
	end
	if has("patches") then
		for k = 1, 3 do
			local z = zHead + sl * (0.6 + (n - 1.2) * (k - 0.5) / 3) + rng:NextNumber(-0.2, 0.2) * sl
			local i = sliceAt(z)
			local h, w = sliceH(i), sliceW(i)
			local ph, pl = h * rng:NextNumber(0.3, 0.45), sl * rng:NextNumber(0.6, 0.95)
			add(T(P(m, "Patch", Vector3.new(w + 0.05 * s, ph, pl), CFrame.new(0, h / 2 - ph / 2 + 0.03 * s, z), stripeC, glowMat)))
		end
	end

	-- 4) fins ---------------------------------------------------------------------------
	local function topY(i: number): number
		return sliceH(i) / 2
	end
	-- dorsal
	if B.dorsal == "fin" or B.dorsal == "rear" then
		local i = if B.dorsal == "rear" then n else mid
		local dh, dl = H * 0.42, sl * 1.3
		local z = sliceZ(i) + (if B.dorsal == "rear" then -sl * 0.2 else 0)
		local d = T(W(m, "Dorsal", Vector3.new(0.16 * s, dh, dl), CFrame.new(0, topY(i) + dh / 2 - 0.05 * s, z), finC, glowMat))
		table.insert(parts, { p = d, z = z, kind = "dorsal", joint = Vector3.new(0, topY(i), z) } :: any)
	elseif B.dorsal == "tall" then
		local dh, dl = H * 0.34, sl * 2.6
		local z = sliceZ(mid) + sl * 0.2
		local d = T(W(m, "Dorsal", Vector3.new(0.14 * s, dh, dl), CFrame.new(0, topY(mid) + dh / 2 - 0.08 * s, z), finC, glowMat))
		table.insert(parts, { p = d, z = z, kind = "dorsal", joint = Vector3.new(0, topY(mid), z) } :: any)
	elseif B.dorsal == "spiky" then
		for k = 0, 3 do
			local z = sliceZ(2) + k * sl * 0.38
			local sh = H * (0.38 - k * 0.04)
			local sp = T(P(m, "Spine", Vector3.new(0.1 * s, sh, 0.14 * s), CFrame.new(0, topY(2) + sh / 2 - 0.05 * s, z) * CFrame.Angles(math.rad(18), 0, 0), finC, glowMat))
			table.insert(parts, { p = sp, z = z, kind = "dorsal", joint = Vector3.new(0, topY(2), z) } :: any)
		end
		local z = sliceZ(4)
		local d = T(W(m, "Dorsal", Vector3.new(0.14 * s, H * 0.3, sl * 1.1), CFrame.new(0, topY(4) + H * 0.15 - 0.05 * s, z), finC, glowMat))
		table.insert(parts, { p = d, z = z, kind = "dorsal", joint = Vector3.new(0, topY(4), z) } :: any)
	else -- "back": a long low ridge
		local dl = sl * 2.4
		local z = sliceZ(mid) + sl * 0.3
		local d = T(P(m, "Dorsal", Vector3.new(0.14 * s, H * 0.16, dl), CFrame.new(0, topY(mid) + H * 0.06, z), finC, glowMat))
		add(T(W(m, "DorsalFront", Vector3.new(0.14 * s, H * 0.2, sl * 0.5), CFrame.new(0, topY(mid) + H * 0.08, z - dl / 2 - sl * 0.2), finC, glowMat)))
		table.insert(parts, { p = d, z = z, kind = "dorsal", joint = Vector3.new(0, topY(mid), z) } :: any)
	end
	if B.adipose then
		add(T(P(m, "Adipose", Vector3.new(0.12 * s, H * 0.14, sl * 0.35), CFrame.new(0, topY(n) + H * 0.05, sliceZ(n)), finC)))
	end
	-- pectoral fins (they flap)
	do
		local i = 2
		local h, w, z = sliceH(i), sliceW(i), sliceZ(i) - sl * 0.1
		local fl, fh = sl * 0.9, H * 0.3
		for _, side in { -1, 1 } do
			local root = Vector3.new(side * w / 2, -h * 0.22, z)
			local cf = CFrame.new(root) * CFrame.Angles(0, 0, side * math.rad(55)) * CFrame.new(0, -fh / 2 + 0.05 * s, fl * 0.3)
			local fp = T(W(m, "SideFin", Vector3.new(0.1 * s, fh, fl), cf * CFrame.Angles(0, math.pi, 0), finC, glowMat))
			table.insert(parts, { p = fp, z = z, kind = if side < 0 then "finL" else "finR", joint = root } :: any)
		end
	end
	-- pelvic + anal fins (hang under the belly)
	do
		local function under(i: number, size: Vector3, name: string)
			local z = sliceZ(i)
			local cf = CFrame.new(0, -sliceH(i) / 2 - size.Y / 2 + 0.05 * s, z) * CFrame.Angles(0, 0, math.pi)
			add(T(W(m, name, size, cf, finC, glowMat)))
		end
		under(mid, Vector3.new(0.12 * s, H * 0.18, sl * 0.6), "Pelvic")
		if B.anal == "tall" then
			under(n - 1, Vector3.new(0.12 * s, H * 0.3, sl * 1.8), "Anal")
		else
			under(n, Vector3.new(0.12 * s, H * 0.18, sl * 0.6), "Anal")
		end
	end

	-- 5) tail -------------------------------------------------------------------------
	do
		local hT = sliceH(n) * 2.1
		local lt = L * 0.22
		local spread = math.rad(14)
		if B.tail == "long" then
			lt, hT, spread = L * 0.34, sliceH(n) * 2.3, math.rad(10)
		elseif B.tail == "round" then
			spread = 0
		elseif B.tail == "fan" then
			hT, spread = sliceH(n) * 2.6, math.rad(4)
		end
		local joint = Vector3.new(0, 0, zTail)
		local tailParts = {}
		-- the "Tail" part: the stalk the fin grows from (FishSim knows this name)
		table.insert(tailParts, T(P(m, "Tail", Vector3.new(0.2 * s, sliceH(n) * 0.75, lt * 0.38), CFrame.new(0, 0, zTail + lt * 0.18), finC, glowMat)))
		if B.tail == "round" then
			table.insert(tailParts, T(P(m, "TailFin", Vector3.new(0.16 * s, hT * 0.7, lt * 0.62), CFrame.new(0, 0, zTail + lt * 0.6), finC, glowMat)))
			table.insert(tailParts, T(W(m, "TailFin", Vector3.new(0.16 * s, hT * 0.15, lt * 0.62), CFrame.new(0, hT * 0.425, zTail + lt * 0.6), finC, glowMat)))
			table.insert(tailParts, T(W(m, "TailFin", Vector3.new(0.16 * s, hT * 0.15, lt * 0.62), CFrame.new(0, -hT * 0.425, zTail + lt * 0.6) * CFrame.Angles(0, 0, math.pi), finC, glowMat)))
		else
			-- two lobes: thin at the stalk, wide at the end, tilted apart for the forked look
			local base = CFrame.new(0, 0, zTail + lt * 0.12)
			local up = base * CFrame.Angles(-spread, 0, 0) * CFrame.new(0, hT / 4, lt / 2)
			local dn = base * CFrame.Angles(spread, 0, 0) * CFrame.new(0, -hT / 4, lt / 2) * CFrame.Angles(0, 0, math.pi)
			table.insert(tailParts, T(W(m, "TailFin", Vector3.new(0.16 * s, hT / 2, lt), up, finC, glowMat)))
			table.insert(tailParts, T(W(m, "TailFin", Vector3.new(0.16 * s, hT / 2, lt), dn, finC, glowMat)))
		end
		for _, tp in tailParts do
			table.insert(parts, { p = tp, z = zTail, kind = "tail", joint = joint } :: any)
		end
	end

	-- 6) studs + animation rig -----------------------------------------------------------
	for _, p in textured do
		studs(p, tile)
	end
	for _, e in parts :: { any } do
		if e.p ~= body then
			rig(body, e.p, e.kind or "bend", e.joint, bendAt(e.z))
		end
	end
	return body
end

-- old shapes (puffer, jelly, shark, angler) get studs + a rig from their part names
local function rigShape(m: Model, body: BasePart, shape: string, s: number)
	for _, p in m:GetDescendants() do
		if not p:IsA("BasePart") then
			continue
		end
		if not PLAIN[p.Name] and p.Name ~= "Spike" then
			studs(p, Models.STUD_TILE * s)
		end
		if p == body then
			continue
		end
		local pos, size = p.Position, p.Size
		if shape == "jelly" and (p.Name == "Tail" or p.Name == "Tentacle") then
			rig(body, p, "tentacle", pos + Vector3.new(0, size.Y / 2, 0))
		elseif p.Name == "Tail" then
			rig(body, p, "tail", Vector3.new(0, pos.Y, pos.Z - size.Z / 2), if shape == "shark" then 1 else 0)
		elseif p.Name == "SideFin" then
			local side = if pos.X < 0 then -1 else 1
			rig(body, p, if side < 0 then "finL" else "finR", Vector3.new(pos.X - side * size.X / 2, pos.Y, pos.Z))
		elseif p.Name == "Dorsal" then
			rig(body, p, "dorsal", Vector3.new(0, pos.Y - size.Y / 2, pos.Z))
		elseif shape == "shark" then
			-- long body: the back half follows the tail a little
			local half = 2.8 * s
			rig(body, p, "bend", nil, if pos.Z >= 0 then math.clamp(pos.Z / half, 0, 1) else math.clamp(pos.Z / -half, 0, 1) * -0.35)
		end
	end
end

-- builds around the origin, then the caller pivots it into place
function Models.buildFish(fishId: string): Model
	local f = Config.FISH_BY_ID[fishId]
	assert(f, "unknown fish " .. tostring(fishId))
	local s = f.size
	local m = Instance.new("Model")
	m.Name = f.id
	local body: Part
	if f.shape == "fish" then
		body = buildBreedFish(m, f, s)
	else
		body = Models.buildShape(m, f, s)
		rigShape(m, body, f.shape, s)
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
	-- lets FishAnim work out how much a model was scaled (ScaleTo) and fix rig + stud sizes
	m:SetAttribute("RigBodySize", body.Size.X)
	m:AddTag("AnimFish")
	return m
end

-- puffer / jelly / shark / angler bodies (unchanged shapes)
function Models.buildShape(m: Model, f: any, s: number): Part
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
	end
	return body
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
function Models.applyVariant(m: Model, variant: string?)
	if variant ~= "Gold" and variant ~= "Rainbow" then
		return
	end
	m:SetAttribute("Variant", variant)
	local body = m.PrimaryPart
	local i = 0
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") and not PLAIN[p.Name] then
			i += 1
			if variant == "Gold" then
				local _, _, v = p.Color:ToHSV()
				p.Color = Color3.fromRGB(255, 196, 40):Lerp(Color3.fromRGB(255, 240, 150), math.clamp(v - 0.5, 0, 0.5))
				p.Material = Enum.Material.Foil
				p.Reflectance = 0.25
			else
				p:SetAttribute("HueOffset", (i * 0.13) % 1)
				-- body stays plastic so the studs read; fins / tail glow
				local fin = p.Name == "Tail" or p.Name == "TailFin" or p.Name == "Dorsal" or p.Name == "SideFin" or p.Name == "Stripe"
				p.Material = if fin then Enum.Material.Neon else Enum.Material.SmoothPlastic
			end
			Models.syncStuds(p)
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
