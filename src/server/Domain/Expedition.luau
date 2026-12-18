--!strict
-- Expedition claims (Phase 2): one known goal id, eligibility re-derived from
-- the draft, claim flag and coin reward written in the same transaction.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local ExpeditionConfig = require(Shared.Config.ExpeditionConfig)
local ExpeditionRules = require(Shared.ExpeditionRules)
local Codes = require(Shared.Protocol).Codes

local Expedition = {}

function Expedition.claim(p: any, goalId: string): (string, any)
	local g = ExpeditionConfig.ById[goalId]
	if not g then
		return Codes.BadRequest, nil
	end
	local pr = ExpeditionRules.progress(p, goalId)
	if not pr then
		return Codes.BadRequest, nil
	end
	if pr.claimed then
		return Codes.GoalClaimed, { goalId = goalId }
	end
	if not pr.eligible then
		return Codes.GoalNotReady, { goalId = goalId, current = pr.current, target = pr.target }
	end
	if g.reward > GameConfig.Wallet.CoinCap - p.coins then
		return Codes.CoinCap, { goalId = goalId }
	end
	p.expedition.claimed[goalId] = true
	p.coins += g.reward
	return Codes.Ok, { goalId = goalId, reward = g.reward, coins = p.coins }
end

return Expedition
