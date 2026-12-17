--!strict
-- Owns runtime sessions: the in-memory profile, private revision counter,
-- transient runtime values (battery, plot) and outbound snapshots/deltas.
-- Clients only ever receive a sanitized private view of their own profile.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local ProfileSchema = require(Shared.ProfileSchema)
local Stats = require(Shared.Stats)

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
	saving: boolean,
	savedRevision: number,
	nextSaveAt: number,
	lastSaveClock: number?,
	leaseExpiresAt: number,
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
		saving = false,
		savedRevision = 0,
		nextSaveAt = 0,
		leaseExpiresAt = 0,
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

function StateService.stats(s: Session)
	return Stats.derive(s.profile.upgrades)
end

local function runtimeView(s: Session): any
	local st = Stats.derive(s.profile.upgrades)
	return {
		battery = s.battery,
		batteryMax = st.batteryMax,
		slotsUsed = ProfileSchema.backpackSlotsUsed(s.profile),
		stats = st,
		plotId = s.plotId,
		isTestProfile = s.isTestProfile,
		frozen = s.frozen,
	}
end

function StateService.sendSnapshot(s: Session)
	if not s.profile then
		return
	end
	deps.Remotes.StateSnapshot:FireClient(s.player, {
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
	if not s.profile then
		return
	end
	deps.Remotes.StateDelta:FireClient(s.player, {
		revision = s.revision,
		serverTime = workspace:GetServerTimeNow(),
		profile = ProfileSchema.privateView(s.profile),
		runtime = runtimeView(s),
		reason = reason,
	})
end

function StateService.notice(player: Player, kind: string, text: string, extra: any?)
	deps.Remotes.Notice:FireClient(player, { kind = kind, text = text, extra = extra })
end

function StateService.broadcastPlots()
	local owners = deps.PlotService.publicOwners()
	for _, p in Players:GetPlayers() do
		deps.Remotes.Notice:FireClient(p, { kind = "plots", plots = owners })
	end
end

return StateService
