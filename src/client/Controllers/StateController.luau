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

local function apply(payload: any, isSnapshot: boolean)
	if type(payload) ~= "table" or type(payload.revision) ~= "number" then
		return
	end
	if not isSnapshot and payload.revision < StateController.revision then
		return -- stale delta
	end
	StateController.revision = payload.revision
	StateController.profile = payload.profile
	local prevBattery = StateController.runtime and StateController.runtime.battery
	StateController.runtime = payload.runtime
	if prevBattery and payload.reason ~= "respawn" and not isSnapshot then
		-- Battery is streamed separately; keep the freshest value.
		StateController.runtime.battery = payload.runtime.battery
	end
	if payload.plots then
		StateController.plots = payload.plots
	end
	StateController.ready = true
	changed:Fire(payload.reason or (if isSnapshot then "snapshot" else "delta"))
end

function StateController.setBattery(battery: number, batteryMax: number?)
	if StateController.runtime then
		StateController.runtime.battery = battery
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
