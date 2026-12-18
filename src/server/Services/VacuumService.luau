--!strict
-- Suction sessions, server targeting, reservations, capture progress, pull
-- motion, battery drain and capture commit.
--
-- The client only supplies intent (Begin/End) and a normalized aim direction
-- with monotonically increasing session and sequence IDs. Origin, range,
-- power, timing, eligibility and rewards are all decided here.

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local MathUtil = require(Shared.MathUtil)
local Stats = require(Shared.Stats)
local Protocol = require(Shared.Protocol)
local Codes = Protocol.Codes
local SanctuaryStats = require(Shared.SanctuaryStats)

local Animals = require(script.Parent.Parent.Domain.Animals)

local VacuumService = {}
local deps: any

local C = GameConfig.Capture
local COS_CONE = math.cos(math.rad(C.ConeHalfAngle))

type Target = {
	entity: any,
	progress: number,
	invalidTime: number,
	finalTime: number?,
	startRoot: Vector3,
	lastRoot: Vector3,
	effective: number,
}

type Session = {
	id: number,
	aim: Vector3,
	aimSeq: number,
	lastAimAt: number,
	startedAt: number,
	targets: { [string]: Target },
	primaryId: string?,
	warning: string?,
	committing: boolean,
}

local sessions: { [Player]: Session } = {}
local lastSessionId: { [Player]: number } = {}

local losParams = RaycastParams.new()
losParams.FilterType = Enum.RaycastFilterType.Include

function VacuumService.Init(d)
	deps = d
end

function VacuumService.isActive(player: Player): boolean
	return sessions[player] ~= nil
end

local function setCharFlag(player: Player, on: boolean, aim: Vector3?)
	local char = player.Character
	if char then
		char:SetAttribute("Suctioning", on)
		if aim then
			char:SetAttribute("AimDir", aim)
		end
	end
end

local function targetCount(sess: Session): number
	local n = 0
	for _ in sess.targets do
		n += 1
	end
	return n
end

local function reservedSlots(sess: Session): number
	local n = 0
	for _, t in sess.targets do
		n += SpeciesConfig.ById[t.entity.speciesId].packSlots
	end
	return n
end

local function dropTarget(sess: Session, id: string)
	local t = sess.targets[id]
	if not t then
		return
	end
	sess.targets[id] = nil
	if t.entity.alive and t.entity.reservedBy ~= nil then
		deps.WildlifeService.releaseReservation(t.entity)
	end
	if sess.primaryId == id then
		sess.primaryId = nil
	end
end

function VacuumService.cancel(player: Player, reason: string)
	local sess = sessions[player]
	if not sess then
		return
	end
	sessions[player] = nil
	for id in sess.targets do
		dropTarget(sess, id)
	end
	local s = deps.StateService.get(player)
	if s then
		s.lastSuctionEnd = os.clock()
		s.actionState = "Ready"
	end
	setCharFlag(player, false)
	deps.AnalyticsService.count("suction_end_" .. reason)
	deps.Remotes.CaptureFeedback:FireClient(player, {
		kind = "ended",
		sessionId = sess.id,
		reason = reason,
		battery = s and s.battery or 0,
		batterySeq = s and s.batterySeq or 0,
	})
end

-- Authoritative origin: the server-replicated nozzle mouth, clamped to an
-- expected offset from the HumanoidRootPart (never a client-supplied origin).
local function originFor(player: Player, aim: Vector3): Vector3?
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return nil
	end
	local estimate = hrp.Position + Vector3.new(0, C.NozzleHeightOffset, 0) + MathUtil.flat(aim).Unit * C.NozzleForwardOffset
	local mouth = deps.EquipmentService.mouthPosition(player)
	if mouth and (mouth - hrp.Position).Magnitude <= C.MaxOriginDrift then
		return mouth
	end
	return estimate
end

-- Set per evaluation: true when the nozzle pokes through a wall (the segment
-- from the player's eye to the mouth is blocked), which blocks every target.
local nozzleBlocked = false

local function hasLOS(origin: Vector3, targetPos: Vector3): boolean
	return not nozzleBlocked and not deps.ZoneService.segmentBlocked(origin, targetPos)
end

function VacuumService.begin(player: Player, sessionId: number, aim: Vector3): string
	local s = deps.StateService.getReady(player)
	if not s then
		return Codes.NotReady
	end
	if not deps.StateService.canMutate(s) then
		return Codes.Frozen
	end
	if sessionId <= (lastSessionId[player] or 0) then
		return Codes.BadRequest -- old or replayed begin never affects a newer session
	end
	lastSessionId[player] = sessionId
	if not deps.EquipmentService.isEquipped(player) then
		return Codes.NotEquipped
	end
	if not deps.InteractionService.rootPosition(player) then
		return Codes.NotReady
	end
	if s.battery < GameConfig.Battery.MinToStart then
		return Codes.BatteryLow
	end
	if sessions[player] then
		VacuumService.cancel(player, "Superseded")
	end
	s.openStation = nil
	sessions[player] = {
		id = sessionId,
		aim = aim,
		aimSeq = 0,
		lastAimAt = os.clock(),
		startedAt = os.clock(),
		targets = {},
		primaryId = nil,
		warning = nil,
		committing = false,
	}
	s.actionState = "SuctionActive"
	setCharFlag(player, true, aim)
	deps.AnalyticsService.count("suction_begin")
	return Codes.Ok
end

function VacuumService.endSession(player: Player, sessionId: number)
	local sess = sessions[player]
	if sess and sessionId >= sess.id then
		VacuumService.cancel(player, "Release")
	end
end

function VacuumService.aim(player: Player, sessionId: number, seq: number, aim: Vector3)
	local sess = sessions[player]
	if not sess or sess.id ~= sessionId or seq <= sess.aimSeq then
		return
	end
	sess.aimSeq = seq
	sess.aim = aim
	sess.lastAimAt = os.clock()
end

local function newAnimalId(): string
	return string.lower((string.gsub(HttpService:GenerateGUID(false), "-", "")))
end

-- Commit one capture in a single non-yielding transaction.
local function commit(player: Player, sess: Session, id: string, t: Target)
	local e = t.entity
	local animalId = newAnimalId()
	local res = deps.TransactionService.run(player, "capture", function(draft, now)
		return Animals.commitCapture(draft, e.speciesId, animalId, now, e.variantId)
	end, { critical = true })
	sess.targets[id] = nil
	if sess.primaryId == id then
		sess.primaryId = nil
	end
	if res.success then
		e.reservedBy = nil
		deps.WildlifeService.removeCaptured(e)
		local s = deps.StateService.get(player)
		deps.Remotes.CaptureFeedback:FireClient(player, {
			kind = "success",
			speciesId = e.speciesId,
			animalId = animalId,
			slots = SpeciesConfig.ById[e.speciesId].packSlots,
			firstDiscovery = res.details and res.details.firstDiscovery,
			variantId = e.variantId,
			firstVariant = res.details and res.details.firstVariant,
			slotsUsed = s and s.profile and ProfileSchema.backpackSlotsUsed(s.profile),
		})
		deps.Remotes.WorldFx:FireAllClients({ kind = "capture", position = t.lastRoot, speciesId = e.speciesId })
		deps.AnalyticsService.count("capture_succeeded_" .. e.speciesId .. (if e.variantId ~= "normal" then "_" .. e.variantId else ""))
		if e.regionId ~= "meadow" then
			deps.AnalyticsService.first(player, "first_capture_" .. e.regionId .. "_seconds")
		end
		deps.AnalyticsService.first(player, "first_capture_seconds")
		if e.speciesId == "woolbleat" then
			deps.AnalyticsService.first(player, "first_woolbleat_seconds")
		end
		deps.EquipmentService.refreshIndicators(player)
	else
		deps.WildlifeService.releaseReservation(e)
		deps.Remotes.CaptureFeedback:FireClient(player, { kind = "failed", code = res.code, message = res.message })
		deps.AnalyticsService.count("capture_commit_failed_" .. tostring(res.code))
	end
end

local function evaluate(player: Player, sess: Session, dt: number)
	local s = deps.StateService.getReady(player)
	if not s or not deps.StateService.canMutate(s) then
		VacuumService.cancel(player, "NotReady")
		return
	end
	if s.openStation then
		VacuumService.cancel(player, "MenuOpen")
		return
	end
	if not deps.EquipmentService.isEquipped(player) or not deps.InteractionService.rootPosition(player) then
		VacuumService.cancel(player, "Unequip")
		return
	end
	local now = os.clock()
	if now - sess.lastAimAt > C.AimKeepaliveTimeout then
		VacuumService.cancel(player, "StaleAim")
		return
	end
	local stats = Stats.derive(s.profile.upgrades)
	-- Battery drain.
	local extra = math.max(0, targetCount(sess) - 1)
	deps.StateService.setBattery(s, math.max(0, s.battery - (GameConfig.Battery.DrainBase + GameConfig.Battery.DrainPerExtraTarget * extra) * dt))
	if s.battery <= 0 then
		VacuumService.cancel(player, "BatteryDepleted")
		return
	end

	local aim = sess.aim
	local origin = originFor(player, aim)
	if not origin then
		VacuumService.cancel(player, "NoCharacter")
		return
	end
	setCharFlag(player, true, aim)
	local hrp = (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
	nozzleBlocked = deps.ZoneService.segmentBlocked(hrp.Position + Vector3.new(0, 1.5, 0), origin)
	local mouthPoint = origin + aim * 1.2
	local freeSlots = stats.capacity - ProfileSchema.backpackSlotsUsed(s.profile) - reservedSlots(sess)

	-- 1) Progress existing reservations.
	for id, t in sess.targets do
		local e = t.entity
		if not e.alive then
			sess.targets[id] = nil
			continue
		end
		local species = SpeciesConfig.ById[e.speciesId]
		local rootPos = e.root.Position
		local toT = rootPos - origin
		local dist = toT.Magnitude
		local valid = dist <= stats.range * 1.15 + 2
		if valid and dist > 4 then
			valid = toT.Unit:Dot(aim) >= math.cos(math.rad(C.ConeHalfAngle + 6))
		end
		if valid then
			valid = hasLOS(origin, rootPos)
		end
		if not valid then
			t.invalidTime += dt
			if t.invalidTime > C.GraceSeconds then
				dropTarget(sess, id)
				deps.AnalyticsService.count("capture_canceled_lost")
			end
			continue
		end
		t.invalidTime = 0
		if t.progress < 1 then
			t.progress = math.min(1, t.progress + dt / t.effective)
		else
			t.finalTime = (t.finalTime or 0) + dt
		end
		-- Pull pose along an eased curve from the real start toward the mouth.
		local p = t.progress
		local k: number
		if p < 0.3 then
			k = p / 0.3 * 0.08
		elseif p < 0.7 then
			k = 0.08 + (p - 0.3) / 0.4 * 0.5
		else
			k = 0.58 + (p - 0.7) / 0.3 * 0.32
		end
		if t.finalTime then
			k = 0.9 + math.min(1, t.finalTime / C.FinalApproachSeconds) * 0.1
		end
		k = MathUtil.easeInOut(k)
		local base = t.startRoot:Lerp(mouthPoint, k)
		local float = if p >= 0.3 then C.PullFloatHeight * math.min(1, (p - 0.3) / 0.2) else 0
		local jitter = if p < 0.3 then math.sin(now * 40) * 0.12 else 0
		local floor = deps.ZoneService.floorAt(base.X, base.Z, base.Y + 4)
		local minY = (floor and floor.position.Y or base.Y - 10) + species.envelope.Y / 2 * 0.6
		local nextRoot = Vector3.new(base.X + jitter, math.max(base.Y + float * (1 - k), minY), base.Z)
		if deps.ZoneService.segmentBlocked(t.lastRoot, nextRoot) then
			t.invalidTime += dt
			if t.invalidTime > C.GraceSeconds then
				dropTarget(sess, id)
			end
			continue
		end
		local faceDir = origin - nextRoot
		local yaw = math.atan2(-faceDir.X, -faceDir.Z)
		local scale = if p >= 0.7 then 1 - (p - 0.7) / 0.3 * 0.2 - (if t.finalTime then 0.15 else 0) else 1
		deps.WildlifeService.setCapturePose(e, nextRoot, yaw, scale)
		t.lastRoot = nextRoot
		if t.progress >= 1 and (nextRoot - mouthPoint).Magnitude <= C.MouthCommitDistance then
			commit(player, sess, id, t)
		elseif t.finalTime and t.finalTime > C.FinalApproachSeconds + 0.2 then
			-- Could not reach the mouth safely: no capture.
			dropTarget(sess, id)
		end
	end
	if sessions[player] ~= sess then
		return
	end

	-- 2) Scan candidates (bounded: only the wild registry, never Workspace).
	local inHub = deps.ZoneService.inHub(origin)
	local best, bestScore = nil, math.huge
	local warnCode: string? = if inHub then Codes.SafeZone else nil
	local candidates = {}
	for id, e in deps.WildlifeService.all() do
		if sess.targets[id] then
			continue
		end
		local rootPos = e.root.Position
		local toT = rootPos - origin
		local dist = toT.Magnitude
		if dist < 0.1 or dist > stats.range * 1.6 then
			continue
		end
		local dot = toT.Unit:Dot(aim)
		if dot < COS_CONE then
			continue
		end
		local angle = math.deg(math.acos(math.clamp(dot, -1, 1)))
		local species = SpeciesConfig.ById[e.speciesId]
		local status = Codes.Ok
		if dist > stats.range then
			status = Codes.OutOfRange
		elseif not deps.ZoneService.captureAllowed(e.pos) then
			status = Codes.SafeZone
		elseif not SanctuaryStats.regionUnlocked(s.profile, e.regionId) then
			-- Never across a boundary into a region this player hasn't opened.
			status = Codes.RegionLocked
		elseif e.reservedBy ~= nil and e.reservedBy ~= player then
			status = Codes.Reserved
		elseif not deps.WildlifeService.capturable(e) then
			status = Codes.Reserved
		elseif stats.power + 1e-6 < species.minPower then
			status = Codes.NeedsPower
		elseif not hasLOS(origin, rootPos) then
			status = Codes.Blocked
		elseif species.packSlots > freeSlots then
			status = Codes.NoCapacity
		end
		-- Hysteresis keeps the current hover target from flickering.
		local score = angle * 10 + dist * 0.05
		if id == sess.primaryId then
			score -= C.TargetHysteresisDegrees * 10
		end
		table.insert(candidates, { id = id, e = e, status = status, score = score, angle = angle, dist = dist })
		if score < bestScore then
			best, bestScore = candidates[#candidates], score
		end
	end
	table.sort(candidates, function(a, b)
		if a.score ~= b.score then
			return a.score < b.score
		end
		return a.id < b.id
	end)
	local hover = nil
	if best then
		hover = { entityId = best.id, speciesId = best.e.speciesId, variantId = best.e.variantId, status = best.status }
		if best.status ~= Codes.Ok then
			warnCode = best.status
		end
	end
	-- 3) Reserve: primary first, then others up to maxTargets and free slots.
	for _, c in candidates do
		if targetCount(sess) >= stats.maxTargets then
			break
		end
		if c.status == Codes.Ok then
			local species = SpeciesConfig.ById[c.e.speciesId]
			if species.packSlots <= freeSlots and deps.WildlifeService.reserve(c.e, player, sess.id) then
				freeSlots -= species.packSlots
				sess.targets[c.id] = {
					entity = c.e,
					progress = 0,
					invalidTime = 0,
					finalTime = nil,
					startRoot = c.e.root.Position,
					lastRoot = c.e.root.Position,
					effective = Stats.effectiveCaptureSeconds(species.baseCaptureSeconds, species.minPower, stats.power, C.MinEffectiveSeconds, C.MaxEffectiveSeconds),
				}
				if not sess.primaryId then
					sess.primaryId = c.id
				end
				deps.AnalyticsService.count("capture_started_" .. c.e.speciesId)
			end
		end
	end
	if best and sess.targets[best.id] then
		sess.primaryId = best.id
	end

	-- 4) Owner-only feedback (bounded ~10 Hz).
	local list = {}
	for id, t in sess.targets do
		table.insert(list, { entityId = id, speciesId = t.entity.speciesId, progress = t.progress, primary = id == sess.primaryId })
	end
	deps.Remotes.CaptureFeedback:FireClient(player, {
		kind = "tick",
		sessionId = sess.id,
		battery = s.battery,
		batteryMax = stats.batteryMax,
		batterySeq = s.batterySeq,
		targets = list,
		hover = hover,
		warning = if #list > 0 then nil else warnCode,
	})
end

function VacuumService.Start()
	local acc = 0
	local interval = 1 / C.TickRate
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < interval then
			return
		end
		local step = math.min(acc, C.MaxTickDt)
		acc = 0
		for player, sess in sessions do
			local ok, err = pcall(evaluate, player, sess, step)
			if not ok then
				warn("[Vacuum] tick error:", err)
				VacuumService.cancel(player, "Error")
			end
		end
	end)
end

function VacuumService.removePlayer(player: Player)
	VacuumService.cancel(player, "Leave")
	lastSessionId[player] = nil
end

return VacuumService
