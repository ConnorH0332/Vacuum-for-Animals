--!strict
-- Sales and purchases. Prices come only from config. The whole transaction is
-- computed before anything is mutated; the first-cycle tutorial bonus is
-- applied inside the same mutation as the qualifying sale.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local ResourceConfig = require(Shared.Config.ResourceConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local UpgradeConfig = require(Shared.Config.UpgradeConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local SanctuaryStats = require(Shared.SanctuaryStats)
local MathUtil = require(Shared.MathUtil)
local Codes = require(Shared.Protocol).Codes
local Tutorial = require(script.Parent.Tutorial)

local Economy = {}

local function applySale(p: any, sold: { [string]: number }): (string, any)
	local earned = 0
	local units = 0
	for resId, qty in sold do
		earned += qty * ResourceConfig.ById[resId].unitPrice
		units += qty
	end
	if units == 0 then
		return Codes.NothingToSell, nil
	end
	local bonus = 0
	if Tutorial.bonusEligible(p) then
		bonus = GameConfig.Tutorial.BonusCoins
	end
	if earned + bonus > GameConfig.Wallet.CoinCap - p.coins then
		return Codes.CoinCap, nil
	end
	for resId, qty in sold do
		p.resources[resId] -= qty
	end
	p.coins += earned + bonus
	if bonus > 0 then
		p.tutorial.bonusClaimed = true
	end
	p.tutorial.milestones.sold = true
	Tutorial.recompute(p)
	return Codes.Ok, { sold = sold, earned = earned, bonus = bonus, coins = p.coins }
end

-- lines: array of { resourceId, quantity } validated by the router schema.
function Economy.sellSelected(p: any, lines: { any }): (string, any)
	local sold: { [string]: number } = {}
	for _, line in lines do
		local resId, qty = line.resourceId, line.quantity
		if not ResourceConfig.ById[resId] or not MathUtil.isSafeInteger(qty) or qty <= 0 then
			return Codes.BadRequest, nil
		end
		sold[resId] = (sold[resId] or 0) + qty
	end
	for resId, qty in sold do
		if (p.resources[resId] or 0) < qty then
			return Codes.InsufficientResources, { resourceId = resId }
		end
	end
	return applySale(p, sold)
end

function Economy.sellAll(p: any): (string, any)
	local sold: { [string]: number } = {}
	for _, r in ResourceConfig.List do
		local n = p.resources[r.id] or 0
		if n > 0 then
			sold[r.id] = n
		end
	end
	return applySale(p, sold)
end

function Economy.quoteUpgrade(p: any, trackId: string): (string, any)
	local track = UpgradeConfig.ById[trackId]
	if not track then
		return Codes.BadRequest, nil
	end
	local cur = p.upgrades[trackId]
	if cur >= #track.levels then
		return Codes.MaxLevel, nil
	end
	local nextLv = track.levels[cur + 1]
	if nextLv.requiresMotor and p.upgrades.motor < nextLv.requiresMotor then
		return Codes.RequiresMotor, { requiresMotor = nextLv.requiresMotor }
	end
	if nextLv.requiresRegion and not SanctuaryStats.regionUnlocked(p, nextLv.requiresRegion) then
		return Codes.RegionRequirement, { regionId = nextLv.requiresRegion }
	end
	if p.coins < nextLv.cost then
		return Codes.InsufficientCoins, { cost = nextLv.cost }
	end
	return Codes.Ok, { cost = nextLv.cost, toLevel = cur + 1 }
end

-- toLevel must be exactly current + 1, which makes replays harmless.
function Economy.purchaseUpgrade(p: any, trackId: string, toLevel: number): (string, any)
	local track = UpgradeConfig.ById[trackId]
	if not track then
		return Codes.BadRequest, nil
	end
	local cur = p.upgrades[trackId]
	if toLevel ~= cur + 1 then
		return if toLevel <= cur then Codes.LevelMismatch else Codes.BadRequest, { level = cur }
	end
	local code, q = Economy.quoteUpgrade(p, trackId)
	if code ~= Codes.Ok then
		return code, q
	end
	p.coins -= q.cost
	p.upgrades[trackId] = toLevel
	Tutorial.recompute(p)
	return Codes.Ok, { trackId = trackId, level = toLevel, cost = q.cost, coins = p.coins }
end

function Economy.purchaseFood(p: any, quantity: number): (string, any)
	if not table.find(FoodConfig.FeedSackQuantities, quantity) then
		return Codes.BadRequest, nil
	end
	local price = FoodConfig.ById.feed_sack.shopPrice :: number
	local cost = price * quantity
	if p.coins < cost then
		return Codes.InsufficientCoins, { cost = cost }
	end
	if quantity > SanctuaryStats.freeFood(p) then
		return Codes.FoodFull, nil
	end
	p.coins -= cost
	p.food.feed_sack = (p.food.feed_sack or 0) + quantity
	return Codes.Ok, { quantity = quantity, cost = cost, coins = p.coins }
end

return Economy
