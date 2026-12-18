--!strict
-- Network protocol: remote names, action allowlist and result codes.
-- The server is authoritative; codes map to short player-facing messages.

local Protocol = {}

Protocol.Remotes = {
	SuctionIntent = "SuctionIntent", -- client -> server
	AimUpdate = "AimUpdate", -- client -> server (unreliable)
	ActionRequest = "ActionRequest", -- client -> server
	SnapshotRequest = "SnapshotRequest", -- client -> server
	ActionResult = "ActionResult", -- server -> requesting client
	StateSnapshot = "StateSnapshot", -- server -> one client
	StateDelta = "StateDelta", -- server -> one client
	CaptureFeedback = "CaptureFeedback", -- server -> owning client
	WorldFx = "WorldFx", -- server -> clients (cosmetic only)
	Notice = "Notice", -- server -> one client (banners / toasts not tied to a request)
}

Protocol.UnreliableRemotes = {
	AimUpdate = true,
	CaptureFeedback = true,
}

Protocol.Actions = {
	OpenStation = "OpenStation",
	CloseStation = "CloseStation",
	PlaceAnimal = "PlaceAnimal",
	TakeBackAnimal = "TakeBackAnimal",
	ReleaseAnimal = "ReleaseAnimal",
	FeedAnimal = "FeedAnimal",
	FeedAll = "FeedAll",
	CollectAnimal = "CollectAnimal",
	CollectAll = "CollectAll",
	HarvestFood = "HarvestFood",
	SellSelected = "SellSelected",
	SellAll = "SellAll",
	PurchaseUpgrade = "PurchaseUpgrade",
	PurchaseFood = "PurchaseFood",
	HideTutorial = "HideTutorial",
	AckWelcome = "AckWelcome",
	UpdateSettings = "UpdateSettings",
}

Protocol.Codes = {
	Ok = "Ok",
	NotReady = "NotReady",
	Frozen = "Frozen",
	RateLimited = "RateLimited",
	BadRequest = "BadRequest",
	UnknownAction = "UnknownAction",
	DuplicateRequest = "DuplicateRequest",
	TooFar = "TooFar",
	NotOwner = "NotOwner",
	NoPlot = "NoPlot",
	UnknownAnimal = "UnknownAnimal",
	WrongLocation = "WrongLocation",
	PenFull = "PenFull",
	PenLocked = "PenLocked",
	CareCycleActive = "CareCycleActive",
	BackpackFull = "BackpackFull",
	NotNeedsFeed = "NotNeedsFeed",
	FoodNotAccepted = "FoodNotAccepted",
	NoFood = "NoFood",
	NotReadyYet = "NotReadyYet",
	ResourceFull = "ResourceFull",
	NothingReady = "NothingReady",
	FoodFull = "FoodFull",
	Cooldown = "Cooldown",
	NothingToSell = "NothingToSell",
	InsufficientResources = "InsufficientResources",
	CoinCap = "CoinCap",
	InsufficientCoins = "InsufficientCoins",
	MaxLevel = "MaxLevel",
	LevelMismatch = "LevelMismatch",
	RequiresMotor = "RequiresMotor",
	ReleaseNotHere = "ReleaseNotHere",
	PocketFull = "PocketFull",
	NoSafeSpot = "NoSafeSpot",
	InvalidState = "InvalidState",
	InternalError = "InternalError",
	-- capture warnings
	NeedsPower = "NeedsPower",
	OutOfRange = "OutOfRange",
	Blocked = "Blocked",
	Reserved = "Reserved",
	NoCapacity = "NoCapacity",
	BatteryDepleted = "BatteryDepleted",
	BatteryLow = "BatteryLow",
	NotEquipped = "NotEquipped",
	NoTarget = "NoTarget",
	SafeZone = "SafeZone",
}

Protocol.Messages = {
	NotReady = "Still loading your sanctuary…",
	Frozen = "Saving is paused. Please rejoin to keep playing safely.",
	RateLimited = "Slow down a little!",
	BadRequest = "That request wasn't valid.",
	UnknownAction = "That action isn't available.",
	TooFar = "Too far from the station.",
	NotOwner = "This plot belongs to another player.",
	NoPlot = "You don't have a sanctuary yet.",
	UnknownAnimal = "That animal isn't in your collection.",
	WrongLocation = "That animal isn't where you expected. Refreshing…",
	PenFull = "Sanctuary full — free a pen space.",
	PenLocked = "That pen isn't unlocked.",
	CareCycleActive = "Finish or collect this care cycle first.",
	BackpackFull = "Backpack full / not enough slots.",
	NotNeedsFeed = "This animal is already fed.",
	FoodNotAccepted = "This animal doesn't eat that.",
	NoFood = "You don't have a food this animal eats. Harvest some from your garden!",
	NotReadyYet = "Not ready yet.",
	ResourceFull = "Resource storage full. Sell some resources.",
	NothingReady = "Nothing is ready to collect yet.",
	FoodFull = "Food storage full.",
	Cooldown = "This plant is still regrowing.",
	NothingToSell = "You have nothing to sell.",
	InsufficientResources = "You don't have that many to sell.",
	CoinCap = "Your wallet is full. Spend some coins first.",
	InsufficientCoins = "Not enough coins.",
	MaxLevel = "Already at max level.",
	LevelMismatch = "That upgrade changed. Refreshing…",
	RequiresMotor = "Requires a stronger Suction Motor.",
	ReleaseNotHere = "Release animals in their home meadow pocket.",
	PocketFull = "That meadow pocket is full right now. Try again soon.",
	NoSafeSpot = "No safe spot to release here. Move a little and try again.",
	InvalidState = "That can't be done right now.",
	InternalError = "Something went wrong. Please try again.",
	NeedsPower = "Upgrade suction to capture this animal.",
	OutOfRange = "Out of range.",
	Blocked = "Something is in the way.",
	Reserved = "Someone else is already catching this one.",
	NoCapacity = "Backpack full / not enough slots.",
	BatteryDepleted = "Battery depleted. Release to recharge.",
	BatteryLow = "Battery too low. Let it recharge.",
	NotEquipped = "Equip your vacuum first.",
	NoTarget = "",
	SafeZone = "No wild animals in the hub — head to the meadow!",
}

function Protocol.message(code: string): string
	return (Protocol.Messages :: any)[code] or code
end

return Protocol
