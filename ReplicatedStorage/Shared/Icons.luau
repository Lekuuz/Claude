--!strict
-- Hand-drawn icon set (flat colour + ink outline), uploaded as images. Used instead of emoji so the
-- UI has one consistent look on every device. Swap any id here to restyle an icon everywhere.
local Icons = {
	shop = "rbxassetid://104052795069487",
	bag = "rbxassetid://75679595765434",
	index = "rbxassetid://136495034042194",
	passes = "rbxassetid://72628370535586",
	daily = "rbxassetid://77888665803967",
	settings = "rbxassetid://113583805413277",
	coin = "rbxassetid://78050447738181",
	sell = "rbxassetid://113069191975865",
	strength = "rbxassetid://110857411979690",
	income = "rbxassetid://128823536051746",
	fish = "rbxassetid://134589748914642",
	snow = "rbxassetid://103275606611527",
	lock = "rbxassetid://133705364304580",
	flake = "rbxassetid://120508275660043",
	flakeSoft = "rbxassetid://129649957471773",
	bolt = "rbxassetid://108801487628409",
	castle = "rbxassetid://124672852951772",
	clover = "rbxassetid://88449509337686",
	diver = "rbxassetid://109713469716659",
	house = "rbxassetid://124127237637017",
	star = "rbxassetid://140311159688408",
	tag = "rbxassetid://74104825710989",
	target = "rbxassetid://115271575101387",
	time = "rbxassetid://93290830221105",
	up = "rbxassetid://105390862219796",
}

-- icon per skill / boost / shop tab (ids from Config)
Icons.SKILL = { ThrowPower = "strength", AimControl = "target", CatchLuck = "clover", MoneyBoost = "coin", DepthDiver = "diver", LuckyFood = "star" } :: { [string]: string }
Icons.BOOST = { Money2x = "coin", LuckyBait = "clover", MegaArm = "strength" } :: { [string]: string }
Icons.PASS = { Money2x = "coin", Power2x = "bolt", LuckyFish = "clover", AutoThrow = "settings", VIP = "star", Bag50 = "bag", StealFish = "lock" } :: { [string]: string }

-- wide artwork behind gamepass cards (2:1)
Icons.PASS_ART = {
	Money2x = "rbxassetid://78676036099249",
	Power2x = "rbxassetid://124793297115378",
	LuckyFish = "rbxassetid://76491502852392",
	AutoThrow = "rbxassetid://79972229791238",
	VIP = "rbxassetid://103357742435848",
	Bag50 = "rbxassetid://125948477296463",
	StealFish = "rbxassetid://96570694350271",
} :: { [string]: string }

-- ImageLabel helper: square icon, no background, keeps its aspect ratio
function Icons.image(id: string, props: { [string]: any }?): ImageLabel
	local img = Instance.new("ImageLabel")
	img.BackgroundTransparency = 1
	img.ScaleType = Enum.ScaleType.Fit
	img.Image = (Icons :: any)[id] or id
	if props then
		for k, v in props do
			(img :: any)[k] = v
		end
	end
	return img
end

return Icons
