--!strict
-- Wild population controller + creature AI (server authoritative).
--
-- * Pockets start at their target population; vacancies are scheduled with
--   server RNG and filled with bounded retries (never a loop per frame).
-- * AI is a cheap steered wander on a fixed tick: Idle / Wander / Alert /
--   Flee / Recover, with floor raycasts, pocket bounds and stuck detection.
--   No PathfindingService per frame.
-- * Capture reservation is a non-yielding check-and-set: the first valid
--   session wins; owned/captured animals are never in this registry.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local CreatureBuilder = require(Shared.CreatureBuilder)
local RegionConfig = require(Shared.Config.RegionConfig)
local VariantConfig = require(Shared.Config.VariantConfig)

local WildlifeService = {}
local deps: any

local W = GameConfig.Wildlife

export type Entity = {
	id: string,
	speciesId: string,
	variantId: string,
	pocketId: string,
	regionId: string,
	model: Model,
	root: BasePart,
	pos: Vector3, -- floor position
	yaw: number,
	state: string,
	stateUntil: number,
	dest: Vector3?,
	fleeFrom: Vector3?,
	reservedBy: Player?,
	sessionId: number?,
	recoverUntil: number,
	noCaptureUntil: number,
	lastPos: Vector3,
	stuckTime: number,
	alive: boolean,
	captureStart: Vector3?,
}

local rng = Random.new()
-- Variant roll source; tests inject a deterministic function (Studio only).
local variantRoll: () -> number = function()
	return rng:NextNumber()
end
local migrateAt: { [string]: number } = {}
local entities: { [string]: Entity } = {}
local pocketActive: { [string]: number } = {}
local pocketPending: { [string]: { number } } = {}
local nextId = 0
local folder: Folder

function WildlifeService.Init(d)
	deps = d
end

local function setState(e: Entity, state: string, duration: number?)
	e.state = state
	e.stateUntil = os.clock() + (duration or 0)
	e.model:SetAttribute("State", state)
end

local function place(e: Entity)
	e.root.CFrame = CreatureBuilder.rootCFrameAt(e.speciesId, e.pos, e.yaw)
end

local function totalActive(): number
	local n = 0
	for _, c in pocketActive do
		n += c
	end
	return n
end

-- Public, read-only availability for release guidance (V14). Clients only
-- display it; the server re-checks every release.
local statusFolder: Configuration? = nil
local function publish(pocketId: string?)
	local f = statusFolder
	if not f then
		return
	end
	if pocketId then
		f:SetAttribute(pocketId .. "Active", pocketActive[pocketId] or 0)
	end
	f:SetAttribute("GlobalActive", totalActive())
end

local function occupiedPositions(): { Vector3 }
	local out = {}
	for _, e in entities do
		table.insert(out, e.pos)
	end
	return out
end

local function regionActive(regionId: string): number
	local n = 0
	local r = RegionConfig.ById[regionId]
	if r then
		for _, pid in r.pockets do
			n += pocketActive[pid] or 0
		end
	end
	return n
end

function WildlifeService.spawnAt(speciesId: string, pocketId: string, floorPos: Vector3, noCaptureFor: number?, variantId: string?): Entity?
	if totalActive() >= W.GlobalCap then
		return nil
	end
	local regionId = RegionConfig.PocketRegion[pocketId] or "meadow"
	local region = RegionConfig.ById[regionId]
	if region and regionActive(regionId) >= region.wildCap then
		return nil
	end
	local vid = variantId or "normal"
	nextId += 1
	local id = "w" .. nextId
	local model = CreatureBuilder.build(speciesId, vid)
	model.Name = speciesId .. "_" .. id
	model:SetAttribute("EntityId", id)
	model:SetAttribute("SpeciesId", speciesId)
	model:SetAttribute("VariantId", vid)
	model:SetAttribute("Wild", true)
	local e: Entity = {
		id = id,
		speciesId = speciesId,
		variantId = vid,
		pocketId = pocketId,
		regionId = regionId,
		model = model,
		root = model.PrimaryPart :: BasePart,
		pos = floorPos,
		yaw = rng:NextNumber(0, math.pi * 2),
		state = "Idle",
		stateUntil = 0,
		dest = nil,
		fleeFrom = nil,
		reservedBy = nil,
		sessionId = nil,
		recoverUntil = 0,
		noCaptureUntil = os.clock() + (noCaptureFor or 0),
		lastPos = floorPos,
		stuckTime = 0,
		alive = true,
		captureStart = nil,
	}
	place(e)
	model.Parent = folder
	entities[id] = e
	pocketActive[pocketId] = (pocketActive[pocketId] or 0) + 1
	publish(pocketId)
	setState(e, "Idle", rng:NextNumber(W.IdleMin, W.IdleMax))
	return e
end

local function pickSpecies(pocket: ZoneConfig.Pocket): string
	local total = 0
	for _, s in pocket.species do
		total += s.weight
	end
	local roll = rng:NextNumber(0, total)
	for _, s in pocket.species do
		roll -= s.weight
		if roll <= 0 then
			return s.id
		end
	end
	return pocket.species[1].id
end

local function trySpawnInPocket(pocket: ZoneConfig.Pocket, initial: boolean): boolean
	local pos = deps.ZoneService.sampleSpawn(pocket.id, rng, if initial then 0 else W.MinPlayerSpawnDistance, occupiedPositions())
	if not pos then
		return false
	end
	-- Exactly one variant roll per natural spawn (server RNG).
	local regionId = RegionConfig.PocketRegion[pocket.id] or "meadow"
	local vid = VariantConfig.rollFor(regionId, variantRoll())
	return WildlifeService.spawnAt(pickSpecies(pocket), pocket.id, pos, nil, vid) ~= nil
end

local function scheduleVacancy(pocketId: string)
	local pocket = ZoneConfig.PocketById[pocketId]
	if not pocket then
		return
	end
	local list = pocketPending[pocketId]
	if not list then
		list = {}
		pocketPending[pocketId] = list
	end
	table.insert(list, os.clock() + rng:NextNumber(pocket.respawnMin, pocket.respawnMax))
end

local function removeEntity(e: Entity, scheduleRespawn: boolean)
	if not e.alive then
		return
	end
	e.alive = false
	entities[e.id] = nil
	pocketActive[e.pocketId] = math.max(0, (pocketActive[e.pocketId] or 1) - 1)
	publish(e.pocketId)
	e.model:Destroy()
	if scheduleRespawn then
		scheduleVacancy(e.pocketId)
	end
end

function WildlifeService.get(id: string): Entity?
	return entities[id]
end

function WildlifeService.all(): { [string]: Entity }
	return entities
end

function WildlifeService.countInPocket(pocketId: string): number
	return pocketActive[pocketId] or 0
end

-- Can this entity be targeted by a new capture right now?
function WildlifeService.capturable(e: Entity): boolean
	local now = os.clock()
	return e.alive and e.reservedBy == nil and now >= e.recoverUntil and now >= e.noCaptureUntil and e.state ~= "Capturing" and e.state ~= "Recover"
end

-- Non-yielding check-and-set. First valid session wins.
function WildlifeService.reserve(e: Entity, player: Player, sessionId: number): boolean
	if not WildlifeService.capturable(e) then
		return false
	end
	e.reservedBy = player
	e.sessionId = sessionId
	e.captureStart = e.pos
	setState(e, "Capturing")
	return true
end

-- Puts the creature back on safe floor and resumes AI after a short recover.
function WildlifeService.releaseReservation(e: Entity)
	if not e.alive then
		return
	end
	e.reservedBy = nil
	e.sessionId = nil
	local f = deps.ZoneService.floorAt(e.pos.X, e.pos.Z, e.pos.Y + 10)
	if f and deps.ZoneService.isWalkable(f) and deps.ZoneService.inRegion(f.position, e.regionId) then
		e.pos = f.position
	elseif e.captureStart then
		e.pos = e.captureStart
	end
	e.captureStart = nil
	e.recoverUntil = os.clock() + GameConfig.Capture.RecoverSeconds
	e.model:ScaleTo(1)
	place(e)
	setState(e, "Recover", GameConfig.Capture.RecoverSeconds)
end

-- Called only after the capture transaction committed.
function WildlifeService.removeCaptured(e: Entity)
	removeEntity(e, true)
end

-- Controlled pull pose while capturing (driven by VacuumService).
function WildlifeService.setCapturePose(e: Entity, worldRootPos: Vector3, yaw: number, scale: number)
	if not e.alive then
		return
	end
	e.yaw = yaw
	local env = SpeciesConfig.ById[e.speciesId].envelope
	e.pos = worldRootPos - Vector3.new(0, env.Y / 2, 0)
	e.root.CFrame = CFrame.new(worldRootPos) * CFrame.Angles(0, yaw, 0)
	local s = math.clamp(scale, 0.6, 1)
	if math.abs(e.model:GetScale() - s) > 0.02 then
		e.model:ScaleTo(s)
	end
end

local function nearestPlayer(pos: Vector3, radius: number): Vector3?
	local best, bestD = nil, radius
	for _, plr in Players:GetPlayers() do
		local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if hrp then
			local d = (hrp.Position - pos).Magnitude
			if d < bestD then
				best, bestD = hrp.Position, d
			end
		end
	end
	return best
end

local function validStep(e: Entity, nextXZ: Vector3): Vector3?
	local pocket = ZoneConfig.PocketById[e.pocketId]
	local padded = pocket.size + Vector3.new(16, 0, 16)
	if not ZoneConfig.inBox(nextXZ, pocket.center, padded) or not deps.ZoneService.inRegion(Vector3.new(nextXZ.X, e.pos.Y + 1, nextXZ.Z), e.regionId) then
		return nil
	end
	local f = deps.ZoneService.floorAt(nextXZ.X, nextXZ.Z, e.pos.Y + 6)
	if not f or not deps.ZoneService.isWalkable(f) then
		return nil
	end
	if math.abs(f.position.Y - e.pos.Y) > 2.5 then
		return nil
	end
	return f.position
end

local function chooseWander(e: Entity): Vector3?
	local pocket = ZoneConfig.PocketById[e.pocketId]
	for _ = 1, 4 do
		local ang = rng:NextNumber(0, math.pi * 2)
		local dist = rng:NextNumber(W.WanderMin, W.WanderMax)
		local d = e.pos + Vector3.new(math.cos(ang) * dist, 0, math.sin(ang) * dist)
		-- Bias back toward the pocket center when near the edge.
		if not ZoneConfig.inBox(d, pocket.center, pocket.size) then
			d = e.pos:Lerp(Vector3.new(pocket.center.X, e.pos.Y, pocket.center.Z), 0.5)
		end
		if not deps.ZoneService.segmentBlocked(e.pos + Vector3.new(0, 1, 0), Vector3.new(d.X, e.pos.Y + 1, d.Z)) then
			return d
		end
	end
	return nil
end

local function moveToward(e: Entity, target: Vector3, speed: number, dt: number): boolean
	local delta = Vector3.new(target.X - e.pos.X, 0, target.Z - e.pos.Z)
	local dist = delta.Magnitude
	if dist < 0.5 then
		return false
	end
	local stepLen = math.min(dist, speed * dt)
	local dir = delta / dist
	local nextXZ = e.pos + dir * stepLen
	local floor = validStep(e, nextXZ)
	if not floor then
		return false
	end
	-- Occasional obstacle ray (cheap: only along the step).
	if deps.ZoneService.segmentBlocked(e.pos + Vector3.new(0, 1, 0), floor + Vector3.new(0, 1, 0) + dir * 0.8) then
		return false
	end
	e.pos = floor
	local targetYaw = math.atan2(-dir.X, -dir.Z)
	local diff = (targetYaw - e.yaw + math.pi) % (2 * math.pi) - math.pi
	e.yaw += diff * math.min(1, dt * 10)
	place(e)
	return true
end

local function tickEntity(e: Entity, dt: number, now: number)
	if e.state == "Capturing" then
		return
	end
	local species = SpeciesConfig.ById[e.speciesId]
	if e.state == "Recover" then
		if now >= e.stateUntil then
			setState(e, "Idle", rng:NextNumber(W.IdleMin, W.IdleMax))
		end
		return
	end
	-- Player proximity: glance or short evade (never a permanent flee).
	if e.state ~= "Flee" and e.state ~= "Alert" then
		local p = nearestPlayer(e.pos, W.AlertRadius)
		if p then
			if rng:NextNumber() < species.shyness then
				e.fleeFrom = p
				setState(e, "Flee", W.FleeSeconds)
			else
				local d = p - e.pos
				e.yaw = math.atan2(-d.X, -d.Z)
				place(e)
				setState(e, "Alert", 1.2)
			end
			return
		end
	end
	if e.state == "Idle" then
		if now >= e.stateUntil then
			e.dest = chooseWander(e)
			if e.dest then
				setState(e, "Wander", 8)
				e.stuckTime = 0
			else
				setState(e, "Idle", rng:NextNumber(W.IdleMin, W.IdleMax))
			end
		end
	elseif e.state == "Alert" then
		if now >= e.stateUntil then
			setState(e, "Idle", rng:NextNumber(0.5, 2))
		end
	elseif e.state == "Wander" then
		local moved = e.dest and moveToward(e, e.dest, species.walkSpeed, dt)
		if not moved then
			e.stuckTime += dt
		end
		if now >= e.stateUntil or (e.dest and (Vector3.new(e.dest.X, 0, e.dest.Z) - Vector3.new(e.pos.X, 0, e.pos.Z)).Magnitude < 0.6) or e.stuckTime > 0.6 then
			setState(e, "Idle", rng:NextNumber(W.IdleMin, W.IdleMax))
		end
	elseif e.state == "Flee" then
		local from = e.fleeFrom or e.pos
		local away = Vector3.new(e.pos.X - from.X, 0, e.pos.Z - from.Z)
		if away.Magnitude < 0.1 then
			away = Vector3.new(1, 0, 0)
		end
		-- Amberfox zigzags; others run straight.
		local dir = away.Unit
		if e.speciesId == "amberfox" then
			local wobble = math.sin(now * 9) * 0.7
			dir = (dir + Vector3.new(-dir.Z, 0, dir.X) * wobble).Unit
		end
		local moved = moveToward(e, e.pos + dir * 3, species.fleeSpeed, dt)
		if not moved or now >= e.stateUntil then
			setState(e, "Idle", rng:NextNumber(W.IdleMin, W.IdleMax))
		end
	end
	-- Out-of-bounds safety: return orphaned creatures to their pocket floor.
	if not deps.ZoneService.inRegion(e.pos + Vector3.new(0, 1, 0), e.regionId) then
		local pocket = ZoneConfig.PocketById[e.pocketId]
		local f = deps.ZoneService.floorAt(pocket.center.X, pocket.center.Z)
		if f then
			e.pos = f.position
			place(e)
		else
			removeEntity(e, true)
		end
	end
end

function WildlifeService.Start()
	local runtime = workspace:FindFirstChild("Runtime") or Instance.new("Folder")
	runtime.Name = "Runtime"
	runtime.Parent = workspace
	local existing = runtime:FindFirstChild("WildCreatures")
	if existing then
		existing:Destroy() -- stale wild models are never authoritative
	end
	folder = Instance.new("Folder")
	folder.Name = "WildCreatures"
	folder.Parent = runtime

	local status = game:GetService("ReplicatedStorage"):FindFirstChild("WildlifeStatus") :: Configuration?
	if not status then
		local c = Instance.new("Configuration")
		c.Name = "WildlifeStatus"
		c.Parent = game:GetService("ReplicatedStorage")
		status = c
	end
	statusFolder = status
	local st = status :: Configuration
	st:SetAttribute("GlobalCap", W.GlobalCap)
	for _, pocket in ZoneConfig.Pockets do
		st:SetAttribute(pocket.id .. "Cap", pocket.targetCount)
	end

	-- Initial prepopulation.
	for _, pocket in ZoneConfig.Pockets do
		pocketActive[pocket.id] = 0
		pocketPending[pocket.id] = {}
		migrateAt[pocket.id] = os.clock() + rng:NextNumber(W.MigrationMin, W.MigrationMax)
		for _ = 1, pocket.targetCount do
			if not trySpawnInPocket(pocket, true) then
				scheduleVacancy(pocket.id)
			end
		end
	end

	local acc = 0
	local interval = 1 / W.TickRate
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < interval then
			return
		end
		local step = math.min(acc, 0.25)
		acc = 0
		local now = os.clock()
		for _, e in entities do
			local ok, err = pcall(tickEntity, e, step, now)
			if not ok then
				warn("[Wildlife] tick error", err)
				setState(e, "Idle", 1)
			end
		end
		-- Fill vacancies.
		for _, pocket in ZoneConfig.Pockets do
			local list = pocketPending[pocket.id]
			local i = 1
			while i <= #list do
				if now >= list[i] then
					table.remove(list, i)
					if (pocketActive[pocket.id] or 0) < pocket.targetCount then
						if not trySpawnInPocket(pocket, false) then
							table.insert(list, now + 2) -- bounded retry later
						end
					end
				else
					i += 1
				end
			end
			-- Guard: keep scheduled + active at target.
			local missing = pocket.targetCount - (pocketActive[pocket.id] or 0) - #list
			for _ = 1, missing do
				scheduleVacancy(pocket.id)
			end
			-- Natural migration (release recovery, Phase 2).
			if now >= (migrateAt[pocket.id] or 0) then
				migrateAt[pocket.id] = now + rng:NextNumber(W.MigrationMin, W.MigrationMax)
				WildlifeService.migrateOne(pocket.id)
			end
		end
	end)
end

-- One ordinary wild animal of a FULL pocket wanders off, opening a short
-- vacancy window (MigrationVacancySeconds) that a release can fill before the
-- normal respawn. Never a reserved, protected, capturing or rare animal, and
-- never while a player is close to it. At most one window per pocket.
function WildlifeService.migrateOne(pocketId: string): boolean
	local pocket = ZoneConfig.PocketById[pocketId]
	if not pocket or (pocketActive[pocketId] or 0) < pocket.targetCount or #(pocketPending[pocketId] or {}) > 0 then
		return false
	end
	local now = os.clock()
	local pick: Entity? = nil
	for _, e in entities do
		if e.pocketId == pocketId and e.alive and e.reservedBy == nil and e.variantId == "normal" and e.state ~= "Capturing" and now >= e.noCaptureUntil and now >= e.recoverUntil then
			if not nearestPlayer(e.pos, W.MigrationPlayerClearance) then
				if not pick or e.id < pick.id then
					pick = e
				end
			end
		end
	end
	if not pick then
		return false
	end
	removeEntity(pick, false)
	local list = pocketPending[pocketId]
	table.insert(list, now + W.MigrationVacancySeconds)
	if statusFolder then
		statusFolder:SetAttribute(pocketId .. "VacancyUntil", workspace:GetServerTimeNow() + W.MigrationVacancySeconds)
	end
	return true
end

-- Spawns one released animal near a point inside its home pocket. The same
-- cosmetic variant is kept, and nobody can capture it for ProtectSeconds.
function WildlifeService.spawnReleased(speciesId: string, pocketId: string, near: Vector3, variantId: string?): (Entity?, string?)
	local pocket = ZoneConfig.PocketById[pocketId]
	if not pocket then
		return nil, "PocketFull"
	end
	if (pocketActive[pocketId] or 0) >= pocket.targetCount or totalActive() >= W.GlobalCap then
		return nil, "PocketFull" -- the cap is never bypassed; an owned record is never deleted
	end
	local pos = deps.ZoneService.sampleSpawn(pocketId, rng, 0, occupiedPositions(), near, 6)
	if not pos then
		return nil, "NoSafeSpot"
	end
	local e = WildlifeService.spawnAt(speciesId, pocketId, pos, VariantConfig.ProtectSeconds, variantId)
	if not e then
		return nil, "PocketFull"
	end
	-- A release fills a vacancy; drop one pending respawn to keep the cap.
	local list = pocketPending[pocketId]
	if list and #list > 0 then
		table.remove(list, 1)
	end
	return e, nil
end

-- Studio test hooks.
if RunService:IsStudio() then
	function WildlifeService._setVariantRoll(fn: (() -> number)?)
		variantRoll = fn or function()
			return rng:NextNumber()
		end
	end
	WildlifeService._rollVariantFor = function(pocketId: string): string
		local regionId = RegionConfig.PocketRegion[pocketId] or "meadow"
		return VariantConfig.rollFor(regionId, variantRoll())
	end
	WildlifeService._regionActive = regionActive
end

function WildlifeService.destroyEntity(e: Entity)
	removeEntity(e, false)
end

return WildlifeService
