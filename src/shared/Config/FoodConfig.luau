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
}

local list: { Food } = {
	{ id = "carrot", displayName = "Carrot", order = 1, color = Color3.fromRGB(242, 140, 50), icon = "▼", gardenNodeId = "carrot_node" },
	{ id = "grain", displayName = "Grain", order = 2, color = Color3.fromRGB(232, 196, 80), icon = "≋", gardenNodeId = "grain_node" },
	{ id = "forage_leaves", displayName = "Forage Leaves", order = 3, color = Color3.fromRGB(96, 186, 84), icon = "❦", gardenNodeId = "forage_node" },
	{ id = "berries", displayName = "Berries", order = 4, color = Color3.fromRGB(176, 52, 110), icon = "●", gardenNodeId = "berries_node" },
	{ id = "clover", displayName = "Clover", order = 5, color = Color3.fromRGB(60, 160, 90), icon = "♣", gardenNodeId = "clover_node" },
	{ id = "feed_sack", displayName = "Feed Sack", order = 6, color = Color3.fromRGB(205, 170, 120), icon = "▣", shopPrice = 5 },
}

local byId: { [string]: Food } = {}
local byNode: { [string]: Food } = {}
for _, f in list do
	byId[f.id] = f
	if f.gardenNodeId then
		byNode[f.gardenNodeId] = f
	end
end

return {
	List = list,
	ById = byId,
	ByGardenNode = byNode,
	GardenNodeIds = { "carrot_node", "grain_node", "forage_node", "berries_node", "clover_node" },
	FeedSackQuantities = { 1, 5, 10 },
	StartingFood = {
		carrot = 6,
		grain = 4,
		forage_leaves = 6,
		berries = 2,
		clover = 2,
		feed_sack = 0,
	},
}
