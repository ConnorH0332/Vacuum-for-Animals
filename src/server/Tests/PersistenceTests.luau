--!strict
-- Studio-only persistence regression tests (V01, V02, V03, V13, T30-T32).
-- Every test builds its own isolated MockStore, synthetic negative user id and
-- fake clock, so nothing touches the live Studio session, its store or the
-- global clock. Fake sessions use a plain table as "player"; StateService
-- never fires remotes for them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local DataCfg = GameConfig.Data
local ProfileSchema = require(Shared.ProfileSchema)
local Codes = require(Shared.Protocol).Codes

local Tests = {}

type Result = { id: string, name: string, ok: boolean, detail: string }

local uidCounter = 0
local function nextUid(): number
	uidCounter += 1
	return -900000 - uidCounter * 7 - math.random(0, 6)
end

local function waitUntil(cond: () -> boolean, timeout: number): boolean
	local t0 = os.clock()
	while not cond() do
		if os.clock() - t0 > timeout then
			return false
		end
		task.wait()
	end
	return true
end

local function profileWith(coins: number): any
	local p = ProfileSchema.defaults(1)
	p.coins = coins
	return p
end

function Tests.run(deps: any): { Result }
	local out: { Result } = {}
	local function check(id: string, name: string, cond: boolean, detail: string?)
		table.insert(out, { id = id, name = name, ok = cond == true, detail = detail or "" })
	end
	local DS = deps.DataService
	if not DS._api then
		check("V01", "persistence tests", false, "Studio test API missing")
		return out
	end
	local PSS = deps.PlayerSessionService

	-- Fixture: isolated store + controllable clock + API bound to both.
	local function fixture()
		local f: any = { now = 1_700_000_000 }
		f.store = DS.MockStore.new()
		f.api = DS._api(f.store, function()
			return f.now
		end)
		f.uid = nextUid()
		f.key = f.api.key(f.uid)
		return f
	end
	local function commit(f: any, token: string, gen: number, base: number, coins: number, release: boolean, id: string?): any
		return f.api.save(f.uid, {
			token = token,
			generation = gen,
			baseVersion = base,
			snapshot = profileWith(coins),
			commitId = id or (token .. "#" .. tostring(math.random(1, 1e9))),
			release = release,
		})
	end
	-- Fake session wired to a fixture, as PlayerSessionService would build it.
	local function fakeSession(f: any, token: string): any
		local r = f.api.acquire(f.uid, token)
		assert(r.ok, "fixture acquire failed: " .. tostring(r.reason))
		return {
			player = { UserId = f.uid, Name = "fixture" },
			userId = f.uid,
			token = token,
			profile = r.profile,
			ready = true,
			frozen = false,
			frozenReason = nil,
			revision = 0,
			runtimeSeq = 0,
			battery = 100,
			batterySeq = 0,
			dirty = false,
			critical = false,
			criticalRevision = 0,
			saving = false,
			savedRevision = 0,
			nextSaveAt = math.huge,
			lastSaveClock = nil,
			leaseExpiresAt = r.expiresAt,
			generation = r.generation,
			committedVersion = r.baseVersion,
			pendingCommitIds = {},
			commitSeq = 0,
			finalizing = false,
			finalized = false,
			epoch = "fixture",
			outSeq = 0,
			saveFailures = 0,
			idCache = {},
			idOrder = {},
			actionState = "Ready",
			firsts = {},
			isTestProfile = true,
			testApi = f.api,
			clock = function()
				return f.now
			end,
		}
	end
	local function addCoins(s: any, n: number, critical: boolean): any
		return deps.TransactionService.runSession(s, "test_coins", function(d)
			d.coins += n
			return Codes.Ok, nil
		end, { critical = critical })
	end
	local function storedCoins(f: any): number?
		local rec = f.store.data[f.key]
		return rec and rec.payload and rec.payload.coins
	end

	---------------------------------------------------------------------------
	-- V01: fencing
	---------------------------------------------------------------------------
	do -- A/B/C from the audit
		local f = fixture()
		local a = f.api.acquire(f.uid, "A")
		local sa = commit(f, "A", a.generation, a.baseVersion, 5, true)
		local b = f.api.acquire(f.uid, "B")
		local sb = commit(f, "B", b.generation, b.baseVersion, 20, true)
		local w = f.store.writes
		local stale = commit(f, "A", a.generation, 1, 5, false) -- A's different v2
		local wAfter = f.store.writes
		local c = f.api.acquire(f.uid, "C")
		check("V01a", "A/B/C: stale session A cannot overwrite B; C loads 20", sa.ok and sb.ok and not stale.ok and stale.reason == "lease_lost" and wAfter == w and c.ok and c.profile.coins == 20, string.format("stale=%s writes+%d C=%s", tostring(stale.reason), wAfter - w, tostring(c.profile and c.profile.coins)))
	end
	do -- absent lease
		local f = fixture()
		local a = f.api.acquire(f.uid, "A")
		commit(f, "A", a.generation, 0, 3, true)
		local w = f.store.writes
		local r = commit(f, "A", a.generation, 1, 9, false)
		check("V01b", "Save with no lease is denied (never re-acquires)", not r.ok and r.reason == "lease_lost" and f.store.writes == w and f.store.data[f.key].lease == nil and storedCoins(f) == 3, tostring(r.reason))
	end
	do -- expired own token
		local f = fixture()
		local a = f.api.acquire(f.uid, "A")
		f.now += GameConfig.Data.LeaseSeconds + 1
		local w = f.store.writes
		local r = commit(f, "A", a.generation, 0, 9, false)
		check("V01c", "Expired own lease: save denied, zero writes", not r.ok and r.reason == "lease_lost" and f.store.writes == w, tostring(r.reason))
	end
	do -- expired foreign lease
		local f = fixture()
		local a = f.api.acquire(f.uid, "A")
		f.now += GameConfig.Data.LeaseSeconds + 1
		local w = f.store.writes
		local rB = commit(f, "B", a.generation, 0, 50, false) -- B never acquired
		local b = f.api.acquire(f.uid, "B")
		local w2 = f.store.writes
		local rA = commit(f, "A", a.generation, 0, 9, false)
		check("V01d", "Expired foreign lease: unacquired writer denied; new owner gets next generation", not rB.ok and rB.reason == "lease_lost" and b.ok and b.generation == a.generation + 1 and not rA.ok and f.store.writes == w2 and w2 == w + 1, string.format("%s gen %d->%d %s", tostring(rB.reason), a.generation, b.generation or -1, tostring(rA.reason)))
	end
	do -- equal-version divergent payload
		local f = fixture()
		local a = f.api.acquire(f.uid, "A")
		local first = commit(f, "A", a.generation, 0, 10, false, "A#1")
		local w = f.store.writes
		local divergent = commit(f, "A", a.generation, 0, 99, false, "A#2")
		check("V01e", "Same base version, different payload: rejected as stale", first.ok and first.version == 1 and not divergent.ok and divergent.reason == "stale" and f.store.writes == w and storedCoins(f) == 10, tostring(divergent.reason))
	end
	do -- lost response after success, exact retry by commit id
		local f = fixture()
		local a = f.api.acquire(f.uid, "A")
		f.store.failNext.afterCommit = 1
		local w = f.store.writes
		local req = { token = "A", generation = a.generation, baseVersion = 0, snapshot = profileWith(12), commitId = "A#lost", release = true }
		local r1 = f.api.save(f.uid, req)
		local r2 = f.api.save(f.uid, req)
		check("V01f", "Lost response: retry with same commit id returns prior success, no second write", not r1.ok and r2.ok and r2.already == true and r2.version == 1 and f.store.writes == w + 1, string.format("%s / already=%s writes+%d", tostring(r1.reason), tostring(r2.already), f.store.writes - w))
	end
	do -- delayed release and delayed final save
		local f = fixture()
		local a = f.api.acquire(f.uid, "A")
		commit(f, "A", a.generation, 0, 4, false, "A#1")
		f.now += GameConfig.Data.LeaseSeconds + 1
		local b = f.api.acquire(f.uid, "B")
		commit(f, "B", b.generation, 1, 30, false, "B#1")
		local w = f.store.writes
		local released = f.api.release(f.uid, "A", a.generation)
		local late = commit(f, "A", a.generation, 1, 4, true, "A#2")
		check("V01g", "Delayed release / final save from an old session: denied, zero writes", not released and not late.ok and f.store.writes == w and storedCoins(f) == 30 and f.store.data[f.key].lease.token == "B", tostring(late.reason))
	end
	do -- concurrent acquisition
		local f = fixture()
		local results = {}
		for _, tok in { "A", "B" } do
			task.spawn(function()
				results[tok] = f.api.acquire(f.uid, tok)
			end)
		end
		waitUntil(function()
			return results.A ~= nil and results.B ~= nil
		end, 5)
		local oks = (if results.A and results.A.ok then 1 else 0) + (if results.B and results.B.ok then 1 else 0)
		local loser = if results.A and results.A.ok then results.B else results.A
		check("V01h", "Concurrent acquisition: exactly one owner", oks == 1 and loser ~= nil and loser.reason == "lease_held", string.format("owners=%d", oks))
	end
	do -- legacy envelope and malformed envelope
		local f = fixture()
		local legacy = profileWith(7)
		legacy.schemaVersion = nil
		f.store.data[f.key] = { payload = legacy, saveVersion = 3, lease = { token = "old", expiresAt = f.now - 5 } }
		local r = f.api.acquire(f.uid, "A")
		local f2 = fixture()
		f2.store.data[f2.key] = { payload = "not a table", saveVersion = 1 }
		local w = f2.store.writes
		local r2 = f2.api.acquire(f2.uid, "A")
		check("V01i", "Legacy envelope migrates (coins kept, base 3); malformed envelope quarantined untouched", r.ok and r.profile.coins == 7 and r.baseVersion == 3 and r.generation == 1 and f.store.data[f.key].format == 2 and not r2.ok and string.find(r2.reason or "", "corrupt") ~= nil and f2.store.writes == w and f2.store.data[f2.key].payload == "not a table", tostring(r2.reason))
	end

	---------------------------------------------------------------------------
	-- T30 / T31 / T32 (service level, on isolated fixtures)
	---------------------------------------------------------------------------
	do
		local f = fixture()
		f.store.failNext.read = 1
		local r = f.api.acquire(f.uid, "A")
		check("T30", "Store read failure: no profile, nothing written", not r.ok and string.find(r.reason or "", "read_failed") ~= nil and f.store.writes == 0 and f.store.data[f.key] == nil, r.reason)
	end
	do
		local f = fixture()
		local s = fakeSession(f, "A")
		addCoins(s, 5, false)
		f.store.failNext.write = GameConfig.Data.SaveRetries -- every attempt fails
		local ok1 = PSS.saveSession(s, false)
		local stillDirty = s.dirty
		local pending = #s.pendingCommitIds
		local ok2 = PSS.saveSession(s, false)
		check("T31", "Write failure: not reported saved, dirty kept, retry later succeeds", not ok1 and stillDirty and pending == 1 and not s.frozen and ok2 and not s.dirty and storedCoins(f) == 5, string.format("pending=%d frozen=%s", pending, tostring(s.frozen)))
	end
	do
		local f = fixture()
		local a = f.api.acquire(f.uid, "A")
		local b = f.api.acquire(f.uid, "B")
		check("T32", "Second session rejected while the lease is held", a.ok and not b.ok and b.reason == "lease_held", tostring(b.reason))
	end

	---------------------------------------------------------------------------
	-- V02: lease safety window with a delayed store
	---------------------------------------------------------------------------
	do
		local f = fixture()
		local s = fakeSession(f, "A")
		local t0 = f.now
		addCoins(s, 1, false)
		local hold = true
		f.store.hook = function()
			while hold do
				task.wait()
			end
		end
		local saveResult = nil
		task.spawn(function()
			saveResult = PSS.saveSession(s, false)
		end)
		waitUntil(function()
			return s.saving
		end, 2)
		-- 151 s into a 180 s lease with the write still hanging.
		f.now = t0 + GameConfig.Data.LeaseSeconds - GameConfig.Data.LeaseSafetyMargin + 1
		PSS._tick(s, os.clock())
		local frozeWhileSaving = s.frozen and s.saving
		local coinsBefore, revBefore = s.profile.coins, s.revision
		local econ = addCoins(s, 100, true)
		local capture = deps.TransactionService.runSession(s, "capture", function(d)
			d.coins += 1
			return Codes.Ok, nil
		end, { critical = true })
		hold = false
		f.store.hook = nil
		waitUntil(function()
			return saveResult ~= nil
		end, 3)
		check("V02a", "Hung write across 150 s: session freezes; no economic or capture commit; late success doesn't thaw", frozeWhileSaving and econ.code == Codes.Frozen and capture.code == Codes.Frozen and s.profile.coins == coinsBefore and s.revision == revBefore and saveResult == true and s.frozen, string.format("froze=%s econ=%s capture=%s save=%s frozenAfter=%s", tostring(frozeWhileSaving), econ.code, capture.code, tostring(saveResult), tostring(s.frozen)))
	end
	do -- loss
		local f = fixture()
		local s = fakeSession(f, "A")
		addCoins(s, 3, false)
		PSS.saveSession(s, false)
		f.now += GameConfig.Data.LeaseSeconds + 5
		local b = f.api.acquire(f.uid, "B")
		PSS._tick(s, os.clock())
		local w = f.store.writes
		local late = PSS.saveSession(s, true)
		check("V02b", "Lease lost: frozen, final save refused with zero writes", s.frozen and b.ok and not late and f.store.writes == w, tostring(s.frozenReason))
	end
	do -- recovery
		local f = fixture()
		local s = fakeSession(f, "A")
		addCoins(s, 8, false)
		PSS.saveSession(s, false)
		f.now += GameConfig.Data.LeaseSeconds + 5
		local b = f.api.acquire(f.uid, "B")
		check("V02c", "Recovery: next session loads the last committed state", b.ok and b.profile.coins == 8 and b.baseVersion == 1, tostring(b.profile and b.profile.coins))
	end

	do -- V02d: the store call is delayed past lease expiry; the save must be
		-- judged at the time the transform runs, not when it was requested.
		local f = fixture()
		local a = f.api.acquire(f.uid, "D")
		local writes = f.store.writes
		f.now += DataCfg.LeaseSeconds - 5 -- still valid when the save is requested
		f.store.hook = function()
			f.now += 30 -- UpdateAsync is delayed; lease expires meanwhile
		end
		local r = commit(f, "D", a.generation, a.baseVersion, 9, false)
		f.store.hook = nil
		check("V02d", "Delayed UpdateAsync past lease expiry: save denied with zero writes", (not r.ok) and r.reason == "lease_lost" and f.store.writes == writes, string.format("%s writes+%d", tostring(r.reason), f.store.writes - writes))
	end
	do -- V02e: a delayed acquire gets its expiry from the transform time, and a
		-- foreign lease that expired during the delay is not reported as held.
		local f = fixture()
		f.api.acquire(f.uid, "E1")
		f.now += DataCfg.LeaseSeconds - 5
		f.store.hook = function()
			f.now += 30
		end
		local b = f.api.acquire(f.uid, "E2")
		f.store.hook = nil
		local after = f.now
		local okSave = b.ok and commit(f, "E2", b.generation, b.baseVersion, 4, false)
		check("V02e", "Delayed acquire: expiry counted from transform time; lease expired during delay is taken over", b.ok and b.expiresAt == after + DataCfg.LeaseSeconds and okSave and okSave.ok == true, string.format("ok=%s exp-now=%s", tostring(b.ok), tostring(b.expiresAt and b.expiresAt - after)))
	end
	do -- re-audit 1: exact timeline acquire 1000 (expiry 1180), save asked 1179, transform 1181
		local f = fixture()
		f.now = 1000
		local a = f.api.acquire(f.uid, "R1")
		f.now = 1179
		f.store.hook = function()
			f.now = 1181
		end
		local w = f.store.writes
		local r = commit(f, "R1", a.generation, 0, 50, false, "R1#1")
		f.store.hook = nil
		check("V02f", "Save requested at 1179 but applied at 1181 (lease 1180) is refused", a.ok and a.expiresAt == 1180 and not r.ok and r.reason == "lease_lost" and f.store.writes == w and storedCoins(f) == nil, string.format("exp=%s %s writes+%d", tostring(a.expiresAt), tostring(r.reason), f.store.writes - w))
	end
	do -- re-audit 2: a reused commit id must carry the identical snapshot
		local f = fixture()
		local a = f.api.acquire(f.uid, "C")
		local first = commit(f, "C", a.generation, 0, 10, false, "C#1")
		local w = f.store.writes
		local divergent = commit(f, "C", a.generation, 0, 99, false, "C#1")
		local releaseFlip = commit(f, "C", a.generation, 0, 10, true, "C#1")
		check("V02g", "Commit id reused with different coins (10 then 99) is a conflict, not a success", first.ok and not divergent.ok and divergent.reason == "commit_conflict" and not releaseFlip.ok and f.store.writes == w and storedCoins(f) == 10, string.format("%s / %s writes+%d coins=%s", tostring(divergent.reason), tostring(releaseFlip.reason), f.store.writes - w, tostring(storedCoins(f))))
		-- Exact retry of the same content built with a different key order is
		-- still recognised (digest is order-independent).
		local snapA = profileWith(10)
		local snapB = {}
		local keys = {}
		for k in snapA do
			table.insert(keys, k)
		end
		for i = #keys, 1, -1 do
			snapB[keys[i]] = ProfileSchema.deepCopy(snapA[keys[i]])
		end
		local retry = f.api.save(f.uid, { token = "C", generation = a.generation, baseVersion = 0, snapshot = snapB, commitId = "C#1", release = false })
		check("V02h", "Exact retry (same content, any key order) still reports the earlier success with no write", retry.ok and retry.already == true and retry.version == 1 and f.store.writes == w and DS.digestOf(snapA) == DS.digestOf(snapB), string.format("ok=%s already=%s", tostring(retry.ok), tostring(retry.already)))
		local other = f.api.save(f.uid, { token = "C", generation = a.generation + 1, baseVersion = 0, snapshot = profileWith(10), commitId = "C#1", release = false })
		check("V02i", "Same commit id from another generation is refused", not other.ok and other.reason == "commit_conflict" and f.store.writes == w, tostring(other.reason))
	end

	---------------------------------------------------------------------------
	-- V03: critical save priority and single finalization
	---------------------------------------------------------------------------
	do
		local f = fixture()
		local s = fakeSession(f, "A")
		addCoins(s, 1, true) -- revision 1 (critical)
		local hold = true
		f.store.hook = function()
			while hold do
				task.wait()
			end
		end
		local done = false
		task.spawn(function()
			PSS.saveSession(s, false)
			done = true
		end)
		waitUntil(function()
			return s.saving
		end, 2)
		addCoins(s, 2, true) -- revision 2 (critical) during I/O
		hold = false
		f.store.hook = nil
		waitUntil(function()
			return done
		end, 3)
		local afterFirst = string.format("saved=%d critical=%s dirty=%s", s.savedRevision, tostring(s.critical), tostring(s.dirty))
		local pendingOk = s.savedRevision == 1 and s.critical and s.dirty
		local c0 = os.clock()
		s.lastSaveClock = c0
		PSS._tick(s, c0 + 1) -- inside the 6 s coalescing window: no save
		local early = s.saving
		PSS._tick(s, c0 + 6.1)
		waitUntil(function()
			return not s.saving and s.savedRevision == 2
		end, 3)
		check("V03a", "Critical N+1 made during save N stays pending and saves at the next eligible checkpoint", pendingOk and not early and s.savedRevision == 2 and not s.critical and not s.dirty and storedCoins(f) == 3, afterFirst)
	end
	do
		local f = fixture()
		local s = fakeSession(f, "A")
		addCoins(s, 4, true)
		local w = f.store.writes
		local n = 0
		for _ = 1, 2 do
			task.spawn(function()
				PSS._finalize(s)
				n += 1
			end)
		end
		waitUntil(function()
			return n == 2
		end, 5)
		local rec = f.store.data[f.key]
		check("V03b", "Overlapping leave + shutdown: exactly one final save and release", f.store.writes == w + 1 and rec.lease == nil and s.finalized and storedCoins(f) == 4, string.format("writes+%d", f.store.writes - w))
	end
	do
		local f = fixture()
		local s = fakeSession(f, "A")
		addCoins(s, 1, true)
		s.testApi = {
			save = function()
				error("boom")
			end,
			release = f.api.release,
		}
		local ok = PSS.saveSession(s, false)
		check("V03c", "An exception during save releases the saving flag", not ok and not s.saving and s.dirty, "")
	end

	---------------------------------------------------------------------------
	-- V13: profile validation / normalization
	---------------------------------------------------------------------------
	do
		local now = 1_000_000
		local function mig(edit: (any) -> ()): (boolean, any)
			local p = ProfileSchema.defaults(now)
			p.coins = 321
			edit(p)
			return ProfileSchema.migrate(p, now)
		end
		local ok1, p1 = mig(function(p)
			p.settings = nil
			p.tutorial.welcomed = nil
			p.tutorial.milestones = nil
		end)
		local ok2, p2 = mig(function(p)
			p.settings.sfxVolume = 5
			p.settings.musicVolume = -2
			p.settings.reducedMotion = "yes"
			p.settings.showHints = 1
			p.settings.junk = true
		end)
		local ok3, p3 = mig(function(p)
			p.tutorial.milestones = { captured = "true", placed = true, bogus = true }
			p.tutorial.welcomed = "no"
		end)
		local ok4 = mig(function(p)
			p.animals.x = "oops"
		end)
		local ok5 = mig(function(p)
			p.schemaVersion = ProfileSchema.CurrentVersion + 1
		end)
		local ok6 = mig(function(p)
			p.tutorial.bonusClaimed = "true"
		end)
		local ok7, p7 = mig(function(p)
			p.tutorial.bonusClaimed = true
			p.tutorial.milestones = { captured = true }
		end)
		check("V13a", "Missing legacy keys are filled (coins kept)", ok1 and p1.coins == 321 and p1.settings.showHints == true and p1.tutorial.welcomed == false, tostring(p1))
		check("V13b", "Out-of-range volumes clamped; string/number flags reset to defaults; unknown setting dropped", ok2 and p2.settings.sfxVolume == 1 and p2.settings.musicVolume == 0 and p2.settings.reducedMotion == false and p2.settings.showHints == true and p2.settings.junk == nil and p2.coins == 321, tostring(p2))
		check("V13c", "Non-boolean or unknown milestones are never treated as reached", ok3 and p3.tutorial.milestones.captured == nil and p3.tutorial.milestones.placed == true and p3.tutorial.milestones.bogus == nil and p3.tutorial.welcomed == false, tostring(p3))
		check("V13d", "Malformed nested record / future version / non-boolean bonus flag are rejected, not repaired", not ok4 and not ok5 and not ok6, "")
		check("V13e", "Claimed bonus is preserved through migration (no second bonus)", ok7 and p7.tutorial.bonusClaimed == true and p7.coins == 321, "")
		-- Validator rejects what normalization would have fixed if it bypassed migration.
		local bad = ProfileSchema.defaults(now)
		bad.settings.sfxVolume = 3
		local v1 = ProfileSchema.validate(bad)
		local bad2 = ProfileSchema.defaults(now)
		bad2.tutorial.milestones.whatever = true
		local v2 = ProfileSchema.validate(bad2)
		check("V13f", "Validator enforces volume range and the milestone whitelist", not v1 and not v2, "")
	end
	return out
end

return Tests
