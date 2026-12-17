--!strict
-- Animal record transitions. Every function mutates a draft profile and
-- returns (code, details). The TransactionService discards the draft unless
-- the code is Ok and the result validates, so a failed branch never leaks a
-- partial change.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local Stats = require(Shared.Stats)
local Codes = require(Shared.Protocol).Codes
local Tutorial = require(script.Parent.Tutorial)

local Animals = {}

function Animals.freeSlots(p: any): number
	return Stats.derive(p.upgrades).capacity - ProfileSchema.backpackSlotsUsed(p)
end

-- Commits one confirmed capture: new owned record + journal + tutorial.
function Animals.commitCapture(p: any, speciesId: string, animalId: string, now: number): (string, any)
	local s = SpeciesConfig.ById[speciesId]
	if not s then
		return Codes.BadRequest, nil
	end
	if p.animals[animalId] then
		return Codes.InvalidState, nil
	end
	if Animals.freeSlots(p) < s.packSlots then
		return Codes.NoCapacity, nil
	end
	p.animals[animalId] = {
		speciesId = speciesId,
		variantId = "normal",
		acquiredAt = now,
		location = "Backpack",
		careState = "NeedsFeed",
	}
	local j = p.journal[speciesId]
	local firstDiscovery = j == nil
	if not j then
		j = { firstDiscoveredAt = now, lifetimeCaptured = 0 }
		p.journal[speciesId] = j
	end
	j.lifetimeCaptured += 1
	Tutorial.mark(p, "captured")
	if speciesId == "woolbleat" then
		p.tutorial.milestones.capturedWoolbleat = true
		Tutorial.recompute(p)
	end
	return Codes.Ok, { animalId = animalId, speciesId = speciesId, firstDiscovery = firstDiscovery }
end

function Animals.place(p: any, animalId: string, penId: string): (string, any)
	local a = p.animals[animalId]
	if not a then
		return Codes.UnknownAnimal, nil
	end
	if a.location ~= "Backpack" then
		return Codes.WrongLocation, nil
	end
	if a.careState ~= "NeedsFeed" or a.pendingUnits ~= nil then
		return Codes.CareCycleActive, nil
	end
	local pen = p.pens[penId]
	if not pen then
		return Codes.BadRequest, nil
	end
	if not pen.unlocked then
		return Codes.PenLocked, nil
	end
	if #ProfileSchema.penOccupants(p, penId) >= GameConfig.Pens.OccupantCapacity then
		return Codes.PenFull, nil
	end
	a.location = "Habitat"
	a.penId = penId
	Tutorial.mark(p, "placed")
	return Codes.Ok, { animalId = animalId, penId = penId, speciesId = a.speciesId }
end

function Animals.takeBack(p: any, animalId: string, penId: string): (string, any)
	local a = p.animals[animalId]
	if not a then
		return Codes.UnknownAnimal, nil
	end
	if a.location ~= "Habitat" or a.penId ~= penId then
		return Codes.WrongLocation, nil
	end
	if a.careState ~= "NeedsFeed" or a.pendingUnits ~= nil then
		return Codes.CareCycleActive, nil
	end
	local s = SpeciesConfig.ById[a.speciesId]
	if Animals.freeSlots(p) < s.packSlots then
		return Codes.BackpackFull, nil
	end
	a.location = "Backpack"
	a.penId = nil
	return Codes.Ok, { animalId = animalId, speciesId = a.speciesId }
end

-- Removes a backpack record for release. Journal and lifetime counts stay.
function Animals.removeForRelease(p: any, animalId: string): (string, any)
	local a = p.animals[animalId]
	if not a then
		return Codes.UnknownAnimal, nil
	end
	if a.location ~= "Backpack" then
		return Codes.WrongLocation, nil
	end
	if a.careState ~= "NeedsFeed" or a.pendingUnits ~= nil then
		return Codes.CareCycleActive, nil
	end
	p.animals[animalId] = nil
	return Codes.Ok, { animalId = animalId, speciesId = a.speciesId }
end

return Animals
