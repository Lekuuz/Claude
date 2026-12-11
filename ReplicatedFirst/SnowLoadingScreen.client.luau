--!strict
-- Snow event loading screen (replaces the default Roblox one while the event is on).
--   * wintry gradient + 3 parallax layers of drifting, swaying snowflakes (capped, fewer on low FPS)
--   * logo with a gentle pulse, snow-capped progress bar driven by ContentProvider:PreloadAsync
--     (never goes backwards), tips every few seconds, "Loading..." with an animated ellipsis
--   * stays up at least LOADING.MIN_TIME, waits until the player's data and HUD are ready,
--     then fades out with TweenService and cleans everything up
-- Note: ParticleEmitters only render in the 3D world (not in GUI or ViewportFrames), so the flakes
-- here are pooled ImageLabels using the same snowflake texture. The in-game snowfall uses a
-- real ParticleEmitter (Client.Modules.SnowTheme).
-- Settings: ReplicatedFirst.SnowEventConfig.
local ContentProvider = game:GetService("ContentProvider")
local MaterialService = game:GetService("MaterialService")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Cfg = require(ReplicatedFirst:WaitForChild("SnowEventConfig")) :: any
if not Cfg.isActive(os.time()) then
	return -- event off or over: keep the default Roblox loading screen
end
ReplicatedFirst:RemoveDefaultLoadingScreen()

local L = Cfg.LOADING
local P = Cfg.PALETTE
local FONT = Enum.Font.FredokaOne
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local t0 = os.clock()

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in props do
		(o :: any)[k] = v
	end
	o.Parent = parent
	return o
end

local function outline(parent: Instance, thickness: number?)
	return make("UIStroke", { Color = P.textOutline, Thickness = thickness or 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }, parent)
end

-- GUI ----------------------------------------------------------------------------------------
local gui = make("ScreenGui", { Name = "SnowLoadingScreen", IgnoreGuiInset = true, ScreenInsets = Enum.ScreenInsets.None, ClipToDeviceSafeArea = false, ResetOnSpawn = false, DisplayOrder = 100, ZIndexBehavior = Enum.ZIndexBehavior.Sibling })
-- plain Frame root (not a CanvasGroup: those render through a texture and look soft / blurry on
-- high-DPI screens). The fade-out tweens each element's own transparency instead.
local root = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0 }, gui)
local bg = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 1 }, root)
make("UIGradient", { Rotation = 90, Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, P.deep),
	ColorSequenceKeypoint.new(0.55, P.deep:Lerp(P.ice, 0.45)),
	ColorSequenceKeypoint.new(1, P.ice),
}) }, bg)
-- blocks clicks into the world while loading
make("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 0 }, root)

-- snowflake layers: far (small, slow, faint) -> near (big, fast, in front of the logo)
local LAYERS = {
	{ share = 0.45, size = { 8, 14 }, speed = { 0.025, 0.045 }, alpha = { 0.1, 0.3 }, sway = 0.008, z = 2 },
	{ share = 0.35, size = { 14, 24 }, speed = { 0.05, 0.08 }, alpha = { 0, 0.2 }, sway = 0.014, z = 3 },
	{ share = 0.2, size = { 24, 38 }, speed = { 0.09, 0.14 }, alpha = { 0, 0.15 }, sway = 0.022, z = 20 },
}
local rng = Random.new()
local flakes = {}
for li, layer in LAYERS do
	for _ = 1, math.floor(L.MAX_FLAKES * layer.share) do
		local s = rng:NextNumber(layer.size[1], layer.size[2])
		local img = make("ImageLabel", {
			BackgroundTransparency = 1,
			Image = if rng:NextNumber() < 0.5 then Cfg.ASSETS.snowflake else Cfg.ASSETS.snowflakeAlt,
			ImageTransparency = rng:NextNumber(layer.alpha[1], layer.alpha[2]),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(s, s),
			ZIndex = layer.z,
		}, root)
		table.insert(flakes, {
			img = img,
			x = rng:NextNumber(),
			y = rng:NextNumber(-0.1, 1.1),
			speed = rng:NextNumber(layer.speed[1], layer.speed[2]),
			sway = layer.sway * rng:NextNumber(0.6, 1.4),
			freq = rng:NextNumber(0.6, 1.6),
			phase = rng:NextNumber(0, math.pi * 2),
			spin = rng:NextNumber(-40, 40),
			layer = li,
		})
	end
end

-- centre column, scaled for phones / tablets / PC (UIScale + UISizeConstraint)
local column = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0.92, 0, 0, 470), BackgroundTransparency = 1, ZIndex = 10 }, root)
make("UISizeConstraint", { MaxSize = Vector2.new(720, math.huge) }, column)
local colScale = make("UIScale", {}, column)
-- the column is laid out at up to 720 px wide and 470 px tall, then scaled to fit; in portrait it
-- narrows to the screen width (down to a 560 px layout) so it still fills a tall phone
local function rescale()
	local vp = workspace.CurrentCamera.ViewportSize
	local s = math.clamp(math.min(vp.X * 0.94 / 560, vp.Y / 620), 0.5, 1.25)
	colScale.Scale = s
	column.Size = UDim2.fromOffset(math.min(720, vp.X * 0.94 / s), 470)
end
rescale()
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)

-- logo
local logoHolder = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.new(1, 0, 0, 190), BackgroundTransparency = 1, ZIndex = 10 }, column)
local logoScale = make("UIScale", {}, logoHolder)
if Cfg.ASSETS.logo ~= "" then
	make("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = Cfg.ASSETS.logo, ScaleType = Enum.ScaleType.Fit, ZIndex = 10 }, logoHolder)
else
	local title = make("TextLabel", { Size = UDim2.new(1, 0, 0, 130), BackgroundTransparency = 1, Font = FONT, Text = "Throw Food For Fishes", TextScaled = true, TextColor3 = Color3.new(1, 1, 1), ZIndex = 10 }, logoHolder)
	outline(title, 6)
	make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), P.accent) }, title)
end
local eventName = make("TextLabel", { Position = UDim2.new(0, 0, 0, 136), Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, Font = FONT, Text = Cfg.ICON .. " " .. Cfg.NAME .. " " .. Cfg.ICON, TextScaled = true, TextColor3 = P.accent, ZIndex = 10 }, logoHolder)
outline(eventName, 3)

-- progress bar: frosted track, icy fill with a shimmer, little snow caps on top
local track = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 236), Size = UDim2.new(0.86, 0, 0, 34), BackgroundColor3 = P.frost, BackgroundTransparency = 0.55, ZIndex = 10 }, column)
make("UICorner", { CornerRadius = UDim.new(1, 0) }, track)
make("UIStroke", { Color = P.stroke, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, track)
local fill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), ClipsDescendants = true, ZIndex = 11 }, track)
make("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)
make("UIGradient", { Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, P.meter[1]),
	ColorSequenceKeypoint.new(0.7, P.meter[2]),
	ColorSequenceKeypoint.new(1, P.meter[3]),
}) }, fill)
local shimmer = make("Frame", { Size = UDim2.new(0, 90, 1, 0), Position = UDim2.new(0, -90, 0, 0), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 12 }, fill)
make("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.45), NumberSequenceKeypoint.new(1, 1) }) }, shimmer)
-- a lumpy drift of snow along the top edge (overlapping rounded blobs)
local DRIFT = { 0.55, 0.85, 0.65, 1, 0.7, 0.9, 0.6, 0.95, 0.75, 0.6, 0.9, 0.7 }
for i, h in DRIFT do
	local x = 0.04 + (i - 1) / (#DRIFT - 1) * 0.92
	local cap = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(x, 0, 0, 2), Size = UDim2.fromOffset(58, math.floor(8 + h * 10)), BackgroundColor3 = Color3.new(1, 1, 1), ZIndex = 13 }, track)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, cap)
end
local pct = make("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = FONT, Text = "0%", TextScaled = true, TextColor3 = Color3.new(1, 1, 1), ZIndex = 14 }, track)
make("UIPadding", { PaddingTop = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5) }, pct)
outline(pct, 2)

-- "Loading..." with an animated ellipsis (hidden dots keep the width steady)
local loadingLabel = make("TextLabel", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 280), Size = UDim2.new(0.5, 0, 0, 30), BackgroundTransparency = 1, Font = FONT, RichText = true, Text = "Loading", TextScaled = true, TextColor3 = Color3.new(1, 1, 1), ZIndex = 10 }, column)
outline(loadingLabel, 2)

-- tips
local tipBox = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 340), Size = UDim2.new(0.94, 0, 0, 84), BackgroundColor3 = P.glass, BackgroundTransparency = 0.35, ZIndex = 10 }, column)
make("UICorner", { CornerRadius = UDim.new(0, 16) }, tipBox)
make("UIStroke", { Color = P.stroke, Thickness = 2, Transparency = 0.2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, tipBox)
local tipLabel = make("TextLabel", { Position = UDim2.fromOffset(16, 10), Size = UDim2.new(1, -32, 1, -20), BackgroundTransparency = 1, Font = FONT, Text = "Tip: " .. L.TIPS[1], TextScaled = true, TextWrapped = true, TextColor3 = Color3.new(1, 1, 1), ZIndex = 11 }, tipBox)
outline(tipLabel, 1.5)
make("UITextSizeConstraint", { MaxTextSize = 30 }, tipLabel)

gui.Parent = playerGui
-- fonts + flake images first, so the very first frames are already crisp (no fallback font pop-in)
task.spawn(function()
	pcall(function()
		ContentProvider:PreloadAsync(root:GetDescendants())
	end)
end)

-- PER FRAME: snow, logo pulse, shimmer, ellipsis, progress ------------------------------------
local target = 0 -- where loading really is (only ever goes up)
local shown = 0 -- what the bar shows (eases toward target, never back)
local function setProgress(p: number)
	target = math.max(target, math.clamp(p, 0, 1))
end
local avgDt = 1 / 60
local visibleFlakes = #flakes
local conn = RunService.RenderStepped:Connect(function(dt)
	local t = os.clock() - t0
	-- fewer flakes when FPS is low (below ~40 fps the count drops, down to 30%)
	avgDt += (dt - avgDt) * 0.05
	local q = math.clamp(1 - (avgDt - 1 / 50) * 30, 0.3, 1)
	visibleFlakes = math.floor(#flakes * q)
	for i, f in flakes do
		if i > visibleFlakes then
			f.img.Visible = false
			continue
		end
		f.img.Visible = true
		f.y += f.speed * dt
		if f.y > 1.08 then
			f.y = -0.08
			f.x = rng:NextNumber()
		end
		f.img.Position = UDim2.fromScale(f.x + math.sin(t * f.freq + f.phase) * f.sway, f.y)
		f.img.Rotation += f.spin * dt
	end
	logoScale.Scale = 1 + math.sin(t * 2.2) * 0.035
	shimmer.Position = UDim2.new((t * 0.6) % 1.4 - 0.2, -45, 0, 0)
	local dots = math.floor(t * 2.5) % 4
	loadingLabel.Text = "Loading" .. string.rep(".", dots) .. '<font transparency="1">' .. string.rep(".", 3 - dots) .. "</font>"
	shown = math.min(target, shown + math.max((target - shown) * math.min(1, dt * 6), dt * 0.05))
	fill.Size = UDim2.fromScale(shown, 1)
	pct.Text = string.format("%d%%", math.floor(shown * 100))
end)

-- tips rotate every TIP_INTERVAL seconds
local tipsRunning = true
task.spawn(function()
	local i = 1
	while tipsRunning do
		task.wait(L.TIP_INTERVAL)
		if not tipsRunning then
			break
		end
		i = i % #L.TIPS + 1
		TweenService:Create(tipLabel, TweenInfo.new(0.25), { TextTransparency = 1 }):Play()
		task.wait(0.25)
		tipLabel.Text = "Tip: " .. L.TIPS[i]
		TweenService:Create(tipLabel, TweenInfo.new(0.25), { TextTransparency = 0 }):Play()
	end
end)

-- LOADING STEPS --------------------------------------------------------------------------------
-- 1. our own images first so the screen looks right
pcall(function()
	ContentProvider:PreloadAsync({ Cfg.ASSETS.snowflake, Cfg.ASSETS.snowflakeAlt, Cfg.ASSETS.logo })
end)
setProgress(0.05)

-- 2. the place itself (progress creeps toward 35% while we wait)
while not game:IsLoaded() do
	setProgress(target + (0.35 - target) * 0.02)
	task.wait()
end
setProgress(0.35)

-- Studio only: simulated slow connection, to check the bar and the minimum time
if RunService:IsStudio() and L.STUDIO_TEST_DELAY > 0 then
	local steps = 20
	for i = 1, steps do
		task.wait(L.STUDIO_TEST_DELAY / steps)
		setProgress(0.35 + 0.1 * i / steps)
	end
end
setProgress(0.45)

-- 3. preload everything with a texture / mesh / sound, in batches (45% -> 90%)
local assets: { Instance } = {}
local function collect(root: Instance)
	for _, d in root:GetDescendants() do
		if d:IsA("Decal") or d:IsA("MeshPart") or d:IsA("SpecialMesh") or d:IsA("Sound") or d:IsA("ImageLabel")
			or d:IsA("ImageButton") or d:IsA("ParticleEmitter") or d:IsA("SurfaceAppearance") or d:IsA("MaterialVariant")
			or d:IsA("Sky") or d:IsA("AudioPlayer") then
			table.insert(assets, d)
		end
	end
end
for _, r in { workspace, ReplicatedStorage, MaterialService, game:GetService("Lighting"), game:GetService("SoundService") } do
	collect(r)
end
local BATCHES = 12
local per = math.max(1, math.ceil(#assets / BATCHES))
local done = 0
while done < #assets do
	local batch = table.move(assets, done + 1, math.min(done + per, #assets), 1, {})
	pcall(function()
		ContentProvider:PreloadAsync(batch)
	end)
	done += #batch
	setProgress(0.45 + 0.45 * done / #assets)
end
setProgress(0.9)

-- 4. ready when the player's data is loaded and the HUD exists (90% -> 100%)
local readyBy = os.clock() + L.READY_TIMEOUT
while os.clock() < readyBy do
	if player:GetAttribute("DataLoaded") and playerGui:FindFirstChild("MainHUD") then
		break
	end
	setProgress(target + (0.98 - target) * 0.03)
	task.wait(0.1)
end
setProgress(1)

-- 5. minimum display time, let the bar reach 100%, then fade out and clean up
while os.clock() - t0 < L.MIN_TIME or shown < 0.999 do
	task.wait()
end
task.wait(0.25)
tipsRunning = false
local fadeInfo = TweenInfo.new(L.FADE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
for _, d in root:GetDescendants() do
	local goal: { [string]: any } = {}
	if d:IsA("GuiObject") then
		goal.BackgroundTransparency = 1
		if d:IsA("TextLabel") then
			goal.TextTransparency = 1
		elseif d:IsA("ImageLabel") then
			goal.ImageTransparency = 1
		end
	elseif d:IsA("UIStroke") then
		goal.Transparency = 1
	else
		continue
	end
	TweenService:Create(d, fadeInfo, goal):Play()
end
task.wait(L.FADE_TIME)
conn:Disconnect()
gui:Destroy()
