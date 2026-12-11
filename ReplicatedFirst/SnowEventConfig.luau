--!strict
-- SNOW EVENT CONFIG - the one place for the winter event (visual / UI only, no gameplay).
-- It lives in ReplicatedFirst so the loading screen can read it before anything else loads.
-- Turn the event off, change its end time or reskin it here; the UI code reads everything
-- from this module.
--   ENABLED = false     -> default look everywhere (Roblox loading screen, normal HUD)
--   after ENDS_AT       -> same as off (banner hides, snow stops, HUD goes back to normal)
local RunService = game:GetService("RunService")

local SnowEvent = {}

SnowEvent.ENABLED = true
SnowEvent.NAME = "Snowfall Splash"
-- when the event ends (UTC). The banner counts down to this.
SnowEvent.ENDS_AT = DateTime.fromUniversalTime(2027, 1, 8, 18, 0, 0).UnixTimestamp

-- PALETTE ----------------------------------------------------------------------------------
-- Rarity colours (Common..Mythic, gold, rainbow) are never taken from here: they stay as they
-- are and are drawn on dark glass or with a dark outline so the snow look can't wash them out.
SnowEvent.PALETTE = {
	deep = Color3.fromRGB(16, 38, 88), -- gradient top, loading background, cutscene dim
	ice = Color3.fromRGB(196, 228, 255), -- gradient bottom
	frost = Color3.fromRGB(226, 242, 255), -- frosted panel tint
	panelBlend = 0.55, -- how far panel colours move toward frost (0 = keep, 1 = all frost)
	buttonBlend = 0.3, -- buttons keep more of their own colour so they stay recognisable
	panelTransparency = 0.12, -- frosted panels are at least this see-through
	gradientBottom = Color3.fromRGB(200, 222, 248), -- bottom of the frosted panel shine
	stroke = Color3.fromRGB(135, 190, 255), -- soft blue outline
	strokeThickness = 2.5,
	text = Color3.new(1, 1, 1),
	textOutline = Color3.fromRGB(12, 30, 68), -- subtle dark outline under white text
	accent = Color3.fromRGB(125, 215, 255), -- timer, highlights
	glass = Color3.fromRGB(18, 40, 84), -- dark frosted glass (behind rarity text)
	glassTransparency = 0.22,
	-- charge bar fill, bottom -> top
	meter = {
		Color3.fromRGB(150, 205, 255),
		Color3.fromRGB(80, 170, 255),
		Color3.fromRGB(60, 120, 255),
		Color3.fromRGB(235, 250, 255), -- the top (best power) glows white
	},
	-- zone banners still change colour every time, but only inside this icy hue band
	zoneHueMin = 0.47, -- cyan
	zoneHueMax = 0.83, -- violet
}

-- ASSETS (PLACEHOLDERS - replace with your own uploads) -------------------------------------
SnowEvent.ASSETS = {
	-- soft round snowflake, white on transparent. Placeholder: Roblox's built-in soft puff texture.
	snowflake = "rbxassetid://120508275660043",
	-- second snowflake shape for variety (placeholder: built-in sparkle texture)
	snowflakeAlt = "rbxassetid://129649957471773",
	-- game logo for the loading screen. Empty = a text logo ("Throw Food For Fishes") is drawn instead.
	logo = "",
}
SnowEvent.ICON = "❄️" -- HUD icon (text emoji, no upload needed)

-- LOADING SCREEN ----------------------------------------------------------------------------
SnowEvent.LOADING = {
	MIN_TIME = 3, -- seconds the screen stays up at least (no flash)
	FADE_TIME = 0.8,
	TIP_INTERVAL = 3,
	READY_TIMEOUT = 20, -- never wait longer than this for the game to be ready
	STUDIO_TEST_DELAY = 0, -- Studio only: seconds of simulated slow loading (0 = off)
	MAX_FLAKES = 70,
	TIPS = {
		"Throw farther to reach deeper, rarer zones.",
		"Hold to charge - let go at the top of the bar for the longest throw.",
		"Gold fish are worth 5x, Rainbow fish 25x!",
		"Put fish on the slots in your base to earn money every second.",
		"Lucky Rain gives everyone 1.5x luck - watch the timer!",
		"Better food = better odds. Check the shop.",
	},
}

-- HUD SNOW ---------------------------------------------------------------------------------
SnowEvent.HUD = {
	OVERLAY_FLAKES = 28, -- subtle 2D snowfall over the world (max)
	WORLD_SNOW_MAX_PARTICLES = 260, -- 3D snowfall around the camera (max alive at once)
	WORLD_SNOW_LIFETIME = 7,
}

-- EVENT REWARD (PLACEHOLDER) ----------------------------------------------------------------
-- Shown on the HUD. Not a real currency yet: the value comes from SnowTheme.setRewardValue(),
-- which nothing calls yet - hook it into the existing coin system later.
SnowEvent.REWARD = {
	NAME = "Snow Coins",
	PLACEHOLDER_VALUE = 0,
}

------------------------------------------------------------------------------------------
-- end time; in Studio a test can override it with the workspace attribute SnowEventEndsAt
function SnowEvent.endsAt(): number
	if RunService:IsStudio() then
		local o = workspace:GetAttribute("SnowEventEndsAt")
		if type(o) == "number" and o > 0 then
			return o
		end
	end
	return SnowEvent.ENDS_AT
end

function SnowEvent.isActive(now: number?): boolean
	return SnowEvent.ENABLED and (now or os.time()) < SnowEvent.endsAt()
end

return SnowEvent
