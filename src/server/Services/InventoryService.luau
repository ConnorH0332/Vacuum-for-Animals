--!strict
-- Server-authoritative animal transfers: place into pen, take back, release.
-- Weighted capacity is always recomputed from records, never from a client.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local Codes = require(Shared.Protocol).Codes
local SanctuaryStats = require(Shared.SanctuaryStats)

local Animals = require(script.Parent.Parent.Domain.Animals)

local InventoryService = {}
local deps: any

function InventoryService.Init(d)
	deps = d
end

local function fail(code: string)
	return { success = false, code = code }
end

-- args: { animalId, penId }
function InventoryService.place(player: Player, args: any)
	local plotId, code = deps.InteractionService.ownPlot(player)
	if not plotId then
		return fail(code)
	end
	local near = deps.InteractionService.checkPen(player, plotId, args.penId)
	if near ~= Codes.Ok then
		return fail(near)
	end
	local res = deps.TransactionService.run(player, "place", function(draft)
		return Animals.place(draft, args.animalId, args.penId)
	end, { critical = true })
	if res.success then
		deps.HabitatService.reconcile(player)
		deps.EquipmentService.refreshIndicators(player)
		deps.AnalyticsService.first(player, "first_deposit_seconds")
	end
	return res
end

-- args: { animalId, penId }
function InventoryService.takeBack(player: Player, args: any)
	local plotId, code = deps.InteractionService.ownPlot(player)
	if not plotId then
		return fail(code)
	end
	local near = deps.InteractionService.checkPen(player, plotId, args.penId)
	if near ~= Codes.Ok then
		return fail(near)
	end
	local res = deps.TransactionService.run(player, "takeBack", function(draft)
		return Animals.takeBack(draft, args.animalId, args.penId)
	end, { critical = true })
	if res.success then
		deps.HabitatService.reconcile(player)
		deps.EquipmentService.refreshIndicators(player)
	end
	return res
end

-- args: { animalId }. Must be standing in/near the species' home pocket.
-- Order: validate -> spawn wild entity -> commit record removal; if the
-- commit fails the spawned entity is destroyed (atomic from the outside).
function InventoryService.release(player: Player, args: any)
	local s = deps.StateService.getReady(player)
	if not s then
		return fail(Codes.NotReady)
	end
	local rec = s.profile.animals[args.animalId]
	if not rec then
		return fail(Codes.UnknownAnimal)
	end
	if rec.location ~= "Backpack" then
		return fail(Codes.WrongLocation)
	end
	if rec.careState ~= "NeedsFeed" then
		return fail(Codes.CareCycleActive)
	end
	local species = SpeciesConfig.ById[rec.speciesId]
	local pocket = ZoneConfig.PocketById[species.pocketId]
	local pos = deps.InteractionService.rootPosition(player)
	-- Home region only, and only if this player has it unlocked.
	if not pos or not deps.ZoneService.inRegion(pos, species.regionId) then
		return { success = false, code = Codes.ReleaseNotHere, details = { pocket = pocket.displayName, pocketId = pocket.id } }
	end
	if not SanctuaryStats.regionUnlocked(s.profile, species.regionId) then
		return { success = false, code = Codes.RegionLocked, details = { regionId = species.regionId } }
	end
	local pad = GameConfig.Interaction.ReleaseNearPocketPadding
	if not ZoneConfig.inBox(pos, pocket.center, pocket.size + Vector3.new(pad * 2, 0, pad * 2)) then
		return { success = false, code = Codes.ReleaseNotHere, details = { pocket = pocket.displayName } }
	end
	-- Spawn near the player but clamped inside the pocket.
	local near = Vector3.new(
		math.clamp(pos.X, pocket.center.X - pocket.size.X / 2 + 3, pocket.center.X + pocket.size.X / 2 - 3),
		pos.Y,
		math.clamp(pos.Z, pocket.center.Z - pocket.size.Z / 2 + 3, pocket.center.Z + pocket.size.Z / 2 - 3)
	)
	local entity, why = deps.WildlifeService.spawnReleased(rec.speciesId, pocket.id, near, rec.variantId)
	if not entity then
		local r = fail(why or Codes.NoSafeSpot)
		r.details = { pocket = pocket.displayName, pocketId = pocket.id }
		return r
	end
	local res = deps.TransactionService.run(player, "release", function(draft)
		return Animals.removeForRelease(draft, args.animalId)
	end, { critical = true })
	if not res.success then
		deps.WildlifeService.destroyEntity(entity)
		return res
	end
	deps.EquipmentService.refreshIndicators(player)
	deps.AnalyticsService.count("release_" .. rec.speciesId)
	return res
end

return InventoryService
