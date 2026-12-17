--!strict
-- Resource Exchange: server-quoted sales at the hub counter only.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Codes = require(Shared.Protocol).Codes

local Economy = require(script.Parent.Parent.Domain.Economy)

local EconomyService = {}
local deps: any

function EconomyService.Init(d)
	deps = d
end

local function afterSale(player: Player, res: any)
	if res.success then
		deps.AnalyticsService.count("coins_from_sales", res.details.earned)
		if res.details.bonus > 0 then
			deps.AnalyticsService.count("tutorial_bonus_granted")
		end
		deps.AnalyticsService.first(player, "first_sale_seconds")
	end
	return res
end

-- args: { lines = { { resourceId, quantity } } }
function EconomyService.sellSelected(player: Player, args: any)
	local near = deps.InteractionService.checkHub(player, "exchange")
	if near ~= Codes.Ok then
		return { success = false, code = near }
	end
	return afterSale(player, deps.TransactionService.run(player, "sellSelected", function(draft)
		return Economy.sellSelected(draft, args.lines)
	end, { critical = true }))
end

function EconomyService.sellAll(player: Player, _args: any)
	local near = deps.InteractionService.checkHub(player, "exchange")
	if near ~= Codes.Ok then
		return { success = false, code = near }
	end
	return afterSale(player, deps.TransactionService.run(player, "sellAll", function(draft)
		return Economy.sellAll(draft)
	end, { critical = true }))
end

return EconomyService
