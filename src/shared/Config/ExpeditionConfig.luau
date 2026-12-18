--!strict
-- Expedition Board goals (Phase 2): finite, one-time, derived from
-- authoritative profile facts. Claimed only at the hub Expedition Board.

export type Goal = {
	id: string,
	title: string,
	description: string,
	group: string, -- "Meadow" | "Marsh" | "Sanctuary" | "Highlands" | "Mastery"
	order: number,
	reward: number,
	-- condition kinds evaluated by ExpeditionRules:
	--   tutorial_woolbleat, distinct(region,count), cycles(count), region(id),
	--   pen(id), all_species, full_sanctuary, motor(level)
	kind: string,
	regionId: string?,
	count: number?,
	penId: string?,
	guideRegion: string?, -- where the map guide points for this goal
}

local goals: { Goal } = {
	{ id = "meadow_welcome", title = "Meadow Keeper", description = "Finish the meadow tutorial and discover a Woolbleat.", group = "Meadow", order = 1, reward = 100, kind = "tutorial_woolbleat", guideRegion = "meadow" },
	{ id = "meadow_five", title = "Meadow Naturalist", description = "Discover all 5 meadow species.", group = "Meadow", order = 2, reward = 300, kind = "distinct", regionId = "meadow", count = 5, guideRegion = "meadow" },
	{ id = "caretaker", title = "Sanctuary Caretaker", description = "Collect 12 care cycles from your animals.", group = "Sanctuary", order = 3, reward = 180, kind = "cycles", count = 12 },
	{ id = "marsh_open", title = "First Expedition", description = "Open the gate to Ripplewater Marsh.", group = "Marsh", order = 4, reward = 120, kind = "region", regionId = "ripplewater", guideRegion = "ripplewater" },
	{ id = "marsh_three", title = "Ripplewater Explorer", description = "Discover 3 marsh species.", group = "Marsh", order = 5, reward = 350, kind = "distinct", regionId = "ripplewater", count = 3, guideRegion = "ripplewater" },
	{ id = "marsh_four", title = "Ripplewater Naturalist", description = "Discover all 4 marsh species.", group = "Marsh", order = 6, reward = 600, kind = "distinct", regionId = "ripplewater", count = 4, guideRegion = "ripplewater" },
	{ id = "third_pen", title = "Growing Sanctuary", description = "Unlock the Creekside Pen (Pen 3).", group = "Sanctuary", order = 7, reward = 200, kind = "pen", penId = "pen_3" },
	{ id = "sunstone_open", title = "Golden Horizon", description = "Open the gate to Sunstone Highlands.", group = "Highlands", order = 8, reward = 400, kind = "region", regionId = "sunstone", guideRegion = "sunstone" },
	{ id = "highlands_three", title = "Highlands Explorer", description = "Discover 3 highlands species.", group = "Highlands", order = 9, reward = 900, kind = "distinct", regionId = "sunstone", count = 3, guideRegion = "sunstone" },
	{ id = "all_species", title = "Wildlife Catalog", description = "Discover all 13 species.", group = "Mastery", order = 10, reward = 1500, kind = "all_species" },
	{ id = "full_sanctuary", title = "Sanctuary Steward", description = "Unlock all 4 pens and expand each to 4 animals.", group = "Mastery", order = 11, reward = 1000, kind = "full_sanctuary" },
	{ id = "final_motor", title = "Master Vacuum", description = "Upgrade the Suction Motor to level 6.", group = "Mastery", order = 12, reward = 800, kind = "motor", count = 6 },
}

local byId: { [string]: Goal } = {}
local ids: { string } = {}
local total = 0
for _, g in goals do
	byId[g.id] = g
	table.insert(ids, g.id)
	total += g.reward
end

return {
	List = goals,
	ById = byId,
	Ids = ids,
	TotalReward = total, -- 6,450 with the shipped table
	CycleCounterCap = 1_000_000, -- bounded integer
}
