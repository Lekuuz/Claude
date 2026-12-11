--!strict
-- Makes the spawn area bigger. The map is built in Studio; this stretches everything behind the
-- cliff edge (bases, walkway, plaza, booths, walls, snow piles) once at server start, using
-- Config.SPAWN_LAYOUT. It runs before GameServer touches the map and before any player joins,
-- so every script (server and client) only ever sees the bigger layout.
--
-- How a piece of the map is treated:
--   * long, straight parts (ground, fence rails, walls, paths) are stretched along their length
--   * small parts (posts, lamps, slot pads...) keep their size and only move
--   * props (booths, leaderboard, signs, statues, trees, snow piles: any small model) move as one
--     piece, so they never get squashed
--   * slot pads always keep their size: a base has the same slots, with more room around them
--   * the sea, the throw spot and the zones are never touched
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local L = Config.SPAWN_LAYOUT
local SX, SZ, C = L.SCALE_X, L.SCALE_Z, L.ANCHOR_Z

-- never touched (sea side of the map)
local SKIP = { Underwater = true, ZoneRocks = true, ThrowSpot = true, Water = true, Sea = true, Zones = true }
-- always moved as one piece, whatever their size
local RIGID = { SellBooth = true, ShopBooth = true, Leaderboard = true, VIPStatue = true, SignAnchor = true, SpawnPoint = true, SlotFish = true }
-- parts inside these keep their size (only move)
local KEEP_SIZE = { Slots = true }

local STRETCH_MIN = 6 -- a part at least this long along X / Z is stretched along that axis
local SMALL_MODEL = 16 -- models up to this wide (and deep) are props: moved as one piece
local SEA_Z = Config.SHORE_Z + 40 -- parts reaching further out than this belong to the sea

local function fx(x: number): number
	return x * SX
end

local function fz(z: number): number
	return if z < C then C + (z - C) * SZ else z
end

-- world X / Z extent of a part (its bounding box on the ground)
local function extents(cf: CFrame, size: Vector3): (number, number)
	local r, u, b = cf.RightVector, cf.UpVector, cf.LookVector
	local ex = math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(b.X) * size.Z
	local ez = math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(b.Z) * size.Z
	return ex, ez
end

-- which local axis (1 = X, 2 = Y, 3 = Z) lines up with a world axis, if any
local function alignedAxis(cf: CFrame, world: Vector3): number?
	for i, v in { cf.RightVector, cf.UpVector, cf.LookVector } do
		if math.abs(v:Dot(world)) > 0.995 then
			return i
		end
	end
	return nil
end

local function withAxis(size: Vector3, axis: number, len: number): Vector3
	return Vector3.new(if axis == 1 then len else size.X, if axis == 2 then len else size.Y, if axis == 3 then len else size.Z)
end

local function inSpawnArea(cf: CFrame, size: Vector3): boolean
	local _, ez = extents(cf, size)
	local zmin, zmax = cf.Position.Z - ez / 2, cf.Position.Z + ez / 2
	return zmin < C + 0.5 and zmax <= SEA_Z
end

local function movePart(p: BasePart, keepSize: boolean)
	local cf, size = p.CFrame, p.Size
	if not inSpawnArea(cf, size) then
		return
	end
	local ex, ez = extents(cf, size)
	local pos = cf.Position
	local x0, x1 = pos.X - ex / 2, pos.X + ex / 2
	local z0, z1 = pos.Z - ez / 2, pos.Z + ez / 2
	local nx, nz = fx(pos.X), fz(pos.Z)
	-- only plain blocks / wedges are stretched; meshes and unions would look squashed
	local canStretch = not keepSize and (p.ClassName == "WedgePart" or p.ClassName == "CornerWedgePart" or (p:IsA("Part") and (p :: Part).Shape == Enum.PartType.Block))
	if canStretch then
		local ax = alignedAxis(cf, Vector3.xAxis)
		if ax and ex >= STRETCH_MIN then
			size = withAxis(size, ax, fx(x1) - fx(x0))
			nx = (fx(x0) + fx(x1)) / 2
		end
		local az = alignedAxis(cf, Vector3.zAxis)
		if az and ez >= STRETCH_MIN then
			size = withAxis(size, az, fz(z1) - fz(z0))
			nz = (fz(z0) + fz(z1)) / 2
		end
	end
	p.Size = size
	p.CFrame = cf.Rotation + Vector3.new(nx, pos.Y, nz)
end

local function moveRigid(m: PVInstance)
	local pivot = m:GetPivot()
	local cf, size
	if m:IsA("Model") then
		local ok, c, sz = pcall(m.GetBoundingBox, m)
		if not ok then
			return -- empty model: nothing to move
		end
		cf, size = c, sz
	else
		cf, size = pivot, Vector3.zero
	end
	if not inSpawnArea(cf, size) then
		return
	end
	-- the model's centre lands where the stretched map puts it
	local c = cf.Position
	local delta = Vector3.new(fx(c.X) - c.X, 0, fz(c.Z) - c.Z)
	m:PivotTo(pivot + delta)
end

local function isSmallModel(m: Model): boolean
	local ok, cf, size = pcall(m.GetBoundingBox, m)
	if not ok then
		return false
	end
	local ex, ez = extents(cf, size)
	return ex <= SMALL_MODEL and ez <= SMALL_MODEL
end

local function walk(inst: Instance, keepSize: boolean, top: boolean)
	for _, child in inst:GetChildren() do
		if SKIP[child.Name] and top then
			continue
		end
		local keep = keepSize or KEEP_SIZE[child.Name] == true
		if child:IsA("Model") then
			-- Base1..Base5, Fences, Fence1..3 etc. are big: walk into them. Props move whole.
			if RIGID[child.Name] or (not keep and isSmallModel(child)) and not child.Name:match("^Base%d+$") and not child.Name:match("^Fence") then
				moveRigid(child)
			else
				walk(child, keep, false)
			end
		elseif child:IsA("BasePart") then
			if RIGID[child.Name] then
				movePart(child, true)
				-- anything parented to it (prompts, attachments, billboards) moves along
			else
				movePart(child, keep)
			end
			walk(child, true, false) -- parts parented under a part (rare) keep their size
		elseif child:IsA("Folder") then
			walk(child, keep, false)
		end
	end
end

local MapLayout = {}

function MapLayout.apply(map: Instance)
	if not L.ENABLED or map:GetAttribute("SpawnLayoutApplied") then
		return
	end
	map:SetAttribute("SpawnLayoutApplied", true)
	-- welds would drag neighbours along while we move parts one by one: switch them off and
	-- back on afterwards (a WeldConstraint re-reads the new positions when it is re-enabled)
	local welds = {}
	for _, d in map:GetDescendants() do
		if d:IsA("WeldConstraint") and d.Enabled then
			d.Enabled = false
			table.insert(welds, d)
		end
	end
	walk(map, false, true)
	for _, w in welds do
		w.Enabled = true
	end
end

return MapLayout
