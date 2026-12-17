--!strict
-- Garden nodes: authoritative harvest (owner only, range, cooldown, capacity)
-- and the grown / regrowing projection via attributes on the node models.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local FoodConfig = require(Shared.Config.FoodConfig)
local Codes = require(Shared.Protocol).Codes

local Care = require(script.Parent.Parent.Domain.Care)

local GardenService = {}
local deps: any

function GardenService.Init(d)
	deps = d
end

local function nodeModel(plotId: string, nodeId: string): Instance?
	local plot = deps.PlotService.model(plotId)
	local garden = plot and plot:FindFirstChild("Garden")
	return garden and garden:FindFirstChild(nodeId)
end

-- Publishes each node's next-ready time so every client renders regrowth.
function GardenService.refresh(player: Player)
	local s = deps.StateService.getReady(player)
	if not s or not s.plotId then
		return
	end
	for _, nodeId in FoodConfig.GardenNodeIds do
		local m = nodeModel(s.plotId, nodeId)
		if m then
			m:SetAttribute("NextReadyAt", s.profile.garden[nodeId] or 0)
		end
	end
end

function GardenService.resetPlot(plotId: string)
	for _, nodeId in FoodConfig.GardenNodeIds do
		local m = nodeModel(plotId, nodeId)
		if m then
			m:SetAttribute("NextReadyAt", 0)
		end
	end
end

-- args: { nodeId }
function GardenService.harvest(player: Player, args: any)
	local plotId, code = deps.InteractionService.ownPlot(player)
	if not plotId then
		return { success = false, code = code }
	end
	local near = deps.InteractionService.checkGarden(player, plotId, args.nodeId)
	if near ~= Codes.Ok then
		return { success = false, code = near }
	end
	local res = deps.TransactionService.run(player, "harvest", function(draft, now)
		return Care.harvest(draft, args.nodeId, now)
	end)
	if res.success then
		GardenService.refresh(player)
		deps.AnalyticsService.count("food_harvested_" .. res.details.foodId, res.details.amount)
	end
	return res
end

return GardenService
