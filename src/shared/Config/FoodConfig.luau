--!strict
-- Food portions. Garden nodes give free portions; Feed Sack is bought at the
-- Upgrade Workshop supply counter. Food is never resold.

export type Food = {
	id: string,
	displayName: string,
	order: number,
	color: Color3,
	icon: string,
	gardenNodeId: string?,
	shopPrice: number?,
	regionId: string?, -- region with free wild forage nodes (Phase 2 foods)
}

export type WildNode = { id: string, foodId: string, regionId: string, position: Vector3 }

local list: { Food } = {
	{ id = "carrot", displayName = "Carrot", order = 1, color = Color3.fromRGB(242, 140, 50), icon = "▼", gardenNodeId = "carrot_node" },
	{ id = "grain", displayName = "Grain", order = 2, color = Color3.fromRGB(232, 196, 80), icon = "≋", gardenNodeId = "grain_node" },
	{ id = "forage_leaves", displayName = "Forage Leaves", order = 3, color = Color3.fromRGB(96, 186, 84), icon = "❦", gardenNodeId = "forage_node" },
	{ id = "berries", displayName = "Berries", order = 4, color = Color3.fromRGB(176, 52, 110), icon = "●", gardenNodeId = "berries_node" },
	{ id = "clover", displayName = "Clover", order = 5, color = Color3.fromRGB(60, 160, 90), icon = "♣", gardenNodeId = "clover_node" },
	{ id = "feed_sack", displayName = "Feed Sack", order = 10, color = Color3.fromRGB(205, 170, 120), icon = "▣", shopPrice = 5 },
	{ id = "reed_shoot", displayName = "Reed Shoot", order = 6, color = Color3.fromRGB(150, 220, 170), icon = "⌇", gardenNodeId = "reed_shoot_node", regionId = "ripplewater" },
	{ id = "pond_berry", displayName = "Pond Berry", order = 7, color = Color3.fromRGB(130, 140, 230), icon = "❁", gardenNodeId = "pond_berry_node", regionId = "ripplewater" },
	{ id = "sunroot", displayName = "Sunroot", order = 8, color = Color3.fromRGB(240, 160, 50), icon = "♁", gardenNodeId = "sunroot_node", regionId = "sunstone" },
	{ id = "stoneleaf", displayName = "Stoneleaf", order = 9, color = Color3.fromRGB(110, 170, 160), icon = "⬮", gardenNodeId = "stoneleaf_node", regionId = "sunstone" },
}

local byId: { [string]: Food } = {}
local byNode: { [string]: Food } = {}
for _, f in list do
	byId[f.id] = f
	if f.gardenNodeId then
		byNode[f.gardenNodeId] = f
	end
end

table.sort(list, function(a, b)
	return a.order < b.order
end)

-- Free wild forage anchors (per-player cooldown per logical node).
local wildNodes: { WildNode } = {
	{ id = "marsh_reed_a", foodId = "reed_shoot", regionId = "ripplewater", position = Vector3.new(128, 0, 258) },
	{ id = "marsh_reed_b", foodId = "reed_shoot", regionId = "ripplewater", position = Vector3.new(-12, 0, 352) },
	{ id = "marsh_berry_a", foodId = "pond_berry", regionId = "ripplewater", position = Vector3.new(58, 0, 262) },
	{ id = "marsh_berry_b", foodId = "pond_berry", regionId = "ripplewater", position = Vector3.new(-92, 0, 278) },
	{ id = "high_sunroot_a", foodId = "sunroot", regionId = "sunstone", position = Vector3.new(-14, 0, 446) },
	{ id = "high_sunroot_b", foodId = "sunroot", regionId = "sunstone", position = Vector3.new(-12, 12, 578) },
	{ id = "high_stoneleaf_a", foodId = "stoneleaf", regionId = "sunstone", position = Vector3.new(14, 0, 446) },
	{ id = "high_stoneleaf_b", foodId = "stoneleaf", regionId = "sunstone", position = Vector3.new(86, 6, 500) },
}
local wildById: { [string]: WildNode } = {}
local wildIds: { string } = {}
for _, n in wildNodes do
	wildById[n.id] = n
	table.insert(wildIds, n.id)
end

-- Garden nodes: the five original beds are always owned; greenhouse beds
-- belong to a sanctuary greenhouse purchase (SanctuaryUpgradeConfig).
local baseGarden = { "carrot_node", "grain_node", "forage_node", "berries_node", "clover_node" }
local greenhouseNodes = {
	marsh_greenhouse = { "reed_shoot_node", "pond_berry_node" },
	highland_greenhouse = { "sunroot_node", "stoneleaf_node" },
}
local allGarden = table.clone(baseGarden)
for _, gid in { "marsh_greenhouse", "highland_greenhouse" } do
	for _, n in greenhouseNodes[gid] do
		table.insert(allGarden, n)
	end
end
local nodeGreenhouse: { [string]: string } = {}
for gid, nodes in greenhouseNodes do
	for _, n in nodes do
		nodeGreenhouse[n] = gid
	end
end

return {
	List = list,
	ById = byId,
	ByGardenNode = byNode,
	GardenNodeIds = baseGarden, -- the five always-owned beds (Phase 1)
	AllGardenNodeIds = allGarden, -- base + greenhouse beds, config order
	GreenhouseNodes = greenhouseNodes,
	NodeGreenhouse = nodeGreenhouse,
	WildNodes = wildNodes,
	WildNodeById = wildById,
	WildNodeIds = wildIds,
	WildHarvestAmount = 3,
	WildCooldownSeconds = 45,
	WildRange = 12,
	FeedSackQuantities = { 1, 5, 10, 20 },
	StartingFood = {
		carrot = 6,
		grain = 4,
		forage_leaves = 6,
		berries = 2,
		clover = 2,
		feed_sack = 0,
	},
}
