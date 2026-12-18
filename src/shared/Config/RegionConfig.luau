--!strict
-- Region registry (Phase 2). Stable IDs: meadow, ripplewater, sunstone.
-- Owns display text, palette, membership boxes, gates, trail stations, pocket
-- lists, unlock requirements and map order. Services, the world builder, the
-- map and the gate panel all read from here; no second copy of these numbers.
--
-- Axes: +X east, +Z south (away from the hub). Membership boxes are 3D
-- (yMin..yMax) so a player under a bridge or outside a wall never counts.

export type Box = { center: Vector3, size: Vector3 }
export type Requirement = {
	kind: string, -- "motor" | "discovered" | "distinct" | "region" | "coins"
	value: number?,
	speciesId: string?,
	regionId: string?,
}
export type Gate = {
	id: string,
	position: Vector3, -- center of the walkable opening
	facing: Vector3, -- direction INTO the region
	width: number,
	outside: Vector3, -- safe return anchor on the locked (outside) side
	inside: Vector3, -- first point inside (walk-in target after unlock)
	panel: Vector3, -- gate panel anchor (outside, beside the opening)
}
export type Station = {
	id: string,
	displayName: string,
	regionId: string, -- region that must be unlocked to discover / use it
	position: Vector3, -- pad center (ground level)
	arrive: Vector3, -- safe arrival anchor (ground level)
	radius: number, -- discovery / use radius
	noCaptureRadius: number,
	order: number,
}
export type Region = {
	id: string,
	displayName: string,
	shortName: string,
	order: number,
	accent: Color3,
	dark: Color3,
	boxes: { Box }, -- union; Y range from each box
	pockets: { string },
	wildCap: number,
	gate: Gate?,
	requirements: { Requirement },
	blurb: string,
	foods: { string }, -- free foods found in this region
}

local regions: { Region } = {
	{
		id = "meadow",
		displayName = "Starter Meadow",
		shortName = "Meadow",
		order = 1,
		accent = Color3.fromRGB(120, 190, 92),
		dark = Color3.fromRGB(47, 121, 82),
		boxes = {
			{ center = Vector3.new(0, 20, 122), size = Vector3.new(430, 90, 190) }, -- z 27..217
		},
		pockets = { "Shrubs", "Grain", "Hill", "Grove", "Clover" },
		wildCap = 31,
		gate = nil,
		requirements = {},
		blurb = "Sunny grass, a windmill and a low creek bridge. Home of the first five animals.",
		foods = { "carrot", "grain", "forage_leaves", "berries", "clover" },
	},
	{
		id = "ripplewater",
		displayName = "Ripplewater Marsh",
		shortName = "Marsh",
		order = 2,
		accent = Color3.fromRGB(86, 196, 206),
		dark = Color3.fromRGB(28, 104, 128),
		boxes = {
			{ center = Vector3.new(0, 20, 313), size = Vector3.new(430, 90, 180) }, -- z 223..403
		},
		pockets = { "MarshCattails", "MarshOxbow", "MarshLily", "MarshCoral" },
		wildCap = 19,
		gate = {
			id = "marsh_gate",
			position = Vector3.new(182, 0, 221),
			facing = Vector3.new(0, 0, 1),
			width = 16,
			outside = Vector3.new(182, 3, 208),
			inside = Vector3.new(170, 3, 236),
			panel = Vector3.new(196, 0, 213),
		},
		requirements = {
			{ kind = "motor", value = 2 },
			{ kind = "discovered", speciesId = "woolbleat" },
			{ kind = "coins", value = 350 },
		},
		blurb = "Turquoise shallows, cattails, lily islands and a waterwheel shelter.",
		foods = { "reed_shoot", "pond_berry" },
	},
	{
		id = "sunstone",
		displayName = "Sunstone Highlands",
		shortName = "Highlands",
		order = 3,
		accent = Color3.fromRGB(232, 182, 84),
		dark = Color3.fromRGB(150, 96, 40),
		boxes = {
			{ center = Vector3.new(0, 40, 528), size = Vector3.new(440, 130, 236) }, -- z 410..646
		},
		pockets = { "HighlandTerrace", "HighlandSwitchback", "HighlandCrystal", "HighlandOverlook" },
		wildCap = 18,
		gate = {
			id = "highlands_gate",
			position = Vector3.new(0, 0, 409),
			facing = Vector3.new(0, 0, 1),
			width = 18,
			outside = Vector3.new(0, 3, 396),
			inside = Vector3.new(0, 3, 424),
			panel = Vector3.new(16, 0, 400),
		},
		requirements = {
			{ kind = "motor", value = 4 },
			{ kind = "region", regionId = "ripplewater" },
			{ kind = "distinct", regionId = "ripplewater", value = 3 },
			{ kind = "coins", value = 1800 },
		},
		blurb = "Golden terraces, a great stone arch and turquoise crystal glints.",
		foods = { "sunroot", "stoneleaf" },
	},
}

local stations: { Station } = {
	{
		id = "hub_station",
		displayName = "Hub Trail Station",
		regionId = "meadow",
		position = Vector3.new(26, 0, -6),
		arrive = Vector3.new(26, 3, -13),
		radius = 10,
		noCaptureRadius = 0,
		order = 1,
	},
	{
		id = "marsh_station",
		displayName = "Waterwheel Station",
		regionId = "ripplewater",
		position = Vector3.new(150, 0, 240),
		arrive = Vector3.new(150, 3, 234),
		radius = 10,
		noCaptureRadius = 14,
		order = 2,
	},
	{
		id = "highlands_station",
		displayName = "Sandstone Station",
		regionId = "sunstone",
		position = Vector3.new(-30, 0, 432),
		arrive = Vector3.new(-30, 3, 426),
		radius = 10,
		noCaptureRadius = 12,
		order = 3,
	},
}

local byId: { [string]: Region } = {}
for _, r in regions do
	byId[r.id] = r
end
local stationById: { [string]: Station } = {}
local stationIds: { string } = {}
for _, s in stations do
	stationById[s.id] = s
	table.insert(stationIds, s.id)
end
local regionIds: { string } = {}
local pocketRegion: { [string]: string } = {}
for _, r in regions do
	table.insert(regionIds, r.id)
	for _, pid in r.pockets do
		pocketRegion[pid] = r.id
	end
end

local RegionConfig = {
	List = regions,
	ById = byId,
	Ids = regionIds,
	Stations = stations,
	StationById = stationById,
	StationIds = stationIds,
	PocketRegion = pocketRegion,
	StartingRegion = "meadow",
	-- Hard global wildlife cap (Meadow 31 + Marsh 19 + Highlands 18).
	GlobalWildCap = 68,
	Travel = {
		CooldownSeconds = 5,
		FadeSeconds = 0.4,
	},
	-- How often the server checks positions against region access.
	EnforceInterval = 0.25,
	-- Map extents used by the world map (X/Z world bounds of all regions + hub).
	MapBounds = { minX = -250, maxX = 250, minZ = -150, maxZ = 650 },
}

function RegionConfig.inBox(pos: Vector3, b: Box): boolean
	local d = pos - b.center
	return math.abs(d.X) <= b.size.X / 2 and math.abs(d.Z) <= b.size.Z / 2 and math.abs(d.Y) <= b.size.Y / 2
end

-- Region whose membership boxes contain pos (3D), or nil.
function RegionConfig.regionAt(pos: Vector3): string?
	for _, r in regions do
		for _, b in r.boxes do
			if RegionConfig.inBox(pos, b) then
				return r.id
			end
		end
	end
	return nil
end

return RegionConfig
