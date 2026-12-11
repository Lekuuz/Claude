--!strict
-- Client entry point. Everything here is presentation + input intent; the server decides outcomes.
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local modules = script:WaitForChild("Modules")
local State = require(modules:WaitForChild("State"))
local Sfx = require(modules:WaitForChild("Sfx"))
local Hud = require(modules:WaitForChild("Hud"))
local Panels = require(modules:WaitForChild("Panels"))
local FishSim = require(modules:WaitForChild("FishSim"))
local Effects = require(modules:WaitForChild("Effects"))
local ThrowController = require(modules:WaitForChild("ThrowController"))
local World = require(modules:WaitForChild("World"))
local Settings = require(modules:WaitForChild("Settings"))
local Hotbar = require(modules:WaitForChild("Hotbar"))
local Daily = require(modules:WaitForChild("Daily"))
local Tutorial = require(modules:WaitForChild("Tutorial"))
local SnowTheme = require(modules:WaitForChild("SnowTheme"))
-- optional: if FishAnim is missing or broken the game still runs (fish just don't animate)
local FishAnim = nil
do
	local fa = modules:WaitForChild("FishAnim", 5)
	if fa then
		local ok, mod = pcall(require, fa)
		if ok then
			FishAnim = mod
		else
			warn("[Client] FishAnim failed to load:", mod)
		end
	else
		warn("[Client] FishAnim ModuleScript not found in Client > Modules - fish won't animate")
	end
end
local Prompts = require(modules:WaitForChild("Prompts"))

local player = Players.LocalPlayer

-- our own leaderboard sits in the top right, so hide the default player list
task.spawn(function()
	for _ = 1, 10 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
		end)
		if ok then
			break
		end
		task.wait(0.5)
	end
end)

Sfx.init()
Prompts.init()
Effects.init()
FishSim.init()
if FishAnim then
	local ok, err = pcall(FishAnim.init) -- swim animation for every fish model
	if not ok then
		warn("[Client] FishAnim.init failed:", err)
	end
end
World.init()
local hudGui = player:WaitForChild("PlayerGui"):WaitForChild("MainHUD") :: ScreenGui
Hud.init(hudGui)
Panels.init(hudGui)
ThrowController.init(hudGui)
Hotbar.init(hudGui, function()
	Panels.open("Bag")
end)
Daily.init(hudGui, Hud.buttons.Daily)
Tutorial.init(hudGui, {
	isPanelOpen = function(name: string): boolean
		return Panels.current() == name
	end,
	onFinish = Daily.maybeShowOnJoin,
})
-- snow event look (does nothing when the event is off / over; see ReplicatedFirst.SnowEventConfig)
SnowTheme.init(hudGui)
-- settings that belong to other modules
Settings.onChanged(function(key: string, on: boolean)
	if key == "music" then
		Sfx.setMusicEnabled(on)
	elseif key == "sfx" then
		Sfx.setSfxEnabled(on)
	elseif key == "low" then
		World.setLowGraphics(on)
	end
end)
State.init()
