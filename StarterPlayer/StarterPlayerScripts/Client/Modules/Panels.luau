--!nonstrict
-- Big Shop (almost full screen: Upgrades / Food / Bags / Base / Boosts), Fish Index with odds,
-- Bag, Settings and the premium Gamepass shop (slides in from the left).
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)
local Rarity = require(ReplicatedStorage.Shared.Rarity)
local UIKit = require(script.Parent.UIKit)
local State = require(script.Parent.State)
local Settings = require(script.Parent.Settings)
local Sfx = require(script.Parent.Sfx)
local Hud = require(script.Parent.Hud)
local ThrowController = require(script.Parent.ThrowController)
local World = require(script.Parent.World)
local Prompts = require(script.Parent.Prompts)
local Icons = require(ReplicatedStorage.Shared.Icons)
local TweenService = game:GetService("TweenService")

local INK = Color3.fromRGB(28, 32, 58)

-- tween with an explicit style (UIKit.pop / bounce are intentionally calm; the shop has its own motion)
local function anim(o: Instance, t: number, goal: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?): Tween
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), goal)
	tw:Play()
	return tw
end

local new, label, button, panel, tween = UIKit.new, UIKit.label, UIKit.button, UIKit.panel, UIKit.tween
local player = Players.LocalPlayer

local Panels = {}

local gui: ScreenGui -- main HUD gui (has a UIScale)
local bigGui: ScreenGui -- full-screen windows (sized by screen %)
local dim: Frame
local window: Frame
local titleLabel: TextLabel
local tabBar: Frame
local content: ScrollingFrame
local footer: TextLabel
local openName: string? = nil
local shopTab = "Upgrades"
local spinners = {}
local updaters = {}
local cardsByKey = {}
local hovered: string? = nil
-- live icons in the cards: they float gently (each with its own phase) and spin up on hover
local floaters: { { img: GuiObject, base: UDim2, phase: number, key: string } } = {}
-- cards only animate in when a page is opened / a tab is picked, not on background data refreshes
local entering = true

local function data()
	return State.data
end

local function fmtChance(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

------------------------------------------------------------------ big window
local function clearContent()
	for _, c in content:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	table.clear(spinners)
	table.clear(updaters)
	table.clear(cardsByKey)
	table.clear(floaters)
	hovered = nil
end

local function buildWindow()
	bigGui = new("ScreenGui", { Name = "BigPanels", ResetOnSpawn = false, DisplayOrder = 5, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = player:WaitForChild("PlayerGui") })
	dim = new("TextButton", { Parent = bigGui, Text = "", AutoButtonColor = false, Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, Visible = false })
	dim.Activated:Connect(function()
		Panels.close()
	end)
	window = panel({
		Name = "Window",
		Parent = bigGui,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.9, 0.86),
		BackgroundColor3 = Color3.fromRGB(70, 150, 230),
		Visible = false,
	})
	new("UIScale", { Parent = window })
	local top = new("Frame", { Parent = window, Size = UDim2.new(1, 0, 0.1, 0), BackgroundColor3 = Color3.fromRGB(255, 180, 50) }, { UIKit.corner(14) })
	new("UIGradient", { Parent = top, Rotation = 90, Color = ColorSequence.new(Color3.fromRGB(255, 220, 110), Color3.fromRGB(255, 160, 40)) })
	local titleIcon = Icons.image("shop", { Name = "TitleIcon", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0.012, 0, 0.5, 0), Size = UDim2.fromScale(0.9, 0.9), Parent = top })
	new("UIAspectRatioConstraint", { Parent = titleIcon, AspectRatio = 1 })
	titleLabel = label({ Parent = top, Text = "SHOP", Size = UDim2.new(0.74, 0, 0.8, 0), Position = UDim2.fromScale(0.07, 0.1), TextXAlignment = Enum.TextXAlignment.Left })
	local close = button({ Parent = top, Text = "X", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromScale(0.05, 0.8), BackgroundColor3 = Color3.fromRGB(240, 70, 70) })
	new("UIAspectRatioConstraint", { Parent = close, AspectRatio = 1 })
	close.Activated:Connect(function()
		Panels.close()
	end)
	tabBar = new("Frame", { Parent = window, BackgroundTransparency = 1, Position = UDim2.fromScale(0.012, 0.12), Size = UDim2.fromScale(0.16, 0.86) }, {
		new("UIListLayout", { Padding = UDim.new(0.015, 0), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	-- soft bubbles drifting up behind the cards (seen through the slightly see-through content area)
	local bubbleLayer = new("Frame", { Name = "Bubbles", Parent = window, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true, ZIndex = 0 }, { UIKit.corner(14) })
	local bubbles = {}
	for i = 1, 18 do
		local s = math.random(14, 46)
		local b = Icons.image("flakeSoft", { Parent = bubbleLayer, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(s, s), ImageTransparency = 0.55, ZIndex = 0 })
		table.insert(bubbles, { img = b, x = math.random(), y = math.random(), speed = 0.03 + math.random() * 0.05, phase = math.random() * 6 })
	end
	RunService.RenderStepped:Connect(function(dt)
		if not window.Visible then
			return
		end
		local t = os.clock()
		for _, b in bubbles do
			b.y -= b.speed * dt
			if b.y < -0.08 then
				b.y = 1.08
				b.x = math.random()
			end
			b.img.Position = UDim2.fromScale(b.x + math.sin(t * 1.1 + b.phase) * 0.012, b.y)
		end
	end)
	content = new("ScrollingFrame", {
		Parent = window,
		BackgroundColor3 = Color3.fromRGB(40, 110, 190),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Position = UDim2.fromScale(0.185, 0.12),
		Size = UDim2.fromScale(0.8, 0.8),
		ScrollBarThickness = 10,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, { UIKit.corner(12) })
	new("UIPadding", { Parent = content, PaddingTop = UDim.new(0, 10), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 14), PaddingBottom = UDim.new(0, 10) })
	new("UIGridLayout", { Parent = content, CellSize = UDim2.fromScale(0.185, 0.47), CellPadding = UDim2.fromScale(0.012, 0.025), SortOrder = Enum.SortOrder.LayoutOrder })
	footer = label({ Parent = window, Text = "", Position = UDim2.fromScale(0.185, 0.925), Size = UDim2.fromScale(0.8, 0.06), TextColor3 = Color3.fromRGB(255, 255, 220) })
end

local function setTabs(list, active, onPick)
	for _, c in tabBar:GetChildren() do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end
	tabBar.Visible = #list > 0
	content.Position = if #list > 0 then UDim2.fromScale(0.185, 0.12) else UDim2.fromScale(0.012, 0.12)
	content.Size = if #list > 0 then UDim2.fromScale(0.8, 0.8) else UDim2.fromScale(0.976, 0.8)
	for i, t in list do
		local isActive = t[1] == active
		local b = button({ Parent = tabBar, LayoutOrder = i, Text = "", Size = UDim2.fromScale(1, 0.13), BackgroundColor3 = if isActive then Color3.fromRGB(255, 200, 60) else Color3.fromRGB(40, 110, 190) })
		local ic = Icons.image(t[2], { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0.03, 0, 0.5, 0), Size = UDim2.fromScale(0.3, 0.86), ZIndex = 3, Parent = b })
		new("UIAspectRatioConstraint", { Parent = ic, AspectRatio = 1 })
		label({ Parent = b, Text = t[1], Position = UDim2.fromScale(0.34, 0.14), Size = UDim2.fromScale(0.62, 0.72), TextXAlignment = Enum.TextXAlignment.Left })
		if isActive then
			-- the picked tab's icon does a little hop + wiggle
			ic.Rotation = -18
			anim(ic, 0.6, { Rotation = 0 }, Enum.EasingStyle.Elastic)
			ic.Position = UDim2.new(0.03, 0, 0.3, 0)
			anim(ic, 0.35, { Position = UDim2.new(0.03, 0, 0.5, 0) }, Enum.EasingStyle.Bounce)
		end
		b.Activated:Connect(function()
			Sfx.play("Click", 0.4)
			onPick(t[1])
		end)
	end
end

-- a shop card. The grid moves an invisible slot; the visible body inside it can lift, tilt and
-- squash freely without fighting the layout.
--   enter: staggered drop-in (scale + small rotation that settles)
--   hover: lifts 8 px, gold outline, a shine band sweeps across, the icon tilts
--   press / buy: squash and stretch, see purchaseFx
local function card(order: number, key: string, opts)
	local slot = new("Frame", { Parent = content, LayoutOrder = order, BackgroundTransparency = 1 })
	local c = new("Frame", { Name = "Body", Parent = slot, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), BackgroundColor3 = opts.bg or Color3.fromRGB(255, 250, 235) }, { UIKit.corner(16) })
	local stroke = UIKit.stroke(opts.stroke or INK, 3)
	stroke.Parent = c
	local sc = new("UIScale", { Parent = c, Scale = 0.6 })
	-- shine band (a white strip clipped to the card, swept on hover)
	local shineClip = new("Frame", { Parent = c, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true, ZIndex = 6 }, { UIKit.corner(16) })
	local shine = new("Frame", { Parent = shineClip, BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Rotation = 18, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(-0.4, 0.5), Size = UDim2.fromScale(0.22, 1.8), ZIndex = 6 }, {
		new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.55), NumberSequenceKeypoint.new(1, 1) }) }),
	})
	local iconBg = new("Frame", { Parent = c, Position = UDim2.fromScale(0.06, 0.04), Size = UDim2.fromScale(0.88, 0.44), BackgroundColor3 = opts.iconBg or Color3.fromRGB(150, 220, 255), ClipsDescendants = true }, { UIKit.corner(12), UIKit.stroke(INK, 2) })
	-- slow-turning light behind the icon
	local glow = new("UIGradient", { Parent = iconBg, Rotation = math.random(0, 360), Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(215, 215, 225)),
		ColorSequenceKeypoint.new(1, Color3.new(1, 1, 1)),
	}) })
	table.insert(spinners, { glow = glow, key = key })
	if opts.model then
		local vp, m = UIKit.viewport(opts.model, { Size = UDim2.fromScale(1, 1), ZIndex = 2 })
		vp.Parent = iconBg
		table.insert(spinners, { model = m, key = key, base = m:GetPivot() })
	elseif opts.icon then
		local img = Icons.image(opts.icon, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.8, 0.8), ZIndex = 2, Parent = iconBg })
		new("UIAspectRatioConstraint", { Parent = img, AspectRatio = 1 })
		table.insert(floaters, { img = img, base = img.Position, phase = order * 0.9, key = key })
	end
	label({ Parent = c, Text = opts.title, Position = UDim2.fromScale(0.04, 0.5), Size = UDim2.fromScale(0.92, 0.12), TextColor3 = opts.titleColor or Color3.fromRGB(50, 70, 120), NoStroke = true })
	local sub = label({ Parent = c, Text = opts.sub or "", Position = UDim2.fromScale(0.04, 0.62), Size = UDim2.fromScale(0.92, 0.1), TextColor3 = Color3.fromRGB(100, 110, 140), NoStroke = true })
	local btn = button({ Parent = c, Text = "", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 0.96), Size = UDim2.fromScale(0.88, 0.17), ZIndex = 7 })
	if opts.levels then
		-- level pips (skills): filled ones are gold
		local pips = new("Frame", { Name = "Pips", Parent = c, BackgroundTransparency = 1, Position = UDim2.fromScale(0.08, 0.735), Size = UDim2.fromScale(0.84, 0.035) }, {
			new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0.01, 0), SortOrder = Enum.SortOrder.LayoutOrder }),
		})
		local n = math.min(opts.levels, 10)
		for i = 1, n do
			new("Frame", { Name = "P" .. i, Parent = pips, LayoutOrder = i, Size = UDim2.new(1 / n, -2, 1, 0), BackgroundColor3 = Color3.fromRGB(205, 210, 225), BorderSizePixel = 0 }, { UIKit.corner(4) })
		end
	end
	if opts.badge then
		local rib = label({ Parent = c, Text = opts.badge, Rotation = -14, Position = UDim2.fromScale(-0.06, 0.02), Size = UDim2.fromScale(0.5, 0.1), BackgroundTransparency = 0, BackgroundColor3 = Color3.fromRGB(255, 60, 80), ZIndex = 8 })
		UIKit.corner(6).Parent = rib
		-- the ribbon swings a little, like it hangs off the corner
		task.spawn(function()
			while rib.Parent do
				anim(rib, 0.9, { Rotation = -10 }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut).Completed:Wait()
				if not rib.Parent then
					break
				end
				anim(rib, 0.9, { Rotation = -17 }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut).Completed:Wait()
			end
		end)
	end
	c.MouseEnter:Connect(function()
		hovered = key
		stroke.Color = UIKit.GOLD
		stroke.Thickness = 4
		anim(c, 0.22, { Position = UDim2.new(0.5, 0, 0.5, -8), Rotation = if order % 2 == 0 then 1.2 else -1.2 }, Enum.EasingStyle.Back)
		shine.Position = UDim2.fromScale(-0.4, 0.5)
		anim(shine, 0.55, { Position = UDim2.fromScale(1.4, 0.5) }, Enum.EasingStyle.Sine)
	end)
	c.MouseLeave:Connect(function()
		if hovered == key then
			hovered = nil
		end
		stroke.Color = opts.stroke or INK
		stroke.Thickness = 3
		anim(c, 0.35, { Position = UDim2.fromScale(0.5, 0.5), Rotation = 0 }, Enum.EasingStyle.Quad)
	end)
	btn.MouseButton1Down:Connect(function()
		anim(sc, 0.08, { Scale = 0.95 })
	end)
	btn.MouseButton1Up:Connect(function()
		anim(sc, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
	end)
	-- staggered entrance
	if not entering then
		sc.Scale = 1
		cardsByKey[key] = c
		return c, btn, sub
	end
	c.Rotation = if order % 2 == 0 then 5 else -5
	c.BackgroundTransparency = 1
	task.delay(0.03 * math.min(order, 20), function()
		if not c.Parent then
			return
		end
		anim(c, 0.18, { BackgroundTransparency = 0 })
		anim(sc, 0.42, { Scale = 1 }, Enum.EasingStyle.Back)
		anim(c, 0.6, { Rotation = 0 }, Enum.EasingStyle.Elastic)
	end)
	cardsByKey[key] = c
	return c, btn, sub
end

-- fill level pips of a skill card
local function setPips(cardBody: Frame, level: number, maxLevel: number)
	local pips = cardBody:FindFirstChild("Pips")
	if not pips then
		return
	end
	local n = #pips:GetChildren() - 1
	local filled = math.floor(level / maxLevel * n + 0.0001)
	for i = 1, n do
		local p = pips:FindFirstChild("P" .. i) :: Frame?
		if p then
			local on = i <= filled
			local col = if on then UIKit.GOLD else Color3.fromRGB(205, 210, 225)
			if p.BackgroundColor3 ~= col then
				p.BackgroundColor3 = col
				if on then
					p.Size = UDim2.new(1 / n, -2, 1.8, 0)
					anim(p, 0.4, { Size = UDim2.new(1 / n, -2, 1, 0) }, Enum.EasingStyle.Bounce)
				end
			end
		end
	end
end

local function setButton(btn: TextButton, text: string, enabled: boolean, color: Color3?)
	btn.Text = text
	btn.AutoButtonColor = enabled
	btn.BackgroundColor3 = color or (if enabled then UIKit.GOOD else UIKit.BAD)
end

-- coins + stars thrown up from a point; they arc and fall with gravity, spinning, then fade
local function sparkleBurst(center: Vector2, parent: Instance?)
	local host = parent or bigGui
	local parts = {}
	for i = 1, 16 do
		local img = Icons.image(if i % 3 == 0 then "star" else "coin", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(center.X, center.Y), Size = UDim2.fromOffset(if i % 3 == 0 then 26 else 32, if i % 3 == 0 then 26 else 32), ZIndex = 60, Parent = host })
		local a = math.rad(-90 + math.random(-70, 70))
		local sp = math.random(260, 520)
		table.insert(parts, { img = img, p = center, v = Vector2.new(math.cos(a), math.sin(a)) * sp, spin = math.random(-540, 540) })
	end
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function(dt)
		local t = os.clock() - t0
		for _, q in parts do
			q.v += Vector2.new(0, 1400) * dt
			q.p += q.v * dt
			q.img.Position = UDim2.fromOffset(q.p.X, q.p.Y)
			q.img.Rotation += q.spin * dt
			q.img.ImageTransparency = math.clamp((t - 0.55) / 0.35, 0, 1)
		end
		if t > 0.95 then
			conn:Disconnect()
			for _, q in parts do
				q.img:Destroy()
			end
		end
	end)
end

-- bought something: the card squashes, stretches and settles; a white flash fades over it,
-- coins fly out and a "+1" floats up
local function purchaseFx(key: string)
	local c = cardsByKey[key]
	if not c then
		return
	end
	local sc = c:FindFirstChildOfClass("UIScale")
	if sc then
		sc.Scale = 1.12
		anim(sc, 0.55, { Scale = 1 }, Enum.EasingStyle.Elastic)
	end
	local flash = new("Frame", { Parent = c, BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.2, Size = UDim2.fromScale(1, 1), ZIndex = 9 }, { UIKit.corner(16) })
	anim(flash, 0.45, { BackgroundTransparency = 1 }).Completed:Once(function()
		flash:Destroy()
	end)
	local center = c.AbsolutePosition + c.AbsoluteSize / 2
	sparkleBurst(center)
	local plus = label({ Parent = bigGui, Text = "+1", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(center.X, center.Y - 20), Size = UDim2.fromOffset(120, 60), TextColor3 = Color3.fromRGB(130, 255, 130), ZIndex = 61 })
	anim(plus, 0.9, { Position = UDim2.fromOffset(center.X, center.Y - 120) }, Enum.EasingStyle.Quart)
	task.delay(0.5, function()
		anim(plus, 0.35, { TextTransparency = 1 })
		local st = plus:FindFirstChildOfClass("UIStroke")
		if st then
			anim(st, 0.35, { Transparency = 1 })
		end
		task.wait(0.4)
		plus:Destroy()
	end)
end

local function silhouette(model: Model)
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.Color = Color3.fromRGB(30, 30, 40)
			p.Material = Enum.Material.SmoothPlastic
		elseif p:IsA("ParticleEmitter") or p:IsA("Light") then
			p:Destroy()
		end
	end
end

------------------------------------------------------------------ SHOP
local SHOP_TABS = { { "Upgrades", "up" }, { "Food", "fish" }, { "Bags", "bag" }, { "Base", "house" }, { "Boosts", "bolt" } }

local function renderShop()
	clearContent()
	setTabs(SHOP_TABS, shopTab, function(t)
		shopTab = t
		renderShop()
	end)
	local d = data()
	titleLabel.Text = "SHOP · $" .. UIKit.formatMoney(d.money)
	if shopTab == "Upgrades" then
		footer.Text = "Upgrades make you throw farther, catch rarer fish and earn more!"
		for i, s in Config.SKILLS do
			local key = "Skill:" .. s.id
			local body, btn, sub = card(i, key, { icon = Icons.SKILL[s.id] or "up", title = s.name, sub = s.desc, iconBg = s.color, levels = s.maxLevel })
			local function upd()
				local dd = data()
				local lvl = dd.skills[s.id] or 0
				sub.Text = string.format("Lv %d/%d · %s", lvl, s.maxLevel, s.desc)
				setPips(body, lvl, s.maxLevel)
				if lvl >= s.maxLevel then
					setButton(btn, "MAX", false, UIKit.GOLD)
				else
					local cost = Config.skillCost(s.id, lvl)
					setButton(btn, "$" .. UIKit.formatMoney(cost), dd.money >= cost)
				end
			end
			upd()
			table.insert(updaters, upd)
			btn.Activated:Connect(function()
				State.remote("Upgrade"):FireServer(s.id)
			end)
		end
	elseif shopTab == "Food" then
		footer.Text = "Every food you own can be thrown. Rare food = bonus money!"
		for i, f in Config.FOODS do
			local key = "Food:" .. f.id
			local _, btn = card(i, key, {
				model = Models.buildFood(f.id),
				title = f.name,
				badge = if f.rare then "RARE" else nil,
				sub = f.bonusText,
				iconBg = if f.rare then Color3.fromRGB(255, 220, 120) else nil,
				stroke = if f.rare then Color3.fromRGB(255, 170, 0) else nil,
			})
			local function upd()
				local dd = data()
				if dd.foods[f.id] then
					setButton(btn, "OWNED", false, Color3.fromRGB(90, 160, 230))
				elseif dd.bestDistance < f.unlockM then
					setButton(btn, string.format("Throw %d m first", f.unlockM), false)
				else
					setButton(btn, "$" .. UIKit.formatMoney(f.price), dd.money >= f.price)
				end
			end
			upd()
			table.insert(updaters, upd)
			btn.Activated:Connect(function()
				State.remote("Buy"):FireServer("Food", f.id)
			end)
		end
	elseif shopTab == "Bags" then
		footer.Text = "A bigger bag = more fish before you have to sell!"
		for lvl = 2, #Config.BAG_SIZES do
			local key = "Bag:" .. lvl
			local _, btn = card(lvl, key, { icon = "bag", title = string.format("Bag of %d", Config.BAG_SIZES[lvl]), sub = string.format("Carry %d fish", Config.BAG_SIZES[lvl]), iconBg = Color3.fromRGB(150, 230, 160) })
			local function upd()
				local dd = data()
				if dd.bagLevel >= lvl then
					setButton(btn, "OWNED", false, Color3.fromRGB(90, 160, 230))
				elseif dd.bagLevel + 1 < lvl then
					setButton(btn, "Buy smaller first", false)
				else
					local p = Config.BAG_PRICES[lvl]
					setButton(btn, "$" .. UIKit.formatMoney(p), dd.money >= p)
				end
			end
			upd()
			table.insert(updaters, upd)
			btn.Activated:Connect(function()
				State.remote("Buy"):FireServer("Bag", tostring(lvl))
			end)
		end
		local g = Config.GAMEPASS_BY_KEY.Bag50
		local _, pbtn = card(99, "Bag:Pass", { icon = "passes", title = "HUGE Bag of " .. Config.BAG_PASS_SIZE, sub = "Gamepass", iconBg = UIKit.GOLD, stroke = UIKit.GOLD, badge = "BEST!" })
		local function updPass()
			if data().passes.Bag50 then
				setButton(pbtn, "OWNED", false, UIKit.GOLD)
			else
				setButton(pbtn, "R$ " .. g.price, true, Color3.fromRGB(60, 200, 90))
			end
		end
		updPass()
		table.insert(updaters, updPass)
		pbtn.Activated:Connect(function()
			if data().passes.Bag50 then
				return
			end
			if g.id == 0 then
				Hud.toast(g.name .. " isn't set up yet (gamepass ID is 0 in Config).", Color3.fromRGB(220, 120, 60))
			else
				MarketplaceService:PromptGamePassPurchase(player, g.id)
			end
		end)
	elseif shopTab == "Base" then
		footer.Text = "A bigger base = a bigger fence and more fish slots earning money!"
		for lvl = 2, #Config.SLOT_ROWS_BY_LEVEL do
			local key = "Base:" .. lvl
			local _, btn = card(lvl, key, { icon = if lvl == 2 then "house" else "castle", title = if lvl == 2 then "Bigger Base" else "Huge Base", sub = string.format("%d fish slots", Config.slotCount(lvl)), iconBg = Color3.fromRGB(180, 240, 160) })
			local function upd()
				local dd = data()
				if dd.baseLevel >= lvl then
					setButton(btn, "OWNED", false, Color3.fromRGB(90, 160, 230))
				elseif dd.baseLevel + 1 < lvl then
					setButton(btn, "Upgrade first", false)
				else
					local p = Config.BASE_UPGRADE_PRICES[lvl - 1]
					setButton(btn, "$" .. UIKit.formatMoney(p), dd.money >= p)
				end
			end
			upd()
			table.insert(updaters, upd)
			btn.Activated:Connect(function()
				State.remote("Buy"):FireServer("Base", tostring(lvl))
			end)
		end
	else
		footer.Text = "Boosts last a few minutes. Stack them for big hauls!"
		for i, bst in Config.BOOSTS do
			local key = "Boost:" .. bst.id
			local _, btn, sub = card(i, key, { icon = Icons.BOOST[bst.id] or "bolt", title = bst.name, sub = bst.desc, iconBg = bst.color })
			local function upd()
				local dd = data()
				local left = dd.boosts[bst.id]
				sub.Text = if left then string.format("Active: %d:%02d left", left // 60, left % 60) else bst.desc
				setButton(btn, "$" .. UIKit.formatMoney(bst.price), dd.money >= bst.price)
			end
			upd()
			table.insert(updaters, upd)
			btn.Activated:Connect(function()
				State.remote("Buy"):FireServer("Boost", bst.id)
			end)
		end
	end
end

------------------------------------------------------------------ INDEX (with odds)
local function renderIndex()
	clearContent()
	setTabs({}, "", function() end)
	local d = data()
	local found = 0
	-- real odds of each fish in its first zone with no extra luck (same math the server rolls with)
	local oddsOf = {}
	for _, f in Config.FISH do
		local p = Rarity.fishProbability(f.id, nil, f.minZone, 1)
		oddsOf[f.id] = if p > 0 then 1 / p else math.huge
	end
	local list = table.clone(Config.FISH)
	table.sort(list, function(x, y)
		return oddsOf[x.id] < oddsOf[y.id]
	end)
	for i, f in list do
		local n = d.index[f.id] or 0
		if n > 0 then
			found += 1
		end
		local model = Models.buildFish(f.id)
		if n == 0 then
			silhouette(model)
		end
		local rc = Config.RARITIES[f.rarity].color
		local _, btn = card(i, "Index:" .. f.id, {
			model = model,
			title = if n > 0 then f.name else "???",
			titleColor = rc:Lerp(Color3.new(0, 0, 0), 0.3),
			sub = string.format("%s · %s", f.rarity, Rarity.formatOdds(oddsOf[f.id])),
			stroke = rc:Lerp(Color3.new(0, 0, 0), 0.2),
			iconBg = Config.ZONES[f.minZone].accent:Lerp(Color3.new(1, 1, 1), 0.4),
		})
		btn.Text = if n > 0 then string.format("x%d · +$%s/s", n, tostring(f.income)) else string.format("Zone %d+", f.minZone)
		btn.AutoButtonColor = false
		btn.BackgroundColor3 = if n > 0 then Color3.fromRGB(90, 160, 230) else UIKit.BAD
	end
	titleLabel.Text = string.format("FISH INDEX  (%d/%d found)", found, #Config.FISH)
	footer.Text = "Farther zones, Lucky Rain and luck upgrades make rare fish easier to get!"
end

------------------------------------------------------------------ BAG
local function renderBag()
	clearContent()
	setTabs({}, "", function() end)
	local d = data()
	local total = 0
	for i, e in d.bag do
		total += e.v
		local f = Config.FISH_BY_ID[e.id]
		local rc = if e.g == "Gold" then Rarity.GOLD_COLOR else Config.RARITIES[f.rarity].color
		local inc = math.floor(f.income * Rarity.valueMult(f.rarity, e.g) * 10 + 0.5) / 10
		local cardFrame, btn = card(i, "Bag" .. i, {
			model = Models.buildFishVariant(e.id, e.g),
			title = Rarity.displayName(f.name, e.g),
			titleColor = rc:Lerp(Color3.new(0, 0, 0), 0.3),
			sub = string.format("Sells for $%s · +$%s/s in base", UIKit.formatMoney(e.v), tostring(inc)),
			stroke = rc:Lerp(Color3.new(0, 0, 0), 0.2),
		})
		setButton(btn, "Put in base", true, Color3.fromRGB(90, 200, 120))
		btn.Activated:Connect(function()
			State.remote("Slot"):FireServer("place", i)
		end)
		-- hold the fish in your hands to show it off
		local holding = Players.LocalPlayer:GetAttribute("HeldFish") == e.id
		local hold = Instance.new("TextButton")
		hold.Name = "Hold"
		hold.AnchorPoint = Vector2.new(1, 0)
		hold.Position = UDim2.new(1, -8, 0, 8)
		hold.Size = UDim2.new(0.42, 0, 0, 32)
		hold.ZIndex = 5
		hold.AutoButtonColor = true
		hold.BackgroundColor3 = if holding then Color3.fromRGB(255, 110, 110) else Color3.fromRGB(255, 190, 60)
		hold.Font = Enum.Font.FredokaOne
		hold.TextScaled = true
		hold.TextColor3 = Color3.new(1, 1, 1)
		hold.Text = if holding then "Put away" else "Hold"
		local hc = Instance.new("UICorner")
		hc.CornerRadius = UDim.new(0, 10)
		hc.Parent = hold
		local hs = Instance.new("UIStroke")
		hs.Thickness = 2
		hs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		hs.Color = Color3.fromRGB(60, 40, 20)
		hs.Parent = hold
		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0, 4)
		pad.PaddingBottom = UDim.new(0, 4)
		pad.Parent = hold
		hold.Parent = cardFrame
		hold.Activated:Connect(function()
			Sfx.play("Click", 0.5)
			State.remote("Hold"):FireServer(if holding then 0 else i)
			task.delay(0.35, function()
				if openName == "Bag" then
					renderBag()
				end
			end)
		end)
	end
	if #d.bag == 0 then
		local c = card(1, "Empty", { icon = "fish", title = "Bag is empty", sub = "Go throw some food!" })
		_ = c
	end
	titleLabel.Text = string.format("MY BAG  (%d/%d)", #d.bag, d.bagCap)
	footer.Text = string.format("Sell everything at the SELL booth for $%s · or put fish in your base to earn money every second!", UIKit.formatMoney(total))
end

local renderers = {
	Shop = renderShop,
	Index = renderIndex,
	Bag = renderBag,
}

function Panels.open(name: string)
	if not data() then
		return
	end
	if openName == name then
		Panels.close()
		return
	end
	Panels.closePasses()
	Panels.closeSettings()
	Sfx.play("Click", 0.5)
	local wasOpen = openName ~= nil
	openName = name
	renderers[name]()
	window.Visible = true
	dim.Visible = true
	local sc = window:FindFirstChildOfClass("UIScale")
	if not wasOpen then
		-- drops in from slightly below and settles with a small overshoot; the screen dims behind it
		sc.Scale = 0.86
		window.Position = UDim2.fromScale(0.5, 0.58)
		window.Rotation = -1.5
		anim(sc, 0.38, { Scale = 1 }, Enum.EasingStyle.Back)
		anim(window, 0.38, { Position = UDim2.fromScale(0.5, 0.52) }, Enum.EasingStyle.Back)
		anim(window, 0.6, { Rotation = 0 }, Enum.EasingStyle.Elastic)
		dim.BackgroundTransparency = 1
		anim(dim, 0.25, { BackgroundTransparency = 0.45 })
		local ti = window:FindFirstChild("TitleIcon", true)
		if ti then
			ti.Rotation = -25
			anim(ti, 0.8, { Rotation = 0 }, Enum.EasingStyle.Elastic)
		end
	else
		sc.Scale = 1
		window.Position = UDim2.fromScale(0.5, 0.52)
	end
	local ti = window:FindFirstChild("TitleIcon", true) :: ImageLabel?
	if ti then
		ti.Image = Icons[if name == "Index" then "index" elseif name == "Bag" then "bag" else "shop"]
	end
end

function Panels.current(): string?
	return openName
end

function Panels.close()
	if not openName then
		return
	end
	openName = nil
	Sfx.play("Click", 0.4, 0.8)
	local sc = window:FindFirstChildOfClass("UIScale")
	anim(dim, 0.18, { BackgroundTransparency = 1 })
	anim(sc, 0.16, { Scale = 0.88 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	anim(window, 0.16, { Position = UDim2.fromScale(0.5, 0.56) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	task.delay(0.16, function()
		if openName then
			return -- reopened meanwhile
		end
		window.Visible = false
		dim.Visible = false
		clearContent()
	end)
end

------------------------------------------------------------------ SETTINGS
-- Built from Config.SETTINGS; values live in the Settings module.
local settingsWindow: Frame
local settingsOpen = false
local toggles: { [string]: TextButton } = {}

local function paintToggle(key: string)
	local t = toggles[key]
	if t then
		local on = Settings.get(key)
		t.Text = if on then "ON" else "OFF"
		t.BackgroundColor3 = if on then UIKit.GOOD else UIKit.BAD
	end
end

local function buildSettings()
	settingsWindow = panel({ Name = "Settings", Parent = gui, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 196, 0.5, 0), Size = UDim2.fromOffset(420, 470), BackgroundColor3 = Color3.fromRGB(60, 70, 110), Visible = false, ZIndex = 45 })
	local head = new("Frame", { Parent = settingsWindow, Size = UDim2.new(1, 0, 0, 52), BackgroundColor3 = Color3.fromRGB(150, 150, 180) }, { UIKit.corner(14) })
	Icons.image("settings", { Parent = head, Position = UDim2.fromOffset(10, 6), Size = UDim2.fromOffset(40, 40) })
	label({ Parent = head, Text = "SETTINGS", Position = UDim2.fromOffset(56, 6), Size = UDim2.new(1, -120, 1, -12), TextXAlignment = Enum.TextXAlignment.Left })
	local close = button({ Parent = head, Text = "X", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(40, 40), BackgroundColor3 = Color3.fromRGB(240, 70, 70) })
	close.Activated:Connect(function()
		Panels.closeSettings()
	end)
	local list = new("ScrollingFrame", {
		Parent = settingsWindow,
		Position = UDim2.fromOffset(8, 60),
		Size = UDim2.new(1, -16, 1, -68),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 8,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, {
		new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	for i, st in Config.SETTINGS do
		local row = new("Frame", { Parent = list, LayoutOrder = i, Size = UDim2.new(1, -12, 0, 62), BackgroundColor3 = Color3.fromRGB(80, 92, 140) }, { UIKit.corner(10) })
		label({ Parent = row, Text = st.name, Position = UDim2.fromOffset(12, 4), Size = UDim2.new(1, -130, 0, 28), TextXAlignment = Enum.TextXAlignment.Left })
		label({ Parent = row, Text = st.desc, Position = UDim2.fromOffset(12, 32), Size = UDim2.new(1, -130, 0, 24), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(200, 210, 240), NoStroke = true })
		local t = button({ Parent = row, Text = "ON", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(96, 44) })
		toggles[st.key] = t
		paintToggle(st.key)
		t.Activated:Connect(function()
			Sfx.play("Click", 0.5)
			Settings.set(st.key, not Settings.get(st.key), true)
		end)
	end
	Settings.onChanged(function(key)
		paintToggle(key)
	end)
end

function Panels.openSettings()
	if settingsOpen then
		Panels.closeSettings()
		return
	end
	Panels.close()
	Panels.closePasses()
	settingsOpen = true
	settingsWindow.Visible = true
end

function Panels.closeSettings()
	if not settingsOpen then
		return
	end
	settingsOpen = false
	settingsWindow.Visible = false
end

------------------------------------------------------------------ GAMEPASS SHOP (left, premium)
-- Picture cards in a scrollable list. Some passes get a full-width row (big artwork behind the
-- text), others sit two to a row (artwork on top). Artwork pans slowly, cards lift on hover, a
-- shine runs across one card at a time, and owned passes get a stamped OWNED badge.
local passWindow: Frame
local passOpen = false
local passRows = {}
local PASS_LAYOUT = { { "VIP" }, { "Money2x", "Power2x" }, { "LuckyFish" }, { "AutoThrow", "Bag50" }, { "StealFish" } }
local PASS_W = 560
local FULL_H, HALF_H = 176, 232
local passPan: { { img: ImageLabel, phase: number } } = {}

local function passCard(parent: Instance, g, full: boolean, order: number)
	local h = if full then FULL_H else HALF_H
	local slot = new("Frame", { Parent = parent, LayoutOrder = order, BackgroundTransparency = 1, Size = if full then UDim2.new(1, 0, 0, h) else UDim2.new(0.5, -6, 0, h) })
	local body = new("TextButton", { Name = "Body", Parent = slot, Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(40, 30, 74), ClipsDescendants = true }, { UIKit.corner(16) })
	local stroke = UIKit.stroke(UIKit.GOLD, 3)
	stroke.Parent = body
	local sc = new("UIScale", { Parent = body })
	-- artwork: bigger than its frame so it can pan
	local artFrame = new("Frame", { Parent = body, BackgroundTransparency = 1, ClipsDescendants = true, Size = if full then UDim2.fromScale(1, 1) else UDim2.new(1, 0, 0.56, 0) })
	local art = new("ImageLabel", { Parent = artFrame, BackgroundTransparency = 1, Image = Icons.PASS_ART[g.key] or "", ScaleType = Enum.ScaleType.Crop, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1.14, 1.14) })
	table.insert(passPan, { img = art, phase = order * 1.7 })
	if full then
		-- dark fade on the left so the text reads over the picture
		new("Frame", { Parent = body, BackgroundColor3 = Color3.fromRGB(20, 14, 44), BorderSizePixel = 0, Size = UDim2.fromScale(0.75, 1), ZIndex = 2 }, {
			new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(0.6, 0.35), NumberSequenceKeypoint.new(1, 1) }) }),
		})
		label({ Parent = body, Text = g.name, Position = UDim2.fromOffset(18, 16), Size = UDim2.new(0.58, 0, 0, 46), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = UIKit.GOLD, ZIndex = 3 })
		label({ Parent = body, Text = g.desc, Position = UDim2.fromOffset(18, 66), Size = UDim2.new(0.56, 0, 0, 52), TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = Color3.fromRGB(235, 232, 255), ZIndex = 3 })
	else
		local info = new("Frame", { Parent = body, BackgroundColor3 = Color3.fromRGB(40, 30, 74), BorderSizePixel = 0, Position = UDim2.fromScale(0, 0.56), Size = UDim2.fromScale(1, 0.44), ZIndex = 2 })
		new("Frame", { Parent = info, BackgroundColor3 = UIKit.GOLD, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 3), ZIndex = 3 })
		label({ Parent = info, Text = g.name, Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -24, 0, 28), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = UIKit.GOLD, ZIndex = 3 })
		label({ Parent = info, Text = g.desc, Position = UDim2.fromOffset(12, 35), Size = UDim2.new(1, -24, 0, 17), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(225, 222, 255), NoStroke = true, ZIndex = 3 })
	end
	local buy = button({ Parent = body, Text = "", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -12, 1, -12), Size = if full then UDim2.fromOffset(150, 48) else UDim2.fromOffset(116, 36), BackgroundColor3 = Color3.fromRGB(60, 200, 90), ZIndex = 5 })
	Icons.image("tag", { Parent = buy, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 6, 0.5, 0), Size = UDim2.fromOffset(28, 28), ZIndex = 6 })
	label({ Parent = buy, Text = "R$ " .. g.price, Position = UDim2.fromOffset(36, 6), Size = UDim2.new(1, -44, 1, -12), ZIndex = 6 })
	local owned = label({ Parent = body, Text = "OWNED", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -12, 1, -12), Size = UDim2.fromOffset(130, 44), BackgroundTransparency = 0, BackgroundColor3 = Color3.fromRGB(70, 200, 110), Visible = false, Rotation = -8, ZIndex = 6 })
	UIKit.corner(10).Parent = owned
	UIKit.stroke(Color3.new(1, 1, 1), 3).Parent = owned
	if g.key == "VIP" then
		local rib = label({ Parent = body, Text = "BEST VALUE", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 34, 0, 14), Size = UDim2.fromOffset(170, 30), Rotation = 30, BackgroundTransparency = 0, BackgroundColor3 = Color3.fromRGB(240, 70, 100), ZIndex = 7 })
		_ = rib
	end
	-- shine band
	local shine = new("Frame", { Parent = body, BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Rotation = 20, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(-0.3, 0.5), Size = UDim2.new(0, 70, 2, 0), ZIndex = 8 }, {
		new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.6), NumberSequenceKeypoint.new(1, 1) }) }),
	})
	body.MouseEnter:Connect(function()
		anim(body, 0.22, { Position = UDim2.new(0.5, 0, 0.5, -6) }, Enum.EasingStyle.Back)
		anim(art, 0.5, { Size = UDim2.fromScale(1.24, 1.24) }, Enum.EasingStyle.Quad)
		stroke.Thickness = 5
	end)
	body.MouseLeave:Connect(function()
		anim(body, 0.3, { Position = UDim2.fromScale(0.5, 0.5) })
		anim(art, 0.6, { Size = UDim2.fromScale(1.14, 1.14) })
		stroke.Thickness = 3
	end)
	local function purchase()
		Sfx.play("Click", 0.5)
		local d = data()
		if d and d.passes and d.passes[g.key] then
			return
		end
		anim(sc, 0.08, { Scale = 0.96 }).Completed:Once(function()
			anim(sc, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
		end)
		if g.id == 0 then
			Hud.toast(g.name .. " isn't set up yet (gamepass ID is 0 in Config).", Color3.fromRGB(220, 120, 60))
			return
		end
		MarketplaceService:PromptGamePassPurchase(player, g.id)
	end
	buy.Activated:Connect(purchase)
	body.Activated:Connect(purchase)
	passRows[g.key] = { row = body, buy = buy, owned = owned, shine = shine, scale = sc }
end

local function buildPassWindow()
	passWindow = panel({
		Name = "Gamepasses",
		Parent = gui,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, -PASS_W - 60, 0.5, 20),
		Size = UDim2.fromOffset(PASS_W + 24, 560),
		BackgroundColor3 = Color3.fromRGB(45, 35, 80),
		Visible = false,
		ZIndex = 45,
	})
	local st = passWindow:FindFirstChildOfClass("UIStroke")
	if st then
		st.Color = UIKit.GOLD
		st.Thickness = 4
	end
	local head = new("Frame", { Parent = passWindow, Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = UIKit.GOLD }, { UIKit.corner(14) })
	new("UIGradient", { Parent = head, Color = ColorSequence.new(Color3.fromRGB(255, 240, 150), Color3.fromRGB(255, 170, 20)), Rotation = 90 })
	local hicon = Icons.image("passes", { Name = "HeadIcon", Parent = head, Position = UDim2.fromOffset(10, 6), Size = UDim2.fromOffset(48, 48) })
	label({ Parent = head, Text = "GAMEPASSES", Position = UDim2.fromOffset(64, 8), Size = UDim2.new(1, -130, 1, -16), TextXAlignment = Enum.TextXAlignment.Left })
	local close = button({ Parent = head, Text = "X", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(44, 44), BackgroundColor3 = Color3.fromRGB(240, 70, 70) })
	close.Activated:Connect(function()
		Panels.closePasses()
	end)
	local list = new("ScrollingFrame", {
		Parent = passWindow,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(12, 70),
		Size = UDim2.new(1, -18, 1, -80),
		ScrollBarThickness = 8,
		ScrollBarImageColor3 = UIKit.GOLD,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, { new("UIListLayout", { Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder }), new("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 12) }) })
	local n = 0
	for r, row in PASS_LAYOUT do
		local full = #row == 1
		local holder = new("Frame", { Name = "Row" .. r, Parent = list, LayoutOrder = r, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, if full then FULL_H else HALF_H) }, {
			new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder }),
		})
		for i, key in row do
			local g = Config.GAMEPASS_BY_KEY[key]
			if g then
				n += 1
				passCard(holder, g, full, n)
			end
		end
	end
	-- passes not placed in PASS_LAYOUT still show up, as half cards at the end
	local placed = {}
	for _, row in PASS_LAYOUT do
		for _, k in row do
			placed[k] = true
		end
	end
	local extra = new("Frame", { Name = "Extra", Parent = list, LayoutOrder = 99, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, {
		new("UIGridLayout", { CellSize = UDim2.new(0.5, -6, 0, HALF_H), CellPadding = UDim2.fromOffset(12, 12) }),
	})
	for _, g in Config.GAMEPASSES do
		if not placed[g.key] then
			n += 1
			passCard(extra, g, false, n)
		end
	end
	-- artwork pan + one shine at a time
	RunService.RenderStepped:Connect(function()
		if not passOpen then
			return
		end
		local t = os.clock()
		for _, p in passPan do
			p.img.Position = UDim2.fromScale(0.5 + math.sin(t * 0.35 + p.phase) * 0.04, 0.5 + math.cos(t * 0.27 + p.phase) * 0.03)
		end
		hicon.Rotation = math.sin(t * 1.6) * 6
	end)
	task.spawn(function()
		local i = 0
		while true do
			task.wait(1.1)
			if passOpen then
				i += 1
				local key = Config.GAMEPASSES[(i % #Config.GAMEPASSES) + 1].key
				local r = passRows[key]
				if r then
					r.shine.Position = UDim2.fromScale(-0.3, 0.5)
					anim(r.shine, 0.8, { Position = UDim2.fromScale(1.3, 0.5) }, Enum.EasingStyle.Sine)
				end
			end
		end
	end)
end

local function refreshPasses()
	local d = data()
	for _, g in Config.GAMEPASSES do
		local r = passRows[g.key]
		if r then
			local own = d and d.passes and d.passes[g.key]
			r.buy.Visible = not own
			r.owned.Visible = own == true
		end
	end
end

function Panels.openPasses()
	if passOpen then
		Panels.closePasses()
		return
	end
	Panels.close()
	passOpen = true
	refreshPasses()
	Sfx.play("Click", 0.5, 1.1)
	passWindow.Visible = true
	passWindow.Position = UDim2.new(0, -PASS_W - 60, 0.5, 20)
	anim(passWindow, 0.45, { Position = UDim2.new(0, 196, 0.5, 0) }, Enum.EasingStyle.Back)
	-- cards follow the window in, one after another
	for _, g in Config.GAMEPASSES do
		local r = passRows[g.key]
		if r then
			r.scale.Scale = 0.7
		end
	end
	local k = 0
	for _, row in PASS_LAYOUT do
		for _, key in row do
			local r = passRows[key]
			if r then
				k += 1
				task.delay(0.12 + k * 0.05, function()
					anim(r.scale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
				end)
			end
		end
	end
	for _, g in Config.GAMEPASSES do
		local r = passRows[g.key]
		if r and r.scale.Scale < 1 then
			task.delay(0.5, function()
				anim(r.scale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
			end)
		end
	end
	if Hud.setSkillsOpen then
		Hud.setSkillsOpen(false)
	end
end

function Panels.closePasses()
	if not passOpen then
		return
	end
	passOpen = false
	local tw = anim(passWindow, 0.3, { Position = UDim2.new(0, -PASS_W - 60, 0.5, 20) }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	tw.Completed:Once(function()
		if not passOpen then
			passWindow.Visible = false
		end
	end)
	if Hud.setSkillsOpen and not openName then
		Hud.setSkillsOpen(true)
	end
end

function Panels.init(screenGui: ScreenGui)
	gui = screenGui
	buildWindow()
	buildPassWindow()
	buildSettings()
	for name, b in Hud.buttons do
		if renderers[name] then
			b.Activated:Connect(function()
				Panels.open(name)
			end)
		end
	end
	Hud.buttons.Gamepasses.Activated:Connect(Panels.openPasses)
	Hud.buttons.Settings.Activated:Connect(Panels.openSettings)
	local autoBtn = Hud.buttons.AutoThrowToggle
	autoBtn.Activated:Connect(function()
		local on = not ThrowController.isAutoThrow()
		ThrowController.setAutoThrow(on)
		autoBtn.Text = if on then "AUTO: ON" else "AUTO: OFF"
		autoBtn.BackgroundColor3 = if on then UIKit.GOOD else Color3.fromRGB(80, 170, 255)
	end)
	-- the SHOP booth in the world opens the big shop (custom prompt, see Prompts)
	Prompts.on("ShopPrompt", function()
		if openName ~= "Shop" then
			Panels.open("Shop")
		end
	end)
	local settingsLoaded = false
	State.onChanged(function(d)
		if not settingsLoaded and d.settings then
			settingsLoaded = true
			Settings.load(d.settings)
		end
		if passOpen then
			refreshPasses()
		end
		if openName == "Shop" then
			titleLabel.Text = "SHOP · $" .. UIKit.formatMoney(d.money)
			for _, u in updaters do
				u()
			end
		elseif openName then
			entering = false
			renderers[openName]()
			entering = true
		end
	end)
	State.onAction(function(res)
		if not res.ok then
			return
		end
		if openName == "Shop" then
			local key = if res.kind == "skill" then "Skill:" .. res.id else res.kind .. ":" .. res.id
			purchaseFx(key)
		end
		if res.kind == "Gamepass" then
			Sfx.play("Rare", 0.5)
			local r = passRows[res.id]
			if r then
				sparkleBurst(r.row.AbsolutePosition + r.row.AbsoluteSize / 2, gui)
			end
		end
	end)
	RunService.RenderStepped:Connect(function()
		if not openName then
			return
		end
		local t = os.clock()
		for _, s in spinners do
			local sel = s.key == hovered
			if s.glow then
				s.glow.Rotation = (s.glow.Rotation + (if sel then 2.4 else 0.5)) % 360
			elseif s.model then
				-- models turn slowly; the hovered one turns faster and bobs
				local spin = 0.6 + math.sin(t * 0.8 + #s.key) * 0.35 + (if sel then t * 2.2 else 0)
				local bob = if sel then math.sin(t * 6) * 0.08 else 0
				s.model:PivotTo(s.base * CFrame.new(0, bob, 0) * CFrame.Angles(0, spin, 0))
			end
		end
		for _, f in floaters do
			local sel = f.key == hovered
			local y = math.sin(t * (if sel then 5 else 2) + f.phase) * (if sel then 0.05 else 0.025)
			f.img.Position = f.base + UDim2.fromScale(0, y)
			f.img.Rotation = if sel then math.sin(t * 9) * 8 else math.sin(t * 1.3 + f.phase) * 3
		end
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			if openName == "Shop" and shopTab == "Boosts" then
				for _, u in updaters do
					u()
				end
			end
		end
	end)
end

return Panels
