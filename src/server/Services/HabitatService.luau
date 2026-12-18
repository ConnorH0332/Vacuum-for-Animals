--!strict
-- Habitat projections: visible owned animals rebuilt from committed records,
-- keyed by animalId (never cloned per CharacterAdded). Owned animals stay
-- confined to their pen region and can never be targeted by a vacuum (they
-- are not in the wild registry and carry Wild = false).

local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local SanctuaryStats = require(Shared.SanctuaryStats)
local CreatureBuilder = require(Shared.CreatureBuilder)

local HabitatService = {}
local deps: any

type Projection = {
	animalId: string,
	speciesId: string,
	penId: string,
	model: Model,
	localPos: Vector3, -- pen-local floor offset (x, z)
	dest: Vector3?,
	yaw: number,
	waitUntil: number,
}

local byPlayer: { [Player]: { [string]: Projection } } = {}
local rng = Random.new()
local folder: Folder

function HabitatService.Init(d)
	deps = d
end

local function penLayout(penId: string): any
	return (ZoneConfig.PlotLayout.Pens :: any)[penId]
end

-- Pen-local position -> world floor position.
local function worldFloor(plotId: string, penId: string, localPos: Vector3): Vector3
	local layout = penLayout(penId)
	local w = deps.PlotService.worldPoint(plotId, layout.center + Vector3.new(localPos.X, 0, localPos.Z))
	local f = deps.ZoneService.floorAt(w.X, w.Z, 20)
	return if f then f.position else Vector3.new(w.X, 0.5, w.Z)
end

local function randomPenPoint(penId: string): Vector3
	local layout = penLayout(penId)
	local hx, hz = layout.size.X / 2 - 4, layout.size.Z / 2 - 4
	return Vector3.new(rng:NextNumber(-hx, hx), 0, rng:NextNumber(-hz, hz))
end

local function placeProjection(plotId: string, proj: Projection)
	local floor = worldFloor(plotId, proj.penId, proj.localPos)
	local plotCF = ZoneConfig.plotCFrame(deps.PlotService.def(plotId))
	local _, plotYaw, _ = plotCF:ToOrientation()
	proj.model:PivotTo(CreatureBuilder.rootCFrameAt(proj.speciesId, floor, plotYaw + proj.yaw))
end

local function applyAttributes(proj: Projection, rec: any, ownerId: number)
	local m = proj.model
	m:SetAttribute("AnimalId", proj.animalId)
	m:SetAttribute("OwnerUserId", ownerId)
	m:SetAttribute("PenId", proj.penId)
	m:SetAttribute("CareState", rec.careState)
	m:SetAttribute("ReadyAt", rec.readyAt or 0)
	m:SetAttribute("PendingUnits", rec.pendingUnits or 0)
	m:SetAttribute("ResourceId", rec.pendingResourceId or "")
end

function HabitatService.reconcile(player: Player)
	local s = deps.StateService.getReady(player)
	if not s or not s.plotId then
		return
	end
	local plotId = s.plotId
	local projs = byPlayer[player]
	if not projs then
		projs = {}
		byPlayer[player] = projs
	end
	local plotFolder = folder:FindFirstChild(plotId)
	if not plotFolder then
		plotFolder = Instance.new("Folder")
		plotFolder.Name = plotId
		plotFolder.Parent = folder
	end
	-- Remove projections whose record moved or disappeared.
	for id, proj in projs do
		local rec = s.profile.animals[id]
		if not rec or rec.location ~= "Habitat" or rec.penId ~= proj.penId then
			proj.model:Destroy()
			projs[id] = nil
		end
	end
	-- Create missing projections; refresh attributes on all.
	for id, rec in s.profile.animals do
		if rec.location == "Habitat" and rec.penId then
			local proj = projs[id]
			if not proj then
				local ok, model = pcall(CreatureBuilder.build, rec.speciesId, rec.variantId)
				if ok then
					model.Name = rec.speciesId .. "_" .. string.sub(id, 1, 6)
					model:SetAttribute("Wild", false)
					proj = {
						animalId = id,
						speciesId = rec.speciesId,
						penId = rec.penId,
						model = model,
						localPos = randomPenPoint(rec.penId),
						dest = nil,
						yaw = rng:NextNumber(0, math.pi * 2),
						waitUntil = 0,
					}
					projs[id] = proj
					placeProjection(plotId, proj)
					model.Parent = plotFolder
				else
					-- Record stays authoritative; retried on the next reconcile.
					warn("[Habitat] projection build failed:", model)
				end
			end
			if proj then
				applyAttributes(proj, rec, player.UserId)
			end
		end
	end
	HabitatService.refreshPlotDisplays(player)
end

-- Pen signs and collector indicator (cosmetic; server values only).
function HabitatService.refreshPlotDisplays(player: Player)
	local s = deps.StateService.getReady(player)
	if not s or not s.plotId then
		return
	end
	local model = deps.PlotService.model(s.plotId)
	if not model then
		return
	end
	local now = os.time()
	local readyCount, readyUnits = 0, 0
	for _, rec in s.profile.animals do
		if rec.location == "Habitat" and (rec.careState == "Ready" or (rec.careState == "Producing" and (rec.readyAt or math.huge) <= now)) then
			readyCount += 1
			readyUnits += rec.pendingUnits or 0
		end
	end
	for _, penId in GameConfig.Pens.Ids do
		local n = #ProfileSchema.penOccupants(s.profile, penId)
		model:SetAttribute("Occupancy_" .. penId, n)
		model:SetAttribute("Capacity_" .. penId, SanctuaryStats.penCapacity(s.profile, penId))
	end
	model:SetAttribute("ReadyCycles", readyCount)
	model:SetAttribute("ReadyUnits", readyUnits)
end

function HabitatService.clear(player: Player)
	local projs = byPlayer[player]
	if projs then
		for _, proj in projs do
			proj.model:Destroy()
		end
	end
	byPlayer[player] = nil
end

function HabitatService.resetPlotDisplays(plotId: string)
	local model = deps.PlotService.model(plotId)
	if not model then
		return
	end
	for _, penId in GameConfig.Pens.Ids do
		model:SetAttribute("Occupancy_" .. penId, 0)
		model:SetAttribute("Capacity_" .. penId, 0)
	end
	model:SetAttribute("ReadyCycles", 0)
	model:SetAttribute("ReadyUnits", 0)
end

-- Finds a projection's world position (for feeding / collect FX).
function HabitatService.projectionPosition(player: Player, animalId: string): Vector3?
	local projs = byPlayer[player]
	local proj = projs and projs[animalId]
	return proj and proj.model.PrimaryPart and proj.model.PrimaryPart.Position
end

function HabitatService.Start()
	local runtime = workspace:FindFirstChild("Runtime") or Instance.new("Folder")
	runtime.Name = "Runtime"
	runtime.Parent = workspace
	local existing = runtime:FindFirstChild("HabitatCreatures")
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = "HabitatCreatures"
	folder.Parent = runtime

	local acc, displayAcc = 0, 0
	local interval = 1 / GameConfig.Habitat.TickRate
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		displayAcc += dt
		if acc < interval then
			return
		end
		local step = acc
		acc = 0
		local now = os.clock()
		for player, projs in byPlayer do
			local s = deps.StateService.get(player)
			local plotId = s and s.plotId
			if plotId then
				for _, proj in projs do
					if now >= proj.waitUntil then
						if not proj.dest then
							proj.dest = randomPenPoint(proj.penId)
						end
						local d = proj.dest :: Vector3
						local delta = d - proj.localPos
						local dist = delta.Magnitude
						if dist < 0.4 then
							proj.dest = nil
							proj.waitUntil = now + rng:NextNumber(2, 6)
						else
							local move = delta.Unit * math.min(dist, GameConfig.Habitat.WalkSpeed * step)
							proj.localPos += move
							proj.yaw = math.atan2(-move.X, -move.Z)
							placeProjection(plotId, proj)
						end
					end
				end
			end
		end
		if displayAcc >= 1 then
			displayAcc = 0
			for player in byPlayer do
				HabitatService.refreshPlotDisplays(player)
			end
		end
	end)
end

HabitatService.SpeciesConfig = SpeciesConfig
return HabitatService
