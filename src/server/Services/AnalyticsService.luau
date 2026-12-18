--!strict
-- Non-sensitive aggregate instrumentation (V16). Bounded by construction:
--   * counters: at most MaxKeys names per scope (overflow goes to "_other")
--   * timings: fixed-bucket histograms plus a small ring buffer of recent
--     samples (no unbounded lists)
--   * tutorial step transitions and denial reasons are counters
-- Scopes keep QA data apart: "live" (production servers), "qa" (Studio or a
-- mock / test profile) and "test" (Studio acceptance fixtures). No raw IDs
-- are recorded. Printed in Studio only.

local RunService = game:GetService("RunService")

local AnalyticsService = {}
local deps: any

AnalyticsService.MaxKeys = 200
AnalyticsService.RingSize = 32
AnalyticsService.Buckets = { 30, 60, 120, 300, 600, 1200 } -- seconds; last bucket is "> 1200"

type Histogram = { count: number, sum: number, min: number, max: number, buckets: { number }, ring: { number }, ringNext: number }
type Store = { counters: { [string]: number }, keys: number, timings: { [string]: Histogram } }

local stores: { [string]: Store } = {}

local function store(scope: string): Store
	local st = stores[scope]
	if not st then
		st = { counters = {}, keys = 0, timings = {} }
		stores[scope] = st
	end
	return st
end

function AnalyticsService.Init(d)
	deps = d
end

-- Scope for a session (or for the server when no session is given).
function AnalyticsService.scopeOf(s: any?): string
	if s and s.testApi then
		return "test"
	end
	if RunService:IsStudio() or (s and s.isTestProfile) then
		return "qa"
	end
	if deps and deps.DataService and deps.DataService.isMock and deps.DataService.isMock() then
		return "qa"
	end
	return "live"
end

local function bump(st: Store, name: string, amount: number)
	if st.counters[name] == nil then
		if st.keys >= AnalyticsService.MaxKeys then
			name = "_other"
		else
			st.keys += 1
		end
	end
	st.counters[name] = (st.counters[name] or 0) + amount
end

function AnalyticsService.count(name: string, amount: number?, s: any?)
	bump(store(AnalyticsService.scopeOf(s)), name, amount or 1)
end

local function observe(st: Store, key: string, seconds: number)
	local h = st.timings[key]
	if not h then
		h = { count = 0, sum = 0, min = math.huge, max = 0, buckets = table.create(#AnalyticsService.Buckets + 1, 0), ring = {}, ringNext = 1 }
		st.timings[key] = h
	end
	h.count += 1
	h.sum += seconds
	h.min = math.min(h.min, seconds)
	h.max = math.max(h.max, seconds)
	local idx = #AnalyticsService.Buckets + 1
	for i, edge in AnalyticsService.Buckets do
		if seconds <= edge then
			idx = i
			break
		end
	end
	h.buckets[idx] += 1
	h.ring[h.ringNext] = seconds
	h.ringNext = (h.ringNext % AnalyticsService.RingSize) + 1
end

AnalyticsService._observe = function(scope: string, key: string, seconds: number)
	observe(store(scope), key, seconds)
end

-- Records seconds since the player's session started, once per session.
function AnalyticsService.first(player: Player, key: string)
	local s = deps.StateService.get(player)
	if not s or s.firsts[key] then
		return
	end
	s.firsts[key] = true
	local seconds = os.clock() - s.joinedAt
	observe(store(AnalyticsService.scopeOf(s)), key, seconds)
	if RunService:IsStudio() then
		print(string.format("[Analytics] %s = %.1fs", key, seconds))
	end
end

-- Tutorial funnel: one counter per observed step transition.
function AnalyticsService.tutorialTransition(s: any, from: string?, to: string?)
	if from == to or to == nil then
		return
	end
	AnalyticsService.count(string.format("tutorial_%s_to_%s", tostring(from), to), 1, s)
end

-- Denials by action label and reason code (codes come from a fixed set).
function AnalyticsService.denied(s: any?, label: string, code: string)
	AnalyticsService.count(string.format("deny_%s_%s", label, code), 1, s)
end

-- Clears one scope (Studio tests use this between fixtures).
function AnalyticsService._reset(scope: string)
	stores[scope] = nil
end

function AnalyticsService.summary(scope: string?): any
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
	local st = store(scope or AnalyticsService.scopeOf(nil))
	local timings = {}
	for k, h in st.timings do
		timings[k] = {
			count = h.count,
			mean = if h.count > 0 then h.sum / h.count else 0,
			min = if h.count > 0 then h.min else 0,
			max = h.max,
			buckets = table.clone(h.buckets),
			recent = table.clone(h.ring),
		}
	end
	return { scope = scope or AnalyticsService.scopeOf(nil), counters = table.clone(st.counters), keys = st.keys, timings = timings, activeWild = wild, activeCaptureSessions = active }
end

return AnalyticsService
