--!strict
-- Single validated entry point for all client remotes.
-- Every payload is type/size/range checked against a per-action schema and
-- rebuilt into a clean args table (unknown keys dropped). Requests are rate
-- limited per category, correlated by requestId, and replay-safe through a
-- bounded per-session result cache.

local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local ResourceConfig = require(Shared.Config.ResourceConfig)
local UpgradeConfig = require(Shared.Config.UpgradeConfig)
local RegionConfig = require(Shared.Config.RegionConfig)
local SanctuaryUpgradeConfig = require(Shared.Config.SanctuaryUpgradeConfig)
local ExpeditionConfig = require(Shared.Config.ExpeditionConfig)
local MathUtil = require(Shared.MathUtil)
local Protocol = require(Shared.Protocol)
local Codes = Protocol.Codes
local A = Protocol.Actions

local RemoteRouterService = {}
local deps: any

function RemoteRouterService.Init(d)
	deps = d
end

---------------------------------------------------------------------------
-- Schema helpers: each returns (ok, cleanValue)
---------------------------------------------------------------------------
local function str(maxLen: number)
	return function(v: any)
		if type(v) ~= "string" or #v == 0 or #v > maxLen then
			return false, nil
		end
		return true, v
	end
end

local function oneOf(list: { string })
	return function(v: any)
		if type(v) ~= "string" or not table.find(list, v) then
			return false, nil
		end
		return true, v
	end
end

local function int(minV: number, maxV: number)
	return function(v: any)
		if not MathUtil.isSafeInteger(v) or v < minV or v > maxV then
			return false, nil
		end
		return true, v
	end
end

local function bool(v: any)
	if type(v) ~= "boolean" then
		return false, nil
	end
	return true, v
end

local function num01(v: any)
	if not MathUtil.isFiniteNumber(v) or v < 0 or v > 1 then
		return false, nil
	end
	return true, v
end

local function optional(check: (any) -> (boolean, any))
	return function(v: any)
		if v == nil then
			return true, nil
		end
		return check(v)
	end
end

local foodIds, resourceIds, trackIds = {}, {}, {}
for _, f in FoodConfig.List do
	table.insert(foodIds, f.id)
end
for _, r in ResourceConfig.List do
	table.insert(resourceIds, r.id)
end
for _, t in UpgradeConfig.Tracks do
	table.insert(trackIds, t.id)
end

-- Largest resource storage any rank allows (bounds a sell line).
local MAX_RESOURCE_CAP = 0
for _, cap in SanctuaryUpgradeConfig.StorageById.resource_storage.capacities do
	MAX_RESOURCE_CAP = math.max(MAX_RESOURCE_CAP, cap)
end
local gatedRegions = {}
for _, r in RegionConfig.List do
	if r.gate then
		table.insert(gatedRegions, r.id)
	end
end

local function sellLines(v: any)
	if type(v) ~= "table" or #v == 0 or #v > #resourceIds then
		return false, nil
	end
	local out = {}
	for i = 1, #v do
		local line = v[i]
		if type(line) ~= "table" then
			return false, nil
		end
		local ok1, rid = oneOf(resourceIds)(line.resourceId)
		local ok2, qty = int(1, MAX_RESOURCE_CAP)(line.quantity)
		if not ok1 or not ok2 then
			return false, nil
		end
		table.insert(out, { resourceId = rid, quantity = qty })
	end
	return true, out
end

local penId = oneOf(GameConfig.Pens.Ids)
local animalId = str(64)
local plotIds = {}
for i = 1, GameConfig.PlotCount do
	table.insert(plotIds, string.format("Plot_%02d", i))
end

local schemas: { [string]: { [string]: (any) -> (boolean, any) } } = {
	[A.OpenStation] = {
		station = oneOf({ "workshop", "exchange", "pen", "collector", "garden", "inventory", "journal", "settings", "map", "gate", "trail", "planning", "sanctuary", "board", "expeditions" }),
		plotId = optional(oneOf(plotIds)),
		penId = optional(penId),
		regionId = optional(oneOf(gatedRegions)),
		stationId = optional(oneOf(RegionConfig.StationIds)),
	},
	[A.CloseStation] = {},
	[A.PlaceAnimal] = { animalId = animalId, penId = penId },
	[A.TakeBackAnimal] = { animalId = animalId, penId = penId },
	[A.ReleaseAnimal] = { animalId = animalId },
	[A.FeedAnimal] = { animalId = animalId, penId = penId, foodId = optional(oneOf(foodIds)) },
	[A.FeedAll] = { penId = penId },
	[A.CollectAnimal] = { animalId = animalId, penId = penId },
	[A.CollectAll] = {},
	[A.HarvestFood] = { nodeId = oneOf(FoodConfig.AllGardenNodeIds) },
	[A.SellSelected] = { lines = sellLines },
	[A.SellAll] = {},
	[A.PurchaseUpgrade] = { trackId = oneOf(trackIds), toLevel = int(2, 10) },
	[A.PurchaseFood] = { quantity = int(1, 20) },
	[A.HideTutorial] = { hidden = bool },
	[A.AckWelcome] = {},
	[A.UpdateSettings] = {
		sfxVolume = optional(num01),
		musicVolume = optional(num01),
		reducedMotion = optional(bool),
		showHints = optional(bool),
	},
	-- Phase 2
	[A.UnlockRegion] = { regionId = oneOf(gatedRegions) },
	[A.VisitTrailStation] = { stationId = oneOf(RegionConfig.StationIds) },
	[A.TravelToStation] = { destinationId = oneOf(RegionConfig.StationIds) },
	[A.PurchaseSanctuaryUpgrade] = { upgradeId = oneOf(SanctuaryUpgradeConfig.UpgradeIds), toRank = int(1, SanctuaryUpgradeConfig.MaxRank) },
	[A.HarvestWildFood] = { nodeId = oneOf(FoodConfig.WildNodeIds) },
	[A.HarvestAllReadyGarden] = {},
	[A.FeedAllEligiblePlot] = {},
	[A.MoveAnimal] = { animalId = animalId, sourcePenId = penId, targetPenId = penId },
	[A.ClaimExpedition] = { goalId = oneOf(ExpeditionConfig.Ids) },
}

local function validateArgs(action: string, raw: any): (boolean, any)
	local schema = schemas[action]
	if not schema then
		return false, nil
	end
	if raw ~= nil and type(raw) ~= "table" then
		return false, nil
	end
	local src = raw or {}
	-- Unknown keys are refused (no arbitrary nested payloads).
	for key in src do
		if type(key) ~= "string" or schema[key] == nil then
			return false, nil
		end
	end
	local clean = {}
	for key, check in schema do
		local ok, v = check(src[key])
		if not ok then
			return false, nil
		end
		clean[key] = v
	end
	return true, clean
end

---------------------------------------------------------------------------
-- Station open/close (UX + suction stop; never authorization for mutations)
---------------------------------------------------------------------------
local function openStation(player: Player, args: any)
	local s = deps.StateService.getReady(player)
	if not s then
		return { success = false, code = Codes.NotReady }
	end
	local station = args.station
	local readOnly = false
	local details: any = { station = station }
	if station == "workshop" or station == "exchange" then
		local c = deps.InteractionService.checkHub(player, station)
		if c ~= Codes.Ok then
			return { success = false, code = c }
		end
	elseif station == "pen" or station == "collector" then
		local plotId = args.plotId or s.plotId
		if not plotId then
			return { success = false, code = Codes.NoPlot }
		end
		local c = if station == "pen"
			then deps.InteractionService.checkPen(player, plotId, args.penId or "pen_1")
			else deps.InteractionService.checkCollector(player, plotId)
		if c ~= Codes.Ok then
			return { success = false, code = c }
		end
		readOnly = plotId ~= s.plotId
		details.plotId = plotId
		details.penId = args.penId
		local owners = deps.PlotService.publicOwners()
		details.ownerName = owners[plotId] and owners[plotId].name or nil
	end
	if station == "gate" then
		if not args.regionId then
			return { success = false, code = Codes.BadRequest }
		end
		local c = deps.InteractionService.checkGate(player, args.regionId)
		if c ~= Codes.Ok then
			return { success = false, code = c }
		end
		details.regionId = args.regionId
	elseif station == "trail" then
		local source = deps.TrailTravelService.sourceFor(player)
		if not source then
			return { success = false, code = Codes.TooFar }
		end
		details.stationId = source
	elseif station == "planning" then
		local c = deps.InteractionService.checkPlanning(player, s.plotId or "")
		if not s.plotId or c ~= Codes.Ok then
			return { success = false, code = if s.plotId then c else Codes.NoPlot }
		end
		details.atTable = true
	elseif station == "board" then
		local c = deps.InteractionService.checkHub(player, "board")
		if c ~= Codes.Ok then
			return { success = false, code = c }
		end
		details.atBoard = true
	elseif station == "map" or station == "sanctuary" or station == "expeditions" then
		-- Read-only previews from anywhere; transactions stay station-bound.
		details.atTable = s.plotId ~= nil and deps.InteractionService.checkPlanning(player, s.plotId) == Codes.Ok
		details.atBoard = deps.InteractionService.checkHub(player, "board") == Codes.Ok
		details.stationId = deps.TrailTravelService.sourceFor(player)
	end
	details.readOnly = readOnly
	-- Any modal suspends suction reliably on the server too.
	s.openStation = station
	deps.VacuumService.cancel(player, "MenuOpen")
	return { success = true, code = Codes.Ok, details = details }
end

local function closeStation(player: Player, _args: any)
	local s = deps.StateService.get(player)
	if s then
		s.openStation = nil
	end
	return { success = true, code = Codes.Ok }
end

local handlers: { [string]: (Player, any) -> any } = {}

function RemoteRouterService.Start()
	local d = deps
	handlers = {
		[A.OpenStation] = openStation,
		[A.CloseStation] = closeStation,
		[A.PlaceAnimal] = d.InventoryService.place,
		[A.TakeBackAnimal] = d.InventoryService.takeBack,
		[A.ReleaseAnimal] = d.InventoryService.release,
		[A.FeedAnimal] = d.ProductionService.feed,
		[A.FeedAll] = d.ProductionService.feedAll,
		[A.CollectAnimal] = d.ProductionService.collect,
		[A.CollectAll] = d.ProductionService.collectAll,
		[A.HarvestFood] = d.GardenService.harvest,
		[A.SellSelected] = d.EconomyService.sellSelected,
		[A.SellAll] = d.EconomyService.sellAll,
		[A.PurchaseUpgrade] = d.UpgradeService.purchaseUpgrade,
		[A.PurchaseFood] = d.UpgradeService.purchaseFood,
		[A.HideTutorial] = d.TutorialService.hide,
		[A.AckWelcome] = d.TutorialService.ackWelcome,
		[A.UpdateSettings] = d.TutorialService.updateSettings,
		[A.UnlockRegion] = d.RegionService.unlock,
		[A.VisitTrailStation] = d.TrailTravelService.visit,
		[A.TravelToStation] = d.TrailTravelService.travel,
		[A.PurchaseSanctuaryUpgrade] = d.SanctuaryService.purchase,
		[A.HarvestWildFood] = d.GardenService.harvestWild,
		[A.HarvestAllReadyGarden] = d.SanctuaryService.harvestAllGarden,
		[A.FeedAllEligiblePlot] = d.SanctuaryService.feedAllPlot,
		[A.MoveAnimal] = d.SanctuaryService.moveAnimal,
		[A.ClaimExpedition] = d.ExpeditionService.claim,
	}
	local R = d.Remotes
	R.ActionRequest.OnServerEvent:Connect(function(player, payload)
		RemoteRouterService.handleAction(player, payload)
	end)
	R.SuctionIntent.OnServerEvent:Connect(function(player, payload)
		RemoteRouterService.handleSuction(player, payload)
	end)
	R.AimUpdate.OnServerEvent:Connect(function(player, payload)
		RemoteRouterService.handleAim(player, payload)
	end)
	R.SnapshotRequest.OnServerEvent:Connect(function(player)
		if not d.RateLimiter.allow(player, "Snapshot") then
			return
		end
		local s = d.StateService.getReady(player)
		if s then
			d.StateService.sendSnapshot(s)
		end
	end)
end

local function reply(player: Player, requestId: string?, result: any)
	local s = deps.StateService.get(player)
	-- Router-level refusals (rate limit, unknown action, bad args, not ready).
	if result.success ~= true and result.code and result.routerLevel then
		deps.AnalyticsService.denied(s, "router", tostring(result.code))
	end
	deps.Remotes.ActionResult:FireClient(player, {
		requestId = requestId,
		success = result.success == true,
		code = result.code or Codes.InternalError,
		message = result.message or (if result.success then nil else Protocol.message(result.code or Codes.InternalError)),
		revision = s and s.revision or nil,
		details = result.details,
	})
end

function RemoteRouterService.handleAction(player: Player, payload: any)
	if type(payload) ~= "table" then
		deps.RateLimiter.noteAnomaly(player)
		return
	end
	local requestId = payload.requestId
	if type(requestId) ~= "string" or #requestId == 0 or #requestId > 48 then
		deps.RateLimiter.noteAnomaly(player)
		return
	end
	if not deps.RateLimiter.allow(player, "Action") then
		reply(player, requestId, { success = false, code = Codes.RateLimited, routerLevel = true })
		return
	end
	local action = payload.action
	if type(action) ~= "string" or not handlers[action] then
		reply(player, requestId, { success = false, code = Codes.UnknownAction, routerLevel = true })
		return
	end
	local ok, args = validateArgs(action, payload.args)
	if not ok then
		deps.RateLimiter.noteAnomaly(player)
		reply(player, requestId, { success = false, code = Codes.BadRequest, routerLevel = true })
		return
	end
	local s = deps.StateService.get(player)
	if not s or not s.ready then
		reply(player, requestId, { success = false, code = Codes.NotReady, routerLevel = true })
		return
	end
	-- Idempotency: same id + same action/args returns the prior result.
	local argsKey = action .. "|" .. HttpService:JSONEncode(args)
	local cached = s.idCache[requestId]
	if cached and os.clock() - cached.at < GameConfig.IdempotencyTtl then
		if cached.key == argsKey then
			reply(player, requestId, cached.result)
		else
			reply(player, requestId, { success = false, code = Codes.DuplicateRequest })
		end
		return
	end
	local okCall, result = pcall(handlers[action], player, args)
	if not okCall then
		warn("[Router] handler error", action, result)
		result = { success = false, code = Codes.InternalError }
	end
	if result == nil then
		result = { success = false, code = Codes.InternalError }
	end
	if s.idCache[requestId] then
		-- Expired entry being reused: drop its old slot so eviction order stays unique.
		local i = table.find(s.idOrder, requestId)
		if i then
			table.remove(s.idOrder, i)
		end
	end
	s.idCache[requestId] = { key = argsKey, result = result, at = os.clock() }
	table.insert(s.idOrder, requestId)
	while #s.idOrder > GameConfig.IdempotencyCacheSize do
		s.idCache[table.remove(s.idOrder, 1) :: string] = nil
	end
	reply(player, requestId, result)
end

function RemoteRouterService.handleSuction(player: Player, payload: any)
	if type(payload) ~= "table" or not MathUtil.isSafeInteger(payload.sessionId) or payload.sessionId <= 0 then
		deps.RateLimiter.noteAnomaly(player)
		return
	end
	if payload.op == "End" then
		-- Protected path: End is never rate limited so suction can't get stuck.
		deps.VacuumService.endSession(player, payload.sessionId)
		return
	end
	if payload.op ~= "Begin" then
		deps.RateLimiter.noteAnomaly(player)
		return
	end
	if not deps.RateLimiter.allow(player, "Suction") then
		return
	end
	local aim = MathUtil.sanitizeDirection(payload.aim)
	if not aim then
		deps.RateLimiter.noteAnomaly(player)
		return
	end
	local code = deps.VacuumService.begin(player, payload.sessionId, aim)
	if code ~= Codes.Ok then
		deps.Remotes.CaptureFeedback:FireClient(player, { kind = "rejected", sessionId = payload.sessionId, code = code, message = Protocol.message(code) })
	end
end

function RemoteRouterService.handleAim(player: Player, payload: any)
	if type(payload) ~= "table" then
		return
	end
	if not deps.RateLimiter.allow(player, "Aim") then
		return
	end
	if not MathUtil.isSafeInteger(payload.sessionId) or not MathUtil.isSafeInteger(payload.seq) then
		return
	end
	local aim = MathUtil.sanitizeDirection(payload.dir)
	if not aim then
		return
	end
	deps.VacuumService.aim(player, payload.sessionId, payload.seq, aim)
end

return RemoteRouterService
