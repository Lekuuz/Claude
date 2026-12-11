--!strict
-- Swim animation for every fish model (world, base slots, catch cutscene, UI viewports).
-- Shared.Models tags each fish "AnimFish" and marks its moving parts with a rig (Rig, RigRest,
-- RigJoint, RigBend attributes). Every frame this bends the body in a wave, swings the tail,
-- flaps the side fins and sways dorsal fins / whiskers / tentacles - all relative to the fish's
-- Body part, so whatever moves the whole fish (swimmers, slot bobbing, cutscenes) keeps working.
-- Only fish near the camera (or shown in a visible viewport) are animated; low FPS / low graphics
-- shrink the range. Held fish (welded to a player) are left still.
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local Effects = require(script.Parent.Effects)

type RigPart = { part: BasePart, kind: string, rest: CFrame, joint: Vector3, bend: number }
type Rig = { model: Model, body: BasePart, parts: { RigPart }, phase: number, speed: number, scale: number, studBase: { [Texture]: number } }

local FishAnim = {}

local rigs: { [Model]: Rig } = {}
local RANGE = 140 -- studs from the camera

local function readRig(m: Model): Rig?
	local body = m.PrimaryPart
	if not body then
		return nil
	end
	local parts = {}
	local studBase = {}
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			local kind = p:GetAttribute("Rig")
			local rest = p:GetAttribute("RigRest")
			if type(kind) == "string" and typeof(rest) == "CFrame" then
				local joint = p:GetAttribute("RigJoint")
				local bend = p:GetAttribute("RigBend")
				table.insert(parts, {
					part = p,
					kind = kind,
					rest = rest,
					joint = if typeof(joint) == "Vector3" then joint else rest.Position,
					bend = if type(bend) == "number" then bend else 0,
				})
			end
			local tile = p:GetAttribute("StudTile")
			if type(tile) == "number" then
				for _, t in p:GetChildren() do
					if t:IsA("Texture") then
						studBase[t] = tile
					end
				end
			end
		end
	end
	local seed = 0
	for i = 1, #m.Name do
		seed = (seed * 17 + string.byte(m.Name, i)) % 1000
	end
	local r = Random.new(seed + math.floor(os.clock() * 1000) % 997)
	return { model = m, body = body, parts = parts, phase = r:NextNumber(0, math.pi * 2), speed = r:NextNumber(0.85, 1.15), scale = -1, studBase = studBase }
end

local function currentScale(r: Rig): number
	local base = r.model:GetAttribute("RigBodySize")
	if type(base) == "number" and base > 0 then
		return r.body.Size.X / base
	end
	return 1
end

-- stud texture tiles were sized for the unscaled fish: keep them the same size on the fish
local function fixStuds(r: Rig, s: number)
	for t, tile in r.studBase do
		if t.Parent then
			t.StudsPerTileU = tile * s
			t.StudsPerTileV = tile * s
		end
	end
end

local function about(j: Vector3, rot: CFrame): CFrame
	return CFrame.new(j) * rot * CFrame.new(-j)
end

local worldParts: { BasePart } = {}
local worldCFrames: { CFrame } = {}

local function animate(r: Rig, t: number, inWorld: boolean)
	local s = r.scale
	local w = (t * r.speed * 7) + r.phase
	local aBend = math.sin(w) * 0.16
	local aTail = math.sin(w - 1.1) * 0.5
	local aFin = math.sin(w * 1.3) * 0.45
	local aSway = math.sin(w * 0.8) * 0.12
	local bodyCF = r.body.CFrame
	for _, rp in r.parts do
		local cf = rp.rest
		local k = rp.kind
		if k == "tail" then
			cf = about(rp.joint, CFrame.Angles(0, aTail, 0)) * cf
		elseif k == "finL" then
			cf = about(rp.joint, CFrame.Angles(0, -aFin * 0.6, aFin)) * cf
		elseif k == "finR" then
			cf = about(rp.joint, CFrame.Angles(0, aFin * 0.6, -aFin)) * cf
		elseif k == "dorsal" then
			cf = about(rp.joint, CFrame.Angles(0, 0, aSway)) * cf
		elseif k == "whisker" then
			cf = about(rp.joint, CFrame.Angles(aSway, aSway * 1.5, 0)) * cf
		elseif k == "tentacle" then
			cf = about(rp.joint, CFrame.Angles(math.sin(w * 0.6 + rp.joint.X) * 0.35, 0, math.cos(w * 0.5 + rp.joint.Z) * 0.25)) * cf
		end
		if rp.bend ~= 0 then
			cf = CFrame.Angles(0, aBend * rp.bend, 0) * cf
		end
		-- the rig is stored for the unscaled fish: scale the offset, keep the rotation
		local final = bodyCF * (CFrame.new(cf.Position * s) * cf.Rotation)
		if inWorld then
			table.insert(worldParts, rp.part)
			table.insert(worldCFrames, final)
		else
			rp.part.CFrame = final
		end
	end
end

local function viewportOf(m: Model): ViewportFrame?
	return m:FindFirstAncestorWhichIsA("ViewportFrame")
end

local function shownOnScreen(vp: ViewportFrame): boolean
	local a: Instance? = vp
	while a and a:IsA("GuiObject") do
		if not a.Visible then
			return false
		end
		a = a.Parent
	end
	local sg = vp:FindFirstAncestorWhichIsA("LayerCollector")
	return sg ~= nil and sg.Enabled
end

local function track(m: Instance)
	if m:IsA("Model") and not rigs[m] then
		-- wait a step: the builder may still be scaling / placing it
		task.defer(function()
			if m.Parent and not rigs[m] then
				local r = readRig(m)
				if r then
					rigs[m] = r
				end
			end
		end)
	end
end

function FishAnim.init()
	for _, m in CollectionService:GetTagged("AnimFish") do
		track(m)
	end
	CollectionService:GetInstanceAddedSignal("AnimFish"):Connect(track)
	CollectionService:GetInstanceRemovedSignal("AnimFish"):Connect(function(m)
		rigs[m :: Model] = nil
	end)

	RunService.RenderStepped:Connect(function()
		local cam = workspace.CurrentCamera
		if not cam then
			return
		end
		local camPos = cam.CFrame.Position
		local range = RANGE * Effects.quality()
		local t = os.clock()
		table.clear(worldParts)
		table.clear(worldCFrames)
		for m, r in rigs do
			if not m.Parent or not r.body.Parent then
				rigs[m] = nil
				continue
			end
			-- size changes (ScaleTo after building, held fish, pets): refresh scale + studs
			local s = currentScale(r)
			if math.abs(s - r.scale) > 1e-3 then
				r.scale = s
				fixStuds(r, s)
			end
			if not r.body.Anchored then
				continue -- welded to a player (held fish): don't fight the welds
			end
			local vp = viewportOf(m)
			if vp then
				if shownOnScreen(vp) then
					animate(r, t, false)
				end
			elseif m:IsDescendantOf(workspace) and (r.body.Position - camPos).Magnitude < range then
				animate(r, t, true)
			end
		end
		if #worldParts > 0 then
			workspace:BulkMoveTo(worldParts, worldCFrames, Enum.BulkMoveMode.FireCFrameChanged)
		end
	end)
end

return FishAnim
