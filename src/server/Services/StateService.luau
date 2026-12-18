--!strict
-- Owns runtime sessions: the in-memory profile, private revision counter,
-- transient runtime values (battery, plot) and outbound snapshots/deltas.
-- Clients only ever receive a sanitized private view of their own profile.

local Players = game:GetService("Players")

local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local ProfileSchema = require(Shared.ProfileSchema)
local Stats = require(Shared.Stats)
local GameConfig = require(Shared.Config.GameConfig)
local Clock = require(script.Parent.Parent.Util.Clock)

local StateService = {}
local deps: any

export type Session = {
	player: Player,
	userId: number,
	token: string,
	profile: any?,
	ready: boolean,
	frozen: boolean,
	frozenReason: string?,
	revision: number,
	runtimeSeq: number,
	plotId: string?,
	battery: number,
	lastSuctionEnd: number,
	dirty: boolean,
	critical: boolean,
	criticalRevision: number, -- latest revision that asked for a near-term checkpoint
	saving: boolean,
	savedRevision: number,
	nextSaveAt: number,
	lastSaveClock: number?,
	leaseExpiresAt: number, -- committed lease expiry (from acquisition / last save)
	generation: number, -- lease generation from acquisition
	committedVersion: number, -- stored saveVersion our next save builds on
	pendingCommitIds: { string }, -- commits whose outcome was never confirmed
	commitSeq: number,
	finalizing: boolean,
	finalized: boolean,
	epoch: string, -- identifies this session to the client (V10)
	outSeq: number, -- monotonic sequence of every outbound state message
	batterySeq: number, -- bumped on every battery change (V07)
	saveFailures: number,
	idCache: { [string]: any },
	idOrder: { string },
	actionState: string,
	openStation: string?,
	joinedAt: number,
	firsts: { [string]: boolean },
	isTestProfile: boolean,
}

local sessions: { [Player]: Session } = {}

function StateService.Init(d)
	deps = d
end

function StateService.create(player: Player, token: string): Session
	local s: Session = {
		player = player,
		userId = player.UserId,
		token = token,
		profile = nil,
		ready = false,
		frozen = false,
		frozenReason = nil,
		revision = 0,
		runtimeSeq = 0,
		plotId = nil,
		battery = 100,
		lastSuctionEnd = 0,
		dirty = false,
		critical = false,
		criticalRevision = 0,
		saving = false,
		savedRevision = 0,
		nextSaveAt = 0,
		leaseExpiresAt = 0,
		generation = 0,
		committedVersion = 0,
		pendingCommitIds = {},
		commitSeq = 0,
		finalizing = false,
		finalized = false,
		epoch = string.sub(HttpService:GenerateGUID(false), 1, 8),
		outSeq = 0,
		batterySeq = 0,
		saveFailures = 0,
		idCache = {},
		idOrder = {},
		actionState = "Loading",
		openStation = nil,
		joinedAt = os.clock(),
		firsts = {},
		isTestProfile = false,
	}
	sessions[player] = s
	return s
end

function StateService.get(player: Player): Session?
	return sessions[player]
end

function StateService.getReady(player: Player): Session?
	local s = sessions[player]
	if s and s.ready and s.profile then
		return s
	end
	return nil
end

function StateService.remove(player: Player)
	sessions[player] = nil
end

function StateService.all(): { [Player]: Session }
	return sessions
end

-- Fake sessions used by Studio tests have a plain table as player.
local function isRealPlayer(p: any): boolean
	return typeof(p) == "Instance"
end

local FREEZE_TEXT = {
	lease_expiring = "Saving is paused while we reconnect to storage. Your progress is kept; please rejoin to keep playing safely.",
	save_failed = "Saving is paused. Your progress is kept in memory; please rejoin to keep playing safely.",
	lease_lost = "Your sanctuary was opened in another server. Please rejoin.",
	stale = "Your sanctuary was updated elsewhere. Please rejoin.",
	corrupt = "We couldn't save safely. Nothing was overwritten; please rejoin.",
}

-- Stops all economic and capture actions for this session. Unsaved memory is
-- kept (a final save may still be attempted; the store fences it). A frozen
-- session never thaws, even if a late save response succeeds.
function StateService.freeze(s: Session, reason: string)
	if s.frozen then
		return
	end
	s.frozen = true
	s.frozenReason = reason
	if isRealPlayer(s.player) then
		deps.VacuumService.cancel(s.player, "Frozen")
	end
	if deps.AnalyticsService then
		deps.AnalyticsService.count("session_frozen_" .. reason)
	end
	StateService.notice(s.player, "error", FREEZE_TEXT[reason] or FREEZE_TEXT.save_failed, { frozenReason = reason })
	StateService.sendDelta(s, "frozen")
end

-- True if this session may commit a gameplay mutation right now. Crossing the
-- lease safety margin freezes the session (independently of any save in
-- flight), so nothing is committed that a lease change could orphan (V02).
function StateService.canMutate(s: Session): boolean
	if s.frozen or not s.ready or not s.profile then
		return false
	end
	local now = if (s :: any).clock then (s :: any).clock() else Clock.now()
	if now >= s.leaseExpiresAt - GameConfig.Data.LeaseSafetyMargin then
		StateService.freeze(s, "lease_expiring")
		return false
	end
	return true
end

-- All battery writes go through here so every value has a sequence number.
function StateService.setBattery(s: Session, value: number)
	if value ~= s.battery then
		s.battery = value
		s.batterySeq += 1
	end
end

function StateService.stats(s: Session)
	return Stats.derive(s.profile.upgrades)
end

local function runtimeView(s: Session): any
	local st = Stats.derive(s.profile.upgrades)
	return {
		battery = s.battery,
		batteryMax = st.batteryMax,
		batterySeq = s.batterySeq,
		slotsUsed = ProfileSchema.backpackSlotsUsed(s.profile),
		stats = st,
		plotId = s.plotId,
		isTestProfile = s.isTestProfile,
		frozen = s.frozen,
		frozenReason = s.frozenReason,
	}
end

function StateService.sendSnapshot(s: Session)
	if not s.profile or not isRealPlayer(s.player) then
		return
	end
	s.outSeq += 1
	deps.Remotes.StateSnapshot:FireClient(s.player, {
		epoch = s.epoch,
		seq = s.outSeq,
		revision = s.revision,
		serverTime = workspace:GetServerTimeNow(),
		profile = ProfileSchema.privateView(s.profile),
		runtime = runtimeView(s),
		plots = deps.PlotService.publicOwners(),
	})
end

-- Deltas carry the full private view (it is small) plus the new revision, so
-- the client can detect gaps and request a resync instead of merging stale data.
function StateService.sendDelta(s: Session, reason: string?)
	if not s.profile or not isRealPlayer(s.player) then
		return
	end
	s.outSeq += 1
	deps.Remotes.StateDelta:FireClient(s.player, {
		epoch = s.epoch,
		seq = s.outSeq,
		revision = s.revision,
		serverTime = workspace:GetServerTimeNow(),
		profile = ProfileSchema.privateView(s.profile),
		runtime = runtimeView(s),
		reason = reason,
	})
end

function StateService.notice(player: Player, kind: string, text: string, extra: any?)
	if not isRealPlayer(player) then
		return
	end
	deps.Remotes.Notice:FireClient(player, { kind = kind, text = text, extra = extra })
end

function StateService.broadcastPlots()
	local owners = deps.PlotService.publicOwners()
	for _, p in Players:GetPlayers() do
		deps.Remotes.Notice:FireClient(p, { kind = "plots", plots = owners })
	end
end

return StateService
