--!strict
-- Zone queries: capture-allowed meadow, safe zones, pockets, plot footprints,
-- floor raycasts and safe spawn sampling. Driven by ZoneConfig so authored
-- zones in a future map only need matching IDs and bounds.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local ZoneConfig = require(Shared.Config.ZoneConfig)

local ZoneService = {}
local deps: any

local floorParams = RaycastParams.new()
floorParams.FilterType = Enum.RaycastFilterType.Include
floorParams.IgnoreWater = false

local losParams = RaycastParams.new()
losParams.FilterType = Enum.RaycastFilterType.Include

function ZoneService.Init(d)
	deps = d
end

function ZoneService.Start()
	local world = workspace:WaitForChild("World")
	-- Floors: terrain + walkable authored ground. Animals, characters and
	-- decorative foliage (tagged NoFloor) are excluded via the Include list.
	local floors: { Instance } = { workspace.Terrain, world:WaitForChild("Ground") }
	for _, plot in world:WaitForChild("Plots"):GetChildren() do
		local f = plot:FindFirstChild("Floor")
		if f then
			table.insert(floors, f)
		end
	end
	floorParams.FilterDescendantsInstances = floors
	-- Line of sight blockers: terrain, buildings, fences, rocks. Foliage that
	-- should not block suction lives in World.Decor (excluded).
	losParams.FilterDescendantsInstances = { workspace.Terrain, world:WaitForChild("Ground"), world:WaitForChild("Blockers") }
end

function ZoneService.plotFootprintAt(pos: Vector3): string?
	for _, def in ZoneConfig.Plots do
		local localPos = ZoneConfig.plotCFrame(def):PointToObjectSpace(pos)
		local half = ZoneConfig.PlotLayout.Size / 2
		if math.abs(localPos.X) <= half.X + 1 and math.abs(localPos.Z) <= half.Z + 1 then
			return def.id
		end
	end
	return nil
end

function ZoneService.inHub(pos: Vector3): boolean
	return ZoneConfig.inBox(pos, ZoneConfig.Hub.center, ZoneConfig.Hub.size)
end

function ZoneService.inMeadow(pos: Vector3): boolean
	if not ZoneConfig.inBox(pos, ZoneConfig.Meadow.center, ZoneConfig.Meadow.size) then
		return false
	end
	return ZoneService.plotFootprintAt(pos) == nil
end

-- Capture is allowed only in the meadow (never hub, never plots).
function ZoneService.captureAllowed(pos: Vector3): boolean
	return ZoneService.inMeadow(pos)
end

function ZoneService.pocketAt(pos: Vector3, padding: number?): string?
	local pad = padding or 0
	for _, p in ZoneConfig.Pockets do
		if ZoneConfig.inBox(pos, p.center, p.size + Vector3.new(pad * 2, 0, pad * 2)) then
			return p.id
		end
	end
	return nil
end

-- Safe zones recharge the battery faster: hub, own plot, shed.
function ZoneService.isSafeFor(pos: Vector3, plotId: string?): boolean
	if ZoneService.inHub(pos) then
		return true
	end
	local fp = ZoneService.plotFootprintAt(pos)
	return fp ~= nil and fp == plotId
end

export type Floor = { position: Vector3, material: Enum.Material, normal: Vector3 }

function ZoneService.floorAt(x: number, z: number, fromY: number?): Floor?
	local origin = Vector3.new(x, (fromY or 80), z)
	local hit = workspace:Raycast(origin, Vector3.new(0, -200, 0), floorParams)
	if not hit then
		return nil
	end
	return { position = hit.Position, material = hit.Material, normal = hit.Normal }
end

function ZoneService.isWalkable(f: Floor): boolean
	return f.material ~= Enum.Material.Water and f.normal.Y > 0.7
end

-- Returns true if the segment is blocked by world geometry.
function ZoneService.segmentBlocked(a: Vector3, b: Vector3): boolean
	local dir = b - a
	if dir.Magnitude < 1e-3 then
		return false
	end
	local hit = workspace:Raycast(a, dir, losParams)
	return hit ~= nil
end

-- Samples a walkable point in a pocket, away from players and other animals.
function ZoneService.sampleSpawn(pocketId: string, rng: Random, minPlayerDist: number, occupied: { Vector3 }, near: Vector3?, nearRadius: number?): Vector3?
	local pocket = ZoneConfig.PocketById[pocketId]
	if not pocket then
		return nil
	end
	local Players = game:GetService("Players")
	for _ = 1, 12 do
		local x, z
		if near then
			local r = nearRadius or 8
			x = near.X + rng:NextNumber(-r, r)
			z = near.Z + rng:NextNumber(-r, r)
		else
			x = pocket.center.X + rng:NextNumber(-pocket.size.X / 2 + 3, pocket.size.X / 2 - 3)
			z = pocket.center.Z + rng:NextNumber(-pocket.size.Z / 2 + 3, pocket.size.Z / 2 - 3)
		end
		local candidate = Vector3.new(x, 0, z)
		if ZoneConfig.inBox(candidate, pocket.center, pocket.size + Vector3.new(4, 0, 4)) and ZoneService.inMeadow(candidate) then
			local f = ZoneService.floorAt(x, z)
			if f and ZoneService.isWalkable(f) then
				local ok = true
				for _, plr in Players:GetPlayers() do
					local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
					if hrp and (hrp.Position - f.position).Magnitude < minPlayerDist then
						ok = false
						break
					end
				end
				if ok then
					for _, o in occupied do
						if (o - f.position).Magnitude < 3 then
							ok = false
							break
						end
					end
				end
				-- headroom check
				if ok and ZoneService.segmentBlocked(f.position + Vector3.new(0, 0.5, 0), f.position + Vector3.new(0, 5, 0)) then
					ok = false
				end
				if ok then
					return f.position
				end
			end
		end
	end
	return nil
end

return ZoneService
