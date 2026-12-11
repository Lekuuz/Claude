--!nonstrict
-- Fish hotbar (bottom-center). One box per bag space, up to Config.HOTBAR_SLOTS (10).
-- Boxes you don't have yet (smaller bag) stay hidden. Press a box or number key 1-0 to
-- hold that fish in your hands (press again to put it away). Bags bigger than 10 get a
-- backpack button that opens the full Bag window.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)
local Rarity = require(ReplicatedStorage.Shared.Rarity)
local UIKit = require(script.Parent.UIKit)
local State = require(script.Parent.State)
local Sfx = require(script.Parent.Sfx)

local new, label, button = UIKit.new, UIKit.label, UIKit.button
local player = Players.LocalPlayer

local Hotbar = {}

local BOX = 66
local GAP = 6
local bar: Frame
local boxes = {}
local backpackBtn: TextButton
local lastSig = ""
local selected: number? = nil
local openBag: (() -> ())? = nil

local KEY_TEXT = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" }

local function shortMoney(n: number): string
	if n >= 1e6 then
		return string.format("$%.1fM", n / 1e6)
	elseif n >= 1e4 then
		return string.format("$%.0fK", n / 1e3)
	end
	return "$" .. UIKit.formatMoney(n)
end

local function paintSelection()
	for i, b in boxes do
		local on = selected == i
		b.stroke.Color = if on then UIKit.GOLD else b.rarityColor
		b.stroke.Thickness = if on then 4 else 2
		b.frame.BackgroundColor3 = if on then Color3.fromRGB(255, 235, 160) else Color3.fromRGB(40, 50, 80)
	end
end

local function press(i: number)
	local d = State.data
	if not d or i > math.min(d.bagCap, Config.HOTBAR_SLOTS) then
		return
	end
	local e = d.bag[i]
	if not e then
		return
	end
	Sfx.play("Click", 0.45)
	if selected == i and player:GetAttribute("HeldFish") == e.id then
		selected = nil
		State.remote("Hold"):FireServer(0)
	else
		selected = i
		State.remote("Hold"):FireServer(i)
	end
	paintSelection()
end

local function makeBox(i: number)
	local f = new("TextButton", {
		Name = "Slot" .. i,
		Parent = bar,
		LayoutOrder = i,
		Text = "",
		AutoButtonColor = false,
		Size = UDim2.fromOffset(BOX, BOX + 10),
		BackgroundColor3 = Color3.fromRGB(40, 50, 80),
		BackgroundTransparency = 0.1,
		Visible = false,
	}, { UIKit.corner(10) })
	f:SetAttribute("SnowRole", "glass") -- event theme: dark glass; the rarity outline is never touched
	local stroke = UIKit.stroke(Color3.fromRGB(20, 25, 45), 2)
	stroke.Parent = f
	local key = label({ Parent = f, Text = KEY_TEXT[i], Position = UDim2.fromOffset(4, 2), Size = UDim2.fromOffset(16, 16), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 3 })
	local icon = new("Frame", { Parent = f, BackgroundTransparency = 1, Position = UDim2.fromOffset(4, 6), Size = UDim2.new(1, -8, 0, BOX - 22) })
	local rarity = label({ Parent = f, Text = "", Position = UDim2.new(0, 2, 1, -30), Size = UDim2.new(1, -4, 0, 13), ZIndex = 3 })
	local price = label({ Parent = f, Text = "", Position = UDim2.new(0, 2, 1, -16), Size = UDim2.new(1, -4, 0, 14), TextColor3 = Color3.fromRGB(140, 255, 120), ZIndex = 3 })
	f.Activated:Connect(function()
		press(i)
	end)
	boxes[i] = { frame = f, stroke = stroke, icon = icon, rarity = rarity, price = price, key = key, rarityColor = Color3.fromRGB(20, 25, 45), id = nil }
end

local function render(d)
	local cap = math.min(d.bagCap, Config.HOTBAR_SLOTS)
	local parts = { tostring(d.bagCap) }
	for i = 1, cap do
		parts[#parts + 1] = if d.bag[i] then d.bag[i].id .. ":" .. d.bag[i].v .. ":" .. (d.bag[i].g or "") else "-"
	end
	local sig = table.concat(parts, ",")
	if sig ~= lastSig then
		lastSig = sig
		for i, b in boxes do
			b.frame.Visible = i <= cap
			local e = d.bag[i]
			local id = if e and i <= cap then e.id else nil
			local key = if id then Rarity.key(id, e.g) else nil
			if key ~= b.id then
				b.id = key
				b.icon:ClearAllChildren()
				if id then
					local vp = UIKit.viewport(Models.buildFishVariant(id, e.g), { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
					vp.Parent = b.icon
				end
			end
			if e and i <= cap then
				local f = Config.FISH_BY_ID[e.id]
				local rc = if e.g == "Gold" then Rarity.GOLD_COLOR else Config.RARITIES[f.rarity].color
				b.rarityColor = rc
				b.rarity.Text = if e.g then e.g else f.rarity
				b.rarity.TextColor3 = rc
				b.price.Text = shortMoney(e.v)
			else
				b.rarityColor = Color3.fromRGB(20, 25, 45)
				b.rarity.Text = ""
				b.price.Text = ""
			end
		end
		backpackBtn.Visible = d.bagCap > Config.HOTBAR_SLOTS
		backpackBtn.Text = string.format("🎒\n%d/%d", #d.bag, d.bagCap)
	end
	-- keep the highlighted box in step with the fish the server says we hold
	local held = player:GetAttribute("HeldFish")
	if not held or held == "" then
		selected = nil
	elseif not (selected and d.bag[selected] and d.bag[selected].id == held) then
		selected = nil
		for i = 1, cap do
			if d.bag[i] and d.bag[i].id == held then
				selected = i
				break
			end
		end
	end
	paintSelection()
end

function Hotbar.init(gui: ScreenGui, openBagWindow: () -> ())
	openBag = openBagWindow
	bar = new("Frame", {
		Name = "Hotbar",
		Parent = gui,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.fromOffset(Config.HOTBAR_SLOTS * (BOX + GAP) + 70, BOX + 10),
		BackgroundTransparency = 1,
	}, {
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, GAP), HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Bottom, SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	for i = 1, Config.HOTBAR_SLOTS do
		makeBox(i)
	end
	backpackBtn = button({ Name = "Backpack", Parent = bar, LayoutOrder = 99, Text = "🎒", Size = UDim2.fromOffset(56, BOX + 10), BackgroundColor3 = Color3.fromRGB(90, 200, 120), Visible = false })
	backpackBtn.Activated:Connect(function()
		if openBag then
			openBag()
		end
	end)
	-- number keys 1-0 (Input Action System)
	local ctx = ReplicatedStorage:WaitForChild("Inputs"):WaitForChild("Gameplay")
	for i = 1, Config.HOTBAR_SLOTS do
		local a = ctx:WaitForChild("Hotbar" .. i) :: InputAction
		a.Pressed:Connect(function()
			press(i)
		end)
	end
	State.onChanged(render)
	player:GetAttributeChangedSignal("HeldFish"):Connect(function()
		if State.data then
			render(State.data)
		end
	end)
end

return Hotbar
