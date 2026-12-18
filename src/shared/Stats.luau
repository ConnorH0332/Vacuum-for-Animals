--!strict
-- Derives vacuum statistics from upgrade levels. Used by the server for
-- authority and by the UI for display, so both always agree.

local UpgradeConfig = require(script.Parent.Config.UpgradeConfig)

export type VacuumStats = {
	power: number,
	range: number,
	capacity: number,
	batteryMax: number,
	maxTargets: number,
	motorLevel: number,
}

local Stats = {}

function Stats.levelValue(trackId: string, level: number): number
	local track = UpgradeConfig.ById[trackId]
	local lv = track.levels[math.clamp(level, 1, #track.levels)]
	return lv.value
end

function Stats.derive(upgrades: { [string]: number }): VacuumStats
	return {
		power = Stats.levelValue("motor", upgrades.motor or 1),
		range = Stats.levelValue("range", upgrades.range or 1),
		capacity = Stats.levelValue("capacity", upgrades.capacity or 1),
		batteryMax = Stats.levelValue("battery", upgrades.battery or 1),
		maxTargets = Stats.levelValue("multiTarget", upgrades.multiTarget or 1),
		motorLevel = upgrades.motor or 1,
	}
end

-- effectiveSeconds = baseCaptureSeconds * minPower / power, clamped.
function Stats.effectiveCaptureSeconds(baseSeconds: number, minPower: number, power: number, minS: number, maxS: number): number
	return math.clamp(baseSeconds * minPower / math.max(power, 1e-3), minS, maxS)
end

return Stats
