--!nonstrict
-- Feeding-frenzy catch cutscene (client only, visuals only - the server already decided the fish).
-- Plays in the real world, underwater at the splash:
--   sink   : the bait sinks a little while a school of fish from this zone rushes in from all sides
--   frenzy : they circle the bait, dart in and bump each other - faster, louder and shakier over
--            time. Rarer catch = bigger school, longer frenzy, more shake. On Rare and better the
--            winner arrives late, glowing, and the school parts for it. Gold / Rainbow flash.
--   bite   : the winner lunges and grabs the bait - burst, flash, tier sound - the rest scatter
--   card   : name, rarity, GOLD / RAINBOW badge, odds "1:N" counting up with ticks, coin value
-- Tap / click / Space after Rarity.SKIP_AFTER seconds skips straight to the result.
-- Cutscene.play(r, ctx) -> (skipped, winnerModel). ctx = { landing, food, setCam }.
-- The caller owns winnerModel afterwards (it flies it back to the player and destroys it).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)
local Rarity = require(ReplicatedStorage.Shared.Rarity)
local UIKit = require(script.Parent.UIKit)
local Sfx = require(script.Parent.Sfx)
local Effects = require(script.Parent.Effects)
local Settings = require(script.Parent.Settings)
local FishSim = require(script.Parent.FishSim)
local SnowTheme = require(script.Parent.SnowTheme)

local player = Players.LocalPlayer
local rng = Random.new()
local Cutscene = {}

local RAINBOW = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 80, 80)),
	ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 190, 60)),
	ColorSequenceKeypoint.new(0.4, Color3.fromRGB(120, 255, 90)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(70, 210, 255)),
	ColorSequenceKeypoint.new(0.8, Color3.fromRGB(170, 90, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 80, 200)),
})
local GOLD = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 190, 40)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 250, 200)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 170, 20)),
})

local LUNGE_TIME = 0.38 -- a crowd fish darting at the bait and getting bumped back
local BITE_TIME = 0.22 -- the winner's final lunge
local function victoryTime(big: boolean): number
	return 0.55 + (if big then 0.35 else 0)
end

local function tween(o: Instance, t: number, props: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?)
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

local function easeOut(a: number): number
	return 1 - (1 - a) ^ 3
end

local function smooth(a: number): number
	return a * a * (3 - 2 * a)
end

local function lookAt(p: Vector3, target: Vector3): CFrame
	if (target - p).Magnitude < 0.01 then
		target = p + Vector3.zAxis
	end
	return CFrame.lookAt(p, target)
end

local function newLabel(parent: Instance, text: string, pos: UDim2, size: UDim2, color: Color3, stroke: number?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = pos
	l.Size = size
	l.Font = UIKit.FONT
	l.TextScaled = true
	l.Text = text
	l.TextColor3 = color
	l.ZIndex = 5
	l.Parent = parent
	local s = Instance.new("UIStroke")
	s.Thickness = stroke or 4
	s.Color = if SnowTheme.active() then SnowTheme.palette.textOutline else Color3.fromRGB(25, 18, 45)
	s.Parent = l
	return l
end

function Cutscene.play(r: any, ctx: any): (boolean, Model)
	ctx = ctx or {}
	local fish = Config.FISH_BY_ID[r.fishId]
	local tier = Rarity.BY_NAME[r.tier or fish.rarity] or Rarity.TIERS[1]
	local variant: string? = r.variant
	local gold = variant == "Gold"
	local rainbow = variant == "Rainbow"
	local accent = if gold then Rarity.GOLD_COLOR else tier.color
	local power = math.clamp((tier.order - 1) / 5, 0, 1) -- 0 common .. 1 mythic+
	local big = tier.order >= 6 or rainbow
	local q = Effects.quality()
	local reveal = Rarity.revealTime(tier.name, variant)
	local countTime = Rarity.countTime(tier.name, variant)
	local odds = r.odds or tier.odds
	local autoSkip = not Settings.get("cinematic")
	-- setCam(cf, focus): focus = what the shot looks at (the caller keeps the camera out of the ground)
	local setCam: (CFrame, Vector3?) -> () = ctx.setCam or function(_cf, _focus) end
	local camera = workspace.CurrentCamera

	-- WORLD SETUP --------------------------------------------------------------------------
	local landing: Vector3 = ctx.landing or Vector3.new(0, Config.WATER_LEVEL, 60)
	local W = Config.WATER_LEVEL
	local floorY = r.restY or (W - 10)
	local C = Vector3.new(landing.X, math.min(W - 3.5, math.max(floorY + 2.5, W - 9)), landing.Z)
	local food: Model? = ctx.food
	local foodStart = if food and food.Parent then food:GetPivot().Position else landing
	local foodPos = foodStart
	local bump = Vector3.zero
	local foodSpin = 0

	-- the winner (its own model so gold / rainbow looks are never put back in the pool)
	local winner = Models.buildFishVariant(fish.id, variant)
	FishSim.prepare(winner)
	winner:PivotTo(CFrame.new(0, -500, 0))
	winner.Parent = Effects.folder()
	local wSize = math.max(winner:GetExtentsSize().Magnitude, 1)
	if tier.order >= 4 and winner.PrimaryPart then
		local light = Instance.new("PointLight")
		light.Name = "CatchGlow"
		light.Color = accent
		light.Range = 10 + power * 10
		light.Brightness = 1.5 + power * 2.5
		light.Parent = winner.PrimaryPart
	end

	-- swimmers: the school + the winner. They circle the bait on rings that shrink toward it.
	local function newSwimmer(m: Model, startRad: number, ang: number?)
		local a = ang or rng:NextNumber(0, math.pi * 2)
		local s = {
			m = m,
			ang = a,
			rad = startRad,
			targetRad = rng:NextNumber(3.6, 7.5),
			approach = rng:NextNumber(2.4, 3.4),
			h = rng:NextNumber(-2.2, 2.2),
			dir = if rng:NextNumber() < 0.5 then -1 else 1,
			spd = rng:NextNumber(9, 15),
			phase = rng:NextNumber(0, 10),
			lunge = -1,
			pos = C + Vector3.new(math.cos(a) * startRad, 0, math.sin(a) * startRad),
			out = nil :: Vector3?,
			outT = 0,
			outSpd = 0,
			active = true,
			pooled = true,
		}
		return s
	end

	local crowd = {}
	local ids = FishSim.crowdIds(r.zone or 1)
	local crowdN = math.clamp(math.floor((7 + power * 9 + (if big then 5 else 0)) * q), 5, 20)
	for _ = 1, crowdN do
		local id = ids[rng:NextInteger(1, #ids)]
		table.insert(crowd, newSwimmer(FishSim.get(id), rng:NextNumber(22, 32)))
	end
	-- common catches: the winner is just one of the school. Rare+: it shows up late.
	local lateWinner = tier.order >= 3 or variant ~= nil
	local ws = newSwimmer(winner, if lateWinner then 36 else rng:NextNumber(22, 30), if lateWinner then math.pi else nil)
	ws.pooled = false
	ws.active = not lateWinner
	if lateWinner then
		ws.targetRad = 3.2
		ws.approach = 1.5
		ws.h = 0
		ws.spd = 6
	else
		ws.targetRad = 4
	end
	local winnerFree = false -- true once the bite animation controls the winner directly

	local function stepSwimmer(s, dt: number)
		if s.out then
			s.outT += dt
			s.pos += s.out * s.outSpd * dt
			s.phase += dt * 30
			FishSim.pose(s.m, lookAt(s.pos, s.pos + s.out), s.phase)
			if s.outT > 1.3 and s.pooled then
				FishSim.release(s.m)
				s.active = false
			end
			return
		end
		s.phase += dt * (8 + s.spd * 0.6)
		s.rad += (s.targetRad - s.rad) * math.min(1, dt * s.approach)
		s.ang += dt * s.spd / math.max(s.rad, 2) * s.dir
		local rr = s.rad
		local faceBait = false
		if s.lunge >= 0 then
			s.lunge += dt / LUNGE_TIME
			if s.lunge >= 1 then
				s.lunge = -1
			else
				rr = s.rad * (1 - 0.78 * math.sin(s.lunge * math.pi))
				faceBait = s.lunge < 0.5
			end
		end
		local p = FishSim.clampWater(C + Vector3.new(math.cos(s.ang) * rr, s.h + math.sin(s.phase * 0.13) * 0.7, math.sin(s.ang) * rr))
		local v = p - s.pos
		s.pos = p
		FishSim.pose(s.m, lookAt(p, if faceBait then foodPos else p + v), s.phase)
	end

	local function scatterAll()
		for _, s in crowd do
			if s.active and not s.out then
				local d = s.pos - C
				d = Vector3.new(d.X, 0, d.Z)
				d = (if d.Magnitude > 0.1 then d.Unit else Vector3.xAxis) + Vector3.new(rng:NextNumber(-0.3, 0.3), rng:NextNumber(-0.5, 0.1), rng:NextNumber(-0.3, 0.3))
				s.out = d.Unit
				s.outSpd = rng:NextNumber(26, 40)
				s.lunge = -1
			end
		end
	end

	local function setFood(p: Vector3)
		foodPos = p
		if food and food.Parent then
			food:PivotTo(CFrame.new(p) * CFrame.Angles(foodSpin * 0.8, foodSpin * 0.5, 0))
		end
	end

	-- camera on the deep-water side (+Z) looking back toward the shore: the seabed only drops
	-- away out there, so nothing gets between the camera and the fish. yaw swings around that.
	local function camAt(dist: number, height: number, yaw: number, look: Vector3?)
		local off = (CFrame.Angles(0, yaw, 0) :: any) * Vector3.new(0, height, dist)
		setCam(CFrame.lookAt(C + off, look or C), look or C)
	end

	-- GUI (overlay only - the action is in the world) -------------------------------------
	local sg = Instance.new("ScreenGui")
	sg.Name = "CatchCutscene"
	sg.DisplayOrder = 20
	sg.IgnoreGuiInset = true
	sg.ScreenInsets = Enum.ScreenInsets.None -- backdrop and flash cover the whole screen, notch included
	sg.ClipToDeviceSafeArea = false
	sg.ResetOnSpawn = false
	sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	sg.Parent = player:WaitForChild("PlayerGui")
	-- hide the normal HUD so only the catch is on screen (restored at the end)
	local hud = sg.Parent:FindFirstChild("MainHUD") :: ScreenGui?
	local hudWasOn = hud ~= nil and hud.Enabled
	if hud then
		hud.Enabled = false
	end
	local root = Instance.new("Frame")
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.Parent = sg
	local backdrop = Instance.new("Frame")
	backdrop.Size = UDim2.fromScale(1, 1)
	local snow = SnowTheme.active()
	local SP = SnowTheme.palette
	backdrop.BackgroundColor3 = if snow then SP.deep else Color3.fromRGB(6, 12, 30)
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Parent = root
	local stage = Instance.new("Frame")
	stage.AnchorPoint = Vector2.new(0.5, 0.5)
	stage.Position = UDim2.fromScale(0.5, 0.5)
	stage.Size = UDim2.fromScale(1, 1)
	stage.BackgroundTransparency = 1
	stage.Parent = root
	-- light rays that follow the winner on screen after the bite
	local rayHolder = Instance.new("Frame")
	rayHolder.AnchorPoint = Vector2.new(0.5, 0.5)
	rayHolder.Position = UDim2.fromScale(0.5, 0.4)
	rayHolder.Size = UDim2.fromOffset(10, 10)
	rayHolder.BackgroundTransparency = 1
	rayHolder.Parent = root
	local rays = {}
	local rayCount = math.max(6, math.floor((8 + power * 10 + (if big then 6 else 0)) * q))
	for i = 1, rayCount do
		-- GuiObjects rotate around their centre: each ray is centred on the hub and twice as long
		-- as it looks, with the bottom half fully transparent
		local ray = Instance.new("Frame")
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Position = UDim2.fromScale(0.5, 0.5)
		ray.Size = UDim2.fromOffset(22 + power * 26, 0)
		ray.BackgroundColor3 = if rainbow then Color3.fromHSV(i / rayCount, 0.7, 1) else accent
		ray.BackgroundTransparency = 1
		ray.BorderSizePixel = 0
		ray.Rotation = i / rayCount * 360
		ray.Parent = rayHolder
		local g = Instance.new("UIGradient")
		g.Rotation = 90
		-- rays are 2D and draw over the world, so they fade out toward the hub: the fish in the
		-- middle always stays visible
		g.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.18, 0.45),
			NumberSequenceKeypoint.new(0.36, 0.5),
			NumberSequenceKeypoint.new(0.47, 1),
			NumberSequenceKeypoint.new(1, 1),
		})
		g.Parent = ray
		rays[i] = ray
	end
	local flash = Instance.new("Frame")
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = Color3.new(1, 1, 1)
	flash.BackgroundTransparency = 1
	flash.BorderSizePixel = 0
	flash.ZIndex = 20
	flash.Parent = root
	local card = Instance.new("Frame")
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = UDim2.fromScale(0.5, 0.64)
	card.Size = UDim2.fromScale(0.6, 0.3)
	card.BackgroundTransparency = 1
	card.Visible = false
	card.ZIndex = 5
	card.Parent = stage
	local cardScale = Instance.new("UIScale")
	cardScale.Parent = card
	-- snow event: dark frosted glass behind the card. Dark (not white) glass on purpose: every
	-- rarity colour, gold and rainbow stays bright and readable on it.
	local glass: Frame? = nil
	if snow then
		local g = Instance.new("Frame")
		g.Name = "SnowGlass"
		g.AnchorPoint = Vector2.new(0.5, 0.5)
		g.Position = UDim2.fromScale(0.5, 0.5)
		g.Size = UDim2.new(1, 24, 1, 16)
		g.BackgroundColor3 = SP.glass
		g.BackgroundTransparency = SP.glassTransparency
		g.BorderSizePixel = 0
		g.ZIndex = 4
		g.Parent = card
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 18)
		c.Parent = g
		local st = Instance.new("UIStroke")
		st.Color = SP.stroke
		st.Thickness = SP.strokeThickness + 0.5
		st.Parent = g
		for _, x in { 0, 1 } do
			local flake = newLabel(g, SnowTheme.config.ICON, UDim2.new(x, if x == 0 then 18 else -18, 0, 16), UDim2.fromOffset(30, 30), Color3.new(1, 1, 1), 0)
			flake.ZIndex = 5
		end
		glass = g
	end
	local tierLabel = newLabel(card, (if gold then "✨ GOLD " elseif rainbow then "🌈 RAINBOW " else "") .. tier.name:upper() .. (if gold then " ✨" elseif rainbow then " 🌈" else ""), UDim2.fromScale(0.5, 0.1), UDim2.fromScale(1, 0.24), Color3.new(1, 1, 1), 5)
	local tierGrad = Instance.new("UIGradient")
	tierGrad.Color = if rainbow then RAINBOW elseif gold then GOLD else ColorSequence.new(accent, accent:Lerp(Color3.new(1, 1, 1), 0.45))
	tierGrad.Parent = tierLabel
	local nameLabel = newLabel(card, Rarity.displayName(fish.name, variant) .. (if r.isNewFish then "  NEW!" else ""), UDim2.fromScale(0.5, 0.34), UDim2.fromScale(0.9, 0.2), Color3.new(1, 1, 1), 4)
	local oddsLabel = newLabel(card, "1:1", UDim2.fromScale(0.5, 0.62), UDim2.fromScale(0.7 + power * 0.25, 0.3 + power * 0.08), Color3.new(1, 1, 1), 5)
	local oddsScale = Instance.new("UIScale")
	oddsScale.Parent = oddsLabel
	local valueLabel = newLabel(card, "$0", UDim2.fromScale(0.5, 0.9), UDim2.fromScale(0.5, 0.17), Color3.fromRGB(140, 255, 120), 3)
	local skipHint = newLabel(root, "Tap to skip", UDim2.new(0.5, 0, 1, -26), UDim2.fromOffset(200, 26), Color3.fromRGB(220, 220, 240), 2)
	skipHint.TextTransparency = 1

	-- SKIP ------------------------------------------------------------------------------
	local started = os.clock()
	local skipped = false
	local inputConn = UserInputService.InputBegan:Connect(function(input)
		local t = input.UserInputType
		local ok = t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch
			or input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA or input.KeyCode == Enum.KeyCode.ButtonR2
		if ok and os.clock() - started >= Rarity.SKIP_AFTER then
			skipped = true
		end
	end)
	task.delay(Rarity.SKIP_AFTER, function()
		if sg.Parent then
			tween(skipHint, 0.3, { TextTransparency = 0.2 })
		end
		if autoSkip then
			skipped = true
		end
	end)

	-- PER-FRAME ---------------------------------------------------------------------------
	local shakePx = 0
	local raysOn = false
	local function frame(): number
		local dt = RunService.RenderStepped:Wait()
		if shakePx > 0.2 and Settings.get("shake") then
			stage.Position = UDim2.new(0.5, math.random(-100, 100) / 100 * shakePx, 0.5, math.random(-100, 100) / 100 * shakePx)
		else
			stage.Position = UDim2.fromScale(0.5, 0.5)
		end
		shakePx *= math.exp(-dt * 6)
		local t = os.clock()
		-- world: the school, the winner, the bait
		for _, s in crowd do
			if s.active then
				stepSwimmer(s, dt)
			end
		end
		if ws.active and not winnerFree then
			stepSwimmer(ws, dt)
		end
		bump *= math.exp(-dt * 8)
		foodSpin += dt
		if food and food.Parent then
			setFood(foodPos)
		end
		-- overlay
		if raysOn then
			local sp = camera:WorldToViewportPoint(winner:GetPivot().Position)
			rayHolder.Position = UDim2.fromOffset(sp.X, sp.Y)
			rayHolder.Rotation = t * (14 + power * 40)
		end
		if rainbow then
			backdrop.BackgroundColor3 = Color3.fromHSV((t * 0.25) % 1, 0.55, 0.2)
			tierGrad.Offset = Vector2.new(math.sin(t * 2) * 0.5, 0)
		elseif gold then
			tierGrad.Offset = Vector2.new(math.sin(t * 3) * 0.6, 0)
		end
		return dt
	end
	local function run(duration: number, step: (number) -> ())
		local t0 = os.clock()
		while not skipped do
			local a = math.clamp((os.clock() - t0) / duration, 0, 1)
			step(a)
			if a >= 1 then
				break
			end
			frame()
		end
	end
	local function showRays(alpha: number, length: number)
		for _, ray in rays do
			ray.BackgroundTransparency = 1 - alpha
			ray.Size = UDim2.fromOffset(ray.Size.X.Offset, length * 2)
		end
	end
	local function doFlash(alpha: number, t: number)
		flash.BackgroundColor3 = if rainbow then Color3.fromHSV(math.random(), 0.4, 1) else Color3.new(1, 1, 1):Lerp(accent, 0.25)
		flash.BackgroundTransparency = 1 - alpha
		tween(flash, t, { BackgroundTransparency = 1 })
	end

	-- 1. SINK: the bait drifts down, the school rushes in ------------------------------------
	local camDist0 = 18 + power * 3
	tween(backdrop, Rarity.INTRO_TIME, { BackgroundTransparency = if big then 0.5 else 0.72 })
	Sfx.play("Bubbles", 0.45, 0.8)
	run(Rarity.INTRO_TIME, function(a)
		setFood(foodStart:Lerp(C, easeOut(a)))
		camAt(camDist0, 3 - a * 0.5, 0)
	end)

	-- 2. FRENZY ---------------------------------------------------------------------------
	local frenzyTime = math.max(0.5, reveal - BITE_TIME - victoryTime(big))
	local winnerAt = 0.4 -- when the late winner shows up (fraction of the frenzy)
	local nextTick = 0
	local lungeBudget = 0
	local flashes = if big then 3 elseif tier.order >= 5 or gold then 1 else 0
	local flashAt = {}
	for i = 1, flashes do
		flashAt[i] = i / (flashes + 1)
	end
	local camYaw = 0 -- offset from straight out to sea
	local fStart = os.clock()
	run(frenzyTime, function(a)
		local dt = math.min(os.clock() - fStart, 0.05)
		fStart = os.clock()
		-- the bait bobs and gets knocked around
		setFood(C + bump + Vector3.new(math.sin(os.clock() * 2.3) * 0.25, math.sin(os.clock() * 1.7) * 0.3, 0))
		-- fish dart at the bait more and more often
		lungeBudget += dt * (1 + a * 5 + power * 2)
		while lungeBudget >= 1 do
			lungeBudget -= 1
			local s = crowd[rng:NextInteger(1, #crowd)]
			if s.active and s.lunge < 0 and not s.out then
				s.lunge = 0
				task.delay(LUNGE_TIME * 0.5, function()
					if skipped then
						return
					end
					local d = foodPos - s.pos
					bump += (if d.Magnitude > 0.1 then d.Unit else Vector3.yAxis) * (0.6 + power * 0.5)
					Sfx.play("Click", 0.2 + a * 0.2, 1.4 + rng:NextNumber(-0.2, 0.3))
					if rng:NextNumber() < 0.5 * q then
						Effects.burst(foodPos, Color3.fromRGB(210, 240, 255), 4, 6)
					end
				end)
			end
		end
		-- the late winner arrives and the school makes room for it
		if lateWinner and not ws.active and a >= winnerAt then
			ws.active = true
			ws.pos = C + Vector3.new(math.cos(ws.ang) * ws.rad, 0, math.sin(ws.ang) * ws.rad)
			for _, s in crowd do
				s.targetRad += 3 + power * 2
			end
			Sfx.play("Bubbles", 0.5, 0.5)
			Effects.shake(0.3 + power * 0.6)
			shakePx = math.max(shakePx, 4 + power * 10)
			if tier.order >= 4 then
				doFlash(0.15 + power * 0.2, 0.4)
			end
		end
		-- ticking that speeds up, screen shake that builds
		local interval = 0.34 - 0.24 * a
		if os.clock() >= nextTick then
			nextTick = os.clock() + interval
			Sfx.play("Click", 0.3 + a * 0.3, 0.8 + a * 0.9 + power * 0.2)
			shakePx = math.max(shakePx, 1 + a * (2 + tier.shake * 10))
			if tier.shake * a > 0.3 then
				Effects.shake(tier.shake * a * 0.35)
			end
		end
		if flashAt[1] and a >= flashAt[1] then
			table.remove(flashAt, 1)
			doFlash(0.3, 0.35)
			shakePx = 12 + power * 12
			Sfx.play("Splash", 0.3, 0.7 + a)
		end
		-- camera creeps in; big catches slowly swing around the school
		if big then
			camYaw = math.sin(a * math.pi) * 0.45
		end
		camAt(camDist0 - a * (4 + power * 2), 2.5 - a * 1.2, camYaw)
	end)

	-- 3. BITE -------------------------------------------------------------------------------
	local closeDist = math.max(8, wSize * 1.9)
	local function finishWorld()
		-- the state everything ends in (also where a skip jumps to)
		if food and food.Parent then
			food:Destroy()
		end
		scatterAll()
		winnerFree = true
		ws.active = true
		raysOn = true
	end
	if not skipped then
		if not ws.active then
			ws.active = true
		end
		local from = ws.pos
		local target = foodPos
		run(BITE_TIME, function(a)
			local p = from:Lerp(target, smooth(a))
			winnerFree = true
			FishSim.pose(winner, lookAt(p, target + (target - from)), a * 25)
			camAt(camDist0 - (4 + power * 2) - a * 1.5, 1.3, camYaw, C:Lerp(p, 0.5))
		end)
	end
	finishWorld()
	local biteAt = foodPos
	Sfx.playAsset(tier.sound, 0.55 + power * 0.3, tier.pitch)
	if gold then
		Sfx.playAsset(Rarity.GOLD_SOUND, 0.6, 1)
	elseif rainbow then
		Sfx.playAsset(Rarity.RAINBOW_SOUND, 0.7, 1.4)
	end
	Sfx.play("Splash", 0.45, 0.6)
	doFlash(0.35 + power * 0.5, 0.5 + power * 0.4)
	Effects.burst(biteAt, accent, 18 + power * 40 + (if big then 20 else 0), 14 + power * 18)
	shakePx = 10 + power * 22
	Effects.shake(0.4 + power * 1.2)

	-- victory spin: the winner turns to show off its side to the camera
	local spot = biteAt + Vector3.new(0, 0.6, 0)
	local profile = CFrame.lookAt(Vector3.zero, Vector3.xAxis)
	local function cardCam()
		local off = Vector3.new(0, 0.4, closeDist)
		setCam(CFrame.lookAt(spot + off, spot - Vector3.new(0, closeDist * 0.2, 0)), spot)
	end
	local spinFrom = winner:GetPivot().Position
	if not skipped then
		local turns = 1 + (if big then 1 else 0)
		run(victoryTime(big), function(a)
			local e = easeOut(a)
			local p = spinFrom:Lerp(spot, e) + Vector3.new(0, math.sin(a * math.pi) * 1.2, 0)
			FishSim.pose(winner, CFrame.new(p) * CFrame.Angles(0, (1 - e) * math.pi * 2 * turns, 0) * profile, a * 40)
			showRays(e * (0.3 + power * 0.25), 160 + e * (220 + power * 220))
			cardCam()
		end)
	end

	-- 4. CARD + ODDS COUNTER -------------------------------------------------------------
	local function hover()
		local t = os.clock()
		FishSim.pose(winner, CFrame.new(spot + Vector3.new(0, math.sin(t * 2.4) * 0.3, 0)) * CFrame.Angles(0, math.sin(t * 1.3) * 0.35, 0) * profile, t * 9)
	end
	card.Visible = true
	cardScale.Scale = 0.4
	tween(cardScale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
	local lastText = ""
	local nextSound = 0
	local function setOdds(a: number)
		-- counts up on a log scale so big numbers race through the digits
		local n = if odds < 10 then 1 + (odds - 1) * a else math.exp(math.log(odds) * a)
		local text = Rarity.formatOdds(n)
		oddsLabel.Text = text
		oddsLabel.TextColor3 = Color3.new(1, 1, 1):Lerp(if rainbow then Color3.fromHSV((os.clock() * 0.5) % 1, 0.8, 1) else accent, math.min(1, a * (0.6 + power)))
		valueLabel.Text = "$" .. UIKit.formatMoney(r.money * a)
		if text ~= lastText then
			lastText = text
			if os.clock() >= nextSound then
				nextSound = os.clock() + 0.045
				Sfx.play("Click", 0.3, 1 + a * 1.2)
				oddsScale.Scale = 1.08
			end
		end
		oddsScale.Scale += (1 - oddsScale.Scale) * 0.25
	end
	run(countTime, function(a)
		setOdds(easeOut(a))
		hover()
		cardCam()
	end)
	-- final value lands (also the skip target)
	setOdds(1)
	hover()
	cardCam()
	oddsLabel.TextColor3 = if rainbow then Color3.fromRGB(255, 140, 255) else accent:Lerp(Color3.new(1, 1, 1), 0.15)
	oddsScale.Scale = 1.25 + power * 0.2
	tween(oddsScale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
	showRays(0.3 + power * 0.25, 380 + power * 220)
	cardScale.Scale = math.max(cardScale.Scale, 0.95)
	if tier.order >= 4 or variant then
		shakePx = 8 + power * 10
		Sfx.play("ChaChing", 0.5, 1)
	end

	-- 5. HOLD + OUTRO --------------------------------------------------------------------
	local holdFor = if skipped then 0.6 else Rarity.HOLD_AFTER_COUNT
	local wasSkipped = skipped
	skipped = false -- the hold always plays (short when skipped)
	local holdStart = os.clock()
	while os.clock() - holdStart < holdFor do
		hover()
		cardCam()
		frame()
	end
	inputConn:Disconnect()
	for _, o in { backdrop, flash, glass } do
		tween(o, Rarity.OUTRO_TIME, { BackgroundTransparency = 1 })
	end
	if glass then
		for _, d in glass:GetDescendants() do
			if d:IsA("TextLabel") then
				tween(d, Rarity.OUTRO_TIME, { TextTransparency = 1 })
			elseif d:IsA("UIStroke") then
				tween(d, Rarity.OUTRO_TIME, { Transparency = 1 })
			end
		end
	end
	for _, l in { tierLabel, nameLabel, oddsLabel, valueLabel, skipHint } do
		tween(l, Rarity.OUTRO_TIME, { TextTransparency = 1 })
		local st = l:FindFirstChildOfClass("UIStroke")
		if st then
			tween(st, Rarity.OUTRO_TIME, { Transparency = 1 })
		end
	end
	for _, ray in rays do
		tween(ray, Rarity.OUTRO_TIME, { BackgroundTransparency = 1 })
	end
	local outroEnd = os.clock() + Rarity.OUTRO_TIME
	while os.clock() < outroEnd do
		hover()
		frame()
	end
	-- anything of the school still on screen goes back to the pool
	for _, s in crowd do
		if s.active then
			FishSim.release(s.m)
			s.active = false
		end
	end
	sg:Destroy()
	if hud and hudWasOn then
		hud.Enabled = true
	end
	return wasSkipped, winner
end

return Cutscene
