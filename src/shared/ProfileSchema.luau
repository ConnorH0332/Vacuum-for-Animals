--!strict
-- Profile defaults, migration, validation and derived counts.
-- Pure functions: no Roblox services, so they run in unit tests too.
--
-- Invariants (checked by validate after every mutation and on load):
--  * coins is an integer in [0, CoinCap]
--  * upgrade levels are integers inside their track; multi-target prereqs hold
--  * all IDs are known; all amounts are non-negative safe integers
--  * total food / resources <= capacity derived from storage rank
--    (SanctuaryStats); weighted backpack slots <= current capacity; each pen
--    holds at most its derived resident capacity (0 while locked)
--  * Phase 2: region flags are a boolean whitelist (meadow always true,
--    sunstone requires ripplewater); trail flags only for unlocked regions;
--    sanctuary ranks/greenhouses within config and their region unlocked;
--    expedition claim flags known ids; journal variant tallies add up to the
--    species lifetime count and use only variants allowed for the species
--  * each animal has exactly one location; Habitat requires a known unlocked
--    pen, Backpack has no pen
--  * only Habitat animals may be Producing/Ready; NeedsFeed has no pending
--    cycle; Producing/Ready have a valid resource, positive units and
--    chronological timestamps

local Config = script.Parent.Config
local GameConfig = require(Config.GameConfig)
local SpeciesConfig = require(Config.SpeciesConfig)
local ResourceConfig = require(Config.ResourceConfig)
local FoodConfig = require(Config.FoodConfig)
local UpgradeConfig = require(Config.UpgradeConfig)
local TutorialConfig = require(Config.TutorialConfig)
local RegionConfig = require(Config.RegionConfig)
local SanctuaryUpgradeConfig = require(Config.SanctuaryUpgradeConfig)
local VariantConfig = require(Config.VariantConfig)
local ExpeditionConfig = require(Config.ExpeditionConfig)
local MathUtil = require(script.Parent.MathUtil)
local Stats = require(script.Parent.Stats)
local SanctuaryStats = require(script.Parent.SanctuaryStats)

local ProfileSchema = {}

ProfileSchema.CurrentVersion = GameConfig.Data.SchemaVersion

function ProfileSchema.deepCopy<T>(value: T): T
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value :: any do
		out[k] = ProfileSchema.deepCopy(v)
	end
	return out :: any
end

function ProfileSchema.defaults(now: number): any
	local food = {}
	for id, n in FoodConfig.StartingFood do
		food[id] = n
	end
	local resources = {}
	for _, r in ResourceConfig.List do
		resources[r.id] = 0
	end
	local garden = {}
	for _, nodeId in FoodConfig.AllGardenNodeIds do
		garden[nodeId] = 0 -- 0 = ready now (greenhouse beds still need ownership)
	end
	local pens = {}
	for _, def in SanctuaryUpgradeConfig.Pens do
		pens[def.id] = { unlocked = def.free, capacityRank = 1 }
	end
	local regions = {}
	for _, r in RegionConfig.List do
		regions[r.id] = r.id == RegionConfig.StartingRegion
	end
	local stations = {}
	for _, st in RegionConfig.Stations do
		stations[st.id] = st.id == "hub_station"
	end
	local wild = {}
	for _, id in FoodConfig.WildNodeIds do
		wild[id] = 0
	end
	return {
		schemaVersion = ProfileSchema.CurrentVersion,
		coins = 0,
		upgrades = { motor = 1, range = 1, capacity = 1, battery = 1, multiTarget = 1 },
		animals = {},
		pens = pens,
		food = food,
		resources = resources,
		garden = garden,
		journal = {},
		tutorial = {
			step = TutorialConfig.Steps[1].id,
			bonusClaimed = false,
			guidanceHidden = false,
			milestones = {},
			welcomed = false,
		},
		settings = { sfxVolume = 0.8, musicVolume = 0.5, reducedMotion = false, showHints = true },
		stats = { createdAt = now },
		saveVersion = 0,
		-- Phase 2
		regions = regions,
		trailStations = stations,
		sanctuary = { foodStorageRank = 1, resourceStorageRank = 1, marshGreenhouse = false, highlandGreenhouse = false },
		wildForage = wild,
		expedition = { claimed = {}, collectedCycles = 0 },
	}
end

-- Builds a journal variant tally for a legacy (Phase 1) entry: every legacy
-- capture was a normal animal, so normal discovery = first discovery and the
-- normal tally = lifetime count. Never manufactures a rare discovery.
local function legacyVariants(j: any): any
	return { normal = { discoveredAt = j.firstDiscoveredAt, captured = j.lifetimeCaptured } }
end

-- Sequential migrations: migrations[n] upgrades a version-n profile to n+1.
-- Each must be idempotent and must not delete owned animals.
local migrations: { [number]: (any) -> any } = {
	-- [0] covers pre-release dev profiles without schemaVersion.
	[0] = function(p)
		p.schemaVersion = 1
		return p
	end,
	-- 1 -> 2 (Phase 2): new region/station/sanctuary/forage/expedition
	-- records at safe locked defaults; existing pens keep their unlock and get
	-- capacity rank 1; journal entries gain a normal-variant tally. Nothing
	-- that exists is changed or removed (coins, animals, pending cycles,
	-- tutorial, settings, garden cooldowns, resources, gear, lifetime counts).
	[1] = function(p)
		local d = ProfileSchema.defaults(0)
		if type(p.pens) == "table" then
			for _, rec in p.pens do
				if type(rec) == "table" and rec.capacityRank == nil then
					rec.capacityRank = 1
				end
			end
			for id, rec in d.pens do
				if p.pens[id] == nil then
					p.pens[id] = rec
				end
			end
		end
		if type(p.garden) == "table" then
			for id, t in d.garden do
				if p.garden[id] == nil then
					p.garden[id] = t
				end
			end
		end
		if type(p.journal) == "table" then
			for _, j in p.journal do
				if type(j) == "table" and j.variants == nil then
					j.variants = legacyVariants(j)
				end
			end
		end
		for _, k in { "regions", "trailStations", "sanctuary", "wildForage", "expedition" } do
			if p[k] == nil then
				p[k] = d[k]
			end
		end
		return p
	end,
}

-- Preferences and guidance flags carry no value, so legacy or malformed ones
-- are repaired to safe defaults instead of rejecting the whole profile (V13).
-- bonusClaimed is NOT repaired here: a non-boolean is rejected by validation
-- so a contradiction can never re-grant the one-time bonus.
local function normalizePreferences(p: any, d: any)
	local st = p.settings
	if type(st) == "table" then
		for _, k in { "sfxVolume", "musicVolume" } do
			local v = st[k]
			if not MathUtil.isFiniteNumber(v) then
				st[k] = d.settings[k]
			else
				st[k] = math.clamp(v, 0, 1)
			end
		end
		for _, k in { "reducedMotion", "showHints" } do
			if type(st[k]) ~= "boolean" then
				st[k] = d.settings[k]
			end
		end
		for k in st do
			if d.settings[k] == nil then
				st[k] = nil
			end
		end
	end
	local t = p.tutorial
	if type(t) == "table" then
		for _, k in { "guidanceHidden", "welcomed" } do
			if type(t[k]) ~= "boolean" then
				t[k] = d.tutorial[k]
			end
		end
		if type(t.milestones) == "table" then
			for k, v in t.milestones do
				if not TutorialConfig.Milestones[k] then
					t.milestones[k] = nil -- unknown legacy flag
				elseif type(v) ~= "boolean" then
					t.milestones[k] = nil -- treated as not reached; never as reached
				end
			end
		end
		if not TutorialConfig.Index[t.step] then
			t.step = d.tutorial.step -- recomputed from milestones after load
		end
	end
end

-- Fill harmless missing optional fields with defaults (never overwrites).
local function fillDefaults(p: any, now: number)
	local d = ProfileSchema.defaults(now)
	for k, v in d do
		if p[k] == nil then
			p[k] = v
		end
	end
	for _, sub in { "upgrades", "pens", "food", "resources", "garden", "tutorial", "settings", "regions", "trailStations", "sanctuary", "wildForage", "expedition" } do
		if type(p[sub]) == "table" then
			for k, v in d[sub] do
				if p[sub][k] == nil then
					p[sub][k] = ProfileSchema.deepCopy(v)
				end
			end
		end
	end
	if type(p.tutorial) == "table" and type(p.tutorial.milestones) ~= "table" then
		p.tutorial.milestones = {}
	end
	if type(p.stats) ~= "table" then
		p.stats = { createdAt = now }
	end
	if type(p.pens) == "table" then
		for _, rec in p.pens do
			if type(rec) == "table" and rec.capacityRank == nil then
				rec.capacityRank = 1
			end
		end
	end
	if type(p.expedition) == "table" and type(p.expedition.claimed) ~= "table" and p.expedition.claimed == nil then
		p.expedition.claimed = {}
	end
	if type(p.animals) == "table" then
		for _, a in p.animals do
			if type(a) == "table" and a.variantId == nil then
				a.variantId = "normal"
			end
		end
	end
	normalizePreferences(p, d)
end

-- Returns ok, profileOrError. Unknown future versions are rejected rather than
-- downgraded; structurally corrupt data is rejected (never silently repaired).
function ProfileSchema.migrate(raw: any, now: number): (boolean, any)
	if type(raw) ~= "table" then
		return false, "profile is not a table"
	end
	local p = ProfileSchema.deepCopy(raw)
	local v = p.schemaVersion
	if v == nil then
		v = 0
	end
	if not MathUtil.isSafeInteger(v) or v < 0 then
		return false, "bad schemaVersion"
	end
	if v > ProfileSchema.CurrentVersion then
		return false, "profile from a newer game version"
	end
	while v < ProfileSchema.CurrentVersion do
		local step = migrations[v]
		if not step then
			return false, "no migration from version " .. tostring(v)
		end
		p = step(p)
		v += 1
		p.schemaVersion = v
	end
	if type(p.animals) ~= "table" then
		return false, "animals missing"
	end
	fillDefaults(p, now)
	local ok, err = ProfileSchema.validate(p)
	if not ok then
		return false, err
	end
	return true, p
end

local function isCount(n: any): boolean
	return MathUtil.isSafeInteger(n) and n >= 0
end

function ProfileSchema.foodTotal(p: any): number
	local t = 0
	for _, n in p.food do
		t += n
	end
	return t
end

function ProfileSchema.resourceTotal(p: any): number
	local t = 0
	for _, n in p.resources do
		t += n
	end
	return t
end

function ProfileSchema.backpackSlotsUsed(p: any): number
	local used = 0
	for _, a in p.animals do
		if a.location == "Backpack" then
			local s = SpeciesConfig.ById[a.speciesId]
			used += if s then s.packSlots else 0
		end
	end
	return used
end

function ProfileSchema.backpackCount(p: any): number
	local n = 0
	for _, a in p.animals do
		if a.location == "Backpack" then
			n += 1
		end
	end
	return n
end

-- Stable order: acquiredAt, then animalId.
function ProfileSchema.sortedIds(p: any, filter: (string, any) -> boolean): { string }
	local ids = {}
	for id, a in p.animals do
		if filter(id, a) then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(x, y)
		local ax, ay = p.animals[x].acquiredAt, p.animals[y].acquiredAt
		if ax ~= ay then
			return ax < ay
		end
		return x < y
	end)
	return ids
end

function ProfileSchema.penOccupants(p: any, penId: string): { string }
	return ProfileSchema.sortedIds(p, function(_, a)
		return a.location == "Habitat" and a.penId == penId
	end)
end

function ProfileSchema.ownedCount(p: any, speciesId: string): number
	local n = 0
	for _, a in p.animals do
		if a.speciesId == speciesId then
			n += 1
		end
	end
	return n
end

-- Producing animals whose readyAt has passed become Ready. Timestamps further
-- in the future than the species duration (+ skew) are clamped down so a bad
-- clock can never strand a cycle. Returns true if anything changed.
function ProfileSchema.reconcileCare(p: any, now: number): boolean
	local changed = false
	for _, a in p.animals do
		if a.careState == "Producing" and type(a.readyAt) == "number" then
			local s = SpeciesConfig.ById[a.speciesId]
			if s and a.readyAt > now + s.productionSeconds + 60 then
				a.readyAt = now + s.productionSeconds
				a.fedAt = now
				changed = true
			end
			if a.readyAt <= now then
				a.careState = "Ready"
				changed = true
			end
		end
	end
	return changed
end

function ProfileSchema.validate(p: any): (boolean, string?)
	if type(p) ~= "table" then
		return false, "not a table"
	end
	if p.schemaVersion ~= ProfileSchema.CurrentVersion then
		return false, "schemaVersion"
	end
	if not isCount(p.coins) or p.coins > GameConfig.Wallet.CoinCap then
		return false, "coins"
	end
	if not isCount(p.saveVersion) then
		return false, "saveVersion"
	end
	-- upgrades
	if type(p.upgrades) ~= "table" then
		return false, "upgrades"
	end
	for _, trackId in UpgradeConfig.TrackIds do
		local lv = p.upgrades[trackId]
		local track = UpgradeConfig.ById[trackId]
		if not MathUtil.isSafeInteger(lv) or lv < 1 or lv > #track.levels then
			return false, "upgrade level " .. trackId
		end
		local req = track.levels[lv].requiresMotor
		if req and p.upgrades.motor < req then
			return false, "upgrade prereq " .. trackId
		end
		for l = 2, lv do
			local rr = track.levels[l].requiresRegion
			if rr and not SanctuaryStats.regionUnlocked(p, rr) then
				return false, "upgrade region " .. trackId
			end
		end
	end
	for k in p.upgrades do
		if not UpgradeConfig.ById[k] then
			return false, "unknown upgrade " .. tostring(k)
		end
	end
	-- regions (boolean whitelist; meadow always open; sunstone needs ripplewater)
	if type(p.regions) ~= "table" then
		return false, "regions"
	end
	for k, v in p.regions do
		if not RegionConfig.ById[k] or type(v) ~= "boolean" then
			return false, "region flag " .. tostring(k)
		end
	end
	if p.regions[RegionConfig.StartingRegion] ~= true then
		return false, "starting region locked"
	end
	if p.regions.sunstone == true and p.regions.ripplewater ~= true then
		return false, "region order"
	end
	-- trail stations: discovered only in unlocked regions; hub always known
	if type(p.trailStations) ~= "table" then
		return false, "trailStations"
	end
	for k, v in p.trailStations do
		local st = RegionConfig.StationById[k]
		if not st or type(v) ~= "boolean" then
			return false, "station flag " .. tostring(k)
		end
		if v and not SanctuaryStats.regionUnlocked(p, st.regionId) then
			return false, "station in locked region " .. k
		end
	end
	-- sanctuary ranks and greenhouses
	local sc = p.sanctuary
	if type(sc) ~= "table" then
		return false, "sanctuary"
	end
	for k in sc do
		if k ~= "foodStorageRank" and k ~= "resourceStorageRank" and k ~= "marshGreenhouse" and k ~= "highlandGreenhouse" then
			return false, "sanctuary key " .. tostring(k)
		end
	end
	for storageId, field in SanctuaryStats.StorageField do
		local def = SanctuaryUpgradeConfig.StorageById[storageId]
		local r = sc[field]
		if not MathUtil.isSafeInteger(r) or r < 1 or r > #def.capacities then
			return false, "storage rank " .. storageId
		end
		for rank = 2, r do
			local req = def.reqs[rank]
			if req.region and not SanctuaryStats.regionUnlocked(p, req.region) then
				return false, "storage rank region " .. storageId
			end
		end
	end
	for gid, field in SanctuaryStats.GreenhouseField do
		local v = sc[field]
		if type(v) ~= "boolean" then
			return false, "greenhouse flag " .. gid
		end
		local req = SanctuaryUpgradeConfig.GreenhouseById[gid].req
		if v and req.region and not SanctuaryStats.regionUnlocked(p, req.region) then
			return false, "greenhouse region " .. gid
		end
	end
	-- pens: known ids, ranks in range, original pens always unlocked
	if type(p.pens) ~= "table" then
		return false, "pens"
	end
	for k, v in p.pens do
		local def = SanctuaryUpgradeConfig.PenById[k]
		if not def or type(v) ~= "table" or type(v.unlocked) ~= "boolean" then
			return false, "pen record"
		end
		if not MathUtil.isSafeInteger(v.capacityRank) or v.capacityRank < 1 or v.capacityRank > #def.capacities then
			return false, "pen rank " .. k
		end
		if def.free and not v.unlocked then
			return false, "starter pen locked " .. k
		end
		if not def.free and v.unlocked and def.unlockReq.region and not SanctuaryStats.regionUnlocked(p, def.unlockReq.region) then
			return false, "pen region " .. k
		end
	end
	for _, def in SanctuaryUpgradeConfig.Pens do
		if p.pens[def.id] == nil then
			return false, "pen missing " .. def.id
		end
	end
	-- wild forage cooldowns
	if type(p.wildForage) ~= "table" then
		return false, "wildForage"
	end
	for k, t in p.wildForage do
		if not FoodConfig.WildNodeById[k] or not MathUtil.isFiniteNumber(t) or t < 0 then
			return false, "wild node " .. tostring(k)
		end
	end
	-- expedition
	local ex = p.expedition
	if type(ex) ~= "table" or type(ex.claimed) ~= "table" or not isCount(ex.collectedCycles) or ex.collectedCycles > ExpeditionConfig.CycleCounterCap then
		return false, "expedition"
	end
	for k, v in ex.claimed do
		if not ExpeditionConfig.ById[k] or v ~= true then
			return false, "expedition claim " .. tostring(k)
		end
	end
	for k in ex do
		if k ~= "claimed" and k ~= "collectedCycles" then
			return false, "expedition key " .. tostring(k)
		end
	end
	-- food / resources
	for _, pair in { { p.food, FoodConfig.ById, "food" }, { p.resources, ResourceConfig.ById, "resources" } } do
		local tbl, known, label = pair[1], pair[2], pair[3]
		if type(tbl) ~= "table" then
			return false, label
		end
		for k, n in tbl do
			if not (known :: any)[k] or not isCount(n) then
				return false, label .. " entry " .. tostring(k)
			end
		end
	end
	if ProfileSchema.foodTotal(p) > SanctuaryStats.foodCapacity(p) then
		return false, "food over capacity"
	end
	if ProfileSchema.resourceTotal(p) > SanctuaryStats.resourceCapacity(p) then
		return false, "resources over capacity"
	end
	-- garden
	if type(p.garden) ~= "table" then
		return false, "garden"
	end
	for k, t in p.garden do
		if not FoodConfig.ByGardenNode[k] or not table.find(FoodConfig.AllGardenNodeIds, k) or not MathUtil.isFiniteNumber(t) or t < 0 then
			return false, "garden node " .. tostring(k)
		end
	end
	-- animals
	if type(p.animals) ~= "table" then
		return false, "animals"
	end
	local penCounts: { [string]: number } = {}
	for id, a in p.animals do
		if type(id) ~= "string" or #id == 0 or #id > 64 or type(a) ~= "table" then
			return false, "animal id"
		end
		local s = SpeciesConfig.ById[a.speciesId]
		if not s then
			return false, "animal species " .. id
		end
		if type(a.variantId) ~= "string" or not table.find(VariantConfig.allowedFor(s.regionId), a.variantId) then
			return false, "animal variant " .. id
		end
		if not MathUtil.isFiniteNumber(a.acquiredAt) then
			return false, "animal acquiredAt " .. id
		end
		if a.location == "Backpack" then
			if a.penId ~= nil then
				return false, "backpack animal has pen " .. id
			end
		elseif a.location == "Habitat" then
			local pen = type(a.penId) == "string" and p.pens[a.penId]
			if not pen or not pen.unlocked then
				return false, "habitat animal pen " .. id
			end
			penCounts[a.penId] = (penCounts[a.penId] or 0) + 1
		else
			return false, "animal location " .. id
		end
		if a.careState == "NeedsFeed" then
			if a.pendingUnits ~= nil or a.pendingResourceId ~= nil or a.readyAt ~= nil or a.fedAt ~= nil then
				return false, "NeedsFeed with pending cycle " .. id
			end
		elseif a.careState == "Producing" or a.careState == "Ready" then
			if a.location ~= "Habitat" then
				return false, "producing outside habitat " .. id
			end
			if a.pendingResourceId ~= s.outputResourceId then
				return false, "pending resource " .. id
			end
			if not MathUtil.isSafeInteger(a.pendingUnits) or a.pendingUnits <= 0 or a.pendingUnits > 100 then
				return false, "pending units " .. id
			end
			if not MathUtil.isFiniteNumber(a.fedAt) or not MathUtil.isFiniteNumber(a.readyAt) or a.readyAt < a.fedAt then
				return false, "care timestamps " .. id
			end
		else
			return false, "care state " .. id
		end
	end
	for penId, n in penCounts do
		if n > SanctuaryStats.penCapacity(p, penId) then
			return false, "pen over capacity"
		end
	end
	local stats = Stats.derive(p.upgrades)
	if ProfileSchema.backpackSlotsUsed(p) > stats.capacity then
		return false, "backpack over capacity"
	end
	-- journal
	if type(p.journal) ~= "table" then
		return false, "journal"
	end
	for k, j in p.journal do
		local sp = SpeciesConfig.ById[k]
		if not sp or type(j) ~= "table" or not isCount(j.lifetimeCaptured) or not MathUtil.isFiniteNumber(j.firstDiscoveredAt) then
			return false, "journal entry " .. tostring(k)
		end
		if type(j.variants) ~= "table" then
			return false, "journal variants " .. k
		end
		local allowed = VariantConfig.allowedFor(sp.regionId)
		local tally = 0
		for vid, rec in j.variants do
			if not table.find(allowed, vid) or type(rec) ~= "table" or not MathUtil.isFiniteNumber(rec.discoveredAt) or not isCount(rec.captured) then
				return false, "journal variant " .. k .. "/" .. tostring(vid)
			end
			tally += rec.captured
		end
		if tally ~= j.lifetimeCaptured then
			return false, "journal variant tally " .. k
		end
	end
	-- tutorial
	local t = p.tutorial
	if type(t) ~= "table" or type(t.bonusClaimed) ~= "boolean" or type(t.guidanceHidden) ~= "boolean" or type(t.welcomed) ~= "boolean" or type(t.milestones) ~= "table" then
		return false, "tutorial"
	end
	if not TutorialConfig.Index[t.step] then
		return false, "tutorial step"
	end
	for k, v in t.milestones do
		if not TutorialConfig.Milestones[k] or type(v) ~= "boolean" then
			return false, "tutorial milestone " .. tostring(k)
		end
	end
	-- settings
	local st = p.settings
	if type(st) ~= "table" then
		return false, "settings"
	end
	for _, k in { "sfxVolume", "musicVolume" } do
		local v = st[k]
		if not MathUtil.isFiniteNumber(v) or v < 0 or v > 1 then
			return false, "settings " .. k
		end
	end
	if type(st.reducedMotion) ~= "boolean" or type(st.showHints) ~= "boolean" then
		return false, "settings flags"
	end
	return true, nil
end

-- What the owning client is allowed to see (no lease metadata, no internals).
function ProfileSchema.privateView(p: any): any
	return {
		coins = p.coins,
		upgrades = ProfileSchema.deepCopy(p.upgrades),
		animals = ProfileSchema.deepCopy(p.animals),
		pens = ProfileSchema.deepCopy(p.pens),
		food = ProfileSchema.deepCopy(p.food),
		resources = ProfileSchema.deepCopy(p.resources),
		garden = ProfileSchema.deepCopy(p.garden),
		journal = ProfileSchema.deepCopy(p.journal),
		tutorial = ProfileSchema.deepCopy(p.tutorial),
		settings = ProfileSchema.deepCopy(p.settings),
		regions = ProfileSchema.deepCopy(p.regions),
		trailStations = ProfileSchema.deepCopy(p.trailStations),
		sanctuary = ProfileSchema.deepCopy(p.sanctuary),
		wildForage = ProfileSchema.deepCopy(p.wildForage),
		expedition = ProfileSchema.deepCopy(p.expedition),
	}
end

return ProfileSchema
