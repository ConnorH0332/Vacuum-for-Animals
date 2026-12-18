--!strict
-- Expedition Board claims (Phase 2). Claims happen only at the hub board;
-- progress is derived from the profile (never from the client) and the
-- claim flag + reward are written in one transaction.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Codes = require(Shared.Protocol).Codes

local Expedition = require(script.Parent.Parent.Domain.Expedition)

local ExpeditionService = {}
local deps: any

function ExpeditionService.Init(d)
	deps = d
end

-- args: { goalId }
function ExpeditionService.claim(player: Player, args: any)
	local near = deps.InteractionService.checkHub(player, "board")
	if near ~= Codes.Ok then
		return { success = false, code = near }
	end
	local res = deps.TransactionService.run(player, "claimExpedition", function(draft)
		return Expedition.claim(draft, args.goalId)
	end, { critical = true })
	if res.success then
		deps.AnalyticsService.count("expedition_claimed_" .. args.goalId)
		deps.AnalyticsService.count("coins_earned_claim", res.details.reward)
		deps.AnalyticsService.first(player, "first_expedition_claim_seconds")
	end
	return res
end

return ExpeditionService
