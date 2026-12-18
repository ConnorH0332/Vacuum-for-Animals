--!strict
-- Serializes every profile mutation for a player.
--
-- run() deep-copies the profile into a draft, calls a NON-YIELDING mutation
-- function, validates every invariant on the draft and only then swaps it in.
-- Because the mutation never yields, two requests cannot interleave and read
-- the same pre-mutation state. Any error or failed validation discards the
-- draft, so nothing is ever partially applied.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local ProfileSchema = require(Shared.ProfileSchema)
local Protocol = require(Shared.Protocol)
local Codes = Protocol.Codes

local TransactionService = {}
local deps: any

function TransactionService.Init(d)
	deps = d
end

export type Result = {
	success: boolean,
	code: string,
	revision: number?,
	details: any?,
	message: string?,
}

local function fail(code: string, details: any?, revision: number?): Result
	return { success = false, code = code, details = details, revision = revision, message = Protocol.message(code) }
end

-- fn(draft, now) -> (code, details). Must not yield.
-- opts.critical: request a near-term checkpoint save (captures, purchases...)
function TransactionService.run(player: Player, label: string, fn: (any, number) -> (string, any), opts: { critical: boolean? }?): Result
	local s = deps.StateService.get(player)
	if not s or not s.ready or not s.profile then
		return fail(Codes.NotReady)
	end
	return TransactionService.runSession(s, label, fn, opts)
end

-- Same as run() for an explicit session (used by run() and by Studio tests).
function TransactionService.runSession(s: any, label: string, fn: (any, number) -> (string, any), opts: { critical: boolean? }?): Result
	if not s.ready or not s.profile then
		return fail(Codes.NotReady)
	end
	if not deps.StateService.canMutate(s) then
		deps.AnalyticsService.denied(s, label, Codes.Frozen)
		return fail(Codes.Frozen, nil, s.revision)
	end
	local now = os.time()
	local draft = ProfileSchema.deepCopy(s.profile)
	ProfileSchema.reconcileCare(draft, now)

	local co = coroutine.create(fn)
	local okResume, code, details = coroutine.resume(co, draft, now)
	if not okResume then
		warn(string.format("[Transaction:%s] error: %s", label, tostring(code)))
		deps.AnalyticsService.count("tx_error_" .. label)
		return fail(Codes.InternalError, nil, s.revision)
	end
	if coroutine.status(co) ~= "dead" then
		-- The mutation yielded: refuse to commit anything from it.
		warn(string.format("[Transaction:%s] mutation yielded; discarded", label))
		return fail(Codes.InternalError, nil, s.revision)
	end
	if code ~= Codes.Ok then
		deps.AnalyticsService.denied(s, label, tostring(code))
		return fail(code, details, s.revision)
	end
	local valid, err = ProfileSchema.validate(draft)
	if not valid then
		warn(string.format("[Transaction:%s] invariant violation, discarded: %s", label, tostring(err)))
		deps.AnalyticsService.count("tx_invalid_" .. label)
		return fail(Codes.InternalError, nil, s.revision)
	end
	-- Re-check the lease right before committing (V02).
	if not deps.StateService.canMutate(s) then
		return fail(Codes.Frozen, nil, s.revision)
	end
	-- Commit.
	local prevStep = s.profile.tutorial and s.profile.tutorial.step
	s.profile = draft
	s.revision += 1
	s.dirty = true
	if opts and opts.critical then
		s.critical = true
		s.criticalRevision = s.revision
	end
	if draft.tutorial and draft.tutorial.step ~= prevStep then
		deps.AnalyticsService.tutorialTransition(s, prevStep, draft.tutorial.step)
	end
	deps.StateService.sendDelta(s, label)
	return { success = true, code = Codes.Ok, revision = s.revision, details = details }
end

-- Read-only access for validation outside a mutation (never mutate this!).
function TransactionService.peek(player: Player): any?
	local s = deps.StateService.getReady(player)
	return s and s.profile
end

return TransactionService
