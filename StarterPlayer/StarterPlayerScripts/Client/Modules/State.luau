--!strict
-- Latest server snapshot of the local player's data + tiny signal helpers.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local State = {}
State.data = nil :: any
State.busy = false -- true while a throw sequence is running

local listeners: { (any) -> () } = {}
local actionListeners: { (any) -> () } = {}
local notifyListeners: { (any) -> () } = {}

function State.onChanged(fn: (any) -> ())
	table.insert(listeners, fn)
	if State.data then
		task.spawn(fn, State.data)
	end
end

function State.onAction(fn: (any) -> ())
	table.insert(actionListeners, fn)
end

function State.onNotify(fn: (any) -> ())
	table.insert(notifyListeners, fn)
end

function State.remotes(): Folder
	return ReplicatedStorage:WaitForChild("Remotes") :: Folder
end

function State.remote(name: string): RemoteEvent
	return State.remotes():WaitForChild(name) :: RemoteEvent
end

function State.init()
	State.remote("DataSync").OnClientEvent:Connect(function(data)
		State.data = data
		for _, fn in listeners do
			task.spawn(fn, data)
		end
	end)
	State.remote("ActionResult").OnClientEvent:Connect(function(res)
		for _, fn in actionListeners do
			task.spawn(fn, res)
		end
	end)
	State.remote("Notify").OnClientEvent:Connect(function(msg)
		for _, fn in notifyListeners do
			task.spawn(fn, msg)
		end
	end)
end

return State
