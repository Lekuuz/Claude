--!strict
-- Sound hooks. Every sound in the game goes through Sfx.play(name); ids live in Config.SFX.
-- Uses the Audio API: AudioPlayer -> Wire -> AudioDeviceOutput (2D).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage.Shared.Config)

local Sfx = {}
local players: { [string]: { AudioPlayer } } = {}
local nextIdx: { [string]: number } = {}
local output: AudioDeviceOutput
local music: AudioPlayer? = nil
local musicOn = true
local sfxOn = true

local function makePlayer(asset: string, name: string): AudioPlayer
	local ap = Instance.new("AudioPlayer")
	ap.Name = name
	ap.Asset = asset
	ap.Parent = SoundService
	local w = Instance.new("Wire")
	w.SourceInstance = ap
	w.TargetInstance = output
	w.Parent = ap
	return ap
end

function Sfx.init()
	output = Instance.new("AudioDeviceOutput")
	output.Name = "FishTossOutput"
	output.Parent = SoundService
	-- 3 voices per effect so quick repeats overlap instead of cutting off
	for name, asset in Config.SFX do
		players[name] = {}
		nextIdx[name] = 1
		for i = 1, 3 do
			table.insert(players[name], makePlayer(asset, "Sfx_" .. name .. i))
		end
	end
	-- MUSIC: two players crossfade. Playlist track changes every MUSIC_SWITCH_TIME; the rain
	-- event has its own track.
	local a = makePlayer(Config.MUSIC_PLAYLIST[1], "MusicA")
	local b = makePlayer(Config.MUSIC_PLAYLIST[2], "MusicB")
	for _, p in { a, b } do
		p.Looping = true
		p.Volume = 0
	end
	local current, other = a, b
	local currentAsset = ""
	local function playTrack(asset: string)
		if asset == currentAsset then
			return
		end
		currentAsset = asset
		other.Asset = asset
		other.TimePosition = 0
		other:Play()
		local from, to = current, other
		current, other = other, current
		music = to
		task.spawn(function()
			for i = 1, 30 do
				local t = i / 30
				local target = if musicOn then Config.MUSIC_VOLUME else 0
				to.Volume = target * t
				from.Volume = math.min(from.Volume, target * (1 - t))
				task.wait(0.08)
			end
			from:Stop()
		end)
	end
	task.delay(1, function()
		local idx = 1
		local switchAt = os.clock() + Config.MUSIC_SWITCH_TIME
		while true do
			if workspace:GetAttribute("EventActive") == true then
				playTrack(Config.MUSIC_EVENT)
			else
				if os.clock() >= switchAt then
					idx = idx % #Config.MUSIC_PLAYLIST + 1
					switchAt = os.clock() + Config.MUSIC_SWITCH_TIME
				end
				playTrack(Config.MUSIC_PLAYLIST[idx])
			end
			task.wait(1)
		end
	end)
end

function Sfx.setMusicEnabled(on: boolean)
	musicOn = on
	if music then
		music.Volume = if on then Config.MUSIC_VOLUME else 0
	end
end

function Sfx.setSfxEnabled(on: boolean)
	sfxOn = on
end

function Sfx.play(name: string, volume: number?, pitch: number?)
	local list = players[name]
	if not list or not sfxOn then
		return
	end
	local i = nextIdx[name]
	nextIdx[name] = i % #list + 1
	local ap = list[i]
	ap.Volume = volume or 0.6
	ap.PlaybackSpeed = pitch or 1
	ap.TimePosition = 0
	ap:Play()
end

-- play any asset id (rarity reveal sounds live in Shared.Rarity); players are created on first use
local assetPlayers: { [string]: { list: { AudioPlayer }, nextIdx: number } } = {}
function Sfx.playAsset(asset: string, volume: number?, pitch: number?)
	if not sfxOn or asset == "" or not output then
		return
	end
	local e = assetPlayers[asset]
	if not e then
		e = { list = {}, nextIdx = 1 }
		for i = 1, 2 do
			table.insert(e.list, makePlayer(asset, "SfxAsset" .. i))
		end
		assetPlayers[asset] = e
	end
	local ap = e.list[e.nextIdx]
	e.nextIdx = e.nextIdx % #e.list + 1
	ap.Volume = volume or 0.6
	ap.PlaybackSpeed = pitch or 1
	ap.TimePosition = 0
	ap:Play()
end

function Sfx.setMusicVolume(v: number)
	if music then
		music.Volume = v
	end
end

return Sfx
