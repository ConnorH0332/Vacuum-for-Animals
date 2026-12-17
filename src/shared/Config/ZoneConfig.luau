--!strict
-- World layout contract. WorldBuilder authors geometry from these numbers and
-- ZoneService validates positions against the same numbers, so moving the
-- prototype to a future map means editing this file (or authoring zone parts
-- with matching IDs) rather than touching gameplay services.
--
-- Axes: +X east, +Z south. Ground level is Y = 0.

export type Box = { center: Vector3, size: Vector3 }
export type Pocket = {
	id: string,
	displayName: string,
	center: Vector3,
	size: Vector3, -- X/Z footprint; Y is the vertical query span
	species: { { id: string, weight: number } },
	targetCount: number,
	respawnMin: number,
	respawnMax: number,
}
export type PlotDef = { id: string, center: Vector3, facing: Vector3 }

local pockets: { Pocket } = {
	{
		id = "Shrubs",
		displayName = "Shrub Patch",
		center = Vector3.new(-25, 0, 78),
		size = Vector3.new(50, 40, 40),
		species = { { id = "cottonbun", weight = 1 } },
		targetCount = 10,
		respawnMin = 5,
		respawnMax = 8,
	},
	{
		id = "Grain",
		displayName = "Grain Field",
		center = Vector3.new(36, 0, 86),
		size = Vector3.new(44, 40, 40),
		species = { { id = "pebblechick", weight = 1 } },
		targetCount = 8,
		respawnMin = 7,
		respawnMax = 10,
	},
	{
		id = "Hill",
		displayName = "Woolly Hill",
		center = Vector3.new(-138, 0, 140),
		size = Vector3.new(56, 60, 50),
		species = { { id = "woolbleat", weight = 1 } },
		targetCount = 6,
		respawnMin = 10,
		respawnMax = 15,
	},
	{
		id = "Grove",
		displayName = "Amber Grove",
		center = Vector3.new(140, 0, 138),
		size = Vector3.new(52, 40, 48),
		species = { { id = "amberfox", weight = 1 } },
		targetCount = 4,
		respawnMin = 16,
		respawnMax = 22,
	},
	{
		id = "Clover",
		displayName = "Clover Clearing",
		center = Vector3.new(0, 0, 168),
		size = Vector3.new(60, 40, 34),
		species = { { id = "clovercalf", weight = 1 } },
		targetCount = 3,
		respawnMin = 20,
		respawnMax = 30,
	},
}

local pocketById: { [string]: Pocket } = {}
for _, p in pockets do
	pocketById[p.id] = p
end

local plots: { PlotDef } = {
	{ id = "Plot_01", center = Vector3.new(-115, 0, -95), facing = Vector3.new(1, 0, 0) },
	{ id = "Plot_02", center = Vector3.new(115, 0, -95), facing = Vector3.new(-1, 0, 0) },
	{ id = "Plot_03", center = Vector3.new(-115, 0, 15), facing = Vector3.new(1, 0, 0) },
	{ id = "Plot_04", center = Vector3.new(115, 0, 15), facing = Vector3.new(-1, 0, 0) },
}

-- Plot-local layout. Local X spans the 100-stud width, local Z the 80-stud
-- depth; the entrance is on the local -Z edge, which faces the hub.
local PlotLayout = {
	Size = Vector3.new(100, 0, 80),
	Entrance = Vector3.new(0, 0, -40),
	RespawnAnchor = Vector3.new(0, 3, -33),
	Pens = {
		pen_1 = {
			center = Vector3.new(-28, 0, 6),
			size = Vector3.new(30, 0, 28),
			gate = Vector3.new(-13, 0, 6), -- gate faces the central path
			feeder = Vector3.new(-28, 0, -5),
			displayName = "Meadow Pen",
		},
		pen_2 = {
			center = Vector3.new(28, 0, 6),
			size = Vector3.new(30, 0, 28),
			gate = Vector3.new(13, 0, 6),
			feeder = Vector3.new(28, 0, -5),
			displayName = "Hillside Pen",
		},
	},
	Collector = Vector3.new(10, 0, 30),
	Shed = { center = Vector3.new(-12, 0, 31), size = Vector3.new(16, 0, 12) },
	Garden = {
		carrot_node = Vector3.new(-42, 0, -28),
		grain_node = Vector3.new(-30, 0, -28),
		forage_node = Vector3.new(-18, 0, -28),
		berries_node = Vector3.new(18, 0, -28),
		clover_node = Vector3.new(30, 0, -28),
	},
	PenStationRadius = 22, -- generous radius around pen center (players inside the pen)
}

local ZoneConfig = {
	WorldBounds = { center = Vector3.new(0, 0, 25), size = Vector3.new(440, 200, 380) } :: Box,
	Hub = {
		center = Vector3.new(0, 0, -45),
		size = Vector3.new(130, 80, 120),
		plazaCenter = Vector3.new(0, 0, -45),
		spawn = Vector3.new(0, 1, -78),
		workshop = { position = Vector3.new(-40, 0, -45), facing = Vector3.new(1, 0, 0), counter = Vector3.new(-30, 0, -45) },
		exchange = { position = Vector3.new(40, 0, -45), facing = Vector3.new(-1, 0, 0), counter = Vector3.new(30, 0, -45) },
	},
	Meadow = {
		center = Vector3.new(0, 0, 122),
		size = Vector3.new(430, 120, 190), -- z 27..217; plot footprints are excluded
		arch = Vector3.new(0, 0, 25),
	},
	Creek = {
		x = -80,
		zStart = 72,
		zEnd = 220,
		width = 10,
		bridgeZ = 110,
	},
	Trail = {
		Vector3.new(0, 0, 25),
		Vector3.new(0, 0, 55),
		Vector3.new(-55, 0, 108),
		Vector3.new(-105, 0, 112),
		Vector3.new(-165, 0, 182),
		Vector3.new(-85, 0, 196),
		Vector3.new(0, 0, 200),
		Vector3.new(85, 0, 196),
		Vector3.new(160, 0, 165),
		Vector3.new(110, 0, 108),
		Vector3.new(55, 0, 108),
		Vector3.new(0, 0, 55),
	},
	Windmill = Vector3.new(-165, 0, 120),
	ExpansionGate = { position = Vector3.new(200, 0, 196), facing = Vector3.new(-1, 0, 0) },
	HillPeak = { center = Vector3.new(-142, -50, 138), radius = 60 },
	Pockets = pockets,
	PocketById = pocketById,
	Plots = plots,
	PlotLayout = PlotLayout,
}

-- Returns the CFrame for a plot whose LookVector (-Z) faces the hub.
function ZoneConfig.plotCFrame(def: PlotDef): CFrame
	return CFrame.lookAt(def.center, def.center + def.facing)
end

-- A point in plot-local layout space to world space. Layout -Z is the
-- entrance, which is the plot CFrame's forward (LookVector) toward the hub.
function ZoneConfig.plotToWorld(def: PlotDef, localPos: Vector3): Vector3
	return (ZoneConfig.plotCFrame(def) * CFrame.new(localPos)).Position
end

function ZoneConfig.inBox(pos: Vector3, center: Vector3, size: Vector3): boolean
	local d = pos - center
	return math.abs(d.X) <= size.X / 2 and math.abs(d.Z) <= size.Z / 2
end

return ZoneConfig
