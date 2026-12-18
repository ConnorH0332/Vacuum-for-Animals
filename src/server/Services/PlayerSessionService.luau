--!strict
-- Join / leave lifecycle, readiness gate, spawning at the owned plot,
-- autosave + lease renewal, and shutdown saves.
--
-- Gate: no request is processed until the profile is validated, the lease is
-- held, a plot is reserved and the first snapshot was sent.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local Stats = require(Shared.Stats)

local Tutorial = require(script.Parent.Parent.Domain.Tutorial)

local PlayerSessionService = {}
local deps: any

local DataCfg = GameConfig.Data

function PlayerSessionService.Init(d)
	deps = d
	Players.CharacterAutoLoads = false
end

local MAX_PENDING_COMMITS = 8
local DEFINITIVE = { lease_lost = true, stale = true, corrupt = true, commit_conflict = true }

-- Studio tests give a fake session its own isolated store API.
local function storeSave(s: any, req: any): any
	if s.testApi then
		return s.testApi.save(s.userId, req)
	end
	return deps.DataService.save(s.userId, req)
end

local function storeRelease(s: any)
	if s.testApi then
		return s.testApi.release(s.userId, s.token, s.generation)
	end
	return deps.DataService.releaseLease(s.userId, s.token, s.generation)
end

-- Saves one immutable snapshot. Never acquires a lease (the store requires the
-- current one). The saving flag is always released, even on errors (V03).
local function saveSession(s: any, release: boolean): boolean
	if not s.profile or s.finalized then
		return false
	end
	if s.frozen and not release then
		return false -- frozen sessions only attempt their final, fenced save
	end
	if s.saving and not release then
		return false
	end
	while s.saving do
		task.wait(0.1) -- a final save waits for an in-flight save (coalescing)
	end
	s.saving = true
	local okRun, outcome = pcall(function(): any
		local revisionAtSnapshot = s.revision
		s.commitSeq += 1
		local req = {
			token = s.token,
			generation = s.generation,
			baseVersion = s.committedVersion,
			snapshot = ProfileSchema.deepCopy(s.profile),
			commitId = s.token .. "#" .. tostring(s.commitSeq),
			pendingCommitIds = table.clone(s.pendingCommitIds),
			release = release,
		}
		local result = { ok = false, reason = "not_attempted" }
		for attempt = 1, DataCfg.SaveRetries do
			result = storeSave(s, req) -- retries reuse the same commit id
			if result.ok or DEFINITIVE[result.reason] then
				break
			end
			if attempt < DataCfg.SaveRetries then
				task.wait(if s.testApi then 0 else attempt)
			end
		end
		return { result = result, revisionAtSnapshot = revisionAtSnapshot, commitId = req.commitId }
	end)
	s.saving = false
	if not okRun then
		warn("[Session] save error:", outcome)
		s.saveFailures += 1
		return false
	end
	local result = outcome.result
	if result.ok then
		s.committedVersion = result.version
		table.clear(s.pendingCommitIds)
		s.profile.saveVersion = result.version
		s.savedRevision = math.max(s.savedRevision, outcome.revisionAtSnapshot)
		s.dirty = s.revision > s.savedRevision
		-- Critical priority is cleared only through the acknowledged revision.
		s.critical = s.criticalRevision > s.savedRevision
		s.saveFailures = 0
		if result.expiresAt then
			-- Committed expiry from the store (never estimated after the call).
			s.leaseExpiresAt = math.max(s.leaseExpiresAt, result.expiresAt)
		end
		if release then
			s.finalized = true
		elseif not s.frozen then
			deps.StateService.notice(s.player, "saved", "")
		end
		return true
	end
	warn(string.format("[Session] save failed (%s)", tostring(result.reason)))
	deps.AnalyticsService.count("save_failed")
	s.saveFailures += 1
	if DEFINITIVE[result.reason] then
		deps.StateService.freeze(s, result.reason)
	else
		-- The outcome is unknown: the write may have landed. Remember its id so
		-- the next save can recognise it instead of treating it as a conflict.
		table.insert(s.pendingCommitIds, outcome.commitId)
		while #s.pendingCommitIds > MAX_PENDING_COMMITS do
			table.remove(s.pendingCommitIds, 1)
		end
		if not release then
			deps.StateService.notice(s.player, "warning", "Saving temporarily unavailable. Your progress is still in memory; trying again.")
		end
	end
	return false
end

-- One final save + lease release per session, shared by leave and shutdown.
-- Concurrent callers wait for the same finalization (V03).
local function finalize(s: any)
	if s.finalized then
		return
	end
	if s.finalizing then
		while s.finalizing do
			task.wait(0.05)
		end
		return
	end
	s.finalizing = true
	s.ready = false
	local ok, err = pcall(function()
		if s.profile then
			if not (s.frozen and DEFINITIVE[s.frozenReason or ""]) then
				saveSession(s, true)
			end
		elseif s.generation > 0 then
			storeRelease(s)
		end
	end)
	if not ok then
		warn("[Session] finalize error:", err)
	end
	s.finalized = true
	s.finalizing = false
end

-- Per-session safety and checkpoint step (run every second; exposed for
-- Studio tests with fake sessions).
local function tick(s: any, nowClock: number)
	if not s.ready or not s.profile or s.frozen or s.finalizing then
		return
	end
	-- Lease safety is checked independently of any save in flight (V02).
	if not deps.StateService.canMutate(s) then
		return
	end
	if s.saving then
		return
	end
	if (s.critical and s.dirty and nowClock - (s.lastSaveClock or -math.huge) >= 6) or nowClock >= s.nextSaveAt then
		-- Critical checkpoints are coalesced to at most one per 6 s per player
		-- to stay inside DataStore write budgets.
		s.lastSaveClock = nowClock
		s.nextSaveAt = nowClock + DataCfg.AutosaveInterval + math.random() * DataCfg.AutosaveJitter
		task.spawn(saveSession, s, false)
	end
end

PlayerSessionService._tick = tick
PlayerSessionService._finalize = finalize
PlayerSessionService.saveSession = saveSession

local function spawnCharacter(s: any)
	if not s.player.Parent then
		return
	end
	s.player:LoadCharacter()
end

local function onCharacterAdded(s: any, char: Model)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	local hrp = char:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not hum or not hrp then
		-- Broken character: try a fresh one instead of leaving the player stuck.
		task.delay(Players.RespawnTime, function()
			if s.player.Parent and s.player.Character == char and deps.StateService.get(s.player) == s then
				spawnCharacter(s)
			end
		end)
		return
	end
	if s.plotId then
		task.defer(function()
			if char.Parent then
				char:PivotTo(deps.PlotService.respawnCFrame(s.plotId) + Vector3.new(0, 2, 0))
			end
		end)
	end
	-- Battery is transient: full on respawn.
	if s.profile then
		deps.StateService.setBattery(s, Stats.derive(s.profile.upgrades).batteryMax)
		s.actionState = "Ready"
	end
	deps.EquipmentService.equipCharacter(s.player)
	hum.Died:Connect(function()
		s.actionState = "Respawning"
		deps.VacuumService.cancel(s.player, "Death")
		task.delay(Players.RespawnTime, function()
			if s.player.Parent and deps.StateService.get(s.player) == s then
				spawnCharacter(s)
			end
		end)
	end)
	if s.ready then
		deps.StateService.sendDelta(s, "respawn")
	end
end

local function onPlayerAdded(player: Player)
	local token = deps.DataService.newToken()
	local s = deps.StateService.create(player, token)
	s.isTestProfile = deps.DataService.isMock()
	player.CharacterAdded:Connect(function(char)
		onCharacterAdded(s, char)
	end)
	deps.StateService.notice(player, "loading", "Loading your sanctuary…")

	local result = deps.DataService.load(player, token)
	if not player.Parent then
		if result.ok then
			deps.DataService.releaseLease(player.UserId, token, result.generation)
		end
		deps.StateService.remove(player)
		return
	end
	if not result.ok then
		warn("[Session] load failed:", result.reason)
		local msg = if result.reason == "lease_held"
			then "Your sanctuary is still open in another server. Please wait a moment and rejoin."
			else "We couldn't load your sanctuary safely. Nothing was changed — please rejoin."
		deps.StateService.notice(player, "fatal", msg)
		task.wait(6)
		if player.Parent then
			player:Kick(msg)
		end
		deps.StateService.remove(player)
		return
	end

	local profile = result.profile
	ProfileSchema.reconcileCare(profile, os.time())
	Tutorial.recompute(profile)
	s.profile = profile
	s.savedRevision = 0
	s.generation = result.generation
	s.committedVersion = result.baseVersion
	s.leaseExpiresAt = result.expiresAt -- committed expiry from acquisition
	s.nextSaveAt = os.clock() + DataCfg.AutosaveInterval + math.random() * DataCfg.AutosaveJitter
	deps.StateService.setBattery(s, Stats.derive(profile.upgrades).batteryMax)

	local plotId = deps.PlotService.assign(player)
	if not plotId then
		deps.StateService.notice(player, "fatal", "This server's sanctuaries are all taken. Please rejoin to find another server.")
		task.wait(6)
		deps.DataService.releaseLease(player.UserId, token, result.generation)
		s.finalized = true
		if player.Parent then
			player:Kick("Server full — please rejoin.")
		end
		deps.StateService.remove(player)
		return
	end
	s.plotId = plotId
	s.ready = true
	s.actionState = "Ready"
	if result.isNew then
		s.dirty = true
		s.critical = true
		s.criticalRevision = s.revision
	end
	deps.StateService.sendSnapshot(s)
	deps.StateService.broadcastPlots()
	deps.HabitatService.reconcile(player)
	deps.GardenService.refresh(player)
	deps.SanctuaryService.project(player)
	deps.AnalyticsService.count("session_ready")
	-- The welcome is shown by the client once its state is ready and then
	-- acknowledged with AckWelcome (V11); nothing is pushed here.
	spawnCharacter(s)
end

local function onPlayerRemoving(player: Player)
	local s = deps.StateService.get(player)
	if not s then
		return
	end
	-- Cancel actions before the final save.
	deps.VacuumService.removePlayer(player)
	deps.EquipmentService.removePlayer(player)
	finalize(s)
	deps.HabitatService.clear(player)
	local plotId = s.plotId
	deps.PlotService.release(player)
	if plotId then
		deps.HabitatService.resetPlotDisplays(plotId)
		deps.GardenService.resetPlot(plotId)
		deps.SanctuaryService.resetPlot(plotId)
	end
	deps.RateLimiter.clear(player)
	deps.StateService.remove(player)
	deps.StateService.broadcastPlots()
end

function PlayerSessionService.Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, p in Players:GetPlayers() do
		task.spawn(onPlayerAdded, p)
	end

	-- Lease safety + autosave / lease renewal loop with per-player jitter;
	-- critical transactions get a near-term checkpoint.
	task.spawn(function()
		while true do
			task.wait(1)
			local nowClock = os.clock()
			for _, s in deps.StateService.all() do
				local ok, err = pcall(tick, s, nowClock)
				if not ok then
					warn("[Session] tick error:", err)
				end
			end
		end
	end)

	-- Shutdown shares finalize() with PlayerRemoving, so an overlapping leave
	-- and shutdown produce exactly one final save + release.
	game:BindToClose(function()
		local pending = 0
		for _, s in deps.StateService.all() do
			pending += 1
			task.spawn(function()
				if typeof(s.player) == "Instance" then
					deps.VacuumService.removePlayer(s.player)
				end
				finalize(s)
				pending -= 1
			end)
		end
		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return PlayerSessionService
