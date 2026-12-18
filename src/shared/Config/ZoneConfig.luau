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
	regionId: string?, -- nil = meadow (Phase 1 pockets)
	floorY: number?, -- walkable floor height of the pocket (terraces); nil = 0
	spawnAreas: { { center: Vector3, size: Vector3 } }?, -- independent spawn sub-areas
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
	-- Phase 2: Ripplewater Marsh (ground level, dry grass islands between ponds).
	{
		id = "MarshCattails",
		displayName = "Cattail Shallows",
		center = Vector3.new(150, 0, 275),
		size = Vector3.new(46, 40, 38),
		species = { { id = "reedbill", weight = 1 } },
		targetCount = 7,
		respawnMin = 8,
		respawnMax = 12,
		regionId = "ripplewater",
	},
	{
		id = "MarshOxbow",
		displayName = "Oxbow Bend",
		center = Vector3.new(35, 0, 285),
		size = Vector3.new(50, 40, 40),
		species = { { id = "shellotter", weight = 1 } },
		targetCount = 5,
		respawnMin = 10,
		respawnMax = 16,
		regionId = "ripplewater",
	},
	{
		id = "MarshLily",
		displayName = "Lily Islands",
		center = Vector3.new(-110, 0, 305),
		size = Vector3.new(54, 40, 44),
		species = { { id = "lilypadleap", weight = 1 } },
		targetCount = 4,
		respawnMin = 14,
		respawnMax = 20,
		regionId = "ripplewater",
	},
	{
		id = "MarshCoral",
		displayName = "Coral Reeds",
		center = Vector3.new(-30, 0, 365),
		size = Vector3.new(55, 40, 38),
		species = { { id = "glowfin", weight = 1 } },
		targetCount = 3,
		respawnMin = 18,
		respawnMax = 26,
		regionId = "ripplewater",
	},
	-- Phase 2: Sunstone Highlands (terraces; floorY is the terrace top).
	{
		id = "HighlandTerrace",
		displayName = "Sunny Terrace",
		center = Vector3.new(0, 0, 465),
		size = Vector3.new(54, 40, 42),
		species = { { id = "duneshell", weight = 1 } },
		targetCount = 6,
		respawnMin = 12,
		respawnMax = 18,
		regionId = "sunstone",
		floorY = 0,
		spawnAreas = {
			{ center = Vector3.new(-14, 0, 456), size = Vector3.new(22, 0, 20) },
			{ center = Vector3.new(14, 0, 456), size = Vector3.new(22, 0, 20) },
			{ center = Vector3.new(0, 0, 476), size = Vector3.new(44, 0, 16) },
		},
	},
	{
		id = "HighlandSwitchback",
		displayName = "Switchback Ledge",
		center = Vector3.new(115, 0, 515),
		size = Vector3.new(50, 40, 45),
		species = { { id = "sunhorn", weight = 1 } },
		targetCount = 5,
		respawnMin = 16,
		respawnMax = 24,
		regionId = "sunstone",
		floorY = 6,
		spawnAreas = {
			{ center = Vector3.new(104, 0, 502), size = Vector3.new(20, 0, 16) },
			{ center = Vector3.new(126, 0, 502), size = Vector3.new(20, 0, 16) },
			{ center = Vector3.new(115, 0, 526), size = Vector3.new(38, 0, 16) },
		},
	},
	{
		id = "HighlandCrystal",
		displayName = "Crystal Hollow",
		center = Vector3.new(-120, 0, 535),
		size = Vector3.new(52, 40, 45),
		species = { { id = "prismtail", weight = 1 } },
		targetCount = 4,
		respawnMin = 20,
		respawnMax = 30,
		regionId = "sunstone",
		floorY = 6,
		spawnAreas = {
			{ center = Vector3.new(-131, 0, 522), size = Vector3.new(20, 0, 16) },
			{ center = Vector3.new(-109, 0, 522), size = Vector3.new(20, 0, 16) },
			{ center = Vector3.new(-120, 0, 546), size = Vector3.new(40, 0, 16) },
		},
	},
	{
		id = "HighlandOverlook",
		displayName = "Cloud Overlook",
		center = Vector3.new(0, 0, 600),
		size = Vector3.new(58, 40, 40),
		species = { { id = "cloudmane", weight = 1 } },
		targetCount = 3,
		respawnMin = 25,
		respawnMax = 35,
		regionId = "sunstone",
		floorY = 12,
		spawnAreas = {
			{ center = Vector3.new(-16, 0, 592), size = Vector3.new(22, 0, 18) },
			{ center = Vector3.new(16, 0, 592), size = Vector3.new(22, 0, 18) },
			{ center = Vector3.new(0, 0, 610), size = Vector3.new(46, 0, 14) },
		},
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

-- Plot-local layout. Local X spans the 100-stud width; local Z runs from the
-- entrance edge (-40, facing the hub) to the Phase 2 rear edge (+90). The
-- footprint is asymmetric about the plot CFrame, so every bounds check uses
-- FootprintMin/FootprintMax (never Size/2).
local PlotLayout = {
	Size = Vector3.new(100, 0, 130),
	FootprintMin = Vector3.new(-50, 0, -40),
	FootprintMax = Vector3.new(50, 0, 90),
	FrontDepth = 80, -- original Phase 1 floor (local Z -40..40)
	Entrance = Vector3.new(0, 0, -40),
	RespawnAnchor = Vector3.new(0, 3, -24),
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
		pen_3 = {
			center = Vector3.new(-28, 0, 66),
			size = Vector3.new(30, 0, 28),
			gate = Vector3.new(-13, 0, 66),
			feeder = Vector3.new(-28, 0, 55),
			displayName = "Creekside Pen",
		},
		pen_4 = {
			center = Vector3.new(28, 0, 66),
			size = Vector3.new(30, 0, 28),
			gate = Vector3.new(13, 0, 66),
			feeder = Vector3.new(28, 0, 55),
			displayName = "Sunstone Pen",
		},
	},
	-- Phase 2 sanctuary modules.
	PlanningTable = Vector3.new(-12, 0, 42),
	GardenBoard = Vector3.new(-6, 0, -20),
	Greenhouses = {
		marsh_greenhouse = { center = Vector3.new(-36, 0, 36), size = Vector3.new(22, 0, 16) },
		highland_greenhouse = { center = Vector3.new(36, 0, 36), size = Vector3.new(22, 0, 16) },
	},
	Collector = Vector3.new(10, 0, 30),
	Shed = { center = Vector3.new(-12, 0, 31), size = Vector3.new(16, 0, 12) },
	Garden = {
		carrot_node = Vector3.new(-42, 0, -28),
		grain_node = Vector3.new(-30, 0, -28),
		forage_node = Vector3.new(-18, 0, -28),
		berries_node = Vector3.new(18, 0, -28),
		clover_node = Vector3.new(30, 0, -28),
		reed_shoot_node = Vector3.new(-42, 0, 36),
		pond_berry_node = Vector3.new(-30, 0, 36),
		sunroot_node = Vector3.new(30, 0, 36),
		stoneleaf_node = Vector3.new(42, 0, 36),
	},
	PenStationRadius = 22, -- generous radius around pen center (players inside the pen)
}

local ZoneConfig = {
	-- Phase 2 playable bounds: X -250..250, Z -165..655.
	WorldBounds = { center = Vector3.new(0, 0, 245), size = Vector3.new(500, 200, 820) } :: Box,
	Hub = {
		center = Vector3.new(0, 0, -45),
		size = Vector3.new(130, 80, 120),
		plazaCenter = Vector3.new(0, 0, -45),
		spawn = Vector3.new(0, 1, -78),
		workshop = { position = Vector3.new(-40, 0, -45), facing = Vector3.new(1, 0, 0), counter = Vector3.new(-30, 0, -45) },
		exchange = { position = Vector3.new(40, 0, -45), facing = Vector3.new(-1, 0, 0), counter = Vector3.new(30, 0, -45) },
		-- Phase 2: Expedition Board shelter (claims happen only here).
		board = { position = Vector3.new(-26, 0, -6), facing = Vector3.new(0, 0, -1), counter = Vector3.new(-26, 0, -11) },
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
	-- Phase 2 region dividers: a continuous ridge with one walkable opening
	-- (the gate in RegionConfig). zLine is the wall's Z.
	Dividers = {
		{ id = "meadow_marsh", zLine = 221, gateRegion = "ripplewater" },
		{ id = "marsh_highlands", zLine = 409, gateRegion = "sunstone" },
	},
	-- Highland terraces (walkable platforms; top = center.Y) and ramps.
	Terraces = {
		{ id = "SwitchbackTerrace", center = Vector3.new(115, 6, 515), size = Vector3.new(70, 0, 70) },
		{ id = "CrystalTerrace", center = Vector3.new(-120, 6, 535), size = Vector3.new(70, 0, 70) },
		{ id = "OverlookTerrace", center = Vector3.new(0, 12, 600), size = Vector3.new(90, 0, 56) },
	},
	Ramps = {
		-- from (low end) -> to (high end), width
		{ id = "SwitchbackRamp", from = Vector3.new(46, 0, 515), to = Vector3.new(80, 6, 515), width = 14 },
		{ id = "CrystalRamp", from = Vector3.new(-51, 0, 535), to = Vector3.new(-85, 6, 535), width = 14 },
		{ id = "OverlookRamp", from = Vector3.new(0, 0, 526), to = Vector3.new(0, 12, 572), width = 16 },
	},
	MarshPonds = {
		{ center = Vector3.new(95, 0, 318), radius = 17 },
		{ center = Vector3.new(-40, 0, 305), radius = 15 },
		{ center = Vector3.new(60, 0, 368), radius = 16 },
		{ center = Vector3.new(-160, 0, 362), radius = 15 },
		{ center = Vector3.new(-170, 0, 250), radius = 13 },
	},
	MarshTrail = {
		Vector3.new(170, 0, 236),
		Vector3.new(150, 0, 250),
		Vector3.new(118, 0, 280),
		Vector3.new(70, 0, 286),
		Vector3.new(10, 0, 330),
		Vector3.new(-60, 0, 340),
		Vector3.new(-110, 0, 335),
		Vector3.new(-115, 0, 270),
		Vector3.new(-60, 0, 262),
		Vector3.new(10, 0, 255),
		Vector3.new(118, 0, 250),
		Vector3.new(150, 0, 250),
	},
	MarshToHighlands = {
		Vector3.new(-20, 0, 335),
		Vector3.new(0, 0, 392),
		Vector3.new(0, 0, 424),
	},
	HighlandTrails = {
		{ Vector3.new(0, 0, 424), Vector3.new(-30, 0, 432), Vector3.new(-10, 0, 450), Vector3.new(0, 0, 495), Vector3.new(0, 0, 526) },
		{ Vector3.new(0, 0, 495), Vector3.new(46, 0, 515) },
		{ Vector3.new(0, 0, 495), Vector3.new(-51, 0, 535) },
	},
	MeadowToMarsh = {
		Vector3.new(160, 0, 165),
		Vector3.new(182, 0, 200),
		Vector3.new(182, 0, 230),
		Vector3.new(170, 0, 236),
	},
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
