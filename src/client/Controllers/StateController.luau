--!strict
-- Client mirror of the server's private view. UI derives everything from
-- here; it is never authority. Stale (older revision) messages are ignored.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ProfileSchema = require(Shared.ProfileSchema)

local Net = require(script.Parent.Net)

local StateController = {}

StateController.profile = nil :: any
StateController.runtime = nil :: any
StateController.plots = {} :: { [string]: any }
StateController.revision = -1
StateController.ready = false

local changed = Instance.new("BindableEvent")
local notice = Instance.new("BindableEvent")
StateController.Changed = changed.Event -- (reason: string?)
StateController.Notice = notice.Event -- (payload)

function StateController.serverNow(): number
	return workspace:GetServerTimeNow()
end

function StateController.slotsUsed(): number
	if not StateController.profile then
		return 0
	end
	return ProfileSchema.backpackSlotsUsed(StateController.profile)
end

function StateController.capacity(): number
	return StateController.runtime and StateController.runtime.stats.capacity or 12
end

function StateController.myPlotId(): string?
	return StateController.runtime and StateController.runtime.plotId
end

StateController.epoch = nil :: string?
StateController.seq = 0

-- Ordering rules (V10):
-- * Every state message carries the server session epoch, a per-session
--   monotonic sequence number and the profile revision.
-- * A message from a different epoch is accepted only if it is a snapshot (a
--   new server session); it resets ordering. Deltas from an unknown epoch are
--   dropped and a resync is requested.
-- * Within an epoch, anything with seq <= the last applied seq (duplicates,
--   reordered or delayed messages) or with a lower revision is ignored, on
--   both channels. Runtime-only updates keep the revision but advance seq.
local function apply(payload: any, isSnapshot: boolean): boolean
	if type(payload) ~= "table" or type(payload.revision) ~= "number" or type(payload.seq) ~= "number" or type(payload.epoch) ~= "string" then
		return false
	end
	if payload.epoch ~= StateController.epoch then
		if not isSnapshot then
			if StateController.epoch ~= nil then
				StateController.requestResync()
			end
			return false
		end
		StateController.epoch = payload.epoch
		StateController.seq = 0
		StateController.revision = -1
	end
	if payload.seq <= StateController.seq or payload.revision < StateController.revision then
		return false -- duplicate, delayed or reordered
	end
	local isNewRevision = payload.revision > StateController.revision
	StateController.seq = payload.seq
	StateController.revision = payload.revision
	StateController.profile = payload.profile
	local prev = StateController.runtime
	StateController.runtime = payload.runtime
	-- Battery has its own sequence: never let an older value replace a newer
	-- streamed one (V07).
	if prev and payload.runtime and (payload.runtime.batterySeq or 0) < (prev.batterySeq or 0) then
		payload.runtime.battery = prev.battery
		payload.runtime.batterySeq = prev.batterySeq
	end
	if payload.plots then
		StateController.plots = payload.plots
	end
	StateController.ready = true
	-- Reward effects key off reasons only when the revision actually advanced,
	-- so a runtime-only refresh never replays them.
	local reason = payload.reason or (if isSnapshot then "snapshot" else "delta")
	if not isNewRevision and not isSnapshot then
		reason = "runtime"
	end
	changed:Fire(reason)
	return true
end

StateController._apply = apply

function StateController.setBattery(battery: number, batteryMax: number?, seq: number?)
	local rt = StateController.runtime
	if rt then
		if type(seq) == "number" then
			if seq < (rt.batterySeq or 0) then
				return -- older than what we already show
			end
			rt.batterySeq = seq
		end
		rt.battery = battery
		if batteryMax then
			StateController.runtime.batteryMax = batteryMax
		end
	end
end

function StateController.requestResync()
	Net.Remotes.SnapshotRequest:FireServer()
end

function StateController.Start()
	Net.Remotes.StateSnapshot.OnClientEvent:Connect(function(p)
		apply(p, true)
	end)
	Net.Remotes.StateDelta.OnClientEvent:Connect(function(p)
		apply(p, false)
	end)
	Net.Remotes.Notice.OnClientEvent:Connect(function(p)
		if type(p) ~= "table" then
			return
		end
		if p.kind == "plots" and type(p.plots) == "table" then
			StateController.plots = p.plots
			changed:Fire("plots")
			return
		end
		notice:Fire(p)
	end)
	-- In case the snapshot was sent before our listeners connected.
	task.delay(3, function()
		if not StateController.ready then
			StateController.requestResync()
		end
	end)
end

return StateController
