--!strict
-- Species are keyed by stable IDs. Display names can change; IDs never do.
-- To add a species: add an entry here, a builder recipe in CreatureBuilder,
-- and list it in a pocket in ZoneConfig. No service needs editing.

export type Species = {
	id: string,
	displayName: string,
	rarity: string, -- "Common" | "Uncommon" | "Rare"
	order: number,
	envelope: Vector3, -- W x H x L in studs (root hit volume)
	packSlots: number,
	minPower: number,
	baseCaptureSeconds: number,
	walkSpeed: number,
	fleeSpeed: number,
	pocketId: string,
	biome: string,
	acceptedFoods: { string },
	outputResourceId: string,
	unitsPerCycle: number,
	productionSeconds: number,
	requiredMotorLevel: number, -- informational; capture eligibility uses minPower
	blurb: string,
	shyness: number, -- 0..1, chance to evade when a player comes close
}

local list: { Species } = {
	{
		id = "cottonbun",
		displayName = "Cottonbun",
		rarity = "Common",
		order = 1,
		envelope = Vector3.new(2.2, 2.8, 2.5),
		packSlots = 1,
		minPower = 1.0,
		baseCaptureSeconds = 1.6,
		walkSpeed = 5,
		fleeSpeed = 9,
		pocketId = "Shrubs",
		biome = "Starter Meadow",
		acceptedFoods = { "carrot", "forage_leaves", "feed_sack" },
		outputResourceId = "cotton_tuft",
		unitsPerCycle = 2,
		productionSeconds = 20,
		requiredMotorLevel = 1,
		blurb = "A round, curious bunny with leafy ears. Hops in short arcs.",
		shyness = 0.15,
	},
	{
		id = "pebblechick",
		displayName = "Pebblechick",
		rarity = "Common",
		order = 2,
		envelope = Vector3.new(2.0, 2.3, 2.0),
		packSlots = 1,
		minPower = 1.0,
		baseCaptureSeconds = 2.0,
		walkSpeed = 4,
		fleeSpeed = 8,
		pocketId = "Grain",
		biome = "Starter Meadow",
		acceptedFoods = { "grain", "feed_sack" },
		outputResourceId = "speckled_egg",
		unitsPerCycle = 2,
		productionSeconds = 25,
		requiredMotorLevel = 1,
		blurb = "A golden chick with a jaunty crest. Loves pecking grain.",
		shyness = 0.2,
	},
	{
		id = "woolbleat",
		displayName = "Woolbleat",
		rarity = "Uncommon",
		order = 3,
		envelope = Vector3.new(3.0, 2.8, 3.6),
		packSlots = 2,
		minPower = 1.6,
		baseCaptureSeconds = 3.2,
		walkSpeed = 4,
		fleeSpeed = 7,
		pocketId = "Hill",
		biome = "Starter Meadow",
		acceptedFoods = { "forage_leaves", "clover", "feed_sack" },
		outputResourceId = "wool_bundle",
		unitsPerCycle = 2,
		productionSeconds = 35,
		requiredMotorLevel = 2,
		blurb = "Calm and cloud-soft, with a mint face. Braces when the wind picks up.",
		shyness = 0.1,
	},
	{
		id = "amberfox",
		displayName = "Amberfox",
		rarity = "Rare",
		order = 4,
		envelope = Vector3.new(2.6, 3.0, 4.6),
		packSlots = 2,
		minPower = 2.3,
		baseCaptureSeconds = 4.0,
		walkSpeed = 6,
		fleeSpeed = 14,
		pocketId = "Grove",
		biome = "Starter Meadow",
		acceptedFoods = { "berries", "feed_sack" },
		outputResourceId = "amber_resin",
		unitsPerCycle = 2,
		productionSeconds = 40,
		requiredMotorLevel = 3,
		blurb = "A shy copper fox with a leafy amber tail. Zigzags when startled.",
		shyness = 0.6,
	},
	{
		id = "clovercalf",
		displayName = "Clovercalf",
		rarity = "Rare",
		order = 5,
		envelope = Vector3.new(3.8, 3.8, 4.5),
		packSlots = 3,
		minPower = 3.1,
		baseCaptureSeconds = 5.0,
		walkSpeed = 4,
		fleeSpeed = 9,
		pocketId = "Clover",
		biome = "Starter Meadow",
		acceptedFoods = { "clover", "forage_leaves", "feed_sack" },
		outputResourceId = "milk_bottle",
		unitsPerCycle = 2,
		productionSeconds = 45,
		requiredMotorLevel = 4,
		blurb = "A sturdy, friendly calf with a teal clover tuft. Plants its paws and pulls back.",
		shyness = 0.05,
	},
}

local byId: { [string]: Species } = {}
for _, s in list do
	byId[s.id] = s
end

local SpeciesConfig = {
	List = list,
	ById = byId,
	RarityOrder = { Common = 1, Uncommon = 2, Rare = 3 },
}

function SpeciesConfig.get(id: string): Species?
	return byId[id]
end

return SpeciesConfig
