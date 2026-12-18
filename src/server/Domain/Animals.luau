--!strict
-- Animal record transitions. Every function mutates a draft profile and
-- returns (code, details). The TransactionService discards the draft unless
-- the code is Ok and the result validates, so a failed branch never leaks a
-- partial change.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local Stats = require(Shared.Stats)
local SanctuaryStats = require(Shared.SanctuaryStats)
local VariantConfig = require(Shared.Config.VariantConfig)
local Codes = require(Shared.Protocol).Codes
local Tutorial = require(script.Parent.Tutorial)

local Animals = {}

function Animals.freeSlots(p: any): number
	return Stats.derive(p.upgrades).capacity - ProfileSchema.backpackSlotsUsed(p)
end

-- Commits one confirmed capture: new owned record + journal + tutorial.
-- variantId is the wild entity's server-rolled cosmetic variant.
function Animals.commitCapture(p: any, speciesId: string, animalId: string, now: number, variantId: string?): (string, any)
	local s = SpeciesConfig.ById[speciesId]
	if not s then
		return Codes.BadRequest, nil
	end
	local vid = variantId or "normal"
	if not table.find(VariantConfig.allowedFor(s.regionId), vid) then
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
		variantId = vid,
		acquiredAt = now,
		location = "Backpack",
		careState = "NeedsFeed",
	}
	local j = p.journal[speciesId]
	local firstDiscovery = j == nil
	if not j then
		j = { firstDiscoveredAt = now, lifetimeCaptured = 0, variants = {} }
		p.journal[speciesId] = j
	end
	j.lifetimeCaptured += 1
	local vrec = j.variants[vid]
	local firstVariant = vrec == nil
	if not vrec then
		vrec = { discoveredAt = now, captured = 0 }
		j.variants[vid] = vrec
	end
	vrec.captured += 1
	Tutorial.mark(p, "captured")
	if speciesId == "woolbleat" then
		p.tutorial.milestones.capturedWoolbleat = true
		Tutorial.recompute(p)
	end
	return Codes.Ok, { animalId = animalId, speciesId = speciesId, variantId = vid, firstDiscovery = firstDiscovery, firstVariant = firstVariant and vid ~= "normal" }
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
	if #ProfileSchema.penOccupants(p, penId) >= SanctuaryStats.penCapacity(p, penId) then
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

-- Direct pen-to-pen transfer at the planning table (Phase 2). Same record,
-- same id, only NeedsFeed residents; never a Producing/Ready animal.
function Animals.move(p: any, animalId: string, sourcePenId: string, targetPenId: string): (string, any)
	if sourcePenId == targetPenId then
		return Codes.BadRequest, nil
	end
	local a = p.animals[animalId]
	if not a then
		return Codes.UnknownAnimal, nil
	end
	if a.location ~= "Habitat" or a.penId ~= sourcePenId then
		return Codes.WrongLocation, nil
	end
	if a.careState ~= "NeedsFeed" or a.pendingUnits ~= nil then
		return Codes.CareCycleActive, nil
	end
	if not SanctuaryStats.penUnlocked(p, targetPenId) then
		return Codes.PenLocked, nil
	end
	if #ProfileSchema.penOccupants(p, targetPenId) >= SanctuaryStats.penCapacity(p, targetPenId) then
		return Codes.PenFull, nil
	end
	a.penId = targetPenId
	return Codes.Ok, { animalId = animalId, fromPenId = sourcePenId, penId = targetPenId, speciesId = a.speciesId }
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
	return Codes.Ok, { animalId = animalId, speciesId = a.speciesId, variantId = a.variantId }
end

return Animals
