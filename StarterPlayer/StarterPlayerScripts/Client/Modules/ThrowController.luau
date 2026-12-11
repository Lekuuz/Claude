--!strict
-- Hold-to-charge throwing: while you stand on the THROW box, hold click / tap / Space / R2 to
-- charge the bar (it bounces at the top), release to throw. Press and release times are sent in
-- server time, and the server recomputes the power and decides the whole catch.
-- Client side is visuals only: spinning food arc, speed-based FOV, shaking zone banners, slow
-- motion on far throws, splash, then the feeding-frenzy cutscene (Cutscene module) for catches.
-- One value drives the intensity of everything: distanceTier (0..1, further = cooler).
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Rarity = require(ReplicatedStorage.Shared.Rarity)
local Settings = require(script.Parent.Settings)
local UIKit = require(script.Parent.UIKit)
local Models = require(ReplicatedStorage.Shared.Models)
local State = require(script.Parent.State)
local Sfx = require(script.Parent.Sfx)
local Hud = require(script.Parent.Hud) :: any
local Effects = require(script.Parent.Effects)
local FishSim = require(script.Parent.FishSim)
local Cutscene = require(script.Parent.Cutscene) :: any

local player = Players.LocalPlayer
local SPM = Config.STUDS_PER_METER

local ThrowController = {}

local gui: ScreenGui
local onPlatform = false
local autoThrowOn = false
local previewDots: { Part } = {}
local landingRing: Part
local savedJump: number? = nil
local camConn: RBXScriptConnection? = nil
local camTarget: CFrame? = nil
local camFocus: Vector3? = nil -- what the camera is looking at (food / fish / player), kept in view
local camFrozen = false

-- set where the scripted camera should go and what it is looking at
local function aimCam(cf: CFrame, focus: Vector3?)
	camTarget = cf
	camFocus = focus
end

-- CAMERA COLLISION: the scripted throw camera must never go inside / under the map.
-- Only solid map parts count (CanCollide on): seabed, shore, cliffs, rocks, bases, booths and
-- terrain. Water, seagrass, trees and clouds are ignored so the underwater shots still work.
local CAM_CLEARANCE = 1.5 -- studs kept between the camera and the ground
local CAM_SOLID = { "Underwater", "Shore", "Cliffs", "ZoneRocks", "Bases", "ThrowSpot", "SellBooth", "ShopBooth" }
local camRayParams = RaycastParams.new()
camRayParams.FilterType = Enum.RaycastFilterType.Include
camRayParams.RespectCanCollide = true

local function refreshCamSolids()
	local list: { Instance } = { workspace.Terrain }
	local map = workspace:FindFirstChild("Map")
	if map then
		for _, name in CAM_SOLID do
			local o = map:FindFirstChild(name)
			if o then
				table.insert(list, o)
			end
		end
	end
	camRayParams.FilterDescendantsInstances = list
end

-- lineOfSight = also make sure nothing solid hides the focus (done on the target so the
-- camera glides there); the floor check runs on every final camera position
local function groundSafe(cf: CFrame, focus: Vector3?, lineOfSight: boolean): CFrame
	local pos = cf.Position
	local moved = false
	-- 1. nothing solid between what we look at and the camera. First try lifting the camera
	--    (keeps the framing, e.g. when the seabed slopes up behind the shot); only if that
	--    does not help, pull it in to just in front of the obstacle.
	if focus and lineOfSight then
		local d = pos - focus
		if d.Magnitude > 0.05 and workspace:Raycast(focus, d, camRayParams) then
			local lifted: Vector3? = nil
			local step = math.max(1.5, d.Magnitude * 0.12)
			for i = 1, 6 do
				local p = pos + Vector3.new(0, step * i, 0)
				if not workspace:Raycast(focus, p - focus, camRayParams) then
					lifted = p
					break
				end
			end
			if lifted then
				pos = lifted
			else
				local hit = workspace:Raycast(focus, d, camRayParams)
				if hit then
					pos = hit.Position - d.Unit * CAM_CLEARANCE + hit.Normal * 0.3
				end
			end
			moved = true
		end
	end
	-- 2. never below the ground right under the camera
	local top = math.max(pos.Y, if focus then focus.Y else pos.Y) + 3
	local down = workspace:Raycast(Vector3.new(pos.X, top, pos.Z), Vector3.new(0, -(top - pos.Y) - 40, 0), camRayParams)
	if down and pos.Y < down.Position.Y + CAM_CLEARANCE then
		pos = Vector3.new(pos.X, down.Position.Y + CAM_CLEARANCE, pos.Z)
		moved = true
	end
	if not moved then
		return cf
	end
	if focus and (focus - pos).Magnitude > 0.5 then
		return CFrame.lookAt(pos, focus)
	end
	return CFrame.new(pos) * cf.Rotation
end

-- FOV is a NumberValue so it can be driven by TweenService
local BASE_FOV = 70
local PEAK_FOV = 95
local fovValue = Instance.new("NumberValue")
fovValue.Value = BASE_FOV
local fovTween: Tween? = nil
local fovTarget = BASE_FOV

-- charging
local charging = false
local chargeStartServer = 0
local chargeStartClock = 0

-- further throws = cooler animation. 0 = tiny lob, 1 = end of the map.
local function distanceTier(distanceM: number): number
	return math.clamp(math.sqrt(math.max(distanceM, 0) / Config.MAX_DISTANCE_M), 0, 1)
end

------------------------------------------------------------------ helpers
local function character(): Model?
	return player.Character
end

local function humanoid(): Humanoid?
	local c = character()
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function hrp(): BasePart?
	local c = character()
	return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function myBase(): Model?
	local idx = player:GetAttribute("Base")
	if not idx then
		return nil
	end
	local map = workspace:FindFirstChild("Map")
	local bases = map and map:FindFirstChild("Bases")
	return bases and bases:FindFirstChild("Base" .. tostring(idx)) :: Model?
end

local function checkOnPlatform(): boolean
	local root = hrp()
	local map = workspace:FindFirstChild("Map")
	local plat = map and map:FindFirstChild("ThrowSpot")
	local zone = plat and plat:FindFirstChild("PlatformZone") :: BasePart?
	if not root or not zone then
		return false
	end
	local rel = zone.CFrame:PointToObjectSpace(root.Position)
	local half = zone.Size / 2
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

local function handPosition(c: Model?): Vector3
	if c then
		local hand = c:FindFirstChild("RightHand") or c:FindFirstChild("Right Arm")
		if hand and hand:IsA("BasePart") then
			return hand.Position
		end
		local root = c:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			return root.Position + Vector3.new(1, 1.5, 0)
		end
	end
	return Vector3.new(0, 6, -16)
end

local function arcPos(origin: Vector3, landing: Vector3, h: number, a: number): Vector3
	return origin:Lerp(landing, a) + Vector3.new(0, 4 * h * a * (1 - a), 0)
end

local function meterColor(p: number): Color3
	if p > 0.9 then
		return Color3.fromRGB(255, 60, 60)
	elseif p > 0.7 then
		return Color3.fromRGB(255, 150, 40)
	elseif p > 0.4 then
		return Color3.fromRGB(255, 230, 60)
	end
	return Color3.fromRGB(90, 230, 90)
end

-- true when the screen point is over visible, interactive UI (so it must not throw)
local function overUi(): boolean
	local pos = UserInputService:GetMouseLocation() - GuiService:GetGuiInset()
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if not pg then
		return false
	end
	for _, o in pg:GetGuiObjectsAtPosition(pos.X, pos.Y) do
		if o.Visible then
			if o:IsA("GuiButton") or o:IsA("TextBox") or o.Active then
				return true
			end
			if o.BackgroundTransparency < 0.9 and o.Name ~= "PowerMeterHit" then
				return true
			end
		end
	end
	return false
end

------------------------------------------------------------------ procedural throw animation
-- Joints are found by name, so it works with Motor6D and AnimationConstraint rigs.
-- Offsets are applied as joint.Transform = offset * joint.Transform in PreSimulation.
local function findJoint(c: Model, name: string): any
	for _, d in c:GetDescendants() do
		if d.Name == name and (d:IsA("Motor6D") or d:IsA("AnimationConstraint")) then
			return d
		end
	end
	return nil
end

local function ease(a: number): number
	return a * a * (3 - 2 * a)
end

-- SPIN THROW (timeline in seconds):
--   0.00-0.72  one full turn on the spot, arm held out with the bait, body leaning into it
--   0.72-0.84  turn finishes facing the sea, arm cocks back, knees dip
--   0.84-0.96  the whip: arm comes over the top, the bait leaves the hand at RELEASE_TIME
--   0.96-1.40  follow-through and settle
local THROW_ANIM_TIME = 1.4
local RELEASE_TIME = 0.9
local SPIN_END = 0.72

-- returns shoulder pitch, waist yaw, body spin (all degrees) and a small root height offset
local function throwPose(t: number): (number, number, number, number)
	if t < SPIN_END then
		local u = t / SPIN_END
		local arm = ease(math.min(1, t / 0.18))
		-- the spin speeds up and eases out right as it comes round to face the sea
		local spin = 360 * (u * u * (3 - 2 * u))
		return -95 * arm, -18 * arm, spin, -0.15 * arm
	elseif t < 0.84 then
		local a = ease((t - SPIN_END) / 0.12)
		return -95 - 55 * a, -18 + 43 * a, 360, -0.15 - 0.25 * a
	elseif t < 0.96 then
		local a = ((t - 0.84) / 0.12) ^ 2
		return -150 + 260 * a, 25 - 45 * a, 360, -0.4 + 0.55 * a
	elseif t < 1.2 then
		local a = ease((t - 0.96) / 0.24)
		return 110 - 80 * a, -20 + 5 * a, 360, 0.15 * (1 - a)
	else
		local a = ease(math.min(1, (t - 1.2) / 0.2))
		return 30 * (1 - a), -15 * (1 - a), 360, 0
	end
end

function ThrowController.playThrowAnim(c: Model, onRelease: (() -> ())?, holdFood: Model?)
	local shoulder = findJoint(c, "RightShoulder") or findJoint(c, "Right Shoulder")
	local waist = findJoint(c, "Waist")
	-- the spin turns the body through the root joint, so it is purely visual: it works the same
	-- for our own character and for other players' (whose root we must not move)
	local rootJoint = findJoint(c, "Root") or findJoint(c, "RootJoint")
	local isR6 = shoulder ~= nil and shoulder.Name == "Right Shoulder"
	local start = os.clock()
	local released = false
	local conn: RBXScriptConnection
	conn = RunService.PreSimulation:Connect(function()
		local t = os.clock() - start
		if t > THROW_ANIM_TIME or not c.Parent then
			conn:Disconnect()
			return
		end
		local pitch, yaw, spin, dip = throwPose(t)
		if shoulder then
			local off = if isR6 then CFrame.Angles(0, 0, math.rad(pitch)) else CFrame.Angles(math.rad(pitch), 0, 0)
			shoulder.Transform = off * shoulder.Transform
		end
		if waist then
			waist.Transform = CFrame.Angles(0, math.rad(yaw), 0) * waist.Transform
		end
		if rootJoint then
			-- R6's RootJoint frame is turned so its Z axis points up
			local off = if isR6 then CFrame.new(0, 0, dip) * CFrame.Angles(0, 0, math.rad(spin)) else CFrame.new(0, dip, 0) * CFrame.Angles(0, math.rad(spin), 0)
			rootJoint.Transform = off * rootJoint.Transform
		end
	end)
	-- keep the food in the hand until the release point
	local holdConn: RBXScriptConnection? = nil
	if holdFood then
		holdConn = RunService.RenderStepped:Connect(function()
			if not released and holdFood.Parent then
				holdFood:PivotTo(CFrame.new(handPosition(c)))
			end
		end)
	end
	task.delay(RELEASE_TIME, function()
		released = true
		if holdConn then
			holdConn:Disconnect()
		end
		if onRelease then
			onRelease()
		end
	end)
end

------------------------------------------------------------------ food
-- trail + sparkle particles get stronger with distanceTier (and weaker on low FPS)
local function spawnFood(foodId: string, parent: Instance, tier: number?): Model
	local k = tier or 0
	local m = Models.buildFood(foodId)
	local f = Config.FOOD_BY_ID[foodId]
	local core = m.PrimaryPart :: BasePart
	local w = 0.4 + k * 0.6
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, w, 0)
	a0.Parent = core
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -w, 0)
	a1.Parent = core
	local trailColor = if f.rare then Color3.fromRGB(255, 240, 120) else Color3.new(1, 1, 1):Lerp(Color3.fromRGB(120, 220, 255), k)
	local trail = Instance.new("Trail")
	trail.Name = "FoodTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = (if f.rare then 0.6 else 0.25) + k * 0.55
	trail.Color = ColorSequence.new(trailColor, Color3.fromHSV(0.55 + k * 0.35, 0.6, 1))
	trail.Transparency = NumberSequence.new(if f.rare then 0 else 0.45 - k * 0.3, 1)
	trail.LightEmission = if f.rare then 1 else k
	trail.FaceCamera = true
	trail.Parent = core
	local fx = Instance.new("ParticleEmitter")
	fx.Name = "FlightFX"
	fx.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	fx.Color = ColorSequence.new(trailColor, Color3.fromHSV(0.1 + k * 0.7, 0.7, 1))
	fx.LightEmission = 1
	fx.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35 + k * 0.6), NumberSequenceKeypoint.new(1, 0) })
	fx.Lifetime = NumberRange.new(0.25, 0.5 + k * 0.5)
	fx.Speed = NumberRange.new(0.5, 2 + k * 4)
	fx.SpreadAngle = Vector2.new(180, 180)
	fx.Rate = 0
	fx.Parent = core
	local bubbles = Instance.new("ParticleEmitter")
	bubbles.Name = "Bubbles"
	bubbles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	bubbles.Color = ColorSequence.new(Color3.fromRGB(220, 250, 255))
	bubbles.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0.5) })
	bubbles.Lifetime = NumberRange.new(0.8, 1.4)
	bubbles.Speed = NumberRange.new(2, 4)
	bubbles.Acceleration = Vector3.new(0, 6, 0)
	bubbles.SpreadAngle = Vector2.new(20, 20)
	bubbles.EmissionDirection = Enum.NormalId.Top
	bubbles.Rate = 0
	bubbles.Parent = core
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
		end
	end
	m.Parent = parent
	return m
end

------------------------------------------------------------------ camera
local function setFov(target: number, time: number, style: Enum.EasingStyle?)
	fovTarget = target
	if fovTween then
		fovTween:Cancel()
	end
	local tw = TweenService:Create(fovValue, TweenInfo.new(time, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target })
	fovTween = tw
	tw:Play()
end

------------------------------------------------------------------ letterbox (cinema bars)
-- Two black bars slide in from the top and bottom while the throw plays, like a cutscene.
-- They sit above the HUD but under the catch reveal (Cutscene uses DisplayOrder 20).
local BAR_SIZE = 0.085 -- of the screen height
local barTop: Frame? = nil
local barBottom: Frame? = nil
local barsShown = false

local function buildLetterbox()
	local sg = Instance.new("ScreenGui")
	sg.Name = "Letterbox"
	sg.IgnoreGuiInset = true
	sg.ScreenInsets = Enum.ScreenInsets.None
	sg.ResetOnSpawn = false
	sg.DisplayOrder = 15
	local function bar(anchorY: number): Frame
		local f = Instance.new("Frame")
		f.BackgroundColor3 = Color3.new(0, 0, 0)
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0, anchorY)
		f.Position = UDim2.fromScale(0, anchorY)
		f.Size = UDim2.fromScale(1, 0)
		f.Active = false
		f.Parent = sg
		return f
	end
	barTop = bar(0)
	barBottom = bar(1)
	sg.Parent = player:WaitForChild("PlayerGui")
end

local function setLetterbox(on: boolean)
	if on == barsShown or not barTop or not barBottom then
		return
	end
	barsShown = on
	local info = if on
		then TweenInfo.new(0.45, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		else TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local size = UDim2.fromScale(1, if on then BAR_SIZE else 0)
	TweenService:Create(barTop, info, { Size = size }):Play()
	TweenService:Create(barBottom, info, { Size = size }):Play()
end

local function startCamera()
	if camConn then
		return -- already running (the throw cutscene starts it before the release)
	end
	local cam = workspace.CurrentCamera
	local root = hrp()
	aimCam(cam.CFrame, if root then root.Position + Vector3.new(0, 1.5, 0) else nil)
	refreshCamSolids()
	camFrozen = false
	fovValue.Value = cam.FieldOfView
	cam.CameraType = Enum.CameraType.Scriptable
	if camConn then
		camConn:Disconnect()
	end
	camConn = RunService.RenderStepped:Connect(function(dt)
		if camTarget then
			local alpha = if camFrozen then 0 else 1 - math.exp(-dt * 6)
			local safeTarget = groundSafe(camTarget, camFocus, true)
			local cf = groundSafe(cam.CFrame:Lerp(safeTarget, alpha), camFocus, false)
			cam.CFrame = cf * Effects.shakeOffset(dt)
			cam.FieldOfView = fovValue.Value
		end
	end)
end

local function stopCamera()
	local cam = workspace.CurrentCamera
	local root = hrp()
	camFrozen = false
	if root then
		local back = root.Position + Vector3.new(0, 7, -14)
		aimCam(CFrame.lookAt(back, root.Position + Vector3.new(0, 2, 10)), root.Position + Vector3.new(0, 1.5, 0))
		setFov(BASE_FOV, 0.6)
		task.wait(0.7)
	end
	if camConn then
		camConn:Disconnect()
		camConn = nil
	end
	camTarget = nil
	camFocus = nil
	if fovTween then
		fovTween:Cancel()
		fovTween = nil
	end
	fovValue.Value = BASE_FOV
	cam.FieldOfView = BASE_FOV
	cam.CameraType = Enum.CameraType.Custom
end

-- the throw cutscene shot: starts close in front of the player (a little to the right), and
-- sweeps round to behind-right while they spin, so it hands over to the bait-follow camera
-- without ever passing through the character. Runs until the bait leaves the hand.
local function orbitWhileSpinning(released: () -> boolean)
	local root = hrp()
	if not root then
		return
	end
	local center = root.Position
	local t0 = os.clock()
	setFov(56, 0.5, Enum.EasingStyle.Sine)
	-- hard cut to the first frame of the shot (a cutscene cuts, it doesn't drift in)
	local first = center + Vector3.new(math.sin(math.rad(35)) * 8, 1.6, math.cos(math.rad(35)) * 8)
	local firstCf = groundSafe(CFrame.lookAt(first, center + Vector3.new(0, 1.4, 0)), center + Vector3.new(0, 1.4, 0), true)
	workspace.CurrentCamera.CFrame = firstCf
	aimCam(firstCf, center + Vector3.new(0, 1.4, 0))
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		if released() then
			conn:Disconnect()
			setFov(BASE_FOV, 0.35)
			return
		end
		local u = math.clamp((os.clock() - t0) / RELEASE_TIME, 0, 1)
		local e = u * u * (3 - 2 * u)
		local theta = math.rad(35 + 115 * e) -- 0 = in front (sea side), 180 = behind
		local radius = 8 + 3 * e
		local height = 1.6 + 2.6 * e
		local pos = center + Vector3.new(math.sin(theta) * radius, height, math.cos(theta) * radius)
		local look = center + Vector3.new(0, 1.4, 4 * e) -- drifts toward the sea as the throw comes
		aimCam(CFrame.lookAt(pos, look), center + Vector3.new(0, 1.4, 0))
	end)
end

------------------------------------------------------------------ preview arc
local function buildPreview()
	for i = 1, 22 do
		local p = Instance.new("Part")
		p.Name = "ArcDot"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Size = Vector3.new(0.45, 0.45, 0.45)
		p.Transparency = 1
		p.Parent = Effects.folder()
		previewDots[i] = p
	end
	landingRing = Instance.new("Part")
	landingRing.Name = "LandingRing"
	landingRing.Shape = Enum.PartType.Cylinder
	landingRing.Anchored = true
	landingRing.CanCollide = false
	landingRing.CanQuery = false
	landingRing.CanTouch = false
	landingRing.Material = Enum.Material.Neon
	landingRing.Transparency = 1
	landingRing.Parent = Effects.folder()
end

local function hidePreview()
	for _, d in previewDots do
		d.Transparency = 1
	end
	landingRing.Transparency = 1
end

local function updatePreview(power: number)
	local data = State.data
	local c = character()
	if not data or not c then
		hidePreview()
		return
	end
	local lvl = data.skills.ThrowPower
	local ratio = data.maxDistance / Config.maxDistance(lvl)
	local dist = Config.distanceForPower(power, lvl) * ratio
	local origin = handPosition(c) + Vector3.new(0, 1, 0)
	local landing = Vector3.new(origin.X, Config.WATER_LEVEL, Config.SHORE_Z + dist * SPM)
	local h = Config.arcHeight(dist)
	local col = meterColor(power)
	-- low Aim Control = the preview wobbles a little (less accurate)
	local wobble = Config.spread(data.skills.AimControl) * 6
	local t = os.clock()
	for i, d in previewDots do
		local a = i / #previewDots
		local p = arcPos(origin, landing, h, a) + Vector3.new(math.sin(t * 3 + i) * wobble * a, 0, 0)
		d.CFrame = CFrame.new(p)
		d.Color = Color3.new(1, 1, 1):Lerp(col, a)
		d.Transparency = 0.15 + a * 0.4
	end
	local spreadStuds = math.max(3, dist * Config.spread(data.skills.AimControl) * SPM * 2)
	landingRing.Size = Vector3.new(0.2, spreadStuds, spreadStuds)
	landingRing.CFrame = CFrame.new(landing + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.rad(90))
	landingRing.Color = col
	landingRing.Transparency = 0.55
end

------------------------------------------------------------------ landing marker (distance shows where the food lands)
local function landingMarker(pos: Vector3, dist: number, zoneIdx: number)
	local z = Config.ZONES[zoneIdx]
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.one
	p.Position = pos + Vector3.new(0, 4, 0)
	p.Parent = Effects.folder()
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(240, 80)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.Parent = p
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 0.65)
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.Text = string.format("%.1f m", dist)
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Parent = bb
	local st = Instance.new("UIStroke")
	st.Thickness = 3
	st.Color = z.accent:Lerp(Color3.new(0, 0, 0), 0.5)
	st.Parent = l
	local l2 = l:Clone()
	l2.Position = UDim2.fromScale(0, 0.62)
	l2.Size = UDim2.fromScale(1, 0.36)
	l2.Text = z.name
	l2.TextColor3 = z.accent
	l2.Parent = bb
	local sc = Instance.new("UIScale")
	sc.Scale = 0
	sc.Parent = l
	TweenService:Create(sc, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	task.delay(3.5, function()
		p:Destroy()
	end)
end

local function bagFull(): boolean
	local d = State.data
	return d ~= nil and d.bag ~= nil and #d.bag >= d.bagCap
end

------------------------------------------------------------------ the throw sequence (own throw)
local pendingResult: any = nil
local resultEvent = Instance.new("BindableEvent")

local function setJumpLocked(locked: boolean)
	local h = humanoid()
	if not h then
		return
	end
	if locked then
		if savedJump == nil then
			savedJump = if h.UseJumpPower then h.JumpPower else h.JumpHeight
		end
		if h.UseJumpPower then
			h.JumpPower = 0
		else
			h.JumpHeight = 0
		end
	elseif savedJump ~= nil then
		if h.UseJumpPower then
			h.JumpPower = savedJump
		else
			h.JumpHeight = savedJump
		end
		savedJump = nil
	end
end

------------------------------------------------------------------ platform lock
-- On the THROW box the player stands still, faces the sea and holds a ready pose.
-- The Leave button (bottom of the screen) steps them back off the box.
local leaveBtn: TextButton? = nil
local readyConn: RBXScriptConnection? = nil
local readyStart = 0
local leftAt = -10

local function platformZone(): BasePart?
	local map = workspace:FindFirstChild("Map")
	local plat = map and map:FindFirstChild("ThrowSpot")
	return plat and plat:FindFirstChild("PlatformZone") :: BasePart?
end

local function stopReadyPose()
	if readyConn then
		readyConn:Disconnect()
		readyConn = nil
	end
end

-- ready pose: arm swings back like the start of a throw, then breathes gently
local function startReadyPose()
	stopReadyPose()
	local c = character()
	if not c then
		return
	end
	local shoulder = findJoint(c, "RightShoulder") or findJoint(c, "Right Shoulder")
	local waist = findJoint(c, "Waist")
	local isR6 = shoulder ~= nil and shoulder.Name == "Right Shoulder"
	readyStart = os.clock()
	readyConn = RunService.PreSimulation:Connect(function()
		if State.busy or not c.Parent then
			return -- the throw animation owns the arm while throwing
		end
		local t = os.clock() - readyStart
		local a = ease(math.min(1, t / 0.45))
		local breathe = math.sin(t * 2.2) * 6
		local pitch = (-70 + breathe) * a
		local yaw = 12 * a
		if shoulder then
			local off = if isR6 then CFrame.Angles(0, 0, math.rad(pitch)) else CFrame.Angles(math.rad(pitch), 0, 0)
			shoulder.Transform = off * shoulder.Transform
		end
		if waist then
			waist.Transform = CFrame.Angles(0, math.rad(yaw), 0) * waist.Transform
		end
	end)
end

local function setPlatformLock(locked: boolean)
	local h = humanoid()
	local root = hrp()
	if locked then
		local zone = platformZone()
		if h then
			h.WalkSpeed = 0
			h.AutoRotate = false
			h:Move(Vector3.zero)
		end
		if root and zone then
			-- stand in the middle of the box, looking straight out to sea (+Z)
			local p = Vector3.new(zone.Position.X, root.Position.Y, zone.Position.Z)
			root.AssemblyLinearVelocity = Vector3.zero
			root.CFrame = CFrame.lookAt(p, p + Vector3.new(0, 0, 1))
		end
		startReadyPose()
	else
		stopReadyPose()
		if h then
			h.WalkSpeed = Config.WALK_SPEED or 16
			h.AutoRotate = true
		end
	end
	if leaveBtn then
		leaveBtn.Visible = locked
	end
end

local function leavePlatform()
	if State.busy or not onPlatform then
		return
	end
	local root = hrp()
	local zone = platformZone()
	leftAt = os.clock()
	onPlatform = false
	setJumpLocked(false)
	setPlatformLock(false)
	Hud.setMeter(false)
	hidePreview()
	if root and zone then
		local p = Vector3.new(zone.Position.X, root.Position.Y, zone.Position.Z - zone.Size.Z / 2 - 5)
		root.CFrame = CFrame.lookAt(p, p - Vector3.new(0, 0, 1))
	end
end

local function buildLeaveButton()
	local b = UIKit.button({
		Name = "LeaveThrow",
		Parent = gui,
		Text = "Leave",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(0.5, -240, 1, -104),
		Size = UDim2.fromOffset(110, 40),
		BackgroundColor3 = Color3.fromRGB(240, 90, 80),
		Visible = false,
	})
	b.Activated:Connect(function()
		Sfx.play("Click", 0.5)
		leavePlatform()
	end)
	leaveBtn = b
end

------------------------------------------------------------------ the throw sequence (own throw)
local function runSequence(r: any, foodModel: Model, released: () -> boolean)
	local c = character()
	while not released() do
		task.wait()
	end
	local origin = handPosition(c)
	local landing: Vector3 = r.landing
	local h = Config.arcHeight(r.distance)
	local flight = r.flightTime
	local tier = distanceTier(r.distance)
	local q = Effects.quality()
	Sfx.play("Throw", 0.6 + tier * 0.3, 0.9 + r.power * 0.3)
	startCamera()
	local core = foodModel.PrimaryPart :: BasePart
	local flightFx = core:FindFirstChild("FlightFX") :: ParticleEmitter?
	if flightFx then
		flightFx.Rate = math.floor((6 + tier * 70) * q)
	end

	-- FLIGHT --------------------------------------------------------------------------------
	-- the food spins on its axes and tilts along the arc. Progress runs on its own clock so the
	-- landing can slow down (slow motion) on far throws.
	local spinRate = 7 + tier * 26 -- rad/s
	local maxSpeed = (r.distance * SPM) / flight + 4 * h / flight
	local slowDur = if tier > 0.2 then 0.2 + tier * 0.5 else 0 -- real seconds of slow motion
	local slowScale = 0.25
	local slowUsed = 0
	local a = 0
	local spin = 0
	local lastZone = 1
	local foodPos = origin
	local prevPos = origin
	local lastFovSet = 0
	local flightShake = tier * tier * 0.35
	while true do
		local dt = RunService.RenderStepped:Wait()
		local timeScale = 1
		if a > 0.86 and slowUsed < slowDur then
			timeScale = slowScale
			slowUsed += dt
			if slowUsed <= dt then
				-- slow motion starts: punch the FOV in a little for drama
				setFov(math.max(BASE_FOV - 8 * tier, 58), 0.25)
				Sfx.play("Bubbles", 0.25 + tier * 0.2, 0.6)
			end
		end
		a = math.min(1, a + dt * timeScale / flight)
		foodPos = arcPos(origin, landing, h, a)
		local vel = (foodPos - prevPos) / math.max(dt * timeScale, 1e-3)
		prevPos = foodPos
		spin += dt * timeScale * spinRate
		local dir = if vel.Magnitude > 0.01 then vel.Unit else Vector3.zAxis
		local tilt = CFrame.lookAt(foodPos, foodPos + dir)
		foodModel:PivotTo(tilt * CFrame.Angles(0, 0, spin) * CFrame.Angles(spin * 0.55, math.sin(spin * 0.3) * 0.6, 0))
		-- camera behind and above, tracking the food
		local back = Vector3.new(0, 5 + 7 * math.sin(math.pi * a), -16 - 6 * a - tier * 6)
		aimCam(CFrame.lookAt(foodPos + back, foodPos + Vector3.new(0, -1, 6)), foodPos)
		-- FOV follows speed: faster = wider; further throws get a bigger kick
		if timeScale == 1 then
			local speedN = math.clamp(vel.Magnitude / math.max(maxSpeed, 1), 0, 1)
			local target = BASE_FOV + (PEAK_FOV - BASE_FOV) * speedN * (0.35 + 0.65 * tier)
			if math.abs(target - fovTarget) > 1.5 and os.clock() - lastFovSet > 0.08 then
				lastFovSet = os.clock()
				setFov(target, 0.2)
			end
		end
		if flightShake > 0.02 then
			Effects.shake(flightShake)
		end
		local dm = math.max(0, (foodPos.Z - Config.SHORE_Z) / SPM)
		Hud.setLiveDistance(dm)
		local z = Config.zoneIndexAt(dm)
		if z > lastZone then
			lastZone = z
			Hud.zoneReached(z, tier)
			Effects.shake(0.2 + tier * 0.5)
		end
		if a >= 1 then
			break
		end
	end
	Hud.setLiveDistance(r.distance)
	if flightFx then
		flightFx.Rate = 0
	end

	-- SPLASH --------------------------------------------------------------------------------
	setFov(BASE_FOV, 0.6, Enum.EasingStyle.Quad)
	Effects.setZone(r.zone)
	Effects.splash(landing, math.max(r.power, tier))
	Effects.burst(landing + Vector3.new(0, 1, 0), Config.ZONES[r.zone].accent, 10 + tier * 50, 12 + tier * 18)
	landingMarker(landing, r.distance, r.zone)
	Sfx.play("Splash", 0.5 + r.power * 0.4, 1.1 - r.power * 0.2)
	Effects.shake(0.3 + tier * 1.6)

	if r.caught and r.fishId then
		local fish = Config.FISH_BY_ID[r.fishId]
		-- freeze the camera for a beat, then the feeding frenzy: a school of fish rushes the bait
		-- and the one the server rolled wins it
		camFrozen = true
		task.wait(0.4)
		camFrozen = false
		local bubbles = core:FindFirstChild("Bubbles") :: ParticleEmitter?
		if bubbles then
			bubbles.Rate = 10
		end
		local _, fishModel = Cutscene.play(r, {
			landing = landing,
			food = foodModel,
			setCam = function(cf: CFrame, focus: Vector3?)
				aimCam(cf, focus)
			end,
		})
		if foodModel.Parent then
			foodModel:Destroy()
		end
		-- the winner jumps out of the water and flies back to the player
		local followConn = RunService.RenderStepped:Connect(function()
			if fishModel.Parent then
				local p = fishModel:GetPivot().Position
				aimCam(CFrame.lookAt(p + Vector3.new(0, 6, -16), p), p)
			end
		end)
		Effects.splash(landing, 0.5)
		local to = handPosition(character()) + Vector3.new(0, 3, 2)
		FishSim.catchFly(fishModel, to, Config.CATCH_ANIM_TIME)
		followConn:Disconnect()
		local fishPos = fishModel:GetPivot().Position
		fishModel:Destroy()
		Effects.coinBurst(fishPos, math.floor(6 + Config.RARITIES[fish.rarity].order * 2))
		local sp = workspace.CurrentCamera:WorldToViewportPoint(fishPos)
		local screen = Vector2.new(sp.X, sp.Y) - GuiService:GetGuiInset()
		local rcol = if r.variant == "Gold" then Rarity.GOLD_COLOR else Config.RARITIES[fish.rarity].color
		Hud.floatText(screen, string.format("🎒 %s  ($%s)", Rarity.displayName(fish.name, r.variant), UIKit.formatMoney(r.money)), rcol)
		if r.isNewFish then
			Sfx.play("NewFish", 0.45)
			Hud.toast("🆕 NEW FISH: " .. fish.name .. " (" .. fish.rarity .. ")", rcol)
		end
	else
		-- MISS: food sinks, a fish sniffs at it and swims off
		FishSim.startScene(landing, r.zone)
		FishSim.scatter(landing)
		local bubbles = core:FindFirstChild("Bubbles") :: ParticleEmitter?
		if bubbles then
			bubbles.Rate = 10
		end
		Sfx.play("Bubbles", 0.25)
		local eaten = false
		local sinkStart = os.clock()
		local restY = r.restY
		local function currentFoodPos(): Vector3
			return foodPos
		end
		FishSim.setFood(function()
			return if eaten then nil else foodPos
		end)
		local sinking = true
		task.spawn(function()
			while sinking do
				local tt = os.clock() - sinkStart
				local sa = math.clamp(tt / r.sinkTime, 0, 1)
				local y = Config.WATER_LEVEL + (restY - Config.WATER_LEVEL) * (1 - (1 - sa) ^ 1.6)
				foodPos = Vector3.new(landing.X + math.sin(tt * 1.3) * 1.2, y, landing.Z + math.sin(tt * 0.7) * 0.8)
				if foodModel.Parent then
					foodModel:PivotTo(CFrame.new(foodPos) * CFrame.Angles(tt * 0.8, tt * 0.5, 0))
				end
				aimCam(CFrame.lookAt(foodPos + Vector3.new(0, 4, -13), foodPos), foodPos)
				RunService.RenderStepped:Wait()
			end
		end)
		FishSim.miss(r.zone, currentFoodPos, r.arriveDelay)
		local remaining = math.max(r.arriveDelay, r.sinkTime) + Config.MISS_TAIL_TIME - (os.clock() - sinkStart)
		if remaining > 0 then
			task.wait(remaining)
		end
		sinking = false
		eaten = true
		if foodModel.Parent then
			foodModel:Destroy()
		end
		FishSim.setFood(nil)
	end
	-- tell the server our sequence is over so the catch is committed now
	State.remote("ThrowDone"):FireServer(r.id)
end

local function doThrow(auto: boolean, releasedAt: number?)
	if State.busy or not onPlatform or bagFull() then
		return
	end
	local c = character()
	local root = hrp()
	if not c or not root then
		return
	end
	State.busy = true
	pendingResult = nil
	State.remote("Throw"):FireServer({ t = releasedAt or workspace:GetServerTimeNow(), auto = auto })
	Hud.setMeter(false)
	Hud.setPrompt(nil)
	hidePreview()
	-- face the sea and freeze movement during the throw
	local h = humanoid()
	if h then
		h.AutoRotate = false
		h.WalkSpeed = 0
	end
	root.CFrame = CFrame.lookAt(root.Position, root.Position + Vector3.new(0, 0, 10))

	-- wait for the server result (normally ~ping)
	local deadline = os.clock() + 2
	while not pendingResult and os.clock() < deadline do
		task.wait()
	end
	local r = pendingResult
	if not r then
		setLetterbox(false)
		if h then
			h.AutoRotate = true
			h.WalkSpeed = 16
		end
		State.busy = false
		return
	end
	Hud.showFood(r.foodId)
	local food = spawnFood(r.foodId, Effects.folder(), distanceTier(r.distance))
	local released = false
	local function isReleased(): boolean
		return released
	end
	-- cutscene: bars in, scripted camera circles the spinning player, then follows the bait
	setLetterbox(true)
	startCamera()
	orbitWhileSpinning(isReleased)
	ThrowController.playThrowAnim(c, function()
		released = true
	end, food)
	runSequence(r, food, isReleased)
	setLetterbox(false)
	-- RESULTS
	local closed = false
	if Settings.get("results") then
		Hud.showResults(r, function()
			closed = true
		end)
	else
		-- results card turned off in Settings: a short message instead
		local f = r.fishId and Config.FISH_BY_ID[r.fishId]
		Hud.toast(if f then string.format("🎒 %s · %.1f m", Rarity.displayName(f.name, r.variant), r.distance or 0) else string.format("No bite this time · %.1f m", r.distance or 0), if f then Config.RARITIES[f.rarity].color else nil)
		closed = true
	end
	stopCamera()
	FishSim.endScene()
	Hud.setLiveDistance(nil)
	while not closed do
		task.wait()
	end
	if h then
		h.AutoRotate = true
		h.WalkSpeed = 16
	end
	State.busy = false
end

------------------------------------------------------------------ charging
local function cancelCharge()
	charging = false
end

local function startCharge()
	if charging or State.busy or not onPlatform or bagFull() then
		return
	end
	charging = true
	chargeStartServer = workspace:GetServerTimeNow()
	chargeStartClock = os.clock()
	State.remote("ChargeStart"):FireServer({ t = chargeStartServer })
	Hud.meterKick(1)
	Sfx.play("Click", 0.5, 0.9)
end

local function releaseCharge()
	if not charging then
		return
	end
	charging = false
	local releasedAt = workspace:GetServerTimeNow()
	if releasedAt - chargeStartServer > Config.MAX_CHARGE_HOLD then
		return
	end
	task.spawn(doThrow, false, releasedAt)
end

------------------------------------------------------------------ other players' throws
local function otherThrow(v: any)
	local p = Players:GetPlayerByUserId(v.userId)
	local c = p and p.Character
	if not c then
		return
	end
	local tier = distanceTier((v.landing.Z - Config.SHORE_Z) / SPM)
	local food = spawnFood(v.foodId, Effects.folder(), tier * 0.6)
	local released = false
	ThrowController.playThrowAnim(c, function()
		released = true
	end, food)
	while not released do
		task.wait()
	end
	local origin = handPosition(c)
	local h = Config.arcHeight((v.landing.Z - Config.SHORE_Z) / SPM)
	local start = os.clock()
	local spinRate = 7 + tier * 20
	while true do
		local a = math.clamp((os.clock() - start) / v.flightTime, 0, 1)
		local t = os.clock() - start
		food:PivotTo(CFrame.new(arcPos(origin, v.landing, h, a)) * CFrame.Angles(t * spinRate, t * spinRate * 0.6, 0))
		if a >= 1 then
			break
		end
		RunService.RenderStepped:Wait()
	end
	Effects.splash(v.landing, v.power)
	food:Destroy()
	if v.fishId then
		task.wait(1.2)
		-- variant fish get their own model (pooled models stay plain)
		local fish = if v.variant then Models.buildFishVariant(v.fishId, v.variant) else FishSim.get(v.fishId)
		if v.variant then
			fish.Parent = Effects.folder()
		end
		fish:PivotTo(CFrame.new(v.landing + Vector3.new(0, -4, 0)))
		FishSim.catchFly(fish, handPosition(c) + Vector3.new(0, 3, 0), Config.CATCH_ANIM_TIME)
		if v.variant then
			fish:Destroy()
		else
			FishSim.release(fish)
		end
	end
end

------------------------------------------------------------------ per-frame meter / platform state
local function step()
	if State.busy then
		return
	end
	local now = checkOnPlatform()
	if now and not onPlatform and os.clock() - leftAt < 1 then
		now = false -- just pressed Leave: don't grab the player again
	end
	if now ~= onPlatform then
		onPlatform = now
		setJumpLocked(now) -- Space throws instead of jumping while on the platform
		setPlatformLock(now)
		if not now then
			cancelCharge()
			Hud.setMeter(false)
			hidePreview()
		end
	elseif onPlatform then
		-- the throw sequence gives walking back at its end: keep the player standing still
		local h = humanoid()
		if h and (h.WalkSpeed ~= 0 or h.AutoRotate) then
			h.WalkSpeed = 0
			h.AutoRotate = false
			local root = hrp()
			if root then
				local p = root.Position
				root.CFrame = CFrame.lookAt(p, p + Vector3.new(0, 0, 1))
			end
		end
	end
	if onPlatform and State.data and bagFull() then
		cancelCharge()
		Hud.setMeter(false)
		hidePreview()
		Hud.setPrompt("🎒 BAG FULL! Sell at the booth or place fish in your base")
	elseif onPlatform and State.data then
		if autoThrowOn and State.data.passes and State.data.passes.AutoThrow then
			Hud.setMeter(true, Config.AUTO_THROW_POWER, false)
			Hud.setPrompt("AUTO THROW is ON")
			updatePreview(Config.AUTO_THROW_POWER)
			task.spawn(doThrow, true)
		elseif charging then
			local held = workspace:GetServerTimeNow() - chargeStartServer
			if held > Config.MAX_CHARGE_HOLD then
				cancelCharge()
			end
			local power = Config.chargeAt(held)
			Hud.setMeter(true, power, true)
			Hud.setPrompt(if power > 0.9 then "RELEASE NOW!" else "RELEASE TO THROW!")
			updatePreview(power)
		else
			Hud.setMeter(true, 0, false)
			Hud.setPrompt("HOLD TO CHARGE!")
			hidePreview()
		end
	else
		Hud.setPrompt(if player:GetAttribute("Base") then "Walk to the yellow THROW box in the middle to throw" else nil)
	end
end

function ThrowController.setAutoThrow(on: boolean)
	autoThrowOn = on
end

function ThrowController.isAutoThrow(): boolean
	return autoThrowOn
end

function ThrowController.init(screenGui: ScreenGui)
	gui = screenGui
	buildPreview()
	buildLeaveButton()
	buildLetterbox()
	local inputs = ReplicatedStorage:WaitForChild("Inputs")
	local action = inputs:WaitForChild("Gameplay"):WaitForChild("Throw") :: InputAction
	-- any press that lands on UI marks the time, so the throw action can ignore it
	local uiPressAt = -1
	local function markUi()
		uiPressAt = os.clock()
	end
	local function hookButton(d: Instance)
		if d:IsA("GuiButton") or d:IsA("TextBox") then
			d.InputBegan:Connect(function(input: InputObject)
				local t = input.UserInputType
				if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
					markUi()
				end
			end)
		end
	end
	local pg = player:WaitForChild("PlayerGui")
	for _, d in pg:GetDescendants() do
		hookButton(d)
	end
	pg.DescendantAdded:Connect(hookButton)
	UserInputService.InputBegan:Connect(function(input, processed)
		local t = input.UserInputType
		if processed and (t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch) then
			markUi()
		end
		-- every extra click / tap / key while charging gives the bar a sharp shake
		if charging and os.clock() - chargeStartClock > 0.06 then
			if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.MouseButton2 or t == Enum.UserInputType.Touch
				or t == Enum.UserInputType.Keyboard or t == Enum.UserInputType.Gamepad1 then
				Hud.meterKick(1.3)
				Sfx.play("Click", 0.45, 1.3 + math.random() * 0.4)
			end
		end
	end)
	action.Pressed:Connect(function()
		if not onPlatform or State.busy or charging then
			return
		end
		local spaceOrPad = UserInputService:IsKeyDown(Enum.KeyCode.Space) or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonR2)
		if not spaceOrPad and overUi() then
			return -- clicks / taps on UI buttons never charge
		end
		local pressedAt = os.clock()
		task.spawn(function()
			-- give the UI one frame to claim the click first
			RunService.Heartbeat:Wait()
			if not spaceOrPad and uiPressAt >= pressedAt - 0.05 then
				return
			end
			startCharge()
		end)
	end)
	action.Released:Connect(function()
		releaseCharge()
	end)
	State.remote("ThrowResult").OnClientEvent:Connect(function(r)
		pendingResult = r
		resultEvent:Fire()
	end)
	State.remote("ThrowVisual").OnClientEvent:Connect(function(v)
		task.spawn(otherThrow, v)
	end)
	RunService.RenderStepped:Connect(step)
	player.CharacterAdded:Connect(function()
		savedJump = nil
		onPlatform = false
		cancelCharge()
		setPlatformLock(false)
	end)
	_ = gui
end

return ThrowController
