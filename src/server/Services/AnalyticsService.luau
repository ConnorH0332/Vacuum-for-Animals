--!strict
-- Non-sensitive aggregate instrumentation: counters and per-session
-- time-to-first-milestone. Printed in Studio; no third-party trackers, no
-- raw IDs logged. Hook to Roblox AnalyticsService custom events later if
-- desired (see README).

local RunService = game:GetService("RunService")

local AnalyticsService = {}
local deps: any

local counters: { [string]: number } = {}
local firsts: { [string]: { number } } = {}

function AnalyticsService.Init(d)
	deps = d
end

function AnalyticsService.count(name: string, amount: number?)
	counters[name] = (counters[name] or 0) + (amount or 1)
end

-- Records seconds since the player's session became ready, once per session.
function AnalyticsService.first(player: Player, key: string)
	local s = deps.StateService.get(player)
	if not s or s.firsts[key] then
		return
	end
	s.firsts[key] = true
	local seconds = os.clock() - s.joinedAt
	local list = firsts[key]
	if not list then
		list = {}
		firsts[key] = list
	end
	table.insert(list, seconds)
	if RunService:IsStudio() then
		print(string.format("[Analytics] %s = %.1fs", key, seconds))
	end
end

function AnalyticsService.summary(): any
	local wild = 0
	for _ in deps.WildlifeService.all() do
		wild += 1
	end
	local active = 0
	for player in deps.StateService.all() do
		if deps.VacuumService.isActive(player) then
			active += 1
		end
	end
	return { counters = counters, firsts = firsts, activeWild = wild, activeCaptureSessions = active }
end

return AnalyticsService
