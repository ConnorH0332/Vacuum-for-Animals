--!strict
-- Feed / collect flows. One transaction path for collection whether it comes
-- from the pen manager (one animal) or the plot collector (all ready cycles).

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Codes = require(Shared.Protocol).Codes

local Care = require(script.Parent.Parent.Domain.Care)

local ProductionService = {}
local deps: any

function ProductionService.Init(d)
	deps = d
end

local function fail(code: string)
	return { success = false, code = code }
end

local function ownPen(player: Player, penId: any): (string?, any)
	local plotId, code = deps.InteractionService.ownPlot(player)
	if not plotId then
		return nil, fail(code)
	end
	local near = deps.InteractionService.checkPen(player, plotId, penId)
	if near ~= Codes.Ok then
		return nil, fail(near)
	end
	return plotId, nil
end

-- args: { animalId, penId, foodId? }
function ProductionService.feed(player: Player, args: any)
	local plotId, err = ownPen(player, args.penId)
	if not plotId then
		return err
	end
	local res = deps.TransactionService.run(player, "feed", function(draft, now)
		return Care.feed(draft, args.animalId, args.penId, args.foodId, now)
	end)
	if res.success then
		deps.HabitatService.reconcile(player)
		deps.AnalyticsService.first(player, "first_feed_seconds")
		deps.AnalyticsService.count("food_used_" .. tostring(res.details.foodId))
	end
	return res
end

-- args: { penId }
function ProductionService.feedAll(player: Player, args: any)
	local plotId, err = ownPen(player, args.penId)
	if not plotId then
		return err
	end
	local res = deps.TransactionService.run(player, "feedAll", function(draft, now)
		return Care.feedAll(draft, args.penId, now)
	end)
	if res.success then
		deps.HabitatService.reconcile(player)
		deps.AnalyticsService.first(player, "first_feed_seconds")
	end
	return res
end

-- args: { animalId, penId }
function ProductionService.collect(player: Player, args: any)
	local plotId, err = ownPen(player, args.penId)
	if not plotId then
		return err
	end
	local res = deps.TransactionService.run(player, "collect", function(draft, now)
		return Care.collect(draft, args.animalId, args.penId, now)
	end)
	if res.success then
		deps.HabitatService.reconcile(player)
	end
	return res
end

function ProductionService.collectAll(player: Player, _args: any)
	local plotId, code = deps.InteractionService.ownPlot(player)
	if not plotId then
		return fail(code)
	end
	local near = deps.InteractionService.checkCollector(player, plotId)
	if near ~= Codes.Ok then
		return fail(near)
	end
	local res = deps.TransactionService.run(player, "collectAll", function(draft, now)
		return Care.collectAll(draft, now)
	end)
	if res.success then
		deps.HabitatService.reconcile(player)
	end
	return res
end

return ProductionService
