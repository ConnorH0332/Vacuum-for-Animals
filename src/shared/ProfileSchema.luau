--!strict
-- Profile defaults, migration, validation and derived counts.
-- Pure functions: no Roblox services, so they run in unit tests too.
--
-- Invariants (checked by validate after every mutation and on load):
--  * coins is an integer in [0, CoinCap]
--  * upgrade levels are integers inside their track; multi-target prereqs hold
--  * all IDs are known; all amounts are non-negative safe integers
--  * total food <= FoodCapacity, total resources <= ResourceCapacity
--  * weighted backpack slots <= current capacity; each pen <= OccupantCapacity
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
local MathUtil = require(script.Parent.MathUtil)
local Stats = require(script.Parent.Stats)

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
	for _, nodeId in FoodConfig.GardenNodeIds do
		garden[nodeId] = 0 -- 0 = ready now
	end
	local pens = {}
	for _, penId in GameConfig.Pens.Ids do
		pens[penId] = { unlocked = true }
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
	}
end

-- Sequential migrations: migrations[n] upgrades a version-n profile to n+1.
-- Each must be idempotent and must not delete owned animals.
local migrations: { [number]: (any) -> any } = {
	-- [0] covers pre-release dev profiles without schemaVersion.
	[0] = function(p)
		p.schemaVersion = 1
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
	for _, sub in { "upgrades", "pens", "food", "resources", "garden", "tutorial", "settings" } do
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
	end
	for k in p.upgrades do
		if not UpgradeConfig.ById[k] then
			return false, "unknown upgrade " .. tostring(k)
		end
	end
	-- pens
	if type(p.pens) ~= "table" then
		return false, "pens"
	end
	for k, v in p.pens do
		if type(k) ~= "string" or type(v) ~= "table" or type(v.unlocked) ~= "boolean" then
			return false, "pen record"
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
	if ProfileSchema.foodTotal(p) > GameConfig.Storage.FoodCapacity then
		return false, "food over capacity"
	end
	if ProfileSchema.resourceTotal(p) > GameConfig.Storage.ResourceCapacity then
		return false, "resources over capacity"
	end
	-- garden
	if type(p.garden) ~= "table" then
		return false, "garden"
	end
	for k, t in p.garden do
		if not FoodConfig.ByGardenNode[k] or not MathUtil.isFiniteNumber(t) or t < 0 then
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
		if a.variantId ~= "normal" then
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
	for _, n in penCounts do
		if n > GameConfig.Pens.OccupantCapacity then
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
		if not SpeciesConfig.ById[k] or type(j) ~= "table" or not isCount(j.lifetimeCaptured) or not MathUtil.isFiniteNumber(j.firstDiscoveredAt) then
			return false, "journal entry " .. tostring(k)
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
	}
end

return ProfileSchema
