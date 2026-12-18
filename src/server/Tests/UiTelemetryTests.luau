--!strict
-- Studio-only checks for workshop text (V08) and bounded telemetry (V16).
-- Telemetry fixtures use the isolated "test" scope; live/qa data is untouched.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UpgradeConfig = require(Shared.Config.UpgradeConfig)
local GameConfig = require(Shared.Config.GameConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local UpgradeText = require(Shared.UpgradeText)
local Codes = require(Shared.Protocol).Codes

local Tests = {}

type Result = { id: string, name: string, ok: boolean, detail: string }

function Tests.run(deps: any): { Result }
	local out: { Result } = {}
	local function check(id: string, name: string, cond: boolean, detail: string?)
		table.insert(out, { id = id, name = name, ok = cond, detail = detail or "" })
	end
	local byId = {}
	for _, t in UpgradeConfig.Tracks do
		byId[t.id] = t
	end

	do -- V08a: no duplicated units
		local cap = byId.capacity
		local line = UpgradeText.statLine(cap, cap.levels[1].value, cap.levels[2].value)
		local range = byId.range
		local rline = UpgradeText.statLine(range, range.levels[1].value, range.levels[2].value)
		local lower = string.lower(line)
		local _, n = string.gsub(lower, "slots", "")
		check("V08a", "Workshop stat lines write the unit once (no \"Slots 12 slots\")", n == 1 and string.find(rline, "studs") ~= nil and select(2, string.gsub(rline, "studs", "")) == 1, line .. " | " .. rline)
	end
	do -- V08b: motor preview leads with newly eligible species
		local m = byId.motor
		local text = UpgradeText.motorPreview(m.levels[1].value, m.levels[2].value)
		local newly = UpgradeText.newlyCatchable(m.levels[1].value, m.levels[2].value)
		check("V08b", "Motor preview starts with newly catchable species", #newly > 0 and string.sub(text, 1, 5) == "New: " and string.find(text, newly[1], 1, true) == 6, text)
	end
	do -- V08c: a level with nothing new says so instead of listing everything
		local m = byId.motor
		local text = UpgradeText.motorPreview(m.levels[2].value, m.levels[2].value)
		check("V08c", "Motor preview with no new species says so", string.find(text, "No new species", 1, true) == 1, text)
	end
	do -- V17: one shared camera offset
		local c = GameConfig.Camera
		check("V17a", "Camera offset comes from one config value (1.4, 0.4, 0)", c.EquippedOffset == Vector3.new(1.4, 0.4, 0) and c.NarrowEquippedOffset.X < c.EquippedOffset.X, tostring(c.EquippedOffset))
	end

	local A = deps.AnalyticsService
	A._reset("test")
	local fake = { testApi = {} }
	do -- V16a: counter key space is bounded
		for i = 1, A.MaxKeys + 100 do
			A.count("fixture_key_" .. i, 1, fake)
		end
		local sum = A.summary("test")
		check("V16a", "Counter names are capped; overflow lands in _other", sum.keys == A.MaxKeys and sum.counters._other == 100, string.format("keys=%d other=%s", sum.keys, tostring(sum.counters._other)))
	end
	A._reset("test")
	do -- V16b: timings are histograms with a bounded ring
		for i = 1, 1000 do
			A._observe("test", "fixture_timing", i)
		end
		local h = A.summary("test").timings.fixture_timing
		local total = 0
		for _, b in h.buckets do
			total += b
		end
		check("V16b", "Timings: 1000 samples -> fixed buckets sum to 1000, ring keeps 32", h and total == 1000 and #h.recent == A.RingSize and h.max == 1000 and h.min == 1, string.format("buckets=%d recent=%d", total, #h.recent))
	end
	A._reset("test")
	do -- V16c/d: tutorial transitions and denial reasons through a real commit path
		local s = {
			player = { Name = "fixture" },
			ready = true,
			profile = ProfileSchema.defaults(os.time()),
			revision = 0,
			frozen = false,
			testApi = {},
			leaseExpiresAt = math.huge,
			clock = function()
				return 0
			end,
		}
		s.profile.tutorial.step = "VisitMeadow"
		local okRes = deps.TransactionService.runSession(s, "fixture_visit", function(d)
			d.tutorial.milestones.visitedMeadow = true
			require(script.Parent.Parent.Domain.Tutorial).recompute(d)
			return Codes.Ok, nil
		end)
		local denyRes = deps.TransactionService.runSession(s, "fixture_sell", function(_d)
			return Codes.InsufficientResources, nil
		end)
		local c = A.summary("test").counters
		local liveC = A.summary("live").counters
		check("V16c", "Tutorial step transition counted once per change", okRes.success and c["tutorial_VisitMeadow_to_CaptureCottonbun"] == 1, tostring(s.profile.tutorial.step))
		check("V16d", "Denial reasons counted by action and code; fixtures never reach live scope", (not denyRes.success) and c["deny_fixture_sell_InsufficientResources"] == 1 and liveC["deny_fixture_sell_InsufficientResources"] == nil, tostring(denyRes.code))
	end
	A._reset("test")
	return out
end

return Tests
