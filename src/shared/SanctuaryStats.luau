--!strict
-- Derived sanctuary capacities (Phase 2). The ONLY place storage and pen
-- capacities are computed: server validation, domain rules and every UI
-- header read from here, so they always agree.

local Config = script.Parent.Config
local SanctuaryUpgradeConfig = require(Config.SanctuaryUpgradeConfig)
local FoodConfig = require(Config.FoodConfig)
local RegionConfig = require(Config.RegionConfig)

local SanctuaryStats = {}

local GREENHOUSE_FIELD = {
	marsh_greenhouse = "marshGreenhouse",
	highland_greenhouse = "highlandGreenhouse",
}
SanctuaryStats.GreenhouseField = GREENHOUSE_FIELD
local STORAGE_FIELD = {
	food_storage = "foodStorageRank",
	resource_storage = "resourceStorageRank",
}
SanctuaryStats.StorageField = STORAGE_FIELD

local function sanct(p: any): any
	return type(p.sanctuary) == "table" and p.sanctuary or {}
end

function SanctuaryStats.storageRank(p: any, storageId: string): number
	local r = sanct(p)[STORAGE_FIELD[storageId]]
	return if type(r) == "number" then r else 1
end

local function storageCap(p: any, storageId: string): number
	local def = SanctuaryUpgradeConfig.StorageById[storageId]
	local r = math.clamp(SanctuaryStats.storageRank(p, storageId), 1, #def.capacities)
	return def.capacities[r]
end

function SanctuaryStats.foodCapacity(p: any): number
	return storageCap(p, "food_storage")
end

function SanctuaryStats.resourceCapacity(p: any): number
	return storageCap(p, "resource_storage")
end

function SanctuaryStats.foodTotal(p: any): number
	local t = 0
	for _, n in p.food do
		t += n
	end
	return t
end

function SanctuaryStats.resourceTotal(p: any): number
	local t = 0
	for _, n in p.resources do
		t += n
	end
	return t
end

function SanctuaryStats.freeFood(p: any): number
	return math.max(0, SanctuaryStats.foodCapacity(p) - SanctuaryStats.foodTotal(p))
end

function SanctuaryStats.freeResource(p: any): number
	return math.max(0, SanctuaryStats.resourceCapacity(p) - SanctuaryStats.resourceTotal(p))
end

function SanctuaryStats.penUnlocked(p: any, penId: string): boolean
	local pen = p.pens and p.pens[penId]
	return type(pen) == "table" and pen.unlocked == true
end

function SanctuaryStats.penRank(p: any, penId: string): number
	local pen = p.pens and p.pens[penId]
	local r = type(pen) == "table" and pen.capacityRank
	return if type(r) == "number" then r else 1
end

-- Resident capacity of a pen (0 when locked). Never weighted transport slots.
function SanctuaryStats.penCapacity(p: any, penId: string): number
	local def = SanctuaryUpgradeConfig.PenById[penId]
	if not def or not SanctuaryStats.penUnlocked(p, penId) then
		return 0
	end
	local r = math.clamp(SanctuaryStats.penRank(p, penId), 1, #def.capacities)
	return def.capacities[r]
end

function SanctuaryStats.unlockedPens(p: any): { string }
	local out = {}
	for _, id in SanctuaryUpgradeConfig.PenIds do
		if SanctuaryStats.penUnlocked(p, id) then
			table.insert(out, id)
		end
	end
	return out
end

function SanctuaryStats.totalPenCapacity(p: any): number
	local n = 0
	for _, id in SanctuaryUpgradeConfig.PenIds do
		n += SanctuaryStats.penCapacity(p, id)
	end
	return n
end

function SanctuaryStats.greenhouseOwned(p: any, greenhouseId: string): boolean
	local f = GREENHOUSE_FIELD[greenhouseId]
	return f ~= nil and sanct(p)[f] == true
end

-- A garden node is usable when it is a base bed or its greenhouse is owned.
function SanctuaryStats.gardenNodeOwned(p: any, nodeId: string): boolean
	if table.find(FoodConfig.GardenNodeIds, nodeId) then
		return true
	end
	local gid = FoodConfig.NodeGreenhouse[nodeId]
	return gid ~= nil and SanctuaryStats.greenhouseOwned(p, gid)
end

function SanctuaryStats.ownedGardenNodes(p: any): { string }
	local out = {}
	for _, nodeId in FoodConfig.AllGardenNodeIds do
		if SanctuaryStats.gardenNodeOwned(p, nodeId) then
			table.insert(out, nodeId)
		end
	end
	return out
end

function SanctuaryStats.regionUnlocked(p: any, regionId: string): boolean
	if regionId == RegionConfig.StartingRegion then
		return true
	end
	return type(p.regions) == "table" and p.regions[regionId] == true
end

-- Requirement rows for a { motor?, region? } requirement.
function SanctuaryStats.reqRows(p: any, req: any): { any }
	local rows = {}
	if req.motor then
		table.insert(rows, { kind = "motor", met = (p.upgrades.motor or 1) >= req.motor, need = req.motor, have = p.upgrades.motor or 1 })
	end
	if req.region then
		local r = RegionConfig.ById[req.region]
		table.insert(rows, { kind = "region", met = SanctuaryStats.regionUnlocked(p, req.region), regionId = req.region, label = r and r.displayName or req.region })
	end
	return rows
end

function SanctuaryStats.reqMet(p: any, req: any): boolean
	for _, row in SanctuaryStats.reqRows(p, req) do
		if not row.met then
			return false
		end
	end
	return true
end

export type Offer = {
	upgradeId: string,
	toRank: number?, -- nil when maxed / not applicable
	cost: number?,
	req: any?,
	maxed: boolean,
	blockedBy: string?, -- "pen_locked" when a capacity upgrade needs the pen first
}

-- The next purchase for an upgrade id (exact rank and price), or maxed.
function SanctuaryStats.offer(p: any, upgradeId: string): Offer?
	local penId, what = string.match(upgradeId, "^(pen_%d)_(%a+)$")
	if penId then
		local def = SanctuaryUpgradeConfig.PenById[penId]
		if not def then
			return nil
		end
		if what == "unlock" then
			if def.free then
				return nil
			end
			if SanctuaryStats.penUnlocked(p, penId) then
				return { upgradeId = upgradeId, maxed = true }
			end
			return { upgradeId = upgradeId, toRank = 1, cost = def.unlockCost, req = def.unlockReq, maxed = false }
		elseif what == "capacity" then
			local cur = SanctuaryStats.penRank(p, penId)
			if cur >= #def.capacities then
				return { upgradeId = upgradeId, maxed = true }
			end
			local o: Offer = { upgradeId = upgradeId, toRank = cur + 1, cost = def.capacityCosts[cur + 1], req = def.capacityReq[cur + 1], maxed = false }
			if not SanctuaryStats.penUnlocked(p, penId) then
				o.blockedBy = "pen_locked"
			end
			return o
		end
		return nil
	end
	local sdef = SanctuaryUpgradeConfig.StorageById[upgradeId]
	if sdef then
		local cur = SanctuaryStats.storageRank(p, upgradeId)
		if cur >= #sdef.capacities then
			return { upgradeId = upgradeId, maxed = true }
		end
		return { upgradeId = upgradeId, toRank = cur + 1, cost = sdef.costs[cur + 1], req = sdef.reqs[cur + 1], maxed = false }
	end
	local gdef = SanctuaryUpgradeConfig.GreenhouseById[upgradeId]
	if gdef then
		if SanctuaryStats.greenhouseOwned(p, upgradeId) then
			return { upgradeId = upgradeId, maxed = true }
		end
		return { upgradeId = upgradeId, toRank = 1, cost = gdef.cost, req = gdef.req, maxed = false }
	end
	return nil
end

return SanctuaryStats
