--!strict
-- Player settings on the client. The list of settings lives in Config.SETTINGS.
-- Modules read Settings.get(key) and can listen with Settings.onChanged.
-- Saving: the values are sent to the server, which only keeps known boolean keys.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)

local Settings = {}
local values: { [string]: boolean } = {}
local listeners: { (string, boolean) -> () } = {}
for _, st in Config.SETTINGS do
	values[st.key] = st.default
end

function Settings.get(key: string): boolean
	local v = values[key]
	if v == nil then
		return true
	end
	return v
end

function Settings.all(): { [string]: boolean }
	return table.clone(values)
end

function Settings.onChanged(fn: (string, boolean) -> ())
	table.insert(listeners, fn)
end

local function fire(key: string, v: boolean)
	for _, fn in listeners do
		task.spawn(fn, key, v)
	end
end

-- change one setting; save = send to the server
function Settings.set(key: string, v: boolean, save: boolean?)
	if values[key] == nil then
		return
	end
	values[key] = v
	fire(key, v)
	if save then
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		local r = remotes and remotes:FindFirstChild("Settings") :: RemoteEvent?
		if r then
			r:FireServer(values)
		end
	end
end

-- load the saved values from the server snapshot (fires every listener once)
function Settings.load(saved: { [string]: any }?)
	for _, st in Config.SETTINGS do
		local v = saved and saved[st.key]
		if type(v) == "boolean" then
			values[st.key] = v
		end
		fire(st.key, values[st.key])
	end
end

return Settings
