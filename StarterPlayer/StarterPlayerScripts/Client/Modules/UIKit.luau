--!nonstrict
-- Small helpers for building the cartoon UI in code.
local TweenService = game:GetService("TweenService")

local UIKit = {}

UIKit.FONT = Enum.Font.FredokaOne
UIKit.WHITE = Color3.new(1, 1, 1)
UIKit.DARK = Color3.fromRGB(35, 40, 70)
UIKit.PANEL = Color3.fromRGB(40, 120, 200)
UIKit.PANEL_DARK = Color3.fromRGB(25, 80, 150)
UIKit.GOOD = Color3.fromRGB(80, 210, 90)
UIKit.BAD = Color3.fromRGB(140, 140, 150)
UIKit.GOLD = Color3.fromRGB(255, 205, 50)
-- stud pattern laid over every panel background (tinted with the panel's own colour)
UIKit.STUD_TEXTURE = "rbxassetid://78617852328385"
UIKit.STUD_TILE = 44

function UIKit.new(class: string, props: { [string]: any }, children: { Instance }?): any
	local o = Instance.new(class)
	for k, v in props do
		if k ~= "Parent" then
			o[k] = v
		end
	end
	if children then
		for _, c in children do
			c.Parent = o
		end
	end
	if props.Parent then
		o.Parent = props.Parent
	end
	return o
end

function UIKit.corner(r: number?): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 12)
	return c
end

function UIKit.stroke(color: Color3?, thick: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color or Color3.fromRGB(20, 30, 60)
	s.Thickness = thick or 3
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	return s
end

function UIKit.textStroke(color: Color3?, thick: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color or Color3.fromRGB(20, 30, 60)
	s.Thickness = thick or 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	return s
end

function UIKit.label(props: { [string]: any }): TextLabel
	local base = {
		BackgroundTransparency = 1,
		Font = UIKit.FONT,
		TextColor3 = UIKit.WHITE,
		TextScaled = true,
	}
	for k, v in props do
		if k ~= "NoStroke" then
			base[k] = v
		end
	end
	local l = UIKit.new("TextLabel", base)
	if props.NoStroke == nil then
		UIKit.textStroke().Parent = l
	end
	return l
end

function UIKit.button(props: { [string]: any }): TextButton
	local base = {
		Font = UIKit.FONT,
		TextColor3 = UIKit.WHITE,
		TextScaled = true,
		AutoButtonColor = true,
		BackgroundColor3 = UIKit.GOOD,
	}
	for k, v in props do
		base[k] = v
	end
	local b = UIKit.new("TextButton", base)
	b:SetAttribute("SnowRole", "button") -- event themes (SnowTheme) restyle tagged elements
	UIKit.corner(10).Parent = b
	UIKit.stroke(nil, 2.5).Parent = b
	UIKit.textStroke(nil, 2).Parent = b
	UIKit.new("UIGradient", { Parent = b, Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(185, 185, 195)) })
	UIKit.hoverBounce(b)
	return b
end

function UIKit.panel(props: { [string]: any }): Frame
	local base = { BackgroundColor3 = UIKit.PANEL, BorderSizePixel = 0 }
	for k, v in props do
		base[k] = v
	end
	local f = UIKit.new("Frame", base)
	f:SetAttribute("SnowRole", "panel") -- event themes (SnowTheme) restyle tagged elements
	UIKit.corner(14).Parent = f
	UIKit.stroke(nil, 3).Parent = f
	UIKit.new("UIGradient", { Parent = f, Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(205, 205, 215)) })
	UIKit.studBackground(f, 14)
	return f
end

-- tiled stud texture behind a frame's contents; follows the frame's colour and transparency
function UIKit.studBackground(f: GuiObject, radius: number?): ImageLabel
	local img = UIKit.new("ImageLabel", {
		Name = "StudTexture",
		Parent = f,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = UIKit.STUD_TEXTURE,
		ScaleType = Enum.ScaleType.Tile,
		TileSize = UDim2.fromOffset(UIKit.STUD_TILE, UIKit.STUD_TILE),
		ImageColor3 = f.BackgroundColor3,
		ImageTransparency = f.BackgroundTransparency,
		ZIndex = -50,
		Active = false,
	}, {
		UIKit.corner(radius or 14),
		UIKit.new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(205, 205, 215)) }),
	})
	f:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
		img.ImageColor3 = f.BackgroundColor3
	end)
	f:GetPropertyChangedSignal("BackgroundTransparency"):Connect(function()
		img.ImageTransparency = f.BackgroundTransparency
	end)
	-- a list/grid layout would treat the texture as an item, so drop it in that case
	f.ChildAdded:Connect(function(c)
		if c:IsA("UIGridStyleLayout") then
			img:Destroy()
		end
	end)
	return img
end

-- hover grows a little, press squashes, release pops back (every button uses this)
function UIKit.hoverBounce(b: GuiButton)
	-- calm UI: buttons don't grow on hover; a tiny dip while pressed so clicks still feel good
	local sc = b:FindFirstChildOfClass("UIScale") or UIKit.new("UIScale", { Parent = b })
	b.MouseButton1Down:Connect(function()
		sc.Scale = 0.96
	end)
	b.MouseButton1Up:Connect(function()
		sc.Scale = 1
	end)
	b.MouseLeave:Connect(function()
		sc.Scale = 1
	end)
end

function UIKit.tween(o: Instance, t: number, props: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?): Tween
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

-- pop: scale a gui from 0 (or a given start) to 1 with a back-out bounce
function UIKit.pop(gui: GuiObject, delay: number?, from: number?)
	-- calm UI: things appear in place instead of popping
	local sc = gui:FindFirstChildOfClass("UIScale") or UIKit.new("UIScale", { Parent = gui })
	if delay and delay > 0 then
		gui.Visible = false
		task.delay(delay, function()
			sc.Scale = 1
			gui.Visible = true
		end)
	else
		sc.Scale = 1
	end
	local _ = from
end

-- bounce: kept for callers, but no longer moves anything
function UIKit.bounce(gui: GuiObject, amount: number?)
	local sc = gui:FindFirstChildOfClass("UIScale")
	if sc then
		sc.Scale = 1
	end
	local _ = amount
end

function UIKit.formatMoney(n: number): string
	n = math.floor(n)
	if n >= 1e9 then
		return string.format("%.2fB", n / 1e9)
	elseif n >= 1e6 then
		return string.format("%.2fM", n / 1e6)
	elseif n >= 1e4 then
		return string.format("%.1fK", n / 1e3)
	end
	local s = tostring(n)
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then
		out = out:sub(2)
	end
	return out
end

-- 3D model preview inside a ViewportFrame; returns the viewport and the model clone
function UIKit.viewport(model: Model, props: { [string]: any }): (ViewportFrame, Model)
	local base = { BackgroundTransparency = 1, Ambient = Color3.fromRGB(200, 200, 200), LightColor = Color3.new(1, 1, 1), LightDirection = Vector3.new(-1, -1, -1) }
	for k, v in props do
		base[k] = v
	end
	local vp = UIKit.new("ViewportFrame", base)
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	cam.Parent = vp
	vp.CurrentCamera = cam
	model:PivotTo(CFrame.new())
	model.Parent = vp
	local _, size = model:GetBoundingBox()
	local r = size.Magnitude
	cam.CFrame = CFrame.lookAt(Vector3.new(r * 1.35, r * 0.35, -r * 1.35), Vector3.zero)
	return vp, model
end

return UIKit
