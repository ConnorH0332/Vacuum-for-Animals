--!strict
-- Derived "what to do next" guidance (V05). Pure function of the player's
-- private profile and a little runtime context: it never changes milestones or
-- the one-time bonus (those are monotonic and server-owned). Every objective is
-- feasible from current records, and each comes with a stable target the
-- client can point at:
--   targetKind: "Arch" | "Pocket" | "Pen" | "Collector" | "Garden" | "Exchange" | "Workshop" | "Plot"
--   targetId:   pocket id, pen id or garden node id where relevant
-- The text never promises a payout that has not been confirmed.

local Shared = script.Parent
local GameConfig = require(Shared.Config.GameConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ResourceConfig = require(Shared.Config.ResourceConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local UpgradeConfig = require(Shared.Config.UpgradeConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local Stats = require(Shared.Stats)
local MathUtil = require(Shared.MathUtil)

export type Context = {
	now: number, -- server Unix time
	input: string?, -- "Touch" | "Gamepad" | other (keyboard & mouse)
	equipped: boolean?,
	visitedMeadow: boolean?,
}

export type Objective = {
	key: string, -- stable text key
	text: string,
	targetKind: string?,
	targetId: string?,
	reason: string?, -- recovery reason when the normal step is blocked
}

local Objective = {}

local PEN_IDS = GameConfig.Pens.Ids
local SanctuaryStats = require(script.Parent.SanctuaryStats)

function Objective.penLabel(penId: string): string
	local idx = table.find(PEN_IDS, penId) or 0
	local def = ZoneConfig.PlotLayout.Pens[penId]
	return string.format("Pen %d (%s)", idx, if def then def.displayName else penId)
end

local function holdVerb(input: string?): string
	if input == "Touch" then
		return "hold the Suction button"
	elseif input == "Gamepad" then
		return "hold RT"
	end
	return "hold the left mouse button"
end

local function equipVerb(input: string?): string
	if input == "Touch" then
		return "tap the Vacuum in your toolbar"
	elseif input == "Gamepad" then
		return "equip the Vacuum from your toolbar"
	end
	return "press 1 to equip the Vacuum"
end

local function plural(n: number, one: string, many: string): string
	return string.format("%d %s", n, if n == 1 then one else many)
end

-- Species the current motor can catch, in config order.
local function catchable(p: any): { any }
	local power = Stats.derive(p.upgrades).power
	local list = {}
	for _, s in SpeciesConfig.List do
		if s.minPower <= power + 1e-6 and SanctuaryStats.regionUnlocked(p, s.regionId) then
			table.insert(list, s)
		end
	end
	return list
end

local function freeSlots(p: any): number
	return Stats.derive(p.upgrades).capacity - ProfileSchema.backpackSlotsUsed(p)
end

local function resourceSpace(p: any): number
	return SanctuaryStats.freeResource(p)
end

local function foodSpace(p: any): number
	return SanctuaryStats.freeFood(p)
end

local function isReady(a: any, now: number): boolean
	return a.location == "Habitat" and (a.careState == "Ready" or (a.careState == "Producing" and (a.readyAt or math.huge) <= now))
end

local function hasAcceptedFood(p: any, speciesId: string): string?
	for _, f in SpeciesConfig.ById[speciesId].acceptedFoods do
		if (p.food[f] or 0) > 0 then
			return f
		end
	end
	return nil
end

-- A garden node that grows food this species accepts, ready ones first.
local function gardenFor(p: any, speciesId: string, now: number): (string?, number?)
	local best, bestWait = nil, math.huge
	for _, f in SpeciesConfig.ById[speciesId].acceptedFoods do
		local food = FoodConfig.ById[f]
		local node = food and food.gardenNodeId
		if node and SanctuaryStats.gardenNodeOwned(p, node) then
			local wait = math.max(0, (p.garden[node] or 0) - now)
			if wait < bestWait then
				best, bestWait = node, wait
			end
		end
	end
	return best, if best then bestWait else nil
end

local function penWithSpace(p: any): string?
	for _, penId in PEN_IDS do
		if #ProfileSchema.penOccupants(p, penId) < SanctuaryStats.penCapacity(p, penId) then
			return penId
		end
	end
	return nil
end

local function motorCost(p: any): (number?, string?)
	local lvl = p.upgrades.motor or 1
	local track = UpgradeConfig.ById.motor
	local nextLv = track and track.levels[lvl + 1]
	if not nextLv then
		return nil, nil
	end
	-- Species the next motor level newly unlocks.
	local names = {}
	for _, s in SpeciesConfig.List do
		if s.minPower > track.levels[lvl].value + 1e-6 and s.minPower <= nextLv.value + 1e-6 then
			table.insert(names, s.displayName)
		end
	end
	return nextLv.cost, table.concat(names, ", ")
end

local function sellableValue(p: any): (number, number)
	local units, value = 0, 0
	for id, n in p.resources do
		local r = ResourceConfig.ById[id]
		if r and n > 0 then
			units += n
			value += n * r.unitPrice
		end
	end
	return units, value
end

-- Objective to go catch something feasible right now.
local function captureObjective(p: any, ctx: Context, reasonPrefix: string?): Objective
	local free = freeSlots(p)
	local list = catchable(p)
	local fits = {}
	for _, s in list do
		if s.packSlots <= free then
			table.insert(fits, s)
		end
	end
	if #fits == 0 then
		-- Backpack too full for anything catchable: make room first.
		local pen = penWithSpace(p)
		if pen and ProfileSchema.backpackCount(p) > 0 then
			return {
				key = "MakeRoomPlace",
				text = string.format("Backpack full (%d free slots). Place an animal in %s to make room.", free, Objective.penLabel(pen)),
				targetKind = "Pen",
				targetId = pen,
				reason = "BackpackFull",
			}
		end
		return {
			key = "MakeRoomRelease",
			text = "Backpack and pens are full. Release an animal in its home pocket to make room (its journal entry stays).",
			targetKind = "Arch",
			reason = "BackpackAndPensFull",
		}
	end
	if not ctx.visitedMeadow and not p.tutorial.milestones.visitedMeadow and not p.tutorial.milestones.captured then
		return { key = "GoMeadow", text = "Head through the Meadow Entrance to find animals.", targetKind = "Arch" }
	end
	local pick = fits[1]
	local pocket = ZoneConfig.PocketById[pick.pocketId]
	local names = {}
	for i, s in fits do
		if i <= 2 then
			table.insert(names, s.displayName)
		end
	end
	local how = if ctx.equipped then holdVerb(ctx.input) else (equipVerb(ctx.input) .. ", then " .. holdVerb(ctx.input))
	return {
		key = "Capture",
		text = string.format("%sCatch a %s at the %s: %s on it.", reasonPrefix or "", table.concat(names, " or "), pocket.displayName, how),
		targetKind = "Pocket",
		targetId = pick.pocketId,
	}
end

function Objective.compute(p: any, ctx: Context): Objective?
	if not p then
		return nil
	end
	local t = p.tutorial
	local now = ctx.now
	local step = t.step
	if t.guidanceHidden or step == "Done" then
		return nil
	end
	local m = t.milestones
	local coins = p.coins

	-- 1) Motor upgrade is the next tutorial goal and affordable.
	local mCost, unlocks = motorCost(p)
	if step == "BuyMotor2" and mCost and coins >= mCost then
		return {
			key = "BuyMotor",
			text = string.format("Buy Motor Level %d at the Upgrade Workshop (%d Coins)%s.", (p.upgrades.motor or 1) + 1, mCost, if unlocks and unlocks ~= "" then (" to catch " .. unlocks) else ""),
			targetKind = "Workshop",
		}
	end

	-- 2) Ready output first.
	local readyIds = ProfileSchema.sortedIds(p, function(_, a)
		return isReady(a, now)
	end)
	if #readyIds > 0 then
		local a = p.animals[readyIds[1]]
		local units = a.pendingUnits or SpeciesConfig.ById[a.speciesId].unitsPerCycle
		if resourceSpace(p) >= units then
			local r = ResourceConfig.ById[a.pendingResourceId or SpeciesConfig.ById[a.speciesId].outputResourceId]
			return {
				key = "Collect",
				text = string.format("%s ready. Collect them at your Resource Collector.", if r then r.pluralName else "Resources"),
				targetKind = "Collector",
			}
		end
		return {
			key = "SellToMakeRoom",
			text = "Resource storage is full. Sell at the Resource Exchange, then collect.",
			targetKind = "Exchange",
			reason = "ResourceFull",
		}
	end

	-- 3) A hungry resident.
	local hungry = ProfileSchema.sortedIds(p, function(_, a)
		return a.location == "Habitat" and a.careState == "NeedsFeed"
	end)
	if #hungry > 0 then
		for _, id in hungry do
			local a = p.animals[id]
			local food = hasAcceptedFood(p, a.speciesId)
			if food then
				local sp = SpeciesConfig.ById[a.speciesId]
				return {
					key = "Feed",
					text = string.format("Feed your %s in %s (1 %s).", sp.displayName, Objective.penLabel(a.penId), FoodConfig.ById[food].displayName),
					targetKind = "Pen",
					targetId = a.penId,
				}
			end
		end
		-- No accepted food for any hungry resident: recover via garden or shop.
		local a = p.animals[hungry[1]]
		local sp = SpeciesConfig.ById[a.speciesId]
		local node, wait = gardenFor(p, a.speciesId, now)
		if foodSpace(p) <= 0 then
			return {
				key = "FoodStorageFull",
				text = string.format("Food storage is full but nothing %s eats. Feed other animals to free space.", sp.displayName),
				targetKind = "Pen",
				targetId = a.penId,
				reason = "FoodFull",
			}
		end
		if node and (wait or 0) <= 0 then
			return {
				key = "Harvest",
				text = string.format("Your %s needs %s. Harvest some at your garden.", sp.displayName, FoodConfig.ByGardenNode[node].displayName),
				targetKind = "Garden",
				targetId = node,
				reason = "NoFood",
			}
		end
		if coins >= FoodConfig.ById.feed_sack.shopPrice then
			return {
				key = "BuyFeed",
				text = string.format("No food for your %s. Buy a Feed Sack (%d Coins) at the Workshop, or wait %s for the garden.", sp.displayName, FoodConfig.ById.feed_sack.shopPrice, MathUtil.formatSeconds(wait or 0)),
				targetKind = "Workshop",
				reason = "NoFood",
			}
		end
		return {
			key = "WaitGarden",
			text = string.format("No food for your %s. The garden regrows in %s.", sp.displayName, MathUtil.formatSeconds(wait or 0)),
			targetKind = "Garden",
			targetId = node,
			reason = "NoFood",
		}
	end

	-- 4) Carried animal and a free pen.
	local carried = ProfileSchema.sortedIds(p, function(_, a)
		return a.location == "Backpack"
	end)
	local pen = penWithSpace(p)
	if #carried > 0 and pen then
		local sp = SpeciesConfig.ById[p.animals[carried[1]].speciesId]
		return {
			key = "Place",
			text = string.format("Place your %s in %s: open the pen manager, choose it, then Place.", sp.displayName, Objective.penLabel(pen)),
			targetKind = "Pen",
			targetId = pen,
		}
	end

	-- 5) Resources to sell (tutorial sale, or saving up for the motor).
	local units, value = sellableValue(p)
	if units > 0 and (not m.sold or (step == "BuyMotor2" and mCost and coins < mCost)) then
		return {
			key = "Sell",
			text = string.format("Sell %s at the Resource Exchange (%d Coins at listed prices).", plural(units, "resource", "resources"), value),
			targetKind = "Exchange",
		}
	end

	-- 6) Tutorial: Woolbleat after the upgrade.
	if step == "CaptureWoolbleat" then
		local wool = SpeciesConfig.ById.woolbleat
		if freeSlots(p) >= wool.packSlots then
			return {
				key = "CaptureWoolbleat",
				text = string.format("Catch a Woolbleat on %s with your new motor.", ZoneConfig.PocketById[wool.pocketId].displayName),
				targetKind = "Pocket",
				targetId = wool.pocketId,
			}
		end
		return captureObjective(p, ctx, "A Woolbleat needs 2 free slots. ")
	end

	-- 7) Something is producing: say what to do meanwhile.
	local producing = ProfileSchema.sortedIds(p, function(_, a)
		return a.location == "Habitat" and a.careState == "Producing"
	end)
	if #producing > 0 then
		local soonest, soonestAt = nil, math.huge
		for _, id in producing do
			local a = p.animals[id]
			if (a.readyAt or math.huge) < soonestAt then
				soonest, soonestAt = a, a.readyAt
			end
		end
		local sp = SpeciesConfig.ById[soonest.speciesId]
		local node, wait = gardenFor(p, soonest.speciesId, now)
		local meanwhile = if node and (wait or 0) <= 0 and foodSpace(p) > 0
			then " Meanwhile, harvest food at your garden for the next cycle."
			else (if freeSlots(p) > 0 then " Meanwhile, catch another animal." else "")
		return {
			key = "Producing",
			text = string.format("Your %s is producing (%s).%s", sp.displayName, MathUtil.formatSeconds(math.max(0, soonestAt - now)), meanwhile),
			targetKind = if node and (wait or 0) <= 0 and foodSpace(p) > 0 then "Garden" else "Collector",
			targetId = if node and (wait or 0) <= 0 and foodSpace(p) > 0 then node else nil,
		}
	end

	-- 8) Carried animals but every pen is full.
	if #carried > 0 and not pen then
		return {
			key = "PensFull",
			text = "All your pens are full. Collect and feed your residents, or take one back to make space.",
			targetKind = "Pen",
			targetId = PEN_IDS[1],
			reason = "PensFull",
		}
	end

	-- 9) Saving up for the motor with nothing running: catch more.
	if step == "BuyMotor2" and mCost and coins < mCost then
		return captureObjective(p, ctx, string.format("%d/%d Coins for Motor %d. ", coins, mCost, (p.upgrades.motor or 1) + 1))
	end

	-- 10) Default: go catch something feasible.
	return captureObjective(p, ctx, nil)
end

return Objective
