--!strict
-- Persistence: versioned profile per UserId, fenced by a session lease.
--
-- Stored envelope (format 2):
--   {
--     format = 2,
--     payload = <profile>,
--     saveVersion = n,             -- bumped by exactly 1 per committed save
--     generation = g,              -- bumped by exactly 1 per acquisition
--     lease = { token, generation, expiresAt }?,
--     lastCommit = { id, version }?, -- identity of the most recent commit
--   }
-- Older envelopes (no format/generation) are read as generation 0 and are
-- rewritten as format 2 on the next acquisition. Malformed envelopes are
-- quarantined: nothing is written and the player is not given defaults.
--
-- Rules (V01):
-- * Acquisition is the only operation that creates a lease. It succeeds only
--   if there is no unexpired foreign lease, and it bumps the generation.
-- * Every save and release must present the CURRENT, UNEXPIRED lease (same
--   token AND generation). An absent or expired lease is a denial; a save never
--   acquires a lease.
-- * A save must also name the stored saveVersion it builds on (expected base).
-- * A retry is recognised only by its commit id (one id per immutable
--   snapshot). If the stored lastCommit already has that id, the earlier write
--   is reported as success and nothing is written again. Equal versions alone
--   never count as a retry.
-- * Transforms only read their argument and pre-computed locals, so they are
--   deterministic when the platform retries them.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local Clock = require(script.Parent.Parent.Util.Clock)

local DataService = {}
local deps: any

local DataCfg = GameConfig.Data
local FORMAT = 2

---------------------------------------------------------------------------
-- Mock store (Studio / tests). Mimics UpdateAsync semantics with failure
-- injection, write counting and optional delays for ordering tests.
---------------------------------------------------------------------------
local MockStore = {}
MockStore.__index = MockStore

function MockStore.new(): any
	return setmetatable({
		data = {},
		writes = 0,
		failNext = { read = 0, write = 0, afterCommit = 0 },
		-- Optional hook(key, phase) called before the transform runs; tests use
		-- it to hold a call open (delays / reordering).
		hook = nil,
	}, MockStore)
end

function MockStore:UpdateAsync(key: string, transform: (any) -> any): any
	task.wait() -- behave asynchronously like the real store
	if self.hook then
		self.hook(key, "before")
	end
	if self.failNext.read > 0 then
		self.failNext.read -= 1
		error("MockStore: simulated read failure")
	end
	local old = ProfileSchema.deepCopy(self.data[key])
	local new = transform(old)
	if new == nil then
		return old
	end
	if self.failNext.write > 0 then
		self.failNext.write -= 1
		error("MockStore: simulated write failure")
	end
	self.data[key] = ProfileSchema.deepCopy(new)
	self.writes += 1
	if self.failNext.afterCommit > 0 then
		-- The write landed but the caller never hears back (lost response).
		self.failNext.afterCommit -= 1
		error("MockStore: simulated lost response after commit")
	end
	return new
end

function MockStore:GetAsync(key: string): any
	return ProfileSchema.deepCopy(self.data[key])
end

-- The shared in-memory store used by Studio play sessions.
local studioMock = MockStore.new()
DataService.MockStore = MockStore

---------------------------------------------------------------------------

local store: any = nil
local usingMock = false

local function keyFor(userId: number): string
	return DataCfg.KeyPrefix .. tostring(userId)
end

function DataService.Init(d)
	deps = d
	if RunService:IsStudio() and DataCfg.UseMockStoreInStudio then
		usingMock = true
		store = studioMock
	else
		local name = if DataCfg.UseProductionStore then DataCfg.ProductionStoreName else DataCfg.StoreName
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(name)
		end)
		if ok then
			store = result
		else
			warn("[DataService] DataStore unavailable:", result)
			store = nil
		end
	end
end

function DataService.isMock(): boolean
	return usingMock
end

function DataService.newToken(): string
	return game.JobId .. ":" .. HttpService:GenerateGUID(false)
end

-- Canonical, order-independent text for a save snapshot: keys sorted by type
-- then value, every value type-tagged, numbers at full precision. Two
-- snapshots with equal content always give the same text whatever the table
-- iteration order (JSON encoding of Luau tables gives no such guarantee).
local function canonical(v: any, out: { string })
	local tv = type(v)
	if tv == "table" then
		local keys = {}
		for k in v do
			table.insert(keys, k)
		end
		table.sort(keys, function(a, b)
			local ta, tb = type(a), type(b)
			if ta ~= tb then
				return ta < tb
			end
			return a < b
		end)
		table.insert(out, "{")
		for _, k in keys do
			canonical(k, out)
			table.insert(out, "=")
			canonical(v[k], out)
			table.insert(out, ";")
		end
		table.insert(out, "}")
	elseif tv == "number" then
		table.insert(out, "n" .. string.format("%.17g", v))
	elseif tv == "string" then
		table.insert(out, "s" .. #v .. ":" .. v)
	elseif tv == "boolean" then
		table.insert(out, if v then "T" else "F")
	else
		table.insert(out, "?" .. tv)
	end
end

-- Content digest of a snapshot: length plus two independent 32-bit hashes
-- (FNV-1a and a multiplicative hash) of the canonical text.
local function digestOf(snapshot: any): string
	local parts = {}
	canonical(snapshot, parts)
	local text = table.concat(parts)
	local h1, h2 = 2166136261, 5381
	for i = 1, #text do
		local b = string.byte(text, i)
		h1 = bit32.bxor(h1, b)
		h1 = (h1 * 16777619) % 4294967296
		h2 = (h2 * 33 + b) % 4294967296
	end
	return string.format("%d:%08x:%08x", #text, h1, h2)
end
DataService.digestOf = digestOf

local function isNonNegInt(v: any): boolean
	return type(v) == "number" and v == v and v >= 0 and v % 1 == 0 and v < 2 ^ 53
end

-- Envelope shape check. Returns an error string for malformed records.
local function envelopeError(rec: any): string?
	if rec == nil then
		return nil
	end
	if type(rec) ~= "table" then
		return "envelope not a table"
	end
	if rec.payload ~= nil and type(rec.payload) ~= "table" then
		return "payload not a table"
	end
	if rec.saveVersion ~= nil and not isNonNegInt(rec.saveVersion) then
		return "bad saveVersion"
	end
	if rec.generation ~= nil and not isNonNegInt(rec.generation) then
		return "bad generation"
	end
	local lease = rec.lease
	if lease ~= nil then
		if type(lease) ~= "table" or type(lease.token) ~= "string" or type(lease.expiresAt) ~= "number" then
			return "bad lease"
		end
		if lease.generation ~= nil and not isNonNegInt(lease.generation) then
			return "bad lease generation"
		end
	end
	local lc = rec.lastCommit
	if lc ~= nil and (type(lc) ~= "table" or type(lc.id) ~= "string" or not isNonNegInt(lc.version)) then
		return "bad lastCommit"
	end
	if lc ~= nil and lc.digest ~= nil and type(lc.digest) ~= "string" then
		return "bad lastCommit digest"
	end
	return nil
end

export type LoadResult = {
	ok: boolean,
	reason: string?,
	profile: any?,
	isNew: boolean?,
	generation: number?,
	baseVersion: number?,
	expiresAt: number?,
}

-- One attempt to acquire the lease and read the payload.
local function acquireWith(st: any, userId: number, token: string, nowFn: () -> number): LoadResult
	if not st then
		return { ok = false, reason = "store_unavailable" }
	end
	local t = nowFn()
	-- Lease time is read inside the transform (each attempt), never before the
	-- store call: a delayed UpdateAsync must judge leases by the current time.
	local expires = 0
	local leaseHeld, malformed = false, nil :: string?
	local gen, base = 0, 0
	local ok, result = pcall(function()
		return st:UpdateAsync(keyFor(userId), function(old)
			leaseHeld, malformed = false, nil
			local tNow = nowFn()
			expires = tNow + DataCfg.LeaseSeconds
			local bad = envelopeError(old)
			if bad then
				malformed = bad
				return nil
			end
			local rec = old or {}
			local lease = rec.lease
			if lease and lease.token == token and lease.generation ~= nil then
				-- Our own acquisition already landed (retried call): keep it.
				gen = lease.generation
			elseif lease and lease.expiresAt > tNow then
				leaseHeld = true
				return nil
			else
				gen = (rec.generation or 0) + 1
			end
			base = rec.saveVersion or 0
			rec.format = FORMAT
			rec.generation = gen
			rec.saveVersion = base
			rec.lease = { token = token, generation = gen, expiresAt = expires }
			return rec
		end)
	end)
	if not ok then
		return { ok = false, reason = "read_failed:" .. tostring(result) }
	end
	if malformed then
		warn(string.format("[DataService] envelope for %d quarantined: %s", userId, malformed))
		return { ok = false, reason = "corrupt:" .. malformed }
	end
	if leaseHeld then
		return { ok = false, reason = "lease_held" }
	end
	local rec = result or {}
	local info = { generation = gen, baseVersion = base, expiresAt = expires }
	if rec.payload == nil then
		local fresh = ProfileSchema.defaults(t)
		return { ok = true, profile = fresh, isNew = true, generation = info.generation, baseVersion = info.baseVersion, expiresAt = info.expiresAt }
	end
	local migrated, profileOrErr = ProfileSchema.migrate(rec.payload, t)
	if not migrated then
		-- Quarantine: do not overwrite, do not play on defaults. Our lease is
		-- released so the record is not locked for the lease duration.
		warn(string.format("[DataService] profile for %d rejected: %s", userId, tostring(profileOrErr)))
		pcall(function()
			st:UpdateAsync(keyFor(userId), function(old)
				if type(old) == "table" and type(old.lease) == "table" and old.lease.token == token and old.lease.generation == gen then
					old.lease = nil
					return old
				end
				return nil
			end)
		end)
		return { ok = false, reason = "corrupt:" .. tostring(profileOrErr) }
	end
	profileOrErr.saveVersion = base
	return { ok = true, profile = profileOrErr, isNew = false, generation = info.generation, baseVersion = info.baseVersion, expiresAt = info.expiresAt }
end

-- Loads with bounded retries and backoff with jitter.
function DataService.load(player: Player, token: string): LoadResult
	local last: LoadResult = { ok = false, reason = "not_attempted" }
	for attempt = 1, DataCfg.LoadRetries do
		if not player.Parent then
			return { ok = false, reason = "left" }
		end
		last = acquireWith(store, player.UserId, token, Clock.now)
		if last.ok then
			return last
		end
		if last.reason and string.sub(last.reason, 1, 7) == "corrupt" then
			return last -- retrying won't help
		end
		deps.AnalyticsService.count("data_load_retry")
		task.wait(math.min(2 ^ attempt, 10) + math.random() * 0.5)
	end
	return last
end

export type SaveRequest = {
	token: string,
	generation: number,
	baseVersion: number, -- the stored saveVersion this snapshot builds on
	snapshot: any, -- immutable deep copy; one snapshot per commitId
	commitId: string,
	pendingCommitIds: { string }?, -- earlier commits whose outcome was never confirmed
	release: boolean,
}

export type SaveResult = {
	ok: boolean,
	reason: string?,
	version: number?, -- the committed saveVersion
	expiresAt: number?, -- committed lease expiry (nil after release)
	already: boolean?, -- this commit id had already landed; nothing was written
}

local function saveWith(st: any, userId: number, req: SaveRequest, nowFn: () -> number): SaveResult
	if not st then
		return { ok = false, reason = "store_unavailable" }
	end
	-- The lease is judged with the time read inside the transform, so a call
	-- delayed by the store (or retried by it) uses the current time.
	-- The digest is computed once, outside the transform, from the immutable
	-- snapshot this commit id names.
	local digest = digestOf(req.snapshot)
	local wantRelease = req.release == true
	local expires = 0
	local reason: string? = nil
	local committed: number? = nil
	local already = false
	local ok, err = pcall(function()
		st:UpdateAsync(keyFor(userId), function(old)
			reason, committed, already = nil, nil, false
			local t = nowFn()
			expires = t + DataCfg.LeaseSeconds
			local bad = envelopeError(old)
			if bad then
				reason = "corrupt"
				return nil
			end
			if old == nil then
				reason = "lease_lost"
				return nil
			end
			local lc = old.lastCommit
			if lc and lc.id == req.commitId then
				-- A retry is only an EXACT repeat of the commit that landed: same
				-- content digest, writer generation, base and release intent.
				-- Anything else reusing the id is a conflicting write, refused
				-- without a false success (re-audit item 2).
				if lc.digest == digest and lc.generation == req.generation and lc.base == req.baseVersion and (lc.release == true) == wantRelease then
					already = true
					committed = lc.version
				else
					reason = "commit_conflict"
				end
				return nil
			end
			local lease = old.lease
			if not lease or lease.token ~= req.token or lease.generation ~= req.generation or lease.expiresAt <= t then
				reason = "lease_lost"
				return nil
			end
			local stored = old.saveVersion or 0
			local base = req.baseVersion
			if req.pendingCommitIds and lc and table.find(req.pendingCommitIds, lc.id) then
				base = lc.version -- our unconfirmed commit did land; build on it
			end
			if stored ~= base then
				reason = "stale"
				return nil
			end
			local v = stored + 1
			committed = v
			return {
				format = FORMAT,
				payload = req.snapshot,
				saveVersion = v,
				generation = old.generation,
				lease = if req.release then nil else { token = req.token, generation = req.generation, expiresAt = expires },
				lastCommit = { id = req.commitId, version = v, digest = digest, generation = req.generation, base = req.baseVersion, release = wantRelease },
			}
		end)
	end)
	if not ok then
		return { ok = false, reason = "write_failed:" .. tostring(err) }
	end
	if already then
		return { ok = true, version = committed, already = true } -- expiry of the earlier write is unknown here
	end
	if reason then
		return { ok = false, reason = reason }
	end
	return { ok = true, version = committed, expiresAt = if req.release then nil else expires }
end

function DataService.save(userId: number, req: SaveRequest): SaveResult
	return saveWith(store, userId, req, Clock.now)
end

-- Releases our lease without writing a payload (player left before their
-- profile finished loading, or the profile is frozen). Needs the current lease.
local function releaseWith(st: any, userId: number, token: string, generation: number): boolean
	if not st then
		return false
	end
	local released = false
	pcall(function()
		st:UpdateAsync(keyFor(userId), function(old)
			released = false
			if envelopeError(old) or old == nil or not old.lease then
				return nil
			end
			if old.lease.token ~= token or old.lease.generation ~= generation then
				return nil
			end
			old.lease = nil
			released = true
			return old
		end)
	end)
	return released
end

function DataService.releaseLease(userId: number, token: string, generation: number): boolean
	return releaseWith(store, userId, token, generation)
end

-- Studio-only hooks for the acceptance tests (mock stores never run live).
if RunService:IsStudio() then
	-- Bind the API to an isolated store instance for independent fixtures.
	-- nowFn lets a test drive lease time without touching live sessions.
	function DataService._api(st: any, nowFn: (() -> number)?)
		local clock = nowFn or Clock.now
		return {
			acquire = function(userId: number, token: string)
				return acquireWith(st, userId, token, clock)
			end,
			save = function(userId: number, req: SaveRequest)
				return saveWith(st, userId, req, clock)
			end,
			release = function(userId: number, token: string, generation: number)
				return releaseWith(st, userId, token, generation)
			end,
			key = keyFor,
		}
	end
	DataService._mockStore = studioMock
end

return DataService
