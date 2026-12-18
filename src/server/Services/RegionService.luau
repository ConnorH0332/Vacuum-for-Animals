--!strict
-- Region access (Phase 2): gate unlock purchases and per-player enforcement.
--
-- Gates are a shared walkable opening; access is per player and decided only
-- here. A player found inside a region they have not unlocked is returned to
-- that gate's outside anchor, suction is cancelled and a rate-limited notice
-- explains the missing requirement. Nothing is globally opened or closed.
-- Also tracks the current region per player for entry notices / telemetry
-- and drives trail-station discovery on physical visits.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local RegionConfig = require(Shared.Config.RegionConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local RegionRules = require(Shared.RegionRules)
local Codes = require(Shared.Protocol).Codes

local Progression = require(script.Parent.Parent.Domain.Progression)

local RegionService = {}
local deps: any

type Track = { region: string?, lastReturnAt: number, lastNoticeAt: number, entered: { [string]: boolean } }
local track: { [Player]: Track } = {}

function RegionService.Init(d)
	deps = d
end

local function trackOf(player: Player): Track
	local t = track[player]
	if not t then
		t = { region = nil, lastReturnAt = 0, lastNoticeAt = 0, entered = {} }
		track[player] = t
	end
	return t
end

-- args: { regionId } at that region's gate panel.
function RegionService.unlock(player: Player, args: any)
	local nearCode = deps.InteractionService.checkGate(player, args.regionId)
	if nearCode ~= Codes.Ok then
		return { success = false, code = nearCode }
	end
	local res = deps.TransactionService.run(player, "unlockRegion", function(draft)
		return Progression.unlockRegion(draft, args.regionId)
	end, { critical = true })
	local s = deps.StateService.get(player)
	if res.success then
		deps.AnalyticsService.count("region_unlock_" .. args.regionId)
		deps.AnalyticsService.count("coins_spent_region", res.details.cost)
		deps.AnalyticsService.first(player, "first_unlock_" .. args.regionId .. "_seconds")
		local r = RegionConfig.ById[args.regionId]
		deps.StateService.notice(player, "toast", string.format("%s is open! Walk through the gate to explore.", r.displayName))
	else
		deps.AnalyticsService.denied(s, "unlockRegion", tostring(res.code))
	end
	return res
end

-- Returns the region a gate leads to for a region id (for messages).
local function missingText(p: any, regionId: string): string
	local r = RegionConfig.ById[regionId]
	local parts = {}
	for _, row in RegionRules.requirements(p, regionId) do
		if not row.met then
			table.insert(parts, row.label)
		end
	end
	return string.format("%s is locked. Still needed: %s. Check the gate panel.", r.displayName, if #parts > 0 then table.concat(parts, ", ") else "unlock at the gate")
end

-- Moves the player's own character to a safe anchor (no other player is
-- touched) and clears unsafe velocity.
function RegionService.moveCharacter(player: Player, pos: Vector3, lookAt: Vector3?): boolean
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not hrp or not hum or hum.Health <= 0 then
		return false
	end
	local target = if lookAt then CFrame.lookAt(pos, Vector3.new(lookAt.X, pos.Y, lookAt.Z)) else CFrame.new(pos)
	char:PivotTo(target + Vector3.new(0, hum.HipHeight + hrp.Size.Y / 2, 0))
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
	return true
end

local function returnToGate(player: Player, s: any, regionId: string, t: Track, now: number)
	local r = RegionConfig.ById[regionId]
	local gate = r and r.gate
	if not gate then
		return
	end
	if now - t.lastReturnAt < 0.5 then
		return -- never a continuous shove: at most two returns a second
	end
	t.lastReturnAt = now
	deps.VacuumService.cancel(player, "RegionLocked")
	RegionService.moveCharacter(player, gate.outside - Vector3.new(0, 3, 0), gate.outside - gate.facing * 10)
	deps.AnalyticsService.count("region_denied_entry_" .. regionId)
	if now - t.lastNoticeAt > 4 then
		t.lastNoticeAt = now
		deps.StateService.notice(player, "warning", missingText(s.profile, regionId))
	end
end

local function outOfBounds(pos: Vector3): boolean
	local b = ZoneConfig.WorldBounds
	return pos.Y < -40 or math.abs(pos.X - b.center.X) > b.size.X / 2 + 20 or math.abs(pos.Z - b.center.Z) > b.size.Z / 2 + 20
end

function RegionService.check(player: Player, now: number)
	local s = deps.StateService.getReady(player)
	if not s or not s.profile then
		return
	end
	local pos = deps.InteractionService.rootPosition(player)
	if not pos then
		return
	end
	local t = trackOf(player)
	if outOfBounds(pos) and s.plotId then
		deps.VacuumService.cancel(player, "OutOfBounds")
		local cf = deps.PlotService.respawnCFrame(s.plotId)
		RegionService.moveCharacter(player, cf.Position - Vector3.new(0, 3, 0), cf.Position + cf.LookVector)
		deps.AnalyticsService.count("out_of_bounds_reset")
		return
	end
	local regionId = deps.ZoneService.regionAt(pos)
	if regionId and not RegionRules.unlocked(s.profile, regionId) then
		returnToGate(player, s, regionId, t, now)
		return
	end
	if regionId ~= t.region then
		t.region = regionId
		if regionId and regionId ~= RegionConfig.StartingRegion then
			local first = not t.entered[regionId]
			t.entered[regionId] = true
			local r = RegionConfig.ById[regionId]
			deps.StateService.notice(player, "region", r.displayName, { regionId = regionId })
			if first then
				deps.AnalyticsService.first(player, "first_entry_" .. regionId .. "_seconds")
				deps.AnalyticsService.count("region_entry_" .. regionId)
			end
		end
	end
	-- Trail station discovery on a physical visit (alive, in range).
	local stationId = deps.ZoneService.stationAt(pos)
	if stationId and s.profile.trailStations[stationId] ~= true then
		deps.TrailTravelService.discover(player, stationId)
	end
end

function RegionService.currentRegion(player: Player): string?
	local t = track[player]
	return t and t.region
end

function RegionService.Start()
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < RegionConfig.EnforceInterval then
			return
		end
		acc = 0
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			local ok, err = pcall(RegionService.check, player, now)
			if not ok then
				warn("[RegionService] check error", err)
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		track[player] = nil
	end)
end

return RegionService
