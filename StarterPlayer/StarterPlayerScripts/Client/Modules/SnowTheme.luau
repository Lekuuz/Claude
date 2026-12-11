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

-- snow cap: a fluffy drift of snow resting ON TOP of a panel / button.
--   * it sits entirely above the element's top edge (its bottom only tucks into the border), so
--     it can never cover the element's own text
--   * it is measured against the GUI above it: the drift is made lower (or left out) so it never
--     reaches into another button, label or window
--   * it is a child of the element with a ZIndex just above it, so a window opened over the
--     element also covers its snow (no snow drawn on top of other GUIs)
--   * it overhangs both sides a little (wider than the element, like real snow on a ledge), with
--     tiny icicles at the corners when there is room next to the element
-- Lump positions come from the element's name, so the same button always gets the same snow.
local CAP_WHITE = Color3.fromRGB(255, 255, 255)
local CAP_ICE = Color3.fromRGB(214, 233, 252) -- lower part of every lump (soft blue shading)
local CAP_SHADE = Color3.fromRGB(160, 196, 236) -- the thin shadow line under the drift
local CAP_LINE = Color3.fromRGB(120, 165, 220) -- outline, so white snow reads on frosted panels
local CAP_SPARKLE = Color3.fromRGB(150, 215, 255)

local function uiScaleOf(o: Instance): number
	local s = 1
	local a: Instance? = o
	while a and not a:IsA("LayerCollector") do
		local sc = a:FindFirstChildOfClass("UIScale")
		if sc then
			s *= sc.Scale
		end
		a = a.Parent
	end
	return if s > 0 then s else 1
end

-- does this element count as "another GUI" the snow must stay clear of?
local function isSolid(d: GuiObject): boolean
	if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
		return (d :: any).Text ~= "" or d.BackgroundTransparency < 0.95
	elseif d:IsA("ImageLabel") or d:IsA("ImageButton") then
		return (d :: any).Image ~= "" or d.BackgroundTransparency < 0.95
	end
	return d.BackgroundTransparency < 0.95
end

-- free room (absolute pixels) above the element and on its left / right
local function roomAround(o: GuiObject, reach: number, side: number): (number, number, number)
	local sg = o:FindFirstAncestorWhichIsA("LayerCollector")
	local pos, size = o.AbsolutePosition, o.AbsoluteSize
	local left, right, top, bottomY = pos.X, pos.X + size.X, pos.Y, pos.Y + size.Y
	local up, l, r = reach, side, side
	if not sg then
		return up, l, r
	end
	for _, d in sg:GetDescendants() do
		if not d:IsA("GuiObject") or d == o or d.Name == "SnowCap" or d:IsDescendantOf(o) or o:IsDescendantOf(d) then
			continue
		end
		if not d.Visible or d:FindFirstAncestor("SnowCap") or not isSolid(d) then
			continue
		end
		local dp, ds = d.AbsolutePosition, d.AbsoluteSize
		if ds.X <= 0 or ds.Y <= 0 then
			continue
		end
		local dl, dr, dt, db = dp.X, dp.X + ds.X, dp.Y, dp.Y + ds.Y
		if dl <= left and dr >= right and dt <= top and db >= bottomY then
			continue -- a backdrop the element sits on, not a neighbour
		end
		-- above: anything over the drift's span whose bottom is just above our top edge
		if dr > left - side and dl < right + side and dt < top then
			up = math.min(up, math.max(0, top - db))
		end
		-- beside the top corners (for the icicles)
		if db > top and dt < top + 12 then
			if dr <= left then
				l = math.min(l, left - dr)
			elseif dl >= right then
				r = math.min(r, dl - right)
			end
		end
	end
	return up, l, r
end

local function capPiece(parent: Instance, props, corner: UDim?, grad: { Color3 }?, line: number?): Frame
	local f = UIKit.new("Frame", props)
	f.BorderSizePixel = 0
	f.Active = false
	UIKit.new("UICorner", { Parent = f, CornerRadius = corner or UDim.new(0.5, 0) })
	if grad then
		UIKit.new("UIGradient", { Parent = f, Rotation = 90, Color = ColorSequence.new(grad[1], grad[2]) })
	end
	if line then
		UIKit.new("UIStroke", { Parent = f, Color = CAP_LINE, Thickness = 1, Transparency = line, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
	end
	f.Parent = parent
	return f
end

local function buildCap(o: GuiObject): Frame?
	local w = o.AbsoluteSize.X
	if w < 40 or o.AbsoluteSize.Y < 16 then
		return nil
	end
	local scale = uiScaleOf(o)
	local big = w > 150 * scale
	local wantH = if big then 18 else 13 -- drift height (UI pixels)
	local overhang = if big then 6 else 4
	local up, roomL, roomR = roomAround(o, (wantH + 2) * scale, (overhang + 4) * scale)
	local h = math.floor(math.min(wantH, up / scale - 2)) -- keep 2px clear of whatever is above
	if h < 6 then
		return nil -- no room at all: better no snow than snow on another GUI
	end
	-- don't overhang into a neighbour that sits right next to us
	local ovL = math.clamp(math.floor(roomL / scale) - 2, 0, overhang)
	local ovR = math.clamp(math.floor(roomR / scale) - 2, 0, overhang)

	local seed = 0
	for i = 1, #o.Name do
		seed = (seed * 31 + string.byte(o.Name, i)) % 2147483647
	end
	local rng = Random.new(seed)
	local z = o.ZIndex
	local tuck = 1 -- the drift's bottom tucks this far into the element's border, no further
	local ICICLE_ROOM = 8
	local cap = UIKit.new("Frame", {
		Name = "SnowCap",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, -ovL, 0, tuck + ICICLE_ROOM),
		Size = UDim2.new(1, ovL + ovR, 0, h + ICICLE_ROOM), -- + room for the corner icicles
		ZIndex = z + 1,
		Active = false,
		Interactable = false,
	})
	local bottom = h -- y (inside the cap) where the snow ends, i.e. the element's top edge + tuck

	-- 1) shadow line: a soft blue edge right where the snow meets the element
	capPiece(cap, { BackgroundColor3 = CAP_SHADE, BackgroundTransparency = 0.15, Position = UDim2.fromOffset(1, bottom - 4), Size = UDim2.new(1, -2, 0, 4), ZIndex = z + 1 }, UDim.new(0, 3))
	-- 2) the snow layer itself: full width, rounded ends that overhang the sides
	local layerH = math.max(5, math.floor(h * 0.45))
	capPiece(cap, { BackgroundColor3 = CAP_WHITE, Position = UDim2.fromOffset(0, bottom - layerH - 1), Size = UDim2.new(1, 0, 0, layerH + 1), ZIndex = z + 2 }, UDim.new(0, math.ceil(layerH / 2)), { CAP_WHITE, CAP_ICE }, 0.35)
	-- 3) lumps: overlapping soft mounds forming a continuous fluffy top line
	local span = w / scale + ovL + ovR
	local count = math.max(3, math.floor(span / (if big then 34 else 24)))
	for i = 1, count do
		local t = (i - 0.5) / count + rng:NextNumber(-0.18, 0.18) / count
		local lw = math.floor(span / count * rng:NextNumber(1.35, 1.9))
		local lh = math.floor(h * rng:NextNumber(0.62, 1))
		-- ends of the drift are a bit lower, like snow sliding off a ledge
		if i == 1 or i == count then
			lh = math.floor(lh * 0.8)
		end
		lh = math.max(lh, layerH + 2)
		local x = UDim.new(math.clamp(t, 0.06, 0.94), 0)
		-- a slightly bigger blue copy behind each lump = soft shading on the lower side
		capPiece(cap, { BackgroundColor3 = CAP_ICE, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(x.Scale, 1, 0, bottom), Size = UDim2.fromOffset(lw + 2, lh + 1), ZIndex = z + 2 }, nil, nil, 0.45)
		capPiece(cap, { BackgroundColor3 = CAP_WHITE, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(x.Scale, 0, 0, bottom - 1), Size = UDim2.fromOffset(lw, lh), ZIndex = z + 3 }, nil, { CAP_WHITE, CAP_ICE })
		-- glossy highlight on the top of the lump
		if lw >= 16 and lh >= 9 then
			capPiece(cap, { BackgroundColor3 = CAP_WHITE, BackgroundTransparency = 0.1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(x.Scale, -math.floor(lw * 0.12), 0, bottom - lh + 2), Size = UDim2.fromOffset(math.floor(lw * 0.45), 3), ZIndex = z + 4 })
		end
	end
	-- 4) sparkles: a few tiny icy glints in the snow
	local sparkles = if big then rng:NextInteger(3, 5) else rng:NextInteger(1, 3)
	for _ = 1, sparkles do
		local s = rng:NextInteger(2, 3)
		capPiece(cap, { BackgroundColor3 = CAP_SPARKLE, BackgroundTransparency = rng:NextNumber(0, 0.3), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(rng:NextNumber(0.08, 0.92), 0, 0, bottom - rng:NextInteger(2, math.max(3, layerH))), Size = UDim2.fromOffset(s, s), ZIndex = z + 5 })
	end
	-- 5) icicles: only under the overhang (outside the element), never over its contents
	for side, ov in { ovL, ovR } do
		if ov >= 3 then
			local len = rng:NextInteger(4, 7)
			local xs = if side == 1 then UDim.new(0, math.floor(ov / 2) + 1) else UDim.new(1, -math.floor(ov / 2) - 1)
			capPiece(cap, { BackgroundColor3 = CAP_ICE, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(xs.Scale, xs.Offset, 0, bottom - 1), Size = UDim2.fromOffset(3, len), ZIndex = z + 2 }, UDim.new(0.5, 0), { CAP_WHITE, CAP_SPARKLE }, 0.5)
		end
	end
	cap.Parent = o
	return cap
end

-- builds the cap and keeps it right: rebuilt (once things settle) when the element changes size,
-- moves, or is shown, since the room above it can change. Returns a function that removes it.
local function attachCap(o: GuiObject): () -> ()
	if o:FindFirstChildWhichIsA("UIGridStyleLayout") then
		return function() end -- a layout would move the cap around like a list item
	end
	local cap: Frame? = nil
	local alive, pending = true, false
	local conns: { RBXScriptConnection } = {}
	-- throttled: at most a few rebuilds a second, even for elements that keep moving
	local function rebuild()
		if pending then
			return
		end
		pending = true
		task.delay(0.3, function()
			pending = false
			if not alive or not o.Parent or not running then
				return
			end
			if cap then
				cap:Destroy()
				cap = nil
			end
			if o.Visible then
				cap = buildCap(o)
			end
		end)
	end
	table.insert(conns, o:GetPropertyChangedSignal("AbsoluteSize"):Connect(rebuild))
	table.insert(conns, o:GetPropertyChangedSignal("AbsolutePosition"):Connect(rebuild))
	table.insert(conns, o:GetPropertyChangedSignal("Visible"):Connect(rebuild))
	rebuild()
	return function()
		alive = false
		for _, c in conns do
			c:Disconnect()
		end
		if cap then
			cap:Destroy()
			cap = nil
		end
	end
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
		rec.uncap = attachCap(o)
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
			if rec.uncap then
				rec.uncap()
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
