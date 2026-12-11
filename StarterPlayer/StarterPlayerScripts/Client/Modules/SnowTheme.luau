--!nonstrict
-- Snow event theme (client, visuals only). All settings: ReplicatedFirst.SnowEventConfig.
--   * skin: frosted panels / buttons (soft blue stroke, icy shine), dark-navy text outlines,
--     dark glass hotbar. It restyles UIKit elements tagged with the "SnowRole" attribute and
--     remembers the originals, so it is fully reversible (event ends / ENABLED = false).
--     Rarity colours are never changed: they are text colours and rarity outlines, which the
--     skin does not touch.
--   * event banner with the event name and a countdown (updated every second, hides itself
--     cleanly when the event ends)
--   * "Snow Coins" chip: placeholder reward display (SnowTheme.setRewardValue)
--   * snowfall: a subtle 2D overlay + a ParticleEmitter around the camera, both capped and
--     reduced on low FPS, and only running while the event is on
-- Other modules ask SnowTheme.active() / listen with SnowTheme.onChanged(fn(on)).
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Cfg = require(ReplicatedFirst:WaitForChild("SnowEventConfig"))
local Config = require(ReplicatedStorage.Shared.Config)
local UIKit = require(script.Parent.UIKit)
local Effects = require(script.Parent.Effects)

local player = Players.LocalPlayer
local P = Cfg.PALETTE

local SnowTheme = {}
SnowTheme.config = Cfg
SnowTheme.palette = P

local running = Cfg.isActive(os.time()) -- refined with server time in init
local listeners: { (boolean) -> () } = {}

function SnowTheme.active(): boolean
	return running
end

function SnowTheme.onChanged(fn: (boolean) -> ())
	table.insert(listeners, fn)
end

local function setRunning(on: boolean)
	if on == running then
		return
	end
	running = on
	for _, fn in listeners do
		task.spawn(fn, on)
	end
end

-- remaining time as text: "12d 04h 31m", "3:59:12" or "4:05"
function SnowTheme.formatLeft(secs: number): string
	secs = math.max(0, math.floor(secs))
	local d, h, m, s = secs // 86400, (secs // 3600) % 24, (secs // 60) % 60, secs % 60
	if d > 0 then
		return string.format("%dd %02dh %02dm", d, h, m)
	elseif h > 0 then
		return string.format("%d:%02d:%02d", h, m, s)
	end
	return string.format("%d:%02d", m, s)
end

------------------------------------------------------------------ skin (reversible)
local DEFAULT_OUTLINE = Color3.fromRGB(20, 30, 60) -- UIKit's default stroke colour
local skinned: { [Instance]: any } = {}
local rootConns: { RBXScriptConnection } = {}

local function same(a: Color3, b: Color3): boolean
	return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 0.02
end

local function remember(o: Instance, rec)
	skinned[o] = rec
	o.Destroying:Once(function()
		skinned[o] = nil
	end)
end

-- white text keeps a subtle dark outline (only UIKit's default outline is recoloured, so
-- outlines that mean something - zone banners, sale popups - stay as they are)
local function skinTextStroke(st: UIStroke)
	if skinned[st] or st.ApplyStrokeMode ~= Enum.ApplyStrokeMode.Contextual or not same(st.Color, DEFAULT_OUTLINE) then
		return
	end
	remember(st, { kind = "text", color = st.Color })
	st.Color = P.textOutline
end

-- snow cap: a lumpy white strip sitting on the top edge of a panel / button, with a few
-- drips hanging over the edge. Lump and drip positions come from the element's name so the
-- same button always gets the same snow (it looks placed, not random every time).
local function addCap(o: GuiObject): Frame?
	if o:FindFirstChildWhichIsA("UIGridStyleLayout") or o:FindFirstChild("SnowCap") then
		return nil -- a layout would move the cap around like a list item
	end
	if o:FindFirstAncestorWhichIsA("ScrollingFrame") then
		return nil -- buttons inside shop/bag lists: snow there would just be clutter
	end
	local w = o.AbsoluteSize.X
	if w > 0 and w < 40 then
		return nil
	end
	local seed = 0
	for i = 1, #o.Name do
		seed = (seed * 31 + string.byte(o.Name, i)) % 2147483647
	end
	local rng = Random.new(seed)
	local big = w == 0 or w > 140
	local thick = if big then 12 else 9
	local cap = UIKit.new("Frame", { Name = "SnowCap", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, -thick + 3), Size = UDim2.new(1, 0, 0, thick * 2), ZIndex = 30, Active = false })
	local function blob(x: UDim, y: number, sx: number, sy: number, shade: boolean?)
		local b = UIKit.new("Frame", { Parent = cap, BackgroundColor3 = if shade then Color3.fromRGB(205, 225, 245) else Color3.fromRGB(250, 253, 255), BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(x.Scale, x.Offset, 0, y), Size = UDim2.fromOffset(sx, sy), ZIndex = if shade then 30 else 31 }, { UIKit.corner(math.floor(math.min(sx, sy) / 2)) })
		return b
	end
	-- base strip (shade under it gives the snow a bit of thickness)
	local shade = UIKit.new("Frame", { Parent = cap, BackgroundColor3 = Color3.fromRGB(196, 218, 242), BorderSizePixel = 0, Position = UDim2.fromOffset(4, 3), Size = UDim2.new(1, -8, 0, thick), ZIndex = 30 }, { UIKit.corner(thick // 2) })
	local top = UIKit.new("Frame", { Parent = cap, BackgroundColor3 = Color3.fromRGB(250, 253, 255), BorderSizePixel = 0, Position = UDim2.fromOffset(3, 0), Size = UDim2.new(1, -6, 0, thick), ZIndex = 31 }, { UIKit.corner(thick // 2), UIKit.stroke(Color3.fromRGB(150, 180, 215), 1.5) })
	_ = shade
	_ = top
	-- lumps along the top
	local lumps = if big then rng:NextInteger(3, 5) else 2
	for i = 1, lumps do
		local sx = rng:NextInteger(if big then 30 else 18, if big then 60 else 30)
		local sy = thick + rng:NextInteger(2, 6)
		-- a shaded copy slightly lower gives each lump a soft underside
		local x = UDim.new((i - 0.5) / lumps + rng:NextNumber(-0.06, 0.06), 0)
		local y = -rng:NextInteger(3, 7)
		blob(x, y + 2, sx + 2, sy, true)
		blob(x, y, sx, sy)
	end
	-- drips over the edge (a short one and a longer one, never in the same spot)
	local drips = if big then rng:NextInteger(2, 3) else 1
	for i = 1, drips do
		local x = UDim.new(rng:NextNumber(0.12, 0.88), 0)
		local len = rng:NextInteger(thick + 3, thick + 10)
		blob(x, thick - 3, 9, len, true)
		blob(x, thick - 4, 7, len - 2)
	end
	cap.Parent = o
	return cap
end

local function skinElement(o: GuiObject)
	local role = o:GetAttribute("SnowRole")
	if not role or skinned[o] then
		return
	end
	local rec = { kind = role, raw = o.BackgroundColor3, bt = o.BackgroundTransparency }
	if role == "glass" then
		o.BackgroundColor3 = P.glass
		o.BackgroundTransparency = P.glassTransparency
		rec.setT = P.glassTransparency
		remember(o, rec)
		return
	end
	-- frost: the element keeps a hint of its own colour (green money panel stays greenish,
	-- red warnings stay reddish). Colour changes made later by the game (zone colour tweens
	-- etc.) are frosted too, as they happen.
	local blend = if role == "button" then P.buttonBlend else P.panelBlend
	-- property-changed signals can arrive deferred, so "is this my own change?" is decided by
	-- value: anything other than the colour we set last came from the game and is frosted again
	local function apply()
		local c = o.BackgroundColor3
		if rec.set and math.abs(c.R - rec.set.R) + math.abs(c.G - rec.set.G) + math.abs(c.B - rec.set.B) < 0.004 then
			return -- our own change coming back
		end
		rec.raw = c
		rec.set = c:Lerp(P.frost, blend)
		o.BackgroundColor3 = rec.set
	end
	apply()
	rec.conn = o:GetPropertyChangedSignal("BackgroundColor3"):Connect(apply)
	if role == "panel" and o.BackgroundTransparency < P.panelTransparency then
		o.BackgroundTransparency = P.panelTransparency
		rec.setT = P.panelTransparency
	end
	for _, c in o:GetChildren() do
		if c:IsA("UIStroke") and c.ApplyStrokeMode == Enum.ApplyStrokeMode.Border and not rec.stroke and same(c.Color, DEFAULT_OUTLINE) then
			rec.stroke, rec.strokeColor, rec.strokeThick = c, c.Color, c.Thickness
			c.Color = P.stroke
			c.Thickness = P.strokeThickness
		elseif c:IsA("UIGradient") and not rec.grad then
			rec.grad, rec.gradColor = c, c.Color
			c.Color = ColorSequence.new(Color3.new(1, 1, 1), P.gradientBottom)
		end
	end
	if not o:GetAttribute("NoSnowCap") then
		rec.cap = addCap(o)
	end
	remember(o, rec)
end

local function visit(d: Instance)
	if d:IsA("UIStroke") then
		skinTextStroke(d)
	elseif d:IsA("GuiObject") then
		skinElement(d)
	end
end

local function skinRoot(root: Instance)
	for _, d in root:GetDescendants() do
		visit(d)
	end
	-- new UI (toasts, cards, windows): wait one step so the builder has tagged + styled it
	table.insert(rootConns, root.DescendantAdded:Connect(function(d)
		task.defer(function()
			if running and d.Parent then
				visit(d)
			end
		end)
	end))
end

local function unskinAll()
	for _, c in rootConns do
		c:Disconnect()
	end
	table.clear(rootConns)
	for o, rec in skinned do
		if rec.kind == "text" then
			(o :: UIStroke).Color = rec.color
		else
			local g = o :: GuiObject
			if rec.conn then
				rec.conn:Disconnect()
			end
			g.BackgroundColor3 = rec.raw
			if rec.setT and math.abs(g.BackgroundTransparency - rec.setT) < 1e-3 then
				g.BackgroundTransparency = rec.bt
			end
			if rec.stroke then
				rec.stroke.Color = rec.strokeColor
				rec.stroke.Thickness = rec.strokeThick
			end
			if rec.grad then
				rec.grad.Color = rec.gradColor
			end
			if rec.cap then
				rec.cap:Destroy()
			end
		end
	end
	table.clear(skinned)
end

------------------------------------------------------------------ glass panels (banner, chip)
local function glassPanel(props): Frame
	local f = UIKit.new("Frame", props)
	f.BackgroundColor3 = P.glass
	f.BackgroundTransparency = P.glassTransparency
	f.BorderSizePixel = 0
	UIKit.corner(12).Parent = f
	local st = UIKit.stroke(P.stroke, P.strokeThickness)
	st.Parent = f
	UIKit.new("UIGradient", { Parent = f, Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(170, 190, 225)) })
	return f
end

local function themedLabel(props): TextLabel
	local l = UIKit.label(props)
	local st = l:FindFirstChildOfClass("UIStroke")
	if st then
		st.Color = P.textOutline
	end
	return l
end

------------------------------------------------------------------ event banner + reward chip
local gui: ScreenGui? = nil
local banner: Frame? = nil
local timerLabel: TextLabel? = nil
local chip: Frame? = nil
local chipLabel: TextLabel? = nil
local rewardValue = Cfg.REWARD.PLACEHOLDER_VALUE

local function bannerY(): number
	-- sits under the tips + rain banners (top-left), whichever of them are visible
	local y = 8
	for _, name in { "Tips", "EventBanner" } do
		local o = gui and gui:FindFirstChild(name)
		if o and o:IsA("GuiObject") and o.Visible then
			y = math.max(y, o.Position.Y.Offset + o.Size.Y.Offset + 6)
		end
	end
	return y
end

local function buildBanner()
	local f = glassPanel({ Name = "SnowEventBanner", Parent = gui, Position = UDim2.fromOffset(12, bannerY()), Size = UDim2.fromOffset(330, 46) })
	themedLabel({ Parent = f, Text = Cfg.ICON, Position = UDim2.fromOffset(6, 5), Size = UDim2.fromOffset(36, 36), NoStroke = true })
	themedLabel({ Parent = f, Text = Cfg.NAME:upper(), Position = UDim2.fromOffset(46, 4), Size = UDim2.new(1, -54, 0, 21), TextXAlignment = Enum.TextXAlignment.Left })
	timerLabel = themedLabel({ Parent = f, Text = "", Position = UDim2.fromOffset(46, 25), Size = UDim2.new(1, -54, 0, 17), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = P.accent })
	banner = f
end

local function updateRewardChip()
	if chipLabel then
		chipLabel.Text = string.format("%s %s: %s", Cfg.ICON, Cfg.REWARD.NAME, UIKit.formatMoney(rewardValue))
	end
end

local function buildChip()
	-- sits right next to the money panel (bottom-left), clear of the button stack
	local money = gui and gui:FindFirstChild("Money")
	local x = if money then money.Position.X.Offset + money.Size.X.Offset + 8 else 280
	local f = glassPanel({ Name = "SnowReward", Parent = gui, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, x, 1, -12), Size = UDim2.fromOffset(210, 34) })
	chipLabel = themedLabel({ Parent = f, Text = "", Position = UDim2.fromOffset(8, 4), Size = UDim2.new(1, -16, 1, -8), TextXAlignment = Enum.TextXAlignment.Left })
	chip = f
	updateRewardChip()
end

-- PLACEHOLDER: call this from the coin system once Snow Coins exist
function SnowTheme.setRewardValue(n: number)
	rewardValue = n
	updateRewardChip()
end

local function fadeOut(f: GuiObject?)
	if not f or not f.Parent then
		return
	end
	local info = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	for _, d in f:GetDescendants() do
		if d:IsA("TextLabel") then
			TweenService:Create(d, info, { TextTransparency = 1 }):Play()
		elseif d:IsA("UIStroke") then
			TweenService:Create(d, info, { Transparency = 1 }):Play()
		end
	end
	TweenService:Create(f, info, { BackgroundTransparency = 1, Position = f.Position - UDim2.fromOffset(0, 12) }):Play()
	task.delay(0.55, function()
		f:Destroy()
	end)
end

------------------------------------------------------------------ snowfall
local overlayGui: ScreenGui? = nil
local snowConn: RBXScriptConnection? = nil
local emitterPart: Part? = nil

local function startSnow()
	local rng = Random.new()
	-- 2D overlay: a few soft flakes over the world, under the HUD
	local sg = UIKit.new("ScreenGui", { Name = "SnowOverlay", IgnoreGuiInset = true, ScreenInsets = Enum.ScreenInsets.None, ClipToDeviceSafeArea = false, ResetOnSpawn = false, DisplayOrder = -1, Parent = player:WaitForChild("PlayerGui") })
	overlayGui = sg
	local flakes = {}
	for i = 1, Cfg.HUD.OVERLAY_FLAKES do
		local s = rng:NextNumber(4, 11)
		local img = UIKit.new("ImageLabel", {
			Parent = sg,
			BackgroundTransparency = 1,
			Image = if i % 2 == 0 then Cfg.ASSETS.snowflake else Cfg.ASSETS.snowflakeAlt,
			ImageTransparency = rng:NextNumber(0.1, 0.4),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(s, s),
			Active = false,
		})
		flakes[i] = { img = img, x = rng:NextNumber(), y = rng:NextNumber(), speed = rng:NextNumber(0.03, 0.07), sway = rng:NextNumber(0.006, 0.018), freq = rng:NextNumber(0.5, 1.4), phase = rng:NextNumber(0, 6.28) }
	end
	-- 3D: ParticleEmitter in a wide slab above the camera
	local part = Instance.new("Part")
	part.Name = "SnowEmitter"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(130, 1, 130)
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = Cfg.ASSETS.snowflake
	pe.Lifetime = NumberRange.new(Cfg.HUD.WORLD_SNOW_LIFETIME * 0.8, Cfg.HUD.WORLD_SNOW_LIFETIME)
	pe.Speed = NumberRange.new(3, 6)
	pe.EmissionDirection = Enum.NormalId.Bottom
	pe.SpreadAngle = Vector2.new(18, 18)
	pe.Acceleration = Vector3.new(1.1, -0.4, 0.5) -- light wind
	pe.Drag = 0.35
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-70, 70)
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8, 0.35), NumberSequenceKeypoint.new(1, 0.8, 0.35) })
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.1, 0), NumberSequenceKeypoint.new(0.85, 0.1), NumberSequenceKeypoint.new(1, 1) })
	pe.LightEmission = 0.6
	pe.LightInfluence = 0.3
	pe.Rate = 0
	pe.Parent = part
	part.Parent = Effects.folder()
	emitterPart = part

	local q, nextQ = 1, 0
	snowConn = RunService.RenderStepped:Connect(function(dt)
		local t = os.clock()
		if t >= nextQ then
			nextQ = t + 0.5
			q = Effects.quality() -- drops on low FPS / low graphics
			-- cap: at most WORLD_SNOW_MAX_PARTICLES alive (rate x lifetime)
			pe.Rate = Cfg.HUD.WORLD_SNOW_MAX_PARTICLES / Cfg.HUD.WORLD_SNOW_LIFETIME * q
		end
		local visible = math.floor(#flakes * q)
		for i, f in flakes do
			if i > visible then
				f.img.Visible = false
				continue
			end
			f.img.Visible = true
			f.y += f.speed * dt
			if f.y > 1.05 then
				f.y = -0.05
				f.x = math.random()
			end
			f.img.Position = UDim2.fromScale(f.x + math.sin(t * f.freq + f.phase) * f.sway, f.y)
		end
		local cam = workspace.CurrentCamera
		local look = cam.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		flat = if flat.Magnitude > 0.01 then flat.Unit else Vector3.zAxis
		part.CFrame = CFrame.new(cam.CFrame.Position + Vector3.new(0, 28, 0) + flat * 30)
		-- no snow underwater
		pe.Enabled = cam.CFrame.Position.Y > Config.WATER_LEVEL + 0.5
	end)
end

local function stopSnow()
	if snowConn then
		snowConn:Disconnect()
		snowConn = nil
	end
	if emitterPart then
		emitterPart:Destroy()
		emitterPart = nil
	end
	if overlayGui then
		overlayGui:Destroy()
		overlayGui = nil
	end
end

------------------------------------------------------------------ snow piles at the spawn corners
-- built in the map (workspace.Map.SnowPiles); shown only while the event runs. Hiding is local to
-- this client (the piles have no collision, so nothing else depends on them).
local piles: Instance? = nil
local pilesHome: Instance? = nil

local function setPiles(on: boolean)
	if not piles then
		local map = workspace:FindFirstChild("Map")
		piles = map and map:FindFirstChild("SnowPiles")
		pilesHome = map
	end
	if piles and pilesHome then
		piles.Parent = if on then pilesHome else nil
	end
end

------------------------------------------------------------------ lifecycle
local started = false

local function start()
	if started then
		return
	end
	started = true
	local pg = player:WaitForChild("PlayerGui")
	for _, name in { "MainHUD", "BigPanels" } do
		local g = pg:FindFirstChild(name)
		if g then
			skinRoot(g)
		end
	end
	table.insert(rootConns, pg.ChildAdded:Connect(function(c)
		if c.Name == "BigPanels" and running then
			skinRoot(c)
		end
	end))
	buildBanner()
	buildChip()
	startSnow()
	setPiles(true)
end

local function stop()
	if not started then
		return
	end
	started = false
	fadeOut(banner)
	fadeOut(chip)
	banner, timerLabel, chip, chipLabel = nil, nil, nil, nil
	stopSnow()
	unskinAll()
	setPiles(false)
end

function SnowTheme.init(hudGui: ScreenGui)
	gui = hudGui
	if not Cfg.ENABLED then
		setRunning(false)
		setPiles(false)
		return
	end
	local function now(): number
		return workspace:GetServerTimeNow()
	end
	setRunning(Cfg.isActive(now()))
	if running then
		start()
	else
		setPiles(false)
	end
	-- once a second: countdown, banner position, end of the event
	task.spawn(function()
		while true do
			local on = Cfg.isActive(now())
			if on ~= running then
				setRunning(on)
				if on then
					start()
				else
					stop()
				end
			end
			if running and banner and timerLabel then
				timerLabel.Text = "Ends in " .. SnowTheme.formatLeft(Cfg.endsAt() - now())
				banner.Position = UDim2.fromOffset(12, bannerY())
			end
			task.wait(1)
		end
	end)
end

return SnowTheme
