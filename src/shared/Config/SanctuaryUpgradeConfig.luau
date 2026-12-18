--!strict
-- Sanctuary expansion (Phase 2): pens, storage ranks and greenhouses.
-- Every capacity in the game is derived from these tables through
-- SanctuaryStats; services never read a storage constant directly.
--
-- Upgrade IDs used by PurchaseSanctuaryUpgrade (upgradeId, toRank):
--   pen_N_unlock      toRank 1      (pen_3 / pen_4 only)
--   pen_N_capacity    toRank 2      (capacity 3 -> 4)
--   food_storage      toRank 2..3
--   resource_storage  toRank 2..3
--   marsh_greenhouse  toRank 1
--   highland_greenhouse toRank 1

export type Req = { motor: number?, region: string? }
export type PenDef = {
	id: string,
	displayName: string,
	number: number,
	free: boolean, -- unlocked from the start
	unlockCost: number,
	unlockReq: Req,
	capacities: { number }, -- by capacity rank
	capacityCosts: { number }, -- cost to reach rank n (index n); [1] = 0
	capacityReq: { Req }, -- requirement to reach rank n
	stripe: Color3,
}
export type StorageDef = {
	id: string,
	displayName: string,
	kind: string, -- "food" | "resource"
	capacities: { number },
	costs: { number },
	reqs: { Req },
}
export type GreenhouseDef = {
	id: string,
	displayName: string,
	cost: number,
	req: Req,
	nodes: { string },
}

local pens: { PenDef } = {
	{ id = "pen_1", displayName = "Meadow Pen", number = 1, free = true, unlockCost = 0, unlockReq = {}, capacities = { 3, 4 }, capacityCosts = { 0, 350 }, capacityReq = { {}, {} }, stripe = Color3.fromRGB(120, 190, 92) },
	{ id = "pen_2", displayName = "Hillside Pen", number = 2, free = true, unlockCost = 0, unlockReq = {}, capacities = { 3, 4 }, capacityCosts = { 0, 350 }, capacityReq = { {}, {} }, stripe = Color3.fromRGB(242, 154, 66) },
	{ id = "pen_3", displayName = "Creekside Pen", number = 3, free = false, unlockCost = 650, unlockReq = { region = "ripplewater" }, capacities = { 3, 4 }, capacityCosts = { 0, 900 }, capacityReq = { {}, { region = "ripplewater" } }, stripe = Color3.fromRGB(86, 196, 206) },
	{ id = "pen_4", displayName = "Sunstone Pen", number = 4, free = false, unlockCost = 1600, unlockReq = { region = "sunstone" }, capacities = { 3, 4 }, capacityCosts = { 0, 1500 }, capacityReq = { {}, { region = "sunstone" } }, stripe = Color3.fromRGB(232, 182, 84) },
}

local storage: { StorageDef } = {
	{ id = "food_storage", displayName = "Food Pantry", kind = "food", capacities = { 100, 180, 300 }, costs = { 0, 450, 1500 }, reqs = { {}, { motor = 2 }, { motor = 2, region = "sunstone" } } },
	{ id = "resource_storage", displayName = "Resource Depot", kind = "resource", capacities = { 200, 350, 600 }, costs = { 0, 550, 1800 }, reqs = { {}, { motor = 2 }, { motor = 2, region = "sunstone" } } },
}

local greenhouses: { GreenhouseDef } = {
	{ id = "marsh_greenhouse", displayName = "Marsh Greenhouse", cost = 500, req = { region = "ripplewater" }, nodes = { "reed_shoot_node", "pond_berry_node" } },
	{ id = "highland_greenhouse", displayName = "Highland Greenhouse", cost = 1400, req = { region = "sunstone" }, nodes = { "sunroot_node", "stoneleaf_node" } },
}

local penById: { [string]: PenDef } = {}
local penIds: { string } = {}
for _, p in pens do
	penById[p.id] = p
	table.insert(penIds, p.id)
end
local storageById: { [string]: StorageDef } = {}
for _, s in storage do
	storageById[s.id] = s
end
local greenhouseById: { [string]: GreenhouseDef } = {}
local greenhouseIds: { string } = {}
for _, g in greenhouses do
	greenhouseById[g.id] = g
	table.insert(greenhouseIds, g.id)
end

-- Every purchasable upgrade id, in display order.
local upgradeIds: { string } = {}
for _, p in pens do
	if not p.free then
		table.insert(upgradeIds, p.id .. "_unlock")
	end
	table.insert(upgradeIds, p.id .. "_capacity")
end
for _, s in storage do
	table.insert(upgradeIds, s.id)
end
for _, g in greenhouses do
	table.insert(upgradeIds, g.id)
end

return {
	Pens = pens,
	PenById = penById,
	PenIds = penIds,
	Storage = storage,
	StorageById = storageById,
	Greenhouses = greenhouses,
	GreenhouseById = greenhouseById,
	GreenhouseIds = greenhouseIds,
	UpgradeIds = upgradeIds,
	MaxRank = 3,
}
