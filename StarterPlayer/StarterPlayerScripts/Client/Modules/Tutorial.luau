--!nonstrict
-- First-time tutorial. Shows a card at the top with one task at a time and a glowing beam
-- from the player to where they need to go. Finishing (or skipping) tells the server once.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local UIKit = require(script.Parent.UIKit)
local State = require(script.Parent.State)
local Sfx = require(script.Parent.Sfx)

local label, button, panel = UIKit.label, UIKit.button, UIKit.panel
local player = Players.LocalPlayer

local Tutorial = {}

local card: Frame
local titleL: TextLabel
local bodyL: TextLabel
local stepL: TextLabel
local nextBtn: TextButton
local running = false
local finished = false
local beam: Beam?
local a0: Attachment?
local a1: Attachment?
local marker: BillboardGui?
local onFinish: (() -> ())? = nil
local isPanelOpen: (string) -> boolean = function()
	return false
end

local function root(): BasePart?
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function clearPointer()
	if beam then beam:Destroy() end
	if a0 then a0:Destroy() end
	if a1 then a1:Destroy() end
	if marker then marker:Destroy() end
	beam, a0, a1, marker = nil, nil, nil, nil
end

-- glowing beam from the player to a world position + a bouncing-free arrow above it
local function pointAt(pos: Vector3?)
	clearPointer()
	if not pos then
		return
	end
	local r = root()
	if not r then
		return
	end
	a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, -2, 0)
	a0.Parent = r
	local anchor = workspace.Terrain
	a1 = Instance.new("Attachment")
	a1.WorldPosition = pos
	a1.Parent = anchor
	local b = Instance.new("Beam")
	b.Attachment0 = a0
	b.Attachment1 = a1
	b.Width0, b.Width1 = 1.2, 1.2
	b.FaceCamera = true
	b.LightEmission = 1
	b.LightInfluence = 0
	b.Color = ColorSequence.new(UIKit.GOLD)
	b.Transparency = NumberSequence.new(0.25)
	b.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	b.TextureMode = Enum.TextureMode.Static
	b.TextureLength = 2
	b.TextureSpeed = 0.6
	b.Segments = 20
	b.Parent = r
	beam = b
	marker = Instance.new("BillboardGui")
	marker.Size = UDim2.fromOffset(70, 70)
	marker.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	marker.AlwaysOnTop = true
	marker.LightInfluence = 0
	marker.Adornee = nil
	local l = label({ Parent = marker, Text = "⬇️", Size = UDim2.fromScale(1, 1), NoStroke = true })
	l.TextScaled = true
	local holder = Instance.new("Part")
	holder.Name = "TutorialMarker"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.one
	holder.Position = pos
	holder.Parent = workspace
	marker.Adornee = holder
	marker.Parent = holder
	-- destroy the holder with the marker
	marker.Destroying:Connect(function()
		holder:Destroy()
	end)
end

local function boothPos(name: string): Vector3?
	local map = workspace:FindFirstChild("Map")
	local b = map and map:FindFirstChild(name)
	return b and (b :: Model):GetPivot().Position + Vector3.new(0, -4, Config.TELEPORT_IN_FRONT)
end

local function throwPos(): Vector3?
	local map = workspace:FindFirstChild("Map")
	local t = map and map:FindFirstChild("ThrowSpot")
	local z = t and t:FindFirstChild("PlatformZone") :: BasePart?
	return z and z.Position - Vector3.new(0, 2, 0)
end

local function near(pos: Vector3?, dist: number): boolean
	local r = root()
	return pos ~= nil and r ~= nil and (r.Position - pos).Magnitude <= dist
end

-- each step: text + where to point + when it counts as done (nil = press Next)
local STEPS = {
	{
		title = "👋 Welcome, fisher!",
		body = "Here you catch fish by throwing food into the sea. Let's learn the basics. It takes one minute!",
	},
	{
		title = "🟨 Walk to the THROW box",
		body = "Follow the golden beam to the yellow checkered pier.",
		where = throwPos,
		done = function()
			return near(throwPos(), 9)
		end,
	},
	{
		title = "🎯 Throw your food!",
		body = "Hold the mouse (or tap / Space) to charge, then let go. Stronger throw = further out = rarer fish. Press Leave (bottom) to step off the box.",
		done = function(ctx)
			local d = State.data
			return d ~= nil and d.catches > ctx.catches0 and not State.busy
		end,
	},
	{
		title = "🎒 Your fish is in the hotbar",
		body = "Every fish goes to your bag. The boxes at the bottom show its price and rarity. Press a box or 1-0 to hold the fish and show it off!",
	},
	{
		title = "💰 Sell your fish",
		body = "Press the red SELL box at the top (or walk to the SELL booth) and press E to sell. You can also put fish in your base to earn money every second.",
		where = function()
			return boothPos("SellBooth")
		end,
		done = function()
			return near(boothPos("SellBooth"), 9)
		end,
	},
	{
		title = "🛒 Visit the shop",
		body = "Press the blue SHOP box at the top, then open the shop. Buy Strength to throw further, better food and bigger bags!",
		where = function()
			return boothPos("ShopBooth")
		end,
		done = function()
			return isPanelOpen("Shop")
		end,
	},
	{
		title = "🎉 You're ready!",
		body = string.format("Golden walls under the water open when you get stronger. Have fun! Here is $%d to start.", Config.TUTORIAL_REWARD),
	},
}

local function finish()
	if finished then
		return
	end
	finished = true
	running = false
	clearPointer()
	card.Visible = false
	State.remote("Tutorial"):FireServer("done")
	if onFinish then
		task.delay(1, onFinish)
	end
end

local function run()
	if running or finished then
		return
	end
	running = true
	card.Visible = true
	local ctx = { catches0 = 0 }
	for i, st in STEPS do
		if not running then
			return
		end
		ctx.catches0 = if State.data then State.data.catches else 0
		stepL.Text = string.format("STEP %d / %d", i, #STEPS)
		titleL.Text = st.title
		bodyL.Text = st.body
		Sfx.play("Click", 0.5, 1.2)
		local pressed = false
		nextBtn.Visible = st.done == nil
		nextBtn.Text = if i == #STEPS then "LET'S GO!" else "NEXT ▶"
		local conn = nextBtn.Activated:Connect(function()
			pressed = true
		end)
		local lastPoint = 0
		while running do
			if st.done then
				if st.done(ctx) then
					break
				end
			elseif pressed then
				break
			end
			-- (re)draw the pointer: also after respawning
			if st.where and (os.clock() - lastPoint > 2 or not (beam and beam.Parent)) then
				lastPoint = os.clock()
				if not (beam and beam.Parent) then
					pointAt(st.where())
				end
			end
			task.wait(0.2)
		end
		conn:Disconnect()
		clearPointer()
		if running then
			Sfx.play("Coin", 0.4)
		end
	end
	if running then
		finish()
	end
end

function Tutorial.isRunning(): boolean
	return running
end

function Tutorial.init(gui: ScreenGui, opts: { isPanelOpen: (string) -> boolean, onFinish: () -> () })
	isPanelOpen = opts.isPanelOpen
	onFinish = opts.onFinish
	-- compact box on the right side (under the leaderboard) so the game stays visible
	card = panel({ Name = "Tutorial", Parent = gui, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 196), Size = UDim2.fromOffset(300, 230), BackgroundColor3 = Color3.fromRGB(60, 120, 220), Visible = false, ZIndex = 40 })
	stepL = label({ Parent = card, Text = "", Position = UDim2.fromOffset(12, 8), Size = UDim2.fromOffset(120, 18), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(255, 230, 120), ZIndex = 41 })
	titleL = label({ Parent = card, Text = "", Position = UDim2.fromOffset(12, 32), Size = UDim2.new(1, -24, 0, 30), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 41 })
	bodyL = label({ Parent = card, Text = "", Position = UDim2.fromOffset(12, 68), Size = UDim2.new(1, -24, 0, 100), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextWrapped = true, TextScaled = false, TextSize = 16, ZIndex = 41 })
	nextBtn = button({ Parent = card, Text = "NEXT ▶", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -10, 1, -10), Size = UDim2.fromOffset(120, 42), ZIndex = 42 })
	local skip = button({ Parent = card, Text = "Skip", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 6), Size = UDim2.fromOffset(60, 24), BackgroundColor3 = Color3.fromRGB(150, 150, 170), ZIndex = 42 })
	skip.Activated:Connect(function()
		Sfx.play("Click", 0.4)
		finish()
	end)
	local checked = false
	State.onChanged(function(d)
		if checked then
			return
		end
		checked = true
		if d.tutorialDone then
			finished = true
		else
			task.delay(1.5, run)
		end
	end)
end

return Tutorial
