--!strict
-- Expedition goal progress (Phase 2), derived only from authoritative
-- profile facts. The client uses the same rules to display progress; the
-- server re-evaluates them inside the claim transaction.

local Config = script.Parent.Config
local ExpeditionConfig = require(Config.ExpeditionConfig)
local SpeciesConfig = require(Config.SpeciesConfig)
local SanctuaryUpgradeConfig = require(Config.SanctuaryUpgradeConfig)
local SanctuaryStats = require(script.Parent.SanctuaryStats)
local RegionRules = require(script.Parent.RegionRules)

local ExpeditionRules = {}

export type Progress = {
	goalId: string,
	current: number,
	target: number,
	eligible: boolean,
	claimed: boolean,
}

function ExpeditionRules.claimed(p: any, goalId: string): boolean
	local e = p.expedition
	return type(e) == "table" and type(e.claimed) == "table" and e.claimed[goalId] == true
end

function ExpeditionRules.progress(p: any, goalId: string): Progress?
	local g = ExpeditionConfig.ById[goalId]
	if not g then
		return nil
	end
	local cur, target = 0, 1
	if g.kind == "tutorial_woolbleat" then
		target = 2
		cur = (if p.tutorial.step == "Done" then 1 else 0) + (if p.journal.woolbleat ~= nil then 1 else 0)
	elseif g.kind == "distinct" then
		target = g.count :: number
		cur = RegionRules.distinctDiscovered(p, g.regionId :: string)
	elseif g.kind == "cycles" then
		target = g.count :: number
		cur = if type(p.expedition) == "table" then p.expedition.collectedCycles or 0 else 0
	elseif g.kind == "region" then
		cur = if SanctuaryStats.regionUnlocked(p, g.regionId :: string) then 1 else 0
	elseif g.kind == "pen" then
		cur = if SanctuaryStats.penUnlocked(p, g.penId :: string) then 1 else 0
	elseif g.kind == "all_species" then
		target = #SpeciesConfig.List
		cur = RegionRules.totalDiscovered(p)
	elseif g.kind == "full_sanctuary" then
		target = #SanctuaryUpgradeConfig.Pens
		for _, def in SanctuaryUpgradeConfig.Pens do
			if SanctuaryStats.penUnlocked(p, def.id) and SanctuaryStats.penCapacity(p, def.id) >= def.capacities[#def.capacities] then
				cur += 1
			end
		end
	elseif g.kind == "motor" then
		target = g.count :: number
		cur = p.upgrades.motor or 1
	end
	cur = math.min(cur, target)
	local claimed = ExpeditionRules.claimed(p, goalId)
	return { goalId = goalId, current = cur, target = target, eligible = cur >= target and not claimed, claimed = claimed }
end

function ExpeditionRules.all(p: any): { Progress }
	local out = {}
	for _, g in ExpeditionConfig.List do
		table.insert(out, ExpeditionRules.progress(p, g.id) :: Progress)
	end
	return out
end

function ExpeditionRules.readyCount(p: any): number
	local n = 0
	for _, pr in ExpeditionRules.all(p) do
		if pr.eligible then
			n += 1
		end
	end
	return n
end

return ExpeditionRules
