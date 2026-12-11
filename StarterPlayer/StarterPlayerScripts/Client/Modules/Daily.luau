--!nonstrict
-- Daily streak window: 7 days of rewards (Config.DAILY_REWARDS). Day 7 is a Legendary fish,
-- then the streak starts again at day 1. The server decides what you can claim.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local UIKit = require(script.Parent.UIKit)
local State = require(script.Parent.State)
local Sfx = require(script.Parent.Sfx)
local Settings = require(script.Parent.Settings)

local new, label, button, panel = UIKit.new, UIKit.label, UIKit.button, UIKit.panel

local Daily = {}

local window: Frame
local cards = {}
local claimBtn: TextButton
local info: TextLabel
local isOpen = false
local shownOnJoin = false
local receivedAt = 0

local ICON = { money = "💰", strength = "💪", fish = "🐟" }

local function fmtTime(sec: number): string
	sec = math.max(0, math.floor(sec))
	return string.format("%02d:%02d:%02d", sec // 3600, (sec % 3600) // 60, sec % 60)
end

local function secondsLeft(): number
	local d = State.data
	if not d or not d.daily then
		return 0
	end
	return d.daily.secondsLeft - (os.clock() - receivedAt)
end

local function render()
	local d = State.data
	if not d or not d.daily or not window then
		return
	end
	local st = d.daily
	local can = st.canClaim or secondsLeft() <= 0
	for i, c in cards do
		local claimed = i < st.day
		local today = i == st.day
		c.frame.BackgroundColor3 = if today then Color3.fromRGB(255, 225, 120) elseif claimed then Color3.fromRGB(120, 200, 130) else Color3.fromRGB(235, 240, 255)
		c.stroke.Color = if today then UIKit.GOLD else Color3.fromRGB(30, 40, 70)
		c.stroke.Thickness = if today then 5 else 3
		c.check.Visible = claimed
	end
	if can then
		claimBtn.Text = string.format("CLAIM DAY %d!", st.day)
		claimBtn.BackgroundColor3 = UIKit.GOOD
		claimBtn.AutoButtonColor = true
		info.Text = "Your reward is ready! Come back every day to keep the streak."
	else
		claimBtn.Text = "Next in " .. fmtTime(secondsLeft())
		claimBtn.BackgroundColor3 = Color3.fromRGB(120, 130, 160)
		claimBtn.AutoButtonColor = false
		info.Text = string.format("Day %d unlocks in 24 hours. Miss a day and the streak restarts.", st.day)
	end
end

local function build(gui: ScreenGui)
	window = panel({ Name = "Daily", Parent = gui, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(780, 380), BackgroundColor3 = Color3.fromRGB(255, 120, 170), Visible = false, ZIndex = 50 })
	label({ Parent = window, Text = "📅 DAILY STREAK", Position = UDim2.fromOffset(16, 8), Size = UDim2.new(1, -80, 0, 46), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 51 })
	local close = button({ Parent = window, Text = "X", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 10), Size = UDim2.fromOffset(42, 42), BackgroundColor3 = Color3.fromRGB(240, 70, 70), ZIndex = 52 })
	close.Activated:Connect(function()
		Daily.close()
	end)
	local row = new("Frame", { Parent = window, BackgroundTransparency = 1, Position = UDim2.fromOffset(14, 66), Size = UDim2.new(1, -28, 0, 190), ZIndex = 51 }, {
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	for i, r in Config.DAILY_REWARDS do
		local last = i == #Config.DAILY_REWARDS
		local f = new("Frame", { Parent = row, LayoutOrder = i, Size = UDim2.fromOffset(if last then 120 else 98, 186), BackgroundColor3 = Color3.fromRGB(235, 240, 255), ZIndex = 52 }, { UIKit.corner(12) })
		local st = UIKit.stroke(Color3.fromRGB(30, 40, 70), 3)
		st.Parent = f
		label({ Parent = f, Text = "DAY " .. i, Position = UDim2.fromOffset(4, 6), Size = UDim2.new(1, -8, 0, 26), TextColor3 = Color3.fromRGB(60, 70, 120), NoStroke = true, ZIndex = 53 })
		label({ Parent = f, Text = ICON[r.kind] or "🎁", Position = UDim2.fromOffset(4, 36), Size = UDim2.new(1, -8, 0, 70), NoStroke = true, ZIndex = 53 })
		local col = if r.rarity and Config.RARITIES[r.rarity] then Config.RARITIES[r.rarity].color else Color3.fromRGB(60, 70, 120)
		label({ Parent = f, Text = r.label, Position = UDim2.fromOffset(4, 112), Size = UDim2.new(1, -8, 0, 52), TextColor3 = col, TextWrapped = true, NoStroke = r.rarity == nil, ZIndex = 53 })
		local check = label({ Parent = f, Text = "✅", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, 4), Size = UDim2.fromOffset(26, 26), NoStroke = true, Visible = false, ZIndex = 54 })
		cards[i] = { frame = f, stroke = st, check = check }
	end
	info = label({ Parent = window, Text = "", Position = UDim2.fromOffset(16, 262), Size = UDim2.new(1, -32, 0, 28), ZIndex = 51 })
	claimBtn = button({ Parent = window, Text = "CLAIM", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -14), Size = UDim2.fromOffset(300, 56), ZIndex = 52 })
	claimBtn.Activated:Connect(function()
		local d = State.data
		if d and d.daily and (d.daily.canClaim or secondsLeft() <= 0) then
			Sfx.play("Click", 0.5)
			State.remote("Daily"):FireServer("claim")
		else
			Sfx.play("Error", 0.4)
		end
	end)
end

function Daily.open()
	if not window then
		return
	end
	isOpen = true
	window.Visible = true
	render()
end

function Daily.close()
	isOpen = false
	if window then
		window.Visible = false
	end
end

function Daily.isOpen(): boolean
	return isOpen
end

-- opened by the tutorial when it ends, and on join for players who already did it
function Daily.maybeShowOnJoin()
	local d = State.data
	if shownOnJoin or not d or not d.daily then
		return
	end
	shownOnJoin = true
	if d.daily.canClaim and Settings.get("dailyPopup") then
		Daily.open()
	end
end

function Daily.init(gui: ScreenGui, dailyButton: GuiButton?)
	build(gui)
	if dailyButton then
		dailyButton.Activated:Connect(function()
			if isOpen then
				Daily.close()
			else
				Daily.open()
			end
		end)
	end
	local settingsReady = false
	State.onChanged(function(d)
		receivedAt = os.clock()
		if dailyButton then
			local badge = dailyButton:FindFirstChild("Badge")
			if badge and d.daily then
				badge.Visible = d.daily.canClaim
			end
		end
		if isOpen then
			render()
		end
		-- first snapshot: returning players see the popup right away (new players after the tutorial)
		if not settingsReady then
			settingsReady = true
			if d.tutorialDone then
				task.delay(1.5, Daily.maybeShowOnJoin)
			end
		end
	end)
	State.onAction(function(res)
		if res.kind ~= "Daily" then
			return
		end
		if res.ok then
			Sfx.play("Rare", 0.5)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			if isOpen then
				render()
			end
		end
	end)
end

return Daily
