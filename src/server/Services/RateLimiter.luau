--!strict
-- Per-player token buckets, one per category. Server-enforced; UI debounce is
-- only cosmetic.

local GameConfig = require(game:GetService("ReplicatedStorage").Shared.Config.GameConfig)

local RateLimiter = {}

type Bucket = { tokens: number, last: number }
local buckets: { [Player]: { [string]: Bucket } } = {}
local anomalies: { [Player]: number } = {}

function RateLimiter.allow(player: Player, category: string): boolean
	local cfg = (GameConfig.RateLimits :: any)[category]
	if not cfg then
		return false
	end
	local byCat = buckets[player]
	if not byCat then
		byCat = {}
		buckets[player] = byCat
	end
	local now = os.clock()
	local b = byCat[category]
	if not b then
		b = { tokens = cfg.burst, last = now }
		byCat[category] = b
	end
	b.tokens = math.min(cfg.burst, b.tokens + (now - b.last) * cfg.rate)
	b.last = now
	if b.tokens >= 1 then
		b.tokens -= 1
		return true
	end
	RateLimiter.noteAnomaly(player)
	return false
end

-- Counts malformed / throttled requests for diagnostics. Never bans.
function RateLimiter.noteAnomaly(player: Player)
	anomalies[player] = (anomalies[player] or 0) + 1
end

function RateLimiter.anomalyCount(player: Player): number
	return anomalies[player] or 0
end

function RateLimiter.clear(player: Player)
	buckets[player] = nil
	anomalies[player] = nil
end

return RateLimiter
