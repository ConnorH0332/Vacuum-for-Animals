--!strict
-- Region access rules (Phase 2). Pure functions over a profile so the server,
-- the gate panel and the map all report exactly the same conditions.

local Config = script.Parent.Config
local RegionConfig = require(Config.RegionConfig)
local SpeciesConfig = require(Config.SpeciesConfig)
local UpgradeConfig = require(Config.UpgradeConfig)
local SanctuaryStats = require(script.Parent.SanctuaryStats)

local RegionRules = {}

RegionRules.unlocked = SanctuaryStats.regionUnlocked

-- Species ids whose home region is regionId, in config order.
function RegionRules.speciesIn(regionId: string): { string }
	local out = {}
	for _, s in SpeciesConfig.List do
		if s.regionId == regionId then
			table.insert(out, s.id)
		end
	end
	return out
end

-- Distinct species of a region with a lifetime journal discovery.
function RegionRules.distinctDiscovered(p: any, regionId: string): number
	local n = 0
	for _, id in RegionRules.speciesIn(regionId) do
		if p.journal[id] ~= nil then
			n += 1
		end
	end
	return n
end

function RegionRules.totalDiscovered(p: any): number
	local n = 0
	for _, s in SpeciesConfig.List do
		if p.journal[s.id] ~= nil then
			n += 1
		end
	end
	return n
end

local function motorName(level: number): string
	local t = UpgradeConfig.ById.motor
	local nm = t.levelNames and t.levelNames[level]
	return if nm then string.format("Motor %d (%s)", level, nm) else "Motor " .. level
end

export type Row = { kind: string, label: string, met: boolean, have: number?, need: number? }

-- One row per condition, in config order (coins last), each with met state.
function RegionRules.requirements(p: any, regionId: string): { Row }
	local r = RegionConfig.ById[regionId]
	local rows: { Row } = {}
	if not r then
		return rows
	end
	for _, req in r.requirements do
		if req.kind == "motor" then
			local have = p.upgrades.motor or 1
			table.insert(rows, { kind = "motor", label = motorName(req.value :: number) .. " or higher", met = have >= (req.value :: number), have = have, need = req.value })
		elseif req.kind == "discovered" then
			local s = SpeciesConfig.ById[req.speciesId :: string]
			table.insert(rows, { kind = "discovered", label = "Discover a " .. (if s then s.displayName else tostring(req.speciesId)), met = p.journal[req.speciesId :: string] ~= nil })
		elseif req.kind == "distinct" then
			local have = RegionRules.distinctDiscovered(p, req.regionId :: string)
			local rr = RegionConfig.ById[req.regionId :: string]
			table.insert(rows, { kind = "distinct", label = string.format("Discover %d %s species", req.value :: number, if rr then rr.shortName else "?"), met = have >= (req.value :: number), have = have, need = req.value })
		elseif req.kind == "region" then
			local rr = RegionConfig.ById[req.regionId :: string]
			table.insert(rows, { kind = "region", label = "Open " .. (if rr then rr.displayName else "?"), met = SanctuaryStats.regionUnlocked(p, req.regionId :: string) })
		elseif req.kind == "coins" then
			table.insert(rows, { kind = "coins", label = string.format("%d coins", req.value :: number), met = p.coins >= (req.value :: number), have = p.coins, need = req.value })
		end
	end
	return rows
end

function RegionRules.cost(regionId: string): number
	local r = RegionConfig.ById[regionId]
	if r then
		for _, req in r.requirements do
			if req.kind == "coins" then
				return req.value :: number
			end
		end
	end
	return 0
end

-- Returns ok, firstUnmetKind.
function RegionRules.canUnlock(p: any, regionId: string): (boolean, string?)
	local r = RegionConfig.ById[regionId]
	if not r or not r.gate then
		return false, "unknown"
	end
	if SanctuaryStats.regionUnlocked(p, regionId) then
		return false, "already"
	end
	for _, row in RegionRules.requirements(p, regionId) do
		if not row.met then
			return false, row.kind
		end
	end
	return true, nil
end

-- Region of a pocket id (meadow for Phase 1 pockets).
function RegionRules.pocketRegion(pocketId: string): string
	return RegionConfig.PocketRegion[pocketId] or RegionConfig.StartingRegion
end

return RegionRules
