--!nonstrict
-- Main HUD: tips banner (top-left), zone marker (top-center), leaderboard (top-right),
-- skill menu (left), money + strength (bottom-left), prompts + power meter (bottom-center),
-- menu buttons (bottom-right), food popup, results card, toasts and coin bursts.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local UIKit = require(script.Parent.UIKit)
local State = require(script.Parent.State)
local Sfx = require(script.Parent.Sfx)
local Settings = require(script.Parent.Settings)
local Rarity = require(ReplicatedStorage.Shared.Rarity)
local SnowTheme = require(script.Parent.SnowTheme)
local Icons = require(ReplicatedStorage.Shared.Icons)
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local new, label, button, panel, tween = UIKit.new, UIKit.label, UIKit.button, UIKit.panel, UIKit.tween
local player = Players.LocalPlayer

local Hud = {}
Hud.buttons = {}

local gui: ScreenGui
local refs: { [string]: any } = {}
local skillRows: { [string]: any } = {}
local lbRows: { [Player]: Frame } = {}
local lastMoney = 0

local meterKick = 0
local meterCharging = false
local meterPower = 0

------------------------------------------------------------------ tips (top-left)
local function buildTips()
	local f = panel({
		Name = "Tips",
		Parent = gui,
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.fromOffset(330, 34),
		BackgroundColor3 = Color3.fromRGB(255, 200, 60),
	})
	local l = label({ Parent = f, Size = UDim2.new(1, -16, 1, -8), Position = UDim2.fromOffset(8, 4), Text = Config.TIPS[1], TextXAlignment = Enum.TextXAlignment.Left })
	refs.tip = l
	task.spawn(function()
		local i = 1
		while true do
			task.wait(9)
			i = i % #Config.TIPS + 1
			tween(l, 0.25, { TextTransparency = 1 })
			task.wait(0.25)
			l.Text = Config.TIPS[i]
			tween(l, 0.25, { TextTransparency = 0 })
		end
	end)
end

------------------------------------------------------------------ zone marker (top-center)
local function buildZoneMarker()
	local f = panel({
		Name = "ZoneMarker",
		Parent = gui,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 6),
		Size = UDim2.fromOffset(360, 66),
		BackgroundColor3 = Config.ZONES[1].accent,
	})
	refs.zoneFrame = f
	refs.zoneName = label({ Parent = f, Size = UDim2.new(1, -16, 0, 30), Position = UDim2.fromOffset(8, 4), Text = "Zone 1 · Sunny Shallows" })
	refs.zoneNext = label({ Parent = f, Size = UDim2.new(1, -16, 0, 22), Position = UDim2.fromOffset(8, 36), Text = "Next: Seagrass Meadow at 15 m", TextColor3 = Color3.fromRGB(255, 255, 230) })
	refs.liveDist = label({
		Parent = gui,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 76),
		Size = UDim2.fromOffset(260, 54),
		Text = "",
		TextColor3 = Color3.fromRGB(255, 255, 255),
	})
	refs.liveDist.Visible = false
end

local shownZone = 0
function Hud.setZoneInfo(distanceM: number)
	local idx = Config.zoneIndexAt(distanceM)
	local z = Config.ZONES[idx]
	refs.zoneName.Text = string.format("Zone %d · %s", idx, z.name)
	local nz = Config.ZONES[idx + 1]
	refs.zoneNext.Text = if nz then string.format("Next: %s at %d m", nz.name, nz.startM) else "Deepest zone reached!"
	if idx ~= shownZone then
		shownZone = idx
		tween(refs.zoneFrame, 0.4, { BackgroundColor3 = z.accent })
		UIKit.bounce(refs.zoneFrame, 1.12)
	end
end

function Hud.setLiveDistance(distanceM: number?)
	if distanceM then
		refs.liveDist.Visible = true
		refs.liveDist.Text = string.format("%.1f m", distanceM)
		Hud.setZoneInfo(distanceM)
	else
		refs.liveDist.Visible = false
	end
end

-- big shaking banner when the food crosses into a new zone. Every banner gets a new colour
-- (golden-ratio hue steps), and further throws (tier 0..1) make it bigger and shake harder.
local zoneBannerCount = 0
local currentBanner: TextLabel? = nil
function Hud.zoneReached(idx: number, tier: number?)
	local z = Config.ZONES[idx]
	local k = math.clamp(tier or 0.3, 0, 1)
	zoneBannerCount += 1
	local hue = (0.08 + zoneBannerCount * 0.618034) % 1
	local color = Color3.fromHSV(hue, 0.75, 1)
	local snow = SnowTheme.active()
	if snow then
		-- snow event: still a new colour every time, but inside the icy hue band (cyan..violet)
		local sp = SnowTheme.palette
		hue = sp.zoneHueMin + ((zoneBannerCount * 0.618034) % 1) * (sp.zoneHueMax - sp.zoneHueMin)
		color = Color3.fromHSV(hue, 0.5, 1)
	end
	if currentBanner then
		currentBanner:Destroy()
	end
	local home = UDim2.fromScale(0.5, 0.28)
	local b = label({
		Parent = gui,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = home,
		Size = UDim2.fromOffset(640 + 260 * k, 84 + 44 * k),
		Text = if snow then string.format("%s ZONE %d · %s! %s", SnowTheme.config.ICON, idx, z.name:upper(), SnowTheme.config.ICON) else string.format("ZONE %d · %s!", idx, z.name:upper()),
		TextColor3 = color,
		ZIndex = 40,
	})
	currentBanner = b
	local st = b:FindFirstChildOfClass("UIStroke")
	if st then
		st.Thickness = 4 + k * 3
		st.Color = if snow then SnowTheme.palette.textOutline else color:Lerp(Color3.new(0, 0, 0), 0.7)
	end
	local grad = new("UIGradient", { Parent = b, Color = if snow then ColorSequence.new(Color3.new(1, 1, 1), color) else ColorSequence.new(Color3.new(1, 1, 1), Color3.fromHSV((hue + 0.12) % 1, 0.5, 1)), Rotation = 90 })
	local sc = new("UIScale", { Parent = b, Scale = 1.6 })
	tween(sc, 0.25, { Scale = 1 }, Enum.EasingStyle.Back)
	Sfx.play("Zone", 0.5 + k * 0.3, 0.8 + idx * 0.06)
	-- positional jitter every frame for 0.6 s
	local amp = 8 + 16 * k
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - t0
		if t > 0.6 or not b.Parent then
			conn:Disconnect()
			if b.Parent then
				b.Position = home
			end
			return
		end
		local a = amp * (1 - t / 0.6)
		b.Position = home + UDim2.fromOffset(math.random(-100, 100) / 100 * a, math.random(-100, 100) / 100 * a)
		b.Rotation = math.random(-100, 100) / 100 * a * 0.12
		grad.Offset = Vector2.new(0, math.sin(t * 20) * 0.2)
	end)
	task.delay(1.3, function()
		if not b.Parent then
			return
		end
		b.Rotation = 0
		tween(b, 0.4, { TextTransparency = 1, Position = UDim2.fromScale(0.5, 0.23) })
		if st then
			tween(st, 0.4, { Transparency = 1 })
		end
		task.wait(0.45)
		b:Destroy()
		if currentBanner == b then
			currentBanner = nil
		end
	end)
end

------------------------------------------------------------------ leaderboard (top-right)
local COLS = { { "Name", 0.32 }, { "Best", 0.17 }, { "Money", 0.19 }, { "Catches", 0.15 }, { "$/s", 0.17 } }

local function buildLeaderboard()
	local f = panel({
		Name = "Leaderboard",
		Parent = gui,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 8),
		Size = UDim2.fromOffset(380, 36 + 5 * 26 + 8),
		BackgroundColor3 = UIKit.PANEL_DARK,
		BackgroundTransparency = 0.1,
	})
	local header = new("Frame", { Parent = f, BackgroundColor3 = UIKit.PANEL, Size = UDim2.new(1, -8, 0, 28), Position = UDim2.fromOffset(4, 4) }, { UIKit.corner(8) })
	local x = 0
	for _, c in COLS do
		label({ Parent = header, Text = c[1], Position = UDim2.new(x, 4, 0, 3), Size = UDim2.new(c[2], -8, 1, -6), TextColor3 = UIKit.GOLD })
		x += c[2]
	end
	refs.lbList = new("Frame", { Parent = f, BackgroundTransparency = 1, Position = UDim2.fromOffset(4, 36), Size = UDim2.new(1, -8, 1, -40) }, {
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }),
	})
	refs.lbFrame = f
	-- small arrow on the left edge; it is part of the board so it slides with it
	local arrow = button({ Name = "HideArrow", Parent = f, Text = "▶", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(0, -4, 0, 4), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = UIKit.PANEL_DARK })
	refs.lbArrow = arrow
	arrow.Activated:Connect(function()
		Hud.toggleLeaderboard()
	end)
end

local lbShown = true
function Hud.toggleLeaderboard(show: boolean?)
	if show == nil then
		show = not lbShown
	end
	lbShown = show :: boolean
	local f = refs.lbFrame
	local w = f.Size.X.Offset
	local target = if lbShown then UDim2.new(1, -12, 0, 8) else UDim2.new(1, w + 6, 0, 8)
	TweenService:Create(f, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = target }):Play()
	refs.lbArrow.Text = if lbShown then "▶" else "◀"
	Sfx.play("Click", 0.3)
end

local function lbRow(p: Player): Frame
	local row = lbRows[p]
	if row then
		return row
	end
	row = new("Frame", {
		Parent = refs.lbList,
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundColor3 = if p == player then Color3.fromRGB(255, 190, 60) else Color3.fromRGB(60, 140, 220),
		BackgroundTransparency = 0.2,
	}, { UIKit.corner(6) })
	local x = 0
	for i, c in COLS do
		label({ Name = "C" .. i, Parent = row, Text = "", Position = UDim2.new(x, 4, 0, 2), Size = UDim2.new(c[2], -8, 1, -4), TextXAlignment = if i == 1 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center })
		x += c[2]
	end
	lbRows[p] = row
	return row
end

local function refreshLeaderboard()
	local list = Players:GetPlayers()
	table.sort(list, function(a, b)
		return (a:GetAttribute("BestDistance") or 0) > (b:GetAttribute("BestDistance") or 0)
	end)
	for i, p in list do
		local row = lbRow(p)
		row.LayoutOrder = i
		row.C1.Text = p.DisplayName
		row.C2.Text = string.format("%.1fm", p:GetAttribute("BestDistance") or 0)
		row.C3.Text = "$" .. UIKit.formatMoney(p:GetAttribute("Money") or 0)
		row.C4.Text = tostring(p:GetAttribute("Catches") or 0)
		row.C5.Text = tostring(p:GetAttribute("MoneyPerSec") or 0)
	end
	for p, row in lbRows do
		if not p.Parent then
			row:Destroy()
			lbRows[p] = nil
		end
	end
end

-- skills now live in the big shop (Upgrades tab); kept as a no-op for older callers
Hud.setSkillsOpen = function(_v: boolean) end

------------------------------------------------------------------ money + strength (bottom-left)
local function buildMoney()
	local f = panel({
		Name = "Money",
		Parent = gui,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -12),
		Size = UDim2.fromOffset(260, 138),
		BackgroundColor3 = Color3.fromRGB(60, 170, 80),
	})
	local function icon(id: string, x: number, y: number, s: number, parent: Instance?)
		local img = Icons.image(id, { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(s, s), ZIndex = 3 })
		img.Parent = parent or f
		return img
	end
	icon("coin", 8, 6, 36)
	refs.money = label({ Parent = f, Text = "$0", Position = UDim2.fromOffset(50, 4), Size = UDim2.new(1, -60, 0, 40), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(255, 240, 120) })
	icon("income", 10, 44, 22)
	refs.income = label({ Parent = f, Text = "+$0/s from your fish", Position = UDim2.fromOffset(38, 44), Size = UDim2.new(1, -48, 0, 22), TextXAlignment = Enum.TextXAlignment.Left })
	local bagBg = new("Frame", { Name = "BagBar", Parent = f, Position = UDim2.fromOffset(10, 72), Size = UDim2.new(1, -20, 0, 28), BackgroundColor3 = Color3.fromRGB(30, 90, 40) }, { UIKit.corner(8), UIKit.stroke(nil, 2) })
	refs.bagFill = new("Frame", { Parent = bagBg, Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(255, 200, 60) }, { UIKit.corner(8) })
	icon("bag", 4, -3, 32, bagBg).ZIndex = 4
	refs.bag = label({ Parent = bagBg, Text = "Bag 0/3", Size = UDim2.fromScale(1, 1), ZIndex = 3 })
	icon("strength", 10, 106, 24)
	refs.strength = label({ Parent = f, Text = "Strength: 20 m max", Position = UDim2.fromOffset(40, 106), Size = UDim2.new(1, -50, 0, 24), TextXAlignment = Enum.TextXAlignment.Left })
	refs.moneyFrame = f
	refs.cash = refs.bag
end

------------------------------------------------------------------ prompt + power meter (bottom-center)
local METER_COLORS = {
	ColorSequenceKeypoint.new(0, Color3.fromRGB(80, 220, 80)),
	ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 230, 60)),
	ColorSequenceKeypoint.new(0.7, Color3.fromRGB(255, 150, 40)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 50, 50)),
}

-- snow event: frost-blue fill (bottom -> top, white-hot at the very top)
local function snowMeterColors(): ColorSequence
	local m = SnowTheme.palette.meter
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, m[1]),
		ColorSequenceKeypoint.new(0.45, m[2]),
		ColorSequenceKeypoint.new(0.85, m[3]),
		ColorSequenceKeypoint.new(1, m[4]),
	})
end

local function applyMeterTheme(on: boolean)
	if not refs.meterGrad then
		return
	end
	refs.meterGrad.Color = if on then snowMeterColors() else ColorSequence.new(METER_COLORS)
	refs.meterShimmer.Visible = on
end

local function buildPromptAndMeter()
	refs.prompt = label({
		Parent = gui,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -104),
		Size = UDim2.fromOffset(460, 40),
		Text = "Hold to charge",
	})
	local meter = panel({
		Name = "PowerMeter",
		Parent = gui,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 270, 1, -104),
		Size = UDim2.fromOffset(44, 230),
		BackgroundColor3 = Color3.fromRGB(30, 30, 50),
		Visible = false,
	})
	-- full-height gradient, revealed from the bottom by a clipping frame
	local clip = new("Frame", { Parent = meter, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 5, 1, -5), Size = UDim2.new(1, -10, 0, 0), BackgroundTransparency = 1, ClipsDescendants = true })
	meter:SetAttribute("SnowRole", "glass") -- snow event: dark glass track so the fill pops
	local fill = new("Frame", { Parent = clip, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.fromOffset(34, 220), BackgroundColor3 = Color3.new(1, 1, 1), ClipsDescendants = true }, {
		UIKit.corner(8),
	})
	refs.meterGrad = new("UIGradient", { Parent = fill, Color = ColorSequence.new(METER_COLORS), Rotation = -90 })
	-- shimmer: a soft white band sweeping up the fill (snow event only)
	refs.meterShimmer = new("Frame", { Parent = fill, Size = UDim2.new(1, 0, 0, 46), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Visible = false, ZIndex = 2 }, {
		new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.35), NumberSequenceKeypoint.new(1, 1) }) }),
	})
	applyMeterTheme(SnowTheme.active())
	SnowTheme.onChanged(applyMeterTheme)
	for _, y in { 0.4, 0.7, 0.9 } do
		new("Frame", { Parent = meter, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 1 - y, 0), Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.4, BorderSizePixel = 0 })
	end
	label({ Parent = meter, Text = "MAX", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0, -2), Size = UDim2.fromOffset(60, 22), TextColor3 = Color3.fromRGB(255, 80, 80) })
	refs.meter = meter
	refs.meterClip = clip
	refs.meterPct = label({ Parent = meter, Text = "0%", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(1, 6, 0.5, 0), Size = UDim2.fromOffset(70, 26) })
	refs.meterHome = meter.Position
	refs.meterPctScale = new("UIScale", { Parent = refs.meterPct })
	-- shake: grows with the charge, plus a sharp kick on every click / tap while charging
	RunService.RenderStepped:Connect(function(dt)
		local m = refs.meter
		if not m.Visible then
			meterKick = 0
			return
		end
		local amp = (if meterCharging then 1 + meterPower ^ 2 * 7 else 0) + meterKick
		-- snow event: click kicks are a little sharper (bigger, and they snap back faster)
		meterKick *= math.exp(-dt * (if SnowTheme.active() then 20 else 14))
		if refs.meterShimmer.Visible then
			refs.meterShimmer.Position = UDim2.new(0, 0, 0, 220 - ((os.clock() * 160) % 300))
		end
		if amp > 0.15 and Settings.get("shake") ~= false then
			m.Position = refs.meterHome + UDim2.fromOffset(math.random(-100, 100) / 100 * amp, math.random(-100, 100) / 100 * amp)
			m.Rotation = math.random(-100, 100) / 100 * amp * 0.35
		else
			m.Position = refs.meterHome
			m.Rotation = 0
		end
		local ps = refs.meterPctScale
		ps.Scale += ((if meterCharging then 1 + meterPower * 0.35 else 1) - ps.Scale) * math.min(1, dt * 12)
	end)
end

-- sharp shake + flash of the bar (each click / tap while charging)
function Hud.meterKick(amount: number?)
	meterKick = math.max(meterKick, (if SnowTheme.active() then 15 else 10) * (amount or 1))
	if refs.meterPctScale then
		refs.meterPctScale.Scale = 1.6
	end
end

function Hud.setPrompt(text: string?)
	refs.prompt.Visible = text ~= nil
	if text and refs.prompt.Text ~= text then
		refs.prompt.Text = text
		UIKit.bounce(refs.prompt, 1.15)
	end
end

function Hud.setMeter(visible: boolean, power: number?, charging: boolean?)
	refs.meter.Visible = visible
	meterCharging = visible and charging == true
	meterPower = power or 0
	if power then
		refs.meterClip.Size = UDim2.new(1, -10, power, -10 * power)
		refs.meterPct.Text = string.format("%d%%", math.floor(power * 100 + 0.5))
		local c = if power > 0.9 then Color3.fromRGB(255, 60, 60) elseif power > 0.7 then Color3.fromRGB(255, 150, 40) elseif power > 0.4 then Color3.fromRGB(255, 230, 60) else Color3.fromRGB(90, 230, 90)
		if SnowTheme.active() then
			local m = SnowTheme.palette.meter
			c = if power > 0.9 then m[4] elseif power > 0.6 then m[2] else m[1]
		end
		refs.meterPct.TextColor3 = c
	end
end

------------------------------------------------------------------ left-middle button stack
-- square menu button: drawn icon on top, word underneath. The icon tilts a little and springs back
-- when you hover, and squashes when you press (UIKit.button already scales the whole button).
local function bigButton(name: string, icon: string, text: string, color: Color3, size: Vector2, order: number, parent: Instance, wide: boolean?)
	local b = button({ Name = name, Parent = parent, LayoutOrder = order, Text = "", Size = UDim2.fromOffset(size.X, size.Y), BackgroundColor3 = color })
	local img
	if wide then
		img = Icons.image(icon, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 6, 0.5, 0), Size = UDim2.fromOffset(size.Y - 10, size.Y - 10), ZIndex = 3 })
		label({ Parent = b, Text = text, Position = UDim2.new(0, size.Y - 2, 0.2, 0), Size = UDim2.new(1, -(size.Y + 6), 0.6, 0) })
	else
		img = Icons.image(icon, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.38), Size = UDim2.fromScale(0.62, 0.62), ZIndex = 3 })
		label({ Parent = b, Text = text, Position = UDim2.fromScale(0.04, 0.68), Size = UDim2.fromScale(0.92, 0.27) })
	end
	img.Name = "Icon"
	img.Parent = b
	b.MouseEnter:Connect(function()
		TweenService:Create(img, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Rotation = -10 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(img, TweenInfo.new(0.45, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), { Rotation = 0 }):Play()
	end)
	local badge = label({ Name = "Badge", Parent = b, Text = "!", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.92, 0.08), Size = UDim2.fromOffset(26, 26), BackgroundTransparency = 0, BackgroundColor3 = Color3.fromRGB(255, 60, 60), Visible = false, ZIndex = 4 })
	UIKit.corner(13).Parent = badge
	Hud.buttons[name] = b
	return b
end

local function buildLeftButtons()
	-- wide SHOP on top, then a 2-column grid. The whole stack ends well above the money / bag
	-- panel in the bottom-left corner, so nothing overlaps it on any screen size.
	local stack = new("Frame", {
		Name = "LeftStack",
		Parent = gui,
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.new(0, 12, 0, 172),
		Size = UDim2.fromOffset(170, 330),
		BackgroundTransparency = 1,
	})
	local grid = new("Frame", { Name = "Grid", Parent = stack, Position = UDim2.fromOffset(0, 86), Size = UDim2.new(1, 0, 1, -86), BackgroundTransparency = 1 }, {
		new("UIGridLayout", { CellSize = UDim2.fromOffset(81, 74), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	bigButton("Shop", "shop", "SHOP", Color3.fromRGB(255, 170, 40), Vector2.new(170, 78), 1, stack, true)
	local cell = Vector2.new(81, 74)
	bigButton("Bag", "bag", "Bag", Color3.fromRGB(90, 200, 120), cell, 2, grid)
	bigButton("Index", "index", "Index", Color3.fromRGB(80, 170, 255), cell, 3, grid)
	local passes = bigButton("Gamepasses", "passes", "Passes", Color3.fromRGB(50, 40, 80), cell, 4, grid)
	local st = passes:FindFirstChildOfClass("UIStroke")
	if st then
		st.Color = UIKit.GOLD
		st.Thickness = 3
	end
	bigButton("Daily", "daily", "Daily", Color3.fromRGB(255, 110, 160), cell, 5, grid)
	bigButton("Settings", "settings", "Settings", Color3.fromRGB(150, 150, 170), cell, 6, grid)
	local auto = button({ Name = "AutoThrow", Parent = gui, Text = "AUTO: OFF", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, -170, 1, -104), Size = UDim2.fromOffset(120, 40), BackgroundColor3 = Color3.fromRGB(80, 170, 255), Visible = false })
	Hud.buttons.AutoThrowToggle = auto
end

------------------------------------------------------------------ teleport boxes (top-center)
local function buildTopButtons()
	local row = new("Frame", { Name = "TopButtons", Parent = gui, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 80), Size = UDim2.fromOffset(276, 44), BackgroundTransparency = 1 }, {
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 12), HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	refs.topButtons = row
	local defs = { { "Sell", "SELL", Color3.fromRGB(230, 70, 60), "sell" }, { "Shop", "SHOP", Color3.fromRGB(50, 130, 230), "shop" } }
	for i, def in defs do
		local where = def[1]
		local b = button({ Name = "Go" .. where, Parent = row, LayoutOrder = i, Text = "", Size = UDim2.fromOffset(132, 44), BackgroundColor3 = def[3] })
		Icons.image(def[4], { Position = UDim2.fromOffset(6, 2), Size = UDim2.fromOffset(40, 40), ZIndex = 3, Parent = b })
		label({ Parent = b, Text = def[2], Position = UDim2.fromOffset(46, 6), Size = UDim2.new(1, -54, 1, -12) })
		Hud.buttons["Go" .. where] = b
		b.Activated:Connect(function()
			Sfx.play("Click", 0.5)
			State.remote("Teleport"):FireServer(where)
		end)
	end
end

------------------------------------------------------------------ bag full warning
function Hud.bagFullWarning()
	local old = gui:FindFirstChild("BagFullWarning")
	if old then
		old:Destroy()
	end
	local f = panel({ Name = "BagFullWarning", Parent = gui, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.33), Size = UDim2.fromOffset(560, 96), BackgroundColor3 = Color3.fromRGB(230, 60, 60), ZIndex = 30 })
	Icons.image("bag", { Parent = f, Position = UDim2.fromOffset(14, 10), Size = UDim2.fromOffset(76, 76), ZIndex = 32 })
	label({ Parent = f, Text = "YOUR BAG IS FULL!", Position = UDim2.fromOffset(96, 8), Size = UDim2.new(1, -110, 0, 44), ZIndex = 31 })
	label({ Parent = f, Text = "Sell at the SELL booth or put fish in your base", Position = UDim2.fromOffset(96, 54), Size = UDim2.new(1, -110, 0, 30), ZIndex = 31, TextColor3 = Color3.fromRGB(255, 235, 235) })
	Sfx.play("Error", 0.6)
	local st = f:FindFirstChildOfClass("UIStroke")
	task.spawn(function()
		for _ = 1, 3 do
			if st then st.Color = Color3.fromRGB(255, 255, 120) end
			task.wait(0.25)
			if st then st.Color = Color3.fromRGB(80, 0, 0) end
			task.wait(0.25)
		end
		task.wait(2.5)
		if f.Parent then
			for _, d in f:GetDescendants() do
				if d:IsA("TextLabel") then tween(d, 0.4, { TextTransparency = 1 }) end
			end
			tween(f, 0.4, { BackgroundTransparency = 1 })
			task.wait(0.45)
			f:Destroy()
		end
	end)
end

------------------------------------------------------------------ settings that hide HUD parts
local function applyHudSetting(key: string, on: boolean)
	if key == "tips" or key == "event" then
		local tips = gui:FindFirstChild("Tips")
		local ev = gui:FindFirstChild("EventBanner")
		if tips then tips.Visible = Settings.get("tips") end
		if ev then
			ev.Visible = Settings.get("event")
			ev.Position = if Settings.get("tips") then UDim2.fromOffset(12, 48) else UDim2.fromOffset(12, 8)
		end
	elseif key == "zone" then
		local z = gui:FindFirstChild("ZoneMarker")
		if z then z.Visible = on end
		if refs.topButtons then
			refs.topButtons.Position = if on then UDim2.new(0.5, 0, 0, 80) else UDim2.new(0.5, 0, 0, 8)
		end
	end
end

------------------------------------------------------------------ rain event banner (under the tips)
local function buildEventBanner()
	local f = panel({ Name = "EventBanner", Parent = gui, Position = UDim2.fromOffset(12, 48), Size = UDim2.fromOffset(330, 34), BackgroundColor3 = Color3.fromRGB(90, 120, 200) })
	local l = label({ Parent = f, Text = "", Size = UDim2.new(1, -16, 1, -8), Position = UDim2.fromOffset(8, 4) })
	local wasActive = false
	task.spawn(function()
		while true do
			local now = workspace:GetServerTimeNow()
			local active = workspace:GetAttribute("EventActive") == true
			if active then
				local left = math.max(0, (workspace:GetAttribute("EventEndsAt") or now) - now)
				l.Text = string.format("LUCKY RAIN! 1.5x luck · %d:%02d", left // 60, math.floor(left % 60))
				f.BackgroundColor3 = Color3.fromRGB(60, 160, 255)
				if not wasActive then
					UIKit.bounce(f, 1.25)
				end
			else
				local left = math.max(0, (workspace:GetAttribute("NextEventAt") or now) - now)
				l.Text = string.format("Next Lucky Rain in %d:%02d", left // 60, math.floor(left % 60))
				f.BackgroundColor3 = Color3.fromRGB(90, 120, 200)
			end
			wasActive = active
			task.wait(1)
		end
	end)
end

-- uniform UI scale so the layout fits PC, tablet and phone without overlaps
local function setupScale()
	local sc = new("UIScale", { Parent = gui })
	local function update()
		local vp = workspace.CurrentCamera.ViewportSize
		sc.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 760), 0.5, 1.15)
	end
	update()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
end

------------------------------------------------------------------ sell feedback: coin rain + big popup
function Hud.sellFeedback(amount: number)
	Sfx.play("ChaChing", 0.8)
	local vp = gui.AbsoluteSize
	for i = 1, 26 do
		local x = math.random(20, math.max(40, math.floor(vp.X) - 20))
		local c = Icons.image("coin", { Parent = gui, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(x, -40), Size = UDim2.fromOffset(34, 34), ZIndex = 50, Rotation = math.random(-40, 40) })
		task.delay(i * 0.03, function()
			tween(c, 1.1 + math.random() * 0.5, { Position = UDim2.fromOffset(x + math.random(-60, 60), vp.Y + 60), Rotation = math.random(-200, 200) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			task.wait(1.7)
			c:Destroy()
		end)
	end
	local big = label({ Parent = gui, Text = "+$" .. UIKit.formatMoney(amount), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.4), Size = UDim2.fromOffset(520, 110), TextColor3 = Color3.fromRGB(120, 255, 120), ZIndex = 55 })
	local st = big:FindFirstChildOfClass("UIStroke")
	if st then
		st.Thickness = 5
		st.Color = Color3.fromRGB(20, 80, 20)
	end
	UIKit.pop(big, 0, 0.2)
	task.delay(1.2, function()
		tween(big, 0.4, { Position = UDim2.fromScale(0.5, 0.3), TextTransparency = 1 })
		if st then
			tween(st, 0.4, { Transparency = 1 })
		end
		task.wait(0.45)
		big:Destroy()
	end)
end

------------------------------------------------------------------ food popup
function Hud.showFood(foodId: string)
	local f = Config.FOOD_BY_ID[foodId]
	local card = panel({
		Parent = gui,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 132),
		Size = UDim2.fromOffset(330, 54),
		BackgroundColor3 = if f.rare then Color3.fromRGB(255, 200, 30) else Color3.fromRGB(255, 255, 255),
	})
	local sw = new("Frame", { Parent = card, Size = UDim2.fromOffset(40, 40), Position = UDim2.fromOffset(7, 7), BackgroundColor3 = f.color }, { UIKit.corner(8), UIKit.stroke(nil, 2) })
	_ = sw
	label({ Parent = card, Text = (if f.rare then "✨ " else "") .. f.name, Position = UDim2.fromOffset(54, 4), Size = UDim2.new(1, -60, 0, 26), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = if f.rare then Color3.new(1, 1, 1) else f.color })
	label({ Parent = card, Text = f.bonusText, Position = UDim2.fromOffset(54, 30), Size = UDim2.new(1, -60, 0, 18), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = if f.rare then Color3.new(1, 1, 1) else Color3.fromRGB(70, 90, 140), NoStroke = not f.rare })
	if f.rare then
		local g = new("UIGradient", { Parent = card, Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 180, 0)), ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 255, 200)), ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 180, 0)) }) })
		task.spawn(function()
			for i = 1, 60 do
				g.Offset = Vector2.new(math.sin(i * 0.2) * 0.5, 0)
				task.wait(0.03)
			end
		end)
	end
	UIKit.pop(card, 0, 0.2)
	task.delay(2.2, function()
		tween(card, 0.3, { Position = UDim2.new(0.5, 0, 0, 110), BackgroundTransparency = 1 })
		for _, d in card:GetDescendants() do
			if d:IsA("TextLabel") then
				tween(d, 0.3, { TextTransparency = 1 })
			elseif d:IsA("Frame") then
				tween(d, 0.3, { BackgroundTransparency = 1 })
			elseif d:IsA("UIStroke") then
				tween(d, 0.3, { Transparency = 1 })
			end
		end
		task.wait(0.35)
		card:Destroy()
	end)
end

------------------------------------------------------------------ toasts
local toastY = 0
function Hud.toast(text: string, color: Color3?)
	local t = panel({
		Parent = gui,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 190 + toastY),
		Size = UDim2.fromOffset(420, 38),
		BackgroundColor3 = color or UIKit.PANEL,
	})
	toastY = (toastY + 44) % 176
	label({ Parent = t, Text = text, Size = UDim2.new(1, -16, 1, -8), Position = UDim2.fromOffset(8, 4) })
	UIKit.pop(t, 0, 0.3)
	task.delay(3, function()
		tween(t, 0.3, { BackgroundTransparency = 1 })
		for _, d in t:GetDescendants() do
			if d:IsA("TextLabel") then
				tween(d, 0.3, { TextTransparency = 1 })
			elseif d:IsA("UIStroke") then
				tween(d, 0.3, { Transparency = 1 })
			end
		end
		task.wait(0.35)
		t:Destroy()
	end)
end

------------------------------------------------------------------ coins flying to the money counter
function Hud.coinBurst(from: Vector2?, amount: number)
	local vp = workspace.CurrentCamera.ViewportSize
	local start = from or Vector2.new(vp.X / 2, vp.Y / 2)
	local target = refs.money.AbsolutePosition + refs.money.AbsoluteSize / 2
	local n = math.clamp(math.floor(4 + math.log10(amount + 1) * 3), 4, 16)
	for i = 1, n do
		local c = Icons.image("coin", { Parent = gui, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(30, 30), Position = UDim2.fromOffset(start.X, start.Y), ZIndex = 20 })
		local a = i / n * math.pi * 2
		local mid = start + Vector2.new(math.cos(a), math.sin(a)) * 70
		tween(c, 0.25, { Position = UDim2.fromOffset(mid.X, mid.Y) })
		task.delay(0.25 + i * 0.03, function()
			tween(c, 0.45, { Position = UDim2.fromOffset(target.X, target.Y), Size = UDim2.fromOffset(18, 18) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			task.wait(0.45)
			c:Destroy()
		end)
	end
	task.delay(0.75, function()
		Sfx.play("Coin", 0.4, 1.3)
		UIKit.bounce(refs.moneyFrame, 1.08)
	end)
end

-- floating "+$X  Fish!" at a screen point
function Hud.floatText(pos: Vector2, text: string, color: Color3)
	local l = label({ Parent = gui, Text = text, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(pos.X, pos.Y), Size = UDim2.fromOffset(360, 44), TextColor3 = color, ZIndex = 15 })
	UIKit.pop(l, 0, 0.4)
	tween(l, 1.4, { Position = UDim2.fromOffset(pos.X, pos.Y - 80) })
	task.delay(1, function()
		tween(l, 0.4, { TextTransparency = 1 })
		task.wait(0.45)
		l:Destroy()
	end)
end

------------------------------------------------------------------ results card
function Hud.showResults(r, onClose: () -> ())
	local zone = Config.ZONES[r.zone]
	local card = panel({
		Name = "Results",
		Parent = gui,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.48),
		Size = UDim2.fromOffset(380, 300),
		BackgroundColor3 = Color3.fromRGB(255, 250, 235),
		ZIndex = 30,
	})
	local head = new("Frame", { Parent = card, Size = UDim2.new(1, 0, 0, 56), BackgroundColor3 = zone.accent, ZIndex = 30 }, { UIKit.corner(14) })
	label({ Parent = head, Text = if r.isBest then "🏆 NEW BEST THROW!" else "THROW RESULTS", Size = UDim2.new(1, -20, 1, -12), Position = UDim2.fromOffset(10, 6), ZIndex = 31 })
	local dist = label({ Parent = card, Text = string.format("%.1f m", r.distance), Position = UDim2.fromOffset(10, 62), Size = UDim2.new(1, -20, 0, 60), TextColor3 = Color3.fromRGB(255, 140, 40), ZIndex = 31 })
	local lines = {
		string.format("Zone %d · %s", r.zone, zone.name),
		string.format("Depth reached: %.1f m", r.depthM),
		if r.caught then string.format("%s%s  %s", Rarity.displayName(Config.FISH_BY_ID[r.fishId].name, r.variant), if r.isNewFish then " (NEW!)" else "", if r.odds then Rarity.formatOdds(r.odds) else "") else "The fish got away...",
		if r.caught then string.format("Into your bag · worth $%s", UIKit.formatMoney(r.money)) else "Better luck next throw!",
	}
	for i, t in lines do
		local col = Color3.fromRGB(50, 70, 120)
		if i == 3 and r.caught then
			col = (if r.variant == "Gold" then Rarity.GOLD_COLOR else Config.RARITIES[Config.FISH_BY_ID[r.fishId].rarity].color):Lerp(Color3.new(0, 0, 0), 0.25)
		elseif i == 4 then
			col = Color3.fromRGB(40, 160, 60)
		end
		local rarityLine = i == 3 and r.caught and SnowTheme.active()
		if rarityLine then
			-- snow event: the exact rarity colour with a dark outline, so it reads on the frosted card
			col = if r.variant == "Gold" then Rarity.GOLD_COLOR else Config.RARITIES[Config.FISH_BY_ID[r.fishId].rarity].color
		end
		local l = label({ Parent = card, Text = t, Position = UDim2.fromOffset(20, 120 + (i - 1) * 32), Size = UDim2.new(1, -40, 0, 28), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = col, NoStroke = not rarityLine, ZIndex = 31 })
		if rarityLine then
			local st = l:FindFirstChildOfClass("UIStroke")
			if st then
				st.Color = SnowTheme.palette.textOutline
				st.Thickness = 2.5
			end
		end
		UIKit.pop(l, 0.15 + i * 0.08)
	end
	local close = button({ Parent = card, Text = "Continue", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -10), Size = UDim2.fromOffset(160, 38), ZIndex = 31 })
	UIKit.pop(card, 0, 0.4)
	UIKit.bounce(dist, 1.4)
	local closed = false
	local function doClose()
		if closed then
			return
		end
		closed = true
		local sc = card:FindFirstChildOfClass("UIScale")
		if sc then
			tween(sc, 0.2, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		end
		task.wait(0.22)
		card:Destroy()
		onClose()
	end
	close.Activated:Connect(doClose)
	task.delay(3.2, doClose)
end

------------------------------------------------------------------ data binding
local moneyValue = Instance.new("NumberValue")
local function onData(data)
	local m = data.money
	if m ~= lastMoney then
		UIKit.bounce(refs.money, if m > lastMoney then 1.2 else 0.9)
		-- count up / down smoothly
		tween(moneyValue, 0.6, { Value = m })
	end
	lastMoney = m
	local at = Hud.buttons.AutoThrowToggle
	if at then
		at.Visible = data.passes ~= nil and data.passes.AutoThrow == true
	end
	refs.income.Text = string.format("+$%s/s from your fish", tostring(data.moneyPerSec))
	local n, cap = #data.bag, data.bagCap
	refs.bag.Text = string.format("Bag %d/%d%s", n, cap, if n >= cap then "  FULL!" else "")
	tween(refs.bagFill, 0.3, { Size = UDim2.fromScale(math.clamp(n / math.max(1, cap), 0, 1), 1), BackgroundColor3 = if n >= cap then Color3.fromRGB(255, 80, 80) else Color3.fromRGB(255, 200, 60) })
	if n >= cap then
		UIKit.bounce(refs.bag.Parent, 1.08)
		if refs.lastBagCount ~= nil and refs.lastBagCount < cap then
			Hud.bagFullWarning()
		end
	end
	refs.lastBagCount = n
	refs.strength.Text = string.format("Strength: %d m max", math.floor(data.maxDistance))
	if not State.busy then
		Hud.setZoneInfo(data.bestDistance)
	end
end

function Hud.init(screenGui: ScreenGui)
	gui = screenGui
	buildTips()
	buildZoneMarker()
	buildLeaderboard()
	buildMoney()
	buildPromptAndMeter()
	buildLeftButtons()
	buildEventBanner()
	buildTopButtons()
	setupScale()
	Settings.onChanged(applyHudSetting)
	local lbAction = ReplicatedStorage:WaitForChild("Inputs"):WaitForChild("Gameplay"):WaitForChild("ToggleLeaderboard") :: InputAction
	lbAction.Pressed:Connect(function()
		Hud.toggleLeaderboard()
	end)
	moneyValue.Changed:Connect(function(v)
		refs.money.Text = "$" .. UIKit.formatMoney(v)
	end)
	State.onChanged(onData)
	State.onAction(function(res)
		if res.ok then
			Sfx.play("Buy", 0.5)
			Hud.toast(res.msg, Color3.fromRGB(70, 190, 90))
			if res.kind == "Sell" then
				Hud.coinBurst(nil, tonumber(res.id) or 10)
				Hud.sellFeedback(tonumber(res.id) or 0)
			end
		else
			Hud.toast(res.msg, Color3.fromRGB(220, 80, 80))
		end
	end)
	State.onNotify(function(msg)
		Hud.toast(msg.text, msg.color)
		if msg.kind == "rare" then
			Sfx.play("Rare", 0.4)
		end
	end)
	-- live leaderboard + cash ticker
	task.spawn(function()
		while true do
			refreshLeaderboard()
			local money = player:GetAttribute("Money")
			if money and money ~= lastMoney then
				lastMoney = money
				tween(moneyValue, 0.6, { Value = money })
			end
			task.wait(1)
		end
	end)
	Players.PlayerAdded:Connect(refreshLeaderboard)
	Players.PlayerRemoving:Connect(function()
		task.defer(refreshLeaderboard)
	end)
end

function Hud.gui(): ScreenGui
	return gui
end

return Hud
