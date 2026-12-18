--!strict
-- Central gameplay constants. UI and services read from here; nothing else may
-- hold a second copy of these numbers.

local GameConfig = {
	GameTitle = "Vacuum for Animals!",
	MaxPlayers = 4, -- must not exceed the number of authored plots
	PlotCount = 4,

	Wallet = {
		CoinCap = 1_000_000_000,
	},

	-- Storage capacities and pen capacities are derived per profile from
	-- SanctuaryUpgradeConfig through the shared SanctuaryStats module.
	Pens = {
		Ids = { "pen_1", "pen_2", "pen_3", "pen_4" },
	},

	Battery = {
		RegenDelay = 1.25, -- seconds after suction stops before recharge begins
		RegenRate = 12, -- points per second in the field
		SafeRegenRate = 30, -- points per second in hub / own plot / shed
		DrainBase = 5, -- points per second while a session is active
		DrainPerExtraTarget = 2, -- points per second per reserved target beyond the first
		MinToStart = 10,
		LowWarningFraction = 0.2,
	},

	Capture = {
		TickRate = 10, -- logical capture ticks per second
		MaxTickDt = 0.2, -- dt clamp after server stalls
		ConeHalfAngle = 22, -- degrees
		MinEffectiveSeconds = 0.8,
		MaxEffectiveSeconds = 8.0,
		GraceSeconds = 0.25, -- invalid aim tolerance before cancelling
		FinalApproachSeconds = 0.35,
		MouthCommitDistance = 3,
		AimKeepaliveTimeout = 0.6, -- server cancels if no aim update for this long
		RecoverSeconds = 0.35,
		NozzleForwardOffset = 2.2, -- studs in front of the character's chest
		NozzleHeightOffset = 1.2,
		MaxOriginDrift = 6, -- clamp of origin from HumanoidRootPart
		TargetHysteresisDegrees = 4,
		PullFloatHeight = 1.2,
	},

	Interaction = {
		StationRange = 12,
		RangeTolerance = 2, -- latency forgiveness added to every range check
		ReleaseNearPocketPadding = 30,
	},

	Garden = {
		HarvestAmount = 3,
		CooldownSeconds = 45,
	},

	Tutorial = {
		BonusCoins = 80,
	},

	Data = {
		StoreName = "VacuumAnimals_Dev_v1", -- isolated development namespace
		ProductionStoreName = "VacuumAnimals_Prod_v1",
		UseProductionStore = false,
		UseMockStoreInStudio = true, -- Studio play uses an in-memory store (not persistent)
		KeyPrefix = "player_",
		SchemaVersion = 2, -- Phase 2 profile schema (envelope format is separate)
		AutosaveInterval = 60,
		AutosaveJitter = 10,
		LeaseSeconds = 180,
		LeaseSafetyMargin = 30, -- freeze mutations if the lease is this close to expiry
		LoadRetries = 5,
		SaveRetries = 3,
	},

	RateLimits = {
		Aim = { rate = 15, burst = 20 },
		Suction = { rate = 4, burst = 6 },
		Action = { rate = 5, burst = 8 },
		Snapshot = { rate = 1, burst = 2 },
	},

	IdempotencyCacheSize = 128,
	IdempotencyTtl = 120,

	Wildlife = {
		GlobalCap = 68, -- Meadow 31 + Marsh 19 + Highlands 18 (hard cap)
		TickRate = 15,
		MinPlayerSpawnDistance = 12,
		SpawnAttempts = 12,
		AlertRadius = 7,
		IdleMin = 1,
		IdleMax = 4,
		WanderMin = 8,
		WanderMax = 18,
		FleeSeconds = 1.5,
		StuckSeconds = 3,
		-- Natural migration (release recovery): a full pocket may let one
		-- ordinary, unreserved wild animal wander off, opening a short vacancy
		-- that a release can fill before normal respawn.
		MigrationMin = 60,
		MigrationMax = 90,
		MigrationVacancySeconds = 12,
		MigrationPlayerClearance = 20,
	},

	Habitat = {
		TickRate = 6,
		WalkSpeed = 2.5,
	},

	SafeZoneIds = { "Hub" },

	Camera = {
		-- Single source for the equipped over-the-shoulder offset (V17). 1.4/0.4
		-- is the value that shipped in the client and was playtested.
		EquippedOffset = Vector3.new(1.4, 0.4, 0),
		-- Narrow viewports (phones in portrait / small windows) shift less so the
		-- character and reticle both stay in frame.
		NarrowEquippedOffset = Vector3.new(0.8, 0.4, 0),
		NarrowWidth = 700,
	},
}

return GameConfig
