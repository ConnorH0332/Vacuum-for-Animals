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
local TutorialConfig = require(Shared.Config.TutorialConfig)

local Tutorial = require(script.Parent.Parent.Domain.Tutorial)

local PlayerSessionService = {}
local deps: any

local DataCfg = GameConfig.Data

function PlayerSessionService.Init(d)
	deps = d
	Players.CharacterAutoLoads = false
end

local function freeze(s: any, reason: string)
	if s.frozen then
		return
	end
	s.frozen = true
	s.frozenReason = reason
	deps.VacuumService.cancel(s.player, "Frozen")
	deps.StateService.notice(s.player, "error", "Saving is paused. Please rejoin to keep playing safely.")
	deps.StateService.sendDelta(s, "frozen")
end

-- Saves a deep-copied snapshot outside any gameplay mutation.
local function saveSession(s: any, release: boolean): boolean
	if not s.profile then
		return false
	end
	if s.saving and not release then
		return false
	end
	while s.saving do
		task.wait(0.1) -- final save waits for an in-flight save (coalescing)
	end
	s.saving = true
	local revisionAtSnapshot = s.revision
	s.profile.saveVersion += 1
	local snapshot = ProfileSchema.deepCopy(s.profile)
	local result = { ok = false, reason = "not_attempted" }
	for attempt = 1, DataCfg.SaveRetries do
		result = deps.DataService.save(s.userId, s.token, snapshot, release)
		if result.ok or result.reason == "lease_lost" or result.reason == "stale" then
			break
		end
		task.wait(attempt)
	end
	s.saving = false
	if result.ok then
		s.savedRevision = revisionAtSnapshot
		if s.revision == revisionAtSnapshot then
			s.dirty = false
		end
		s.critical = false
		s.saveFailures = 0
		s.leaseExpiresAt = os.time() + DataCfg.LeaseSeconds
		deps.StateService.notice(s.player, "saved", "")
		return true
	end
	warn(string.format("[Session] save failed (%s)", tostring(result.reason)))
	deps.AnalyticsService.count("save_failed")
	s.saveFailures += 1
	if result.reason == "lease_lost" or result.reason == "stale" then
		freeze(s, result.reason)
	elseif not release then
		deps.StateService.notice(s.player, "warning", "Saving temporarily unavailable. Your progress is still in memory; trying again.")
	end
	return false
end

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
		s.battery = Stats.derive(s.profile.upgrades).batteryMax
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
			deps.DataService.releaseLease(player.UserId, token)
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
	s.leaseExpiresAt = os.time() + DataCfg.LeaseSeconds
	s.nextSaveAt = os.clock() + DataCfg.AutosaveInterval + math.random() * DataCfg.AutosaveJitter
	s.battery = Stats.derive(profile.upgrades).batteryMax

	local plotId = deps.PlotService.assign(player)
	if not plotId then
		deps.StateService.notice(player, "fatal", "This server's sanctuaries are all taken. Please rejoin to find another server.")
		task.wait(6)
		deps.DataService.releaseLease(player.UserId, token)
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
	end
	deps.StateService.sendSnapshot(s)
	deps.StateService.broadcastPlots()
	deps.HabitatService.reconcile(player)
	deps.GardenService.refresh(player)
	deps.AnalyticsService.count("session_ready")
	if not profile.tutorial.welcomed then
		deps.StateService.notice(player, "welcome", TutorialConfig.WelcomeText)
	end
	spawnCharacter(s)
end

local leavingSaves = 0

local function onPlayerRemoving(player: Player)
	local s = deps.StateService.get(player)
	if not s then
		return
	end
	-- Cancel actions and freeze before the final save.
	deps.VacuumService.removePlayer(player)
	deps.EquipmentService.removePlayer(player)
	local wasReady = s.ready
	s.ready = false
	if wasReady and s.profile and not s.frozen then
		-- Counted so BindToClose waits for a leave-save that overlaps shutdown.
		leavingSaves += 1
		local okSave, err = pcall(saveSession, s, true)
		leavingSaves -= 1
		if not okSave then
			warn("[PlayerSession] final save error", err)
		end
	elseif s.profile and not s.frozen then
		deps.DataService.releaseLease(s.userId, s.token)
	end
	deps.HabitatService.clear(player)
	local plotId = s.plotId
	deps.PlotService.release(player)
	if plotId then
		deps.HabitatService.resetPlotDisplays(plotId)
		deps.GardenService.resetPlot(plotId)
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

	-- Autosave / lease renew loop with per-player jitter; critical
	-- transactions get a near-term checkpoint.
	task.spawn(function()
		while true do
			task.wait(2)
			local nowClock = os.clock()
			for _, s in deps.StateService.all() do
				if s.ready and s.profile and not s.frozen and not s.saving then
					if os.time() > s.leaseExpiresAt - DataCfg.LeaseSafetyMargin then
						-- Could not renew in time: stop mutations before the lease lapses.
						freeze(s, "lease_expiring")
					elseif (s.critical and s.dirty and nowClock - (s.lastSaveClock or 0) >= 6) or nowClock >= s.nextSaveAt then
						-- Critical checkpoints are coalesced to at most one per 6 s
						-- per player to stay inside DataStore write budgets.
						s.lastSaveClock = nowClock
						s.nextSaveAt = nowClock + DataCfg.AutosaveInterval + math.random() * DataCfg.AutosaveJitter
						task.spawn(saveSession, s, false)
					end
				end
			end
		end
	end)

	game:BindToClose(function()
		local pending = 0
		for _, s in deps.StateService.all() do
			if s.ready and s.profile and not s.frozen then
				pending += 1
				task.spawn(function()
					deps.VacuumService.removePlayer(s.player)
					s.ready = false
					saveSession(s, true)
					pending -= 1
				end)
			end
		end
		local deadline = os.clock() + 25
		while (pending > 0 or leavingSaves > 0) and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return PlayerSessionService
