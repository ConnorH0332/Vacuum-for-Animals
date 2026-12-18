--!strict
-- Phase 2 progression transitions (pure draft mutations, non-yielding):
-- region unlocks, sanctuary purchases and trail-station discovery. Each
-- returns (code, details); the TransactionService validates and commits the
-- draft atomically, so coins and the new flag always change together.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local RegionConfig = require(Shared.Config.RegionConfig)
local SanctuaryUpgradeConfig = require(Shared.Config.SanctuaryUpgradeConfig)
local RegionRules = require(Shared.RegionRules)
local SanctuaryStats = require(Shared.SanctuaryStats)
local Codes = require(Shared.Protocol).Codes

local Progression = {}

-- Exact next region only; every condition re-checked here.
function Progression.unlockRegion(p: any, regionId: string): (string, any)
	local r = RegionConfig.ById[regionId]
	if not r or not r.gate then
		return Codes.BadRequest, nil
	end
	if SanctuaryStats.regionUnlocked(p, regionId) then
		return Codes.AlreadyUnlocked, { regionId = regionId }
	end
	local ok, unmet = RegionRules.canUnlock(p, regionId)
	if not ok then
		local rows = RegionRules.requirements(p, regionId)
		if unmet == "coins" then
			return Codes.InsufficientCoins, { regionId = regionId, rows = rows, cost = RegionRules.cost(regionId) }
		end
		return Codes.RegionRequirement, { regionId = regionId, rows = rows, unmet = unmet }
	end
	local cost = RegionRules.cost(regionId)
	p.coins -= cost
	p.regions[regionId] = true
	return Codes.Ok, { regionId = regionId, cost = cost, coins = p.coins }
end

-- Marks a station discovered (first physical visit in an unlocked region).
function Progression.visitStation(p: any, stationId: string): (string, any)
	local st = RegionConfig.StationById[stationId]
	if not st then
		return Codes.BadRequest, nil
	end
	if not SanctuaryStats.regionUnlocked(p, st.regionId) then
		return Codes.RegionLocked, { regionId = st.regionId }
	end
	if p.trailStations[stationId] == true then
		return Codes.AlreadyUnlocked, { stationId = stationId }
	end
	p.trailStations[stationId] = true
	return Codes.Ok, { stationId = stationId }
end

-- upgradeId + the exact next rank. Prerequisites, coins and ownership are
-- all re-derived from the draft.
function Progression.purchaseSanctuary(p: any, upgradeId: string, toRank: number): (string, any)
	local offer = SanctuaryStats.offer(p, upgradeId)
	if not offer then
		return Codes.BadRequest, nil
	end
	if offer.maxed then
		return Codes.MaxLevel, { upgradeId = upgradeId }
	end
	if offer.toRank ~= toRank then
		return Codes.InvalidUpgradeRank, { upgradeId = upgradeId, toRank = offer.toRank }
	end
	if offer.blockedBy == "pen_locked" then
		return Codes.PenLocked, { upgradeId = upgradeId }
	end
	for _, row in SanctuaryStats.reqRows(p, offer.req or {}) do
		if not row.met then
			if row.kind == "motor" then
				return Codes.RequiresMotor, { requiresMotor = row.need }
			end
			return Codes.RegionRequirement, { regionId = row.regionId }
		end
	end
	local cost = offer.cost :: number
	if p.coins < cost then
		return Codes.InsufficientCoins, { cost = cost }
	end
	p.coins -= cost
	local penId, what = string.match(upgradeId, "^(pen_%d)_(%a+)$")
	if penId then
		if what == "unlock" then
			p.pens[penId].unlocked = true
		else
			p.pens[penId].capacityRank = toRank
		end
	elseif SanctuaryUpgradeConfig.StorageById[upgradeId] then
		p.sanctuary[SanctuaryStats.StorageField[upgradeId]] = toRank
	elseif SanctuaryUpgradeConfig.GreenhouseById[upgradeId] then
		p.sanctuary[SanctuaryStats.GreenhouseField[upgradeId]] = true
	else
		return Codes.BadRequest, nil
	end
	return Codes.Ok, { upgradeId = upgradeId, toRank = toRank, cost = cost, coins = p.coins }
end

return Progression
