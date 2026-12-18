--!strict
-- Zone queries: capture-allowed meadow, safe zones, pockets, plot footprints,
-- floor raycasts and safe spawn sampling. Driven by ZoneConfig so authored
-- zones in a future map only need matching IDs and bounds.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local ZoneConfig = require(Shared.Config.ZoneConfig)
local RegionConfig = require(Shared.Config.RegionConfig)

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

-- Plot footprints are asymmetric about the plot CFrame (local Z -40..90).
function ZoneService.plotFootprintAt(pos: Vector3): string?
	local mn, mx = ZoneConfig.PlotLayout.FootprintMin, ZoneConfig.PlotLayout.FootprintMax
	for _, def in ZoneConfig.Plots do
		local l = ZoneConfig.plotCFrame(def):PointToObjectSpace(pos)
		if l.X >= mn.X - 1 and l.X <= mx.X + 1 and l.Z >= mn.Z - 1 and l.Z <= mx.Z + 1 then
			return def.id
		end
	end
	return nil
end

function ZoneService.inHub(pos: Vector3): boolean
	return ZoneConfig.inBox(pos, ZoneConfig.Hub.center, ZoneConfig.Hub.size)
end

-- Wild region at a position (3D membership), excluding plot footprints.
-- Plot, hub and station checks take precedence over broad region bounds.
function ZoneService.regionAt(pos: Vector3): string?
	if ZoneService.plotFootprintAt(pos) ~= nil then
		return nil
	end
	return RegionConfig.regionAt(pos)
end

function ZoneService.inRegion(pos: Vector3, regionId: string): boolean
	return ZoneService.regionAt(pos) == regionId
end

-- Phase 1 name kept for callers that only mean the starter meadow.
function ZoneService.inMeadow(pos: Vector3): boolean
	return ZoneService.inRegion(pos, "meadow")
end

-- Trail station whose pad radius contains pos (flat distance), or nil.
function ZoneService.stationAt(pos: Vector3, extra: number?): string?
	for _, st in RegionConfig.Stations do
		local d = Vector3.new(pos.X - st.position.X, 0, pos.Z - st.position.Z).Magnitude
		if d <= st.radius + (extra or 0) and math.abs(pos.Y - st.position.Y) < 12 then
			return st.id
		end
	end
	return nil
end

local function inStationNoCapture(pos: Vector3): boolean
	for _, st in RegionConfig.Stations do
		if st.noCaptureRadius > 0 and Vector3.new(pos.X - st.position.X, 0, pos.Z - st.position.Z).Magnitude <= st.noCaptureRadius then
			return true
		end
	end
	return false
end

-- Capture is allowed in wild regions only (never hub, plots or the area
-- around a trail station). Region ACL is checked separately per player.
function ZoneService.captureAllowed(pos: Vector3): boolean
	return ZoneService.regionAt(pos) ~= nil and not inStationNoCapture(pos)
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
	if ZoneService.inHub(pos) or ZoneService.stationAt(pos, 4) ~= nil then
		return true
	end
	local fp = ZoneService.plotFootprintAt(pos)
	return fp ~= nil and fp == plotId
end

export type Floor = { position: Vector3, material: Enum.Material, normal: Vector3, water: boolean }

function ZoneService.floorAt(x: number, z: number, fromY: number?): Floor?
	local origin = Vector3.new(x, (fromY or 80), z)
	local hit = workspace:Raycast(origin, Vector3.new(0, -200, 0), floorParams)
	if not hit then
		return nil
	end
	return { position = hit.Position, material = hit.Material, normal = hit.Normal, water = hit.Instance:GetAttribute("Water") == true }
end

function ZoneService.isWalkable(f: Floor): boolean
	return f.material ~= Enum.Material.Water and not f.water and f.normal.Y > 0.7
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
	local regionId = RegionConfig.PocketRegion[pocketId] or "meadow"
	local floorY = pocket.floorY -- nil: natural terrain (meadow hill), no level check
	for _ = 1, 12 do
		local x, z
		if near then
			local r = nearRadius or 8
			x = near.X + rng:NextNumber(-r, r)
			z = near.Z + rng:NextNumber(-r, r)
		elseif pocket.spawnAreas and #pocket.spawnAreas > 0 then
			-- Independent spawn sub-areas (terraces): pick one, then a point.
			local area = pocket.spawnAreas[rng:NextInteger(1, #pocket.spawnAreas)]
			x = area.center.X + rng:NextNumber(-area.size.X / 2, area.size.X / 2)
			z = area.center.Z + rng:NextNumber(-area.size.Z / 2, area.size.Z / 2)
		else
			x = pocket.center.X + rng:NextNumber(-pocket.size.X / 2 + 3, pocket.size.X / 2 - 3)
			z = pocket.center.Z + rng:NextNumber(-pocket.size.Z / 2 + 3, pocket.size.Z / 2 - 3)
		end
		local candidate = Vector3.new(x, (floorY or 0) + 1, z)
		if ZoneConfig.inBox(candidate, pocket.center, pocket.size + Vector3.new(4, 0, 4)) and ZoneService.inRegion(candidate, regionId) and not inStationNoCapture(candidate) then
			local f = ZoneService.floorAt(x, z)
			-- Must land on the pocket's own floor level (never below a terrace
			-- edge or on top of a rock).
			if f and ZoneService.isWalkable(f) and (floorY == nil or math.abs(f.position.Y - floorY) <= 1.5) then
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
