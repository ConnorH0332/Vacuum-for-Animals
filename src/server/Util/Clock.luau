--!strict
-- Single wall-clock source for leases, saves and session safety checks.
-- Tests never override it globally (that would affect live sessions); they
-- pass their own clock to isolated stores and fake sessions instead.

local Clock = {}

function Clock.now(): number
	return os.time()
end

return Clock
