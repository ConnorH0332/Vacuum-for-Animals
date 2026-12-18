--!strict
-- Upgrade tracks. levels[n].cost is the price to move from level n-1 to n.
-- Level 1 is free and owned from the start.

export type Level = { cost: number, value: number, requiresMotor: number?, requiresRegion: string? }
export type Track = {
	id: string,
	displayName: string,
	statLabel: string,
	unit: string,
	order: number,
	levels: { Level },
	levelNames: { string }?,
}

local tracks: { Track } = {
	{
		id = "motor",
		displayName = "Suction Motor",
		statLabel = "Power",
		unit = "",
		order = 1,
		levels = {
			{ cost = 0, value = 1.00 },
			{ cost = 100, value = 1.65 },
			{ cost = 450, value = 2.40 },
			{ cost = 1200, value = 3.30 },
			{ cost = 3800, value = 4.30, requiresRegion = "sunstone" },
			{ cost = 8500, value = 5.40, requiresRegion = "sunstone" },
		},
		levelNames = { "Starter", "Turbo", "Industrial", "Amber Coil", "Sunstone Drive", "Prism Drive" },
	},
	{
		id = "range",
		displayName = "Range Coil",
		statLabel = "Range",
		unit = " studs",
		order = 2,
		levels = {
			{ cost = 0, value = 22 },
			{ cost = 150, value = 28 },
			{ cost = 550, value = 34 },
			{ cost = 1400, value = 42 },
			{ cost = 3200, value = 48, requiresRegion = "sunstone" },
			{ cost = 6800, value = 54, requiresRegion = "sunstone" },
		},
	},
	{
		id = "capacity",
		displayName = "Transport Chamber",
		statLabel = "Slots",
		unit = " slots",
		order = 3,
		levels = {
			{ cost = 0, value = 12 },
			{ cost = 200, value = 18 },
			{ cost = 700, value = 24 },
			{ cost = 1600, value = 36 },
			{ cost = 3600, value = 48, requiresRegion = "sunstone" },
			{ cost = 7200, value = 60, requiresRegion = "sunstone" },
		},
	},
	{
		id = "battery",
		displayName = "Battery",
		statLabel = "Battery",
		unit = " pts",
		order = 4,
		levels = {
			{ cost = 0, value = 100 },
			{ cost = 120, value = 130 },
			{ cost = 500, value = 170 },
			{ cost = 1300, value = 220 },
			{ cost = 2800, value = 280, requiresRegion = "sunstone" },
			{ cost = 6000, value = 360, requiresRegion = "sunstone" },
		},
	},
	{
		id = "multiTarget",
		displayName = "Multi-Target Nozzle",
		statLabel = "Targets",
		unit = "",
		order = 5,
		levels = {
			{ cost = 0, value = 1 },
			{ cost = 800, value = 2, requiresMotor = 3 },
			{ cost = 2500, value = 3, requiresMotor = 4 },
		},
	},
}

local byId: { [string]: Track } = {}
for _, t in tracks do
	byId[t.id] = t
end

return {
	Tracks = tracks,
	ById = byId,
	TrackIds = { "motor", "range", "capacity", "battery", "multiTarget" },
}
