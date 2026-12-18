--!strict
-- Upgrade Workshop: sequential level purchases and the Feed Sack supply shelf.
-- Suction is stopped before gear changes; replays are harmless because the
-- request names the exact next level.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Codes = require(Shared.Protocol).Codes

local Economy = require(script.Parent.Parent.Domain.Economy)

local UpgradeService = {}
local deps: any

function UpgradeService.Init(d)
	deps = d
end

-- args: { trackId, toLevel }
function UpgradeService.purchaseUpgrade(player: Player, args: any)
	local near = deps.InteractionService.checkHub(player, "workshop")
	if near ~= Codes.Ok then
		return { success = false, code = near }
	end
	deps.VacuumService.cancel(player, "Shop")
	local res = deps.TransactionService.run(player, "upgrade", function(draft)
		return Economy.purchaseUpgrade(draft, args.trackId, args.toLevel)
	end, { critical = true })
	if res.success then
		deps.EquipmentService.onProfileChanged(player)
		deps.AnalyticsService.count("upgrade_" .. args.trackId .. "_" .. args.toLevel)
		if args.trackId == "motor" then
			deps.AnalyticsService.first(player, "first_upgrade_seconds")
		end
	end
	return res
end

-- args: { quantity } in {1, 5, 10}
function UpgradeService.purchaseFood(player: Player, args: any)
	local near = deps.InteractionService.checkHub(player, "workshop")
	if near ~= Codes.Ok then
		return { success = false, code = near }
	end
	local res = deps.TransactionService.run(player, "purchaseFood", function(draft)
		return Economy.purchaseFood(draft, args.quantity)
	end, { critical = true })
	if res.success then
		deps.AnalyticsService.count("coins_spent_food", res.details.cost)
	end
	return res
end

return UpgradeService
