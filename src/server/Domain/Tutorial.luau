--!strict
-- Tutorial progress derived from verified milestones.
-- Policy (persisted): skipping only hides guidance. The valid first-play
-- sequence is still tracked and the one-time bonus is granted once, inside the
-- qualifying sale mutation.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local TutorialConfig = require(Shared.Config.TutorialConfig)

local Tutorial = {}

-- Records a milestone only if every earlier milestone in the bonus sequence is
-- already set, which enforces "capture -> place -> feed -> collect" ordering.
function Tutorial.mark(p: any, milestone: string)
	local m = p.tutorial.milestones
	if m[milestone] then
		return
	end
	local seq = TutorialConfig.BonusSequence
	local idx = table.find(seq, milestone)
	if idx then
		for i = 1, idx - 1 do
			if not m[seq[i]] then
				return
			end
		end
	end
	m[milestone] = true
	Tutorial.recompute(p)
end

-- Location visits are guidance only (never a payout trigger).
function Tutorial.markVisit(p: any, visit: string)
	if p.tutorial.milestones[visit] then
		return false
	end
	p.tutorial.milestones[visit] = true
	Tutorial.recompute(p)
	return true
end

function Tutorial.bonusEligible(p: any): boolean
	if p.tutorial.bonusClaimed then
		return false
	end
	for _, key in TutorialConfig.BonusSequence do
		if not p.tutorial.milestones[key] then
			return false
		end
	end
	return true
end

-- Step = first step whose completion condition is not yet satisfied.
function Tutorial.recompute(p: any)
	local m = p.tutorial.milestones
	local captured = m.captured == true
	local done = {
		VisitMeadow = m.visitedMeadow == true or captured,
		CaptureCottonbun = captured,
		ReturnToPlot = m.returnedHome == true or m.placed == true,
		PlaceAnimal = m.placed == true,
		FeedAnimal = m.fed == true,
		CollectResource = m.collected == true,
		SellResource = m.sold == true or p.tutorial.bonusClaimed,
		BuyMotor2 = (p.upgrades.motor or 1) >= 2,
		CaptureWoolbleat = m.capturedWoolbleat == true,
	}
	for _, step in TutorialConfig.Steps do
		if step.id == "Done" or not (done :: any)[step.id] then
			p.tutorial.step = step.id
			return
		end
	end
end

return Tutorial
