--!strict
-- Feeding, production and collection, plus garden harvesting.
-- Readiness is derived from server Unix time; promised yield is fixed at feed
-- time so config changes mid-cycle never alter a pending payout.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local ResourceConfig = require(Shared.Config.ResourceConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local SanctuaryStats = require(Shared.SanctuaryStats)
local ExpeditionConfig = require(Shared.Config.ExpeditionConfig)
local Codes = require(Shared.Protocol).Codes
local Tutorial = require(script.Parent.Tutorial)

local Care = {}

-- First accepted food (in species preference order) the player has.
function Care.pickFood(p: any, speciesId: string): string?
	local s = SpeciesConfig.ById[speciesId]
	for _, foodId in s.acceptedFoods do
		if (p.food[foodId] or 0) > 0 then
			return foodId
		end
	end
	return nil
end

local function startCycle(p: any, a: any, foodId: string, now: number)
	local s = SpeciesConfig.ById[a.speciesId]
	p.food[foodId] -= 1
	a.careState = "Producing"
	a.fedAt = now
	a.readyAt = now + s.productionSeconds
	a.pendingResourceId = s.outputResourceId
	a.pendingUnits = s.unitsPerCycle
end

function Care.feed(p: any, animalId: string, penId: string, foodId: string?, now: number): (string, any)
	local a = p.animals[animalId]
	if not a then
		return Codes.UnknownAnimal, nil
	end
	if a.location ~= "Habitat" or a.penId ~= penId then
		return Codes.WrongLocation, nil
	end
	if a.careState ~= "NeedsFeed" then
		return Codes.NotNeedsFeed, nil
	end
	local s = SpeciesConfig.ById[a.speciesId]
	local chosen = foodId
	if chosen == nil then
		chosen = Care.pickFood(p, a.speciesId)
		if chosen == nil then
			return Codes.NoFood, { speciesId = a.speciesId }
		end
	else
		if not FoodConfig.ById[chosen] or not table.find(s.acceptedFoods, chosen) then
			return Codes.FoodNotAccepted, nil
		end
		if (p.food[chosen] or 0) < 1 then
			return Codes.NoFood, { speciesId = a.speciesId }
		end
	end
	startCycle(p, a, chosen :: string, now)
	Tutorial.mark(p, "fed")
	return Codes.Ok, { animalId = animalId, foodId = chosen, readyAt = a.readyAt, speciesId = a.speciesId }
end

-- Feeds every NeedsFeed resident of the pen in stable order with its preferred
-- available food. Never spends coins. Reports fed/eligible counts and the
-- foods that were missing.
function Care.feedAll(p: any, penId: string, now: number): (string, any)
	local fed, eligible = 0, 0
	local missing: { [string]: boolean } = {}
	for _, id in ProfileSchema.penOccupants(p, penId) do
		local a = p.animals[id]
		if a.careState == "NeedsFeed" then
			eligible += 1
			local foodId = Care.pickFood(p, a.speciesId)
			if foodId then
				startCycle(p, a, foodId, now)
				fed += 1
			else
				missing[SpeciesConfig.ById[a.speciesId].acceptedFoods[1]] = true
			end
		end
	end
	if eligible == 0 then
		return Codes.NotNeedsFeed, { fed = 0, eligible = 0 }
	end
	if fed == 0 then
		local list = {}
		for f in missing do
			table.insert(list, f)
		end
		return Codes.NoFood, { fed = 0, eligible = eligible, missing = list }
	end
	Tutorial.mark(p, "fed")
	local list = {}
	for f in missing do
		table.insert(list, f)
	end
	table.sort(list)
	return Codes.Ok, { fed = fed, eligible = eligible, missing = list }
end

-- Counts legitimately collected cycles for the Caretaker goal (bounded).
local function countCycles(p: any, n: number)
	local ex = p.expedition
	ex.collectedCycles = math.min(ExpeditionConfig.CycleCounterCap, ex.collectedCycles + n)
end

local function collectOne(p: any, a: any): number
	local units = a.pendingUnits
	p.resources[a.pendingResourceId] = (p.resources[a.pendingResourceId] or 0) + units
	a.careState = "NeedsFeed"
	a.fedAt = nil
	a.readyAt = nil
	a.pendingUnits = nil
	a.pendingResourceId = nil
	return units
end

function Care.collect(p: any, animalId: string, penId: string?, now: number): (string, any)
	ProfileSchema.reconcileCare(p, now)
	local a = p.animals[animalId]
	if not a then
		return Codes.UnknownAnimal, nil
	end
	if a.location ~= "Habitat" or (penId ~= nil and a.penId ~= penId) then
		return Codes.WrongLocation, nil
	end
	if a.careState == "Producing" then
		return Codes.NotReadyYet, { readyAt = a.readyAt }
	end
	if a.careState ~= "Ready" then
		return Codes.NothingReady, nil
	end
	local free = SanctuaryStats.freeResource(p)
	if free < a.pendingUnits then
		return Codes.ResourceFull, nil
	end
	local resId = a.pendingResourceId
	local units = collectOne(p, a)
	countCycles(p, 1)
	Tutorial.mark(p, "collected")
	return Codes.Ok, { collected = { [resId] = units }, cycles = 1 }
end

-- Whole cycles in stable order from a snapshot of ready IDs; a cycle that does
-- not fit is left intact. No mutation if nothing fits.
function Care.collectAll(p: any, now: number): (string, any)
	ProfileSchema.reconcileCare(p, now)
	local ready = ProfileSchema.sortedIds(p, function(_, a)
		return a.location == "Habitat" and a.careState == "Ready"
	end)
	if #ready == 0 then
		return Codes.NothingReady, nil
	end
	local free = SanctuaryStats.freeResource(p)
	local collected: { [string]: number } = {}
	local cycles, skipped = 0, 0
	for _, id in ready do
		local a = p.animals[id]
		if a.pendingUnits <= free then
			local resId = a.pendingResourceId
			local units = collectOne(p, a)
			free -= units
			collected[resId] = (collected[resId] or 0) + units
			cycles += 1
		else
			skipped += 1
		end
	end
	if cycles == 0 then
		return Codes.ResourceFull, { remaining = skipped }
	end
	countCycles(p, cycles)
	Tutorial.mark(p, "collected")
	return Codes.Ok, { collected = collected, cycles = cycles, remaining = skipped }
end

function Care.harvest(p: any, nodeId: string, now: number): (string, any)
	local food = FoodConfig.ByGardenNode[nodeId]
	if not food or not table.find(FoodConfig.AllGardenNodeIds, nodeId) then
		return Codes.BadRequest, nil
	end
	if not SanctuaryStats.gardenNodeOwned(p, nodeId) then
		return Codes.NotOwned, nil -- greenhouse bed not purchased: no yield
	end
	local nextReady = p.garden[nodeId] or 0
	-- Clamp corrupt far-future cooldowns.
	if nextReady > now + GameConfig.Garden.CooldownSeconds + 60 then
		nextReady = now + GameConfig.Garden.CooldownSeconds
		p.garden[nodeId] = nextReady
	end
	if nextReady > now then
		return Codes.Cooldown, { nextReadyAt = nextReady }
	end
	local free = SanctuaryStats.freeFood(p)
	local amount = math.min(GameConfig.Garden.HarvestAmount, free)
	if amount <= 0 then
		return Codes.FoodFull, nil
	end
	p.food[food.id] = (p.food[food.id] or 0) + amount
	p.garden[nodeId] = now + GameConfig.Garden.CooldownSeconds
	return Codes.Ok, { foodId = food.id, amount = amount, nextReadyAt = p.garden[nodeId], partial = amount < GameConfig.Garden.HarvestAmount }
end

-- Wild forage (Phase 2): per player, per logical node, 45 s cooldown, up to
-- 3 portions bounded by free food storage. Region and proximity are checked by
-- the service; the region flag is re-checked here inside the transaction.
function Care.harvestWild(p: any, nodeId: string, now: number): (string, any)
	local node = FoodConfig.WildNodeById[nodeId]
	if not node then
		return Codes.BadRequest, nil
	end
	if not SanctuaryStats.regionUnlocked(p, node.regionId) then
		return Codes.RegionLocked, { regionId = node.regionId }
	end
	local cd = FoodConfig.WildCooldownSeconds
	local nextReady = p.wildForage[nodeId] or 0
	if nextReady > now + cd + 60 then
		nextReady = now + cd
		p.wildForage[nodeId] = nextReady
	end
	if nextReady > now then
		return Codes.Cooldown, { nextReadyAt = nextReady }
	end
	local amount = math.min(FoodConfig.WildHarvestAmount, SanctuaryStats.freeFood(p))
	if amount <= 0 then
		return Codes.FoodFull, nil
	end
	p.food[node.foodId] = (p.food[node.foodId] or 0) + amount
	p.wildForage[nodeId] = now + cd
	return Codes.Ok, { foodId = node.foodId, amount = amount, nextReadyAt = p.wildForage[nodeId], partial = amount < FoodConfig.WildHarvestAmount }
end

-- Harvests every owned, ready garden bed in config order, bounded by food
-- storage. Beds that are cooling down or don't fit are left untouched.
function Care.harvestAllGarden(p: any, now: number): (string, any)
	local results = {}
	local total = 0
	local anyReady = false
	for _, nodeId in SanctuaryStats.ownedGardenNodes(p) do
		local nextReady = p.garden[nodeId] or 0
		if nextReady > now + GameConfig.Garden.CooldownSeconds + 60 then
			nextReady = now + GameConfig.Garden.CooldownSeconds
			p.garden[nodeId] = nextReady
		end
		if nextReady > now then
			table.insert(results, { nodeId = nodeId, amount = 0, skipped = "cooldown" })
		else
			anyReady = true
			local food = FoodConfig.ByGardenNode[nodeId]
			local amount = math.min(GameConfig.Garden.HarvestAmount, SanctuaryStats.freeFood(p))
			if amount <= 0 then
				table.insert(results, { nodeId = nodeId, amount = 0, skipped = "full" })
			else
				p.food[food.id] = (p.food[food.id] or 0) + amount
				p.garden[nodeId] = now + GameConfig.Garden.CooldownSeconds
				total += amount
				table.insert(results, { nodeId = nodeId, foodId = food.id, amount = amount })
			end
		end
	end
	if total == 0 then
		return if anyReady then Codes.FoodFull else Codes.Cooldown, { nodes = results }
	end
	return Codes.Ok, { nodes = results, total = total }
end

-- Plot-wide feed (Phase 2): every NeedsFeed resident across unlocked pens in
-- stable order, one accepted portion each in species preference order. Never
-- buys food, never touches Producing/Ready animals; partial success allowed.
function Care.feedAllPlot(p: any, now: number): (string, any)
	local fed, eligible = 0, 0
	local missing: { [string]: boolean } = {}
	local fedIds = {}
	for _, penId in SanctuaryStats.unlockedPens(p) do
		for _, id in ProfileSchema.penOccupants(p, penId) do
			local a = p.animals[id]
			if a.careState == "NeedsFeed" then
				eligible += 1
				local foodId = Care.pickFood(p, a.speciesId)
				if foodId then
					startCycle(p, a, foodId, now)
					fed += 1
					table.insert(fedIds, id)
				else
					missing[SpeciesConfig.ById[a.speciesId].acceptedFoods[1]] = true
				end
			end
		end
	end
	local list = {}
	for f in missing do
		table.insert(list, f)
	end
	table.sort(list)
	if eligible == 0 then
		return Codes.NotNeedsFeed, { fed = 0, eligible = 0 }
	end
	if fed == 0 then
		return Codes.NoFood, { fed = 0, eligible = eligible, missing = list }
	end
	Tutorial.mark(p, "fed")
	return Codes.Ok, { fed = fed, eligible = eligible, missing = list, food = ProfileSchema.deepCopy(p.food), animalIds = fedIds }
end

Care.ResourceConfig = ResourceConfig
return Care
