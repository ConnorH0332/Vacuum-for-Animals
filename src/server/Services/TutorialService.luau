--!strict
-- Tutorial guidance + player settings. Location visits are guidance-only
-- milestones (never a payout trigger); the bonus lives in the sale mutation.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MathUtil = require(Shared.MathUtil)
local Codes = require(Shared.Protocol).Codes

local Tutorial = require(script.Parent.Parent.Domain.Tutorial)

local TutorialService = {}
local deps: any

function TutorialService.Init(d)
	deps = d
end

function TutorialService.hide(player: Player, args: any)
	return deps.TransactionService.run(player, "hideTutorial", function(draft)
		draft.tutorial.guidanceHidden = args.hidden == true
		return Codes.Ok, { hidden = draft.tutorial.guidanceHidden }
	end)
end

-- args: { sfxVolume?, musicVolume?, reducedMotion?, showHints? }
function TutorialService.updateSettings(player: Player, args: any)
	return deps.TransactionService.run(player, "settings", function(draft)
		local st = draft.settings
		if args.sfxVolume ~= nil then
			if not MathUtil.isFiniteNumber(args.sfxVolume) then
				return Codes.BadRequest, nil
			end
			st.sfxVolume = math.clamp(args.sfxVolume, 0, 1)
		end
		if args.musicVolume ~= nil then
			if not MathUtil.isFiniteNumber(args.musicVolume) then
				return Codes.BadRequest, nil
			end
			st.musicVolume = math.clamp(args.musicVolume, 0, 1)
		end
		if args.reducedMotion ~= nil then
			st.reducedMotion = args.reducedMotion == true
		end
		if args.showHints ~= nil then
			st.showHints = args.showHints == true
		end
		return Codes.Ok, nil
	end)
end

-- Records that the client actually displayed the welcome (V11). Idempotent:
-- acknowledging again is a no-op success that changes nothing.
function TutorialService.ackWelcome(player: Player, _args: any)
	local s = deps.StateService.getReady(player)
	if s and s.profile.tutorial.welcomed then
		return { success = true, code = Codes.Ok, revision = s.revision }
	end
	return deps.TransactionService.run(player, "ackWelcome", function(draft)
		draft.tutorial.welcomed = true
		return Codes.Ok, nil
	end)
end

local function checkVisits(player: Player)
	local s = deps.StateService.getReady(player)
	if not s or s.frozen then
		return
	end
	local pos = deps.InteractionService.rootPosition(player)
	if not pos then
		return
	end
	local m = s.profile.tutorial.milestones
	local visit: string? = nil
	if not m.visitedMeadow and deps.ZoneService.inMeadow(pos) then
		visit = "visitedMeadow"
	elseif m.captured and not m.returnedHome and s.plotId and deps.ZoneService.plotFootprintAt(pos) == s.plotId then
		visit = "returnedHome"
	end
	if visit then
		local v = visit :: string
		deps.TransactionService.run(player, "visit", function(draft)
			if Tutorial.markVisit(draft, v) then
				return Codes.Ok, nil
			end
			return Codes.InvalidState, nil
		end)
	end
end

function TutorialService.Start()
	task.spawn(function()
		while true do
			task.wait(1)
			for player in deps.StateService.all() do
				local ok, err = pcall(checkVisits, player)
				if not ok then
					warn("[Tutorial] visit check:", err)
				end
			end
		end
	end)
end

return TutorialService
