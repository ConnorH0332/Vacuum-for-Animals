--!strict
-- Persistence: versioned profile per UserId with a session lease (fencing).
--
-- Raw record layout in the store:
--   { payload = <profile>, saveVersion = n, lease = { token, expiresAt } }
--
-- * Load acquires the lease atomically via UpdateAsync; it only succeeds if the
--   lease is missing, expired, or already ours. A failed read is never treated
--   as a new player: only a successful read with no payload creates defaults.
-- * Saves require our token and never overwrite a newer saveVersion.
-- * UpdateAsync transforms are deterministic and side-effect free (they only
--   set local diagnostic flags), because the platform may retry them.
-- * In Studio (configurable) an in-memory mock store is used and the client is
--   told it is a TEST PROFILE that does not persist across sessions.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local ProfileSchema = require(Shared.ProfileSchema)

local DataService = {}
local deps: any

local DataCfg = GameConfig.Data

---------------------------------------------------------------------------
-- Mock store (Studio / tests). Mimics UpdateAsync semantics closely enough
-- for load, lease and save tests, with failure injection.
---------------------------------------------------------------------------
local MockStore = {}
MockStore.__index = MockStore
MockStore.data = {} :: { [string]: any }
MockStore.failNext = { read = 0, write = 0 }

function MockStore:UpdateAsync(key: string, transform: (any) -> any): any
	task.wait() -- behave asynchronously like the real store
	local isWrite = true
	if MockStore.failNext.read > 0 then
		MockStore.failNext.read -= 1
		error("MockStore: simulated read failure")
	end
	local old = ProfileSchema.deepCopy(MockStore.data[key])
	local new = transform(old)
	if new == nil then
		return old
	end
	if isWrite and MockStore.failNext.write > 0 then
		MockStore.failNext.write -= 1
		error("MockStore: simulated write failure")
	end
	MockStore.data[key] = ProfileSchema.deepCopy(new)
	return new
end

function MockStore:GetAsync(key: string): any
	return ProfileSchema.deepCopy(MockStore.data[key])
end

DataService.MockStore = MockStore

---------------------------------------------------------------------------

local store: any = nil
local usingMock = false

local function now(): number
	return os.time()
end

local function keyFor(userId: number): string
	return DataCfg.KeyPrefix .. tostring(userId)
end

function DataService.Init(d)
	deps = d
	if RunService:IsStudio() and DataCfg.UseMockStoreInStudio then
		usingMock = true
		store = MockStore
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

export type LoadResult = { ok: boolean, reason: string?, profile: any?, isNew: boolean? }

-- One attempt to acquire the lease and read the payload.
local function tryLoad(userId: number, token: string): LoadResult
	if not store then
		return { ok = false, reason = "store_unavailable" }
	end
	local leaseHeld = false
	local t = now()
	local ok, result = pcall(function()
		return store:UpdateAsync(keyFor(userId), function(old)
			leaseHeld = false
			local rec = old or {}
			local lease = rec.lease
			if lease and lease.token ~= token and (lease.expiresAt or 0) > t then
				leaseHeld = true
				return nil -- abort: another session owns this profile
			end
			rec.lease = { token = token, expiresAt = t + DataCfg.LeaseSeconds }
			rec.saveVersion = rec.saveVersion or 0
			return rec
		end)
	end)
	if not ok then
		return { ok = false, reason = "read_failed:" .. tostring(result) }
	end
	if leaseHeld then
		return { ok = false, reason = "lease_held" }
	end
	local rec = result or {}
	if rec.payload == nil then
		local fresh = ProfileSchema.defaults(t)
		return { ok = true, profile = fresh, isNew = true }
	end
	local migrated, profileOrErr = ProfileSchema.migrate(rec.payload, t)
	if not migrated then
		-- Quarantine: do not overwrite, do not play on defaults.
		warn(string.format("[DataService] profile for %d rejected: %s", userId, tostring(profileOrErr)))
		return { ok = false, reason = "corrupt:" .. tostring(profileOrErr) }
	end
	profileOrErr.saveVersion = math.max(profileOrErr.saveVersion or 0, rec.saveVersion or 0)
	return { ok = true, profile = profileOrErr, isNew = false }
end

-- Loads with bounded retries and backoff with jitter.
function DataService.load(player: Player, token: string): LoadResult
	local last: LoadResult = { ok = false, reason = "not_attempted" }
	for attempt = 1, DataCfg.LoadRetries do
		if not player.Parent then
			return { ok = false, reason = "left" }
		end
		last = tryLoad(player.UserId, token)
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

export type SaveResult = { ok: boolean, reason: string? }

-- Saves a snapshot built by the caller (deep-copied before any yield).
-- release=true clears our lease after writing (final save on leave).
function DataService.save(userId: number, token: string, snapshot: any, release: boolean): SaveResult
	if not store then
		return { ok = false, reason = "store_unavailable" }
	end
	local lost, stale = false, false
	local t = now()
	local version = snapshot.saveVersion
	local ok, err = pcall(function()
		store:UpdateAsync(keyFor(userId), function(old)
			lost, stale = false, false
			local rec = old or {}
			local lease = rec.lease
			if lease and lease.token ~= token and (lease.expiresAt or 0) > t then
				lost = true
				return nil
			end
			if lease == nil and old ~= nil and rec.payload ~= nil and (rec.saveVersion or 0) > version then
				stale = true
				return nil
			end
			if (rec.saveVersion or 0) > version then
				stale = true
				return nil
			end
			return {
				payload = snapshot,
				saveVersion = version,
				lease = if release then nil else { token = token, expiresAt = t + DataCfg.LeaseSeconds },
			}
		end)
	end)
	if not ok then
		return { ok = false, reason = "write_failed:" .. tostring(err) }
	end
	if lost then
		return { ok = false, reason = "lease_lost" }
	end
	if stale then
		return { ok = false, reason = "stale" }
	end
	return { ok = true }
end

-- Releases a lease without writing a payload (used when a player leaves
-- before their profile finished loading).
function DataService.releaseLease(userId: number, token: string)
	if not store then
		return
	end
	pcall(function()
		store:UpdateAsync(keyFor(userId), function(old)
			if not old or not old.lease or old.lease.token ~= token then
				return nil
			end
			old.lease = nil
			return old
		end)
	end)
end

-- Studio-only hooks for the acceptance tests (MockStore never runs live).
if game:GetService("RunService"):IsStudio() then
	DataService._tryLoadForTests = tryLoad
	DataService._mockStore = MockStore
end

return DataService
