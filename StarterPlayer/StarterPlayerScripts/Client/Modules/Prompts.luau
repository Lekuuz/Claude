--!strict
-- Custom proximity prompts. Every ProximityPrompt in the game is switched to Style = Custom and
-- drawn here instead of the stock Roblox bubble:
--   * a chunky key cap (keyboard key / gamepad button / a tap hint on touch) that physically
--     presses down while you hold
--   * the card fills from left to right over HoldDuration, then pops and flashes on trigger
--   * on touch the whole card is the button (hold it to fill)
-- Booth prompts also get their game action here: ShopPrompt opens the big shop.
local ProximityPromptService = game:GetService("ProximityPromptService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Icons = require(ReplicatedStorage.Shared.Icons)
local Sfx = require(script.Parent.Sfx)

local player = Players.LocalPlayer
local Prompts = {}

local INK = Color3.fromRGB(28, 32, 58)
local FONT = Enum.Font.FredokaOne
local onTrigger: { [string]: (ProximityPrompt) -> () } = {}

-- per-prompt accent colour (falls back to a calm blue)
local ACCENT: { [string]: Color3 } = {
	SellPrompt = Color3.fromRGB(240, 90, 70),
	ShopPrompt = Color3.fromRGB(70, 150, 240),
	StealPrompt = Color3.fromRGB(160, 90, 240),
	OwnerPrompt = Color3.fromRGB(80, 200, 110),
}
local ICON: { [string]: string } = {
	SellPrompt = "sell",
	ShopPrompt = "shop",
	OwnerPrompt = "fish",
	StealPrompt = "lock",
}

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in props do
		(o :: any)[k] = v
	end
	if parent then
		o.Parent = parent
	end
	return o
end

local function keyText(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType): string
	if inputType == Enum.ProximityPromptInputType.Gamepad then
		local k = prompt.GamepadKeyCode.Name
		return (k:gsub("^Button", ""))
	elseif inputType == Enum.ProximityPromptInputType.Touch then
		return ""
	end
	local k = prompt.KeyboardKeyCode
	local s = UserInputService:GetStringForKeyCode(k)
	return if s ~= "" then s:upper() else k.Name
end

local function tw(o: Instance, t: number, goal: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?): Tween
	local tween = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), goal)
	tween:Play()
	return tween
end

-- builds the billboard for one prompt; returns a cleanup function
local function show(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType, gui: Instance): () -> ()
	local accent = ACCENT[prompt.Name] or Color3.fromRGB(70, 150, 240)
	local touch = inputType == Enum.ProximityPromptInputType.Touch
	local hold = prompt.HoldDuration > 0
	local conns: { RBXScriptConnection } = {}

	local bb = make("BillboardGui", {
		Name = "Prompt_" .. prompt.Name,
		AlwaysOnTop = true,
		Size = UDim2.fromOffset(260, 86),
		SizeOffset = Vector2.new(0, 0.5),
		StudsOffset = Vector3.new(0, 1.2, 0),
		LightInfluence = 0,
		Active = true,
		ResetOnSpawn = false,
		Adornee = prompt.Parent,
	}, gui)
	-- root scales in / out (UIScale keeps the text sharp)
	local root = make("TextButton", {
		Text = "", AutoButtonColor = false, Active = touch,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(240, 66),
		BackgroundColor3 = Color3.fromRGB(24, 30, 56), BackgroundTransparency = 0.08,
	}, bb)
	make("UICorner", { CornerRadius = UDim.new(0, 18) }, root)
	local stroke = make("UIStroke", { Color = INK, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, root)
	local scale = make("UIScale", { Scale = 0.55 }, root)
	-- hold fill (clipped to the rounded card)
	local clip = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true }, root)
	make("UICorner", { CornerRadius = UDim.new(0, 18) }, clip)
	local fill = make("Frame", { BackgroundColor3 = accent, BorderSizePixel = 0, Position = UDim2.fromOffset(60, 0), Size = UDim2.new(0, 0, 1, 0), BackgroundTransparency = 0.15 }, clip)
	make("UIGradient", { Rotation = 90, Color = ColorSequence.new(accent:Lerp(Color3.new(1, 1, 1), 0.25), accent:Lerp(Color3.new(0, 0, 0), 0.15)) }, fill)
	-- accent strip on the left edge
	local strip = make("Frame", { BackgroundColor3 = accent, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 0), Size = UDim2.new(0, 70, 1, 0), ZIndex = 2 }, root)
	make("UICorner", { CornerRadius = UDim.new(0, 18) }, strip)
	make("Frame", { BackgroundColor3 = accent, BorderSizePixel = 0, Position = UDim2.new(1, -18, 0, 0), Size = UDim2.new(0, 18, 1, 0), ZIndex = 2 }, strip)

	-- key cap: a raised key with a darker base; the top moves down 4 px while held
	local capBase = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 35, 0.5, 3), Size = UDim2.fromOffset(46, 46), BackgroundColor3 = Color3.fromRGB(170, 176, 196), ZIndex = 3 }, root)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, capBase)
	make("UIStroke", { Color = INK, Thickness = 3 }, capBase)
	local capTop = make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, -6), Size = UDim2.new(1, 0, 1, 0), BackgroundColor3 = Color3.fromRGB(250, 250, 255), ZIndex = 4 }, capBase)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, capTop)
	make("UIStroke", { Color = INK, Thickness = 3 }, capTop)
	if touch then
		Icons.image(ICON[prompt.Name] or "fish", { Size = UDim2.fromScale(0.8, 0.8), Position = UDim2.fromScale(0.1, 0.1), ZIndex = 5, Parent = capTop })
	else
		make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Font = FONT, Text = keyText(prompt, inputType), TextScaled = true, TextColor3 = INK, ZIndex = 5 }, capTop)
		make("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7), PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }, capTop:FindFirstChildOfClass("TextLabel"))
	end

	local verb = if touch then (if hold then "Hold" else "Tap") else (if hold then "Hold" else "Press")
	local object = make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(80, 6), Size = UDim2.new(1, -90, 0, 20), Font = FONT, Text = prompt.ObjectText ~= "" and prompt.ObjectText or verb, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(190, 205, 240), ZIndex = 3 }, root)
	local action = make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(80, 26), Size = UDim2.new(1, -90, 0, 32), Font = FONT, Text = prompt.ActionText, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.new(1, 1, 1), ZIndex = 3 }, root)
	make("UIStroke", { Color = INK, Thickness = 2 }, action)
	table.insert(conns, prompt:GetPropertyChangedSignal("ActionText"):Connect(function()
		action.Text = prompt.ActionText
	end))
	table.insert(conns, prompt:GetPropertyChangedSignal("ObjectText"):Connect(function()
		object.Text = prompt.ObjectText ~= "" and prompt.ObjectText or verb
	end))

	-- appear: overshoot a touch, settle with a tiny tilt that straightens out
	root.Rotation = -4
	tw(scale, 0.34, { Scale = 1 }, Enum.EasingStyle.Back)
	tw(root, 0.5, { Rotation = 0 }, Enum.EasingStyle.Elastic)

	local holding = false
	local holdTween: Tween? = nil
	local function press(down: boolean)
		tw(capTop, 0.08, { Position = UDim2.new(0.5, 0, 0, if down then -1 else -6) })
		tw(scale, 0.12, { Scale = if down then 0.96 else 1 })
	end
	table.insert(conns, prompt.PromptButtonHoldBegan:Connect(function()
		holding = true
		press(true)
		fill.Size = UDim2.new(0, 0, 1, 0)
		holdTween = tw(fill, prompt.HoldDuration, { Size = UDim2.new(1, -60, 1, 0) }, Enum.EasingStyle.Linear)
		Sfx.play("Click", 0.25, 0.8)
	end))
	table.insert(conns, prompt.PromptButtonHoldEnded:Connect(function()
		holding = false
		press(false)
		if holdTween then
			holdTween:Cancel()
		end
		tw(fill, 0.2, { Size = UDim2.new(0, 0, 1, 0) })
	end))
	table.insert(conns, prompt.Triggered:Connect(function()
		Sfx.play("Click", 0.5, 1.25)
		press(true)
		fill.Size = UDim2.new(1, -60, 1, 0)
		fill.BackgroundTransparency = 0
		stroke.Color = Color3.new(1, 1, 1)
		scale.Scale = 1.14
		tw(scale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
		task.delay(0.12, function()
			press(false)
			stroke.Color = INK
			tw(fill, 0.35, { Size = UDim2.new(0, 0, 1, 0), BackgroundTransparency = 0.15 })
		end)
	end))
	-- touch: the card itself is the button
	if touch then
		table.insert(conns, root.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				prompt:InputHoldBegin()
			end
		end))
		table.insert(conns, root.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				prompt:InputHoldEnd()
			end
		end))
	end
	-- idle: the key cap bobs very slightly so the eye finds it
	local t0 = os.clock()
	table.insert(conns, RunService.RenderStepped:Connect(function()
		if not holding then
			capBase.Position = UDim2.new(0, 35, 0.5, 3 + math.sin((os.clock() - t0) * 3.2) * 1.5)
		end
	end))

	return function()
		for _, c in conns do
			c:Disconnect()
		end
		local out = tw(scale, 0.16, { Scale = 0.4 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		for _, d in bb:GetDescendants() do
			if d:IsA("TextLabel") then
				tw(d, 0.14, { TextTransparency = 1 })
			end
		end
		out.Completed:Once(function()
			bb:Destroy()
		end)
	end
end

local function customise(p: Instance)
	if p:IsA("ProximityPrompt") then
		p.Style = Enum.ProximityPromptStyle.Custom
	end
end

-- register what a prompt does on this client (by prompt name)
function Prompts.on(name: string, fn: (ProximityPrompt) -> ())
	onTrigger[name] = fn
end

function Prompts.init()
	-- a Folder (BillboardGuis inside a ScreenGui are not drawn)
	local gui = make("Folder", { Name = "CustomPrompts" }, player:WaitForChild("PlayerGui"))
	for _, d in workspace:GetDescendants() do
		customise(d)
	end
	workspace.DescendantAdded:Connect(customise)
	local open: { [ProximityPrompt]: () -> () } = {}
	ProximityPromptService.PromptShown:Connect(function(prompt, inputType)
		if prompt.Style ~= Enum.ProximityPromptStyle.Custom then
			return
		end
		if open[prompt] then
			open[prompt]()
		end
		open[prompt] = show(prompt, inputType, gui)
		prompt.PromptHidden:Once(function()
			local close = open[prompt]
			open[prompt] = nil
			if close then
				close()
			end
		end)
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
		if who == player and onTrigger[prompt.Name] then
			onTrigger[prompt.Name](prompt)
		end
	end)
end

return Prompts
