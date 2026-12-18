--!strict
-- Trail stations (Phase 2): discovery on a physical visit and free travel
-- between discovered stations with a server-held 5 s cooldown. Only the
-- caller's own character moves; no currency, no region bypass, no profile
-- change other than the first-visit flag.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local RegionConfig = require(Shared.Config.RegionConfig)
local SanctuaryStats = require(Shared.SanctuaryStats)
local Codes = require(Shared.Protocol).Codes

local Progression = require(script.Parent.Parent.Domain.Progression)

local TrailTravelService = {}
local deps: any
local lastTravel: { [Player]: number } = {}

function TrailTravelService.Init(d)
	deps = d
end

function TrailTravelService.discover(player: Player, stationId: string)
	local res = deps.TransactionService.run(player, "visitStation", function(draft)
		return Progression.visitStation(draft, stationId)
	end)
	if res.success then
		local st = RegionConfig.StationById[stationId]
		deps.AnalyticsService.count("station_discovered_" .. stationId)
		deps.StateService.notice(player, "toast", string.format("Trail station discovered: %s. You can travel here from any discovered station.", st.displayName))
	end
	return res
end

-- args: { stationId }. Explicit request path (automatic detection is the
-- normal route); the caller must physically stand at the station.
function TrailTravelService.visit(player: Player, args: any)
	local c = deps.InteractionService.checkTrailStation(player, args.stationId)
	if c ~= Codes.Ok then
		return { success = false, code = c }
	end
	return TrailTravelService.discover(player, args.stationId)
end

-- Station the player is standing at (verified), or nil.
function TrailTravelService.sourceFor(player: Player): string?
	for _, st in RegionConfig.Stations do
		if deps.InteractionService.checkTrailStation(player, st.id) == Codes.Ok then
			return st.id
		end
	end
	return nil
end

-- args: { destinationId }
function TrailTravelService.travel(player: Player, args: any)
	local s = deps.StateService.getReady(player)
	if not s then
		return { success = false, code = Codes.NotReady }
	end
	if not deps.StateService.canMutate(s) then
		return { success = false, code = Codes.Frozen }
	end
	local dest = RegionConfig.StationById[args.destinationId]
	if not dest then
		return { success = false, code = Codes.BadRequest }
	end
	local source = TrailTravelService.sourceFor(player)
	if not source then
		deps.AnalyticsService.count("travel_denied_not_at_station")
		return { success = false, code = Codes.TooFar }
	end
	if source == dest.id then
		return { success = false, code = Codes.SameStation }
	end
	local p = s.profile
	if p.trailStations[source] ~= true then
		return { success = false, code = Codes.StationUndiscovered, details = { stationId = source } }
	end
	if not SanctuaryStats.regionUnlocked(p, dest.regionId) then
		deps.AnalyticsService.count("travel_denied_locked")
		return { success = false, code = Codes.RegionLocked, details = { regionId = dest.regionId } }
	end
	if p.trailStations[dest.id] ~= true then
		deps.AnalyticsService.count("travel_denied_undiscovered")
		return { success = false, code = Codes.StationUndiscovered, details = { stationId = dest.id } }
	end
	local now = os.clock()
	local last = lastTravel[player] or -math.huge
	local wait = RegionConfig.Travel.CooldownSeconds - (now - last)
	if wait > 0 then
		return { success = false, code = Codes.TravelCooldown, details = { wait = math.ceil(wait) } }
	end
	-- Validated: cancel suction/reservations, then move this character only.
	local char = player.Character
	deps.VacuumService.cancel(player, "Travel")
	if player.Character ~= char then
		return { success = false, code = Codes.InvalidState }
	end
	s.openStation = nil
	local ok = deps.RegionService.moveCharacter(player, dest.arrive - Vector3.new(0, 3, 0), dest.position + (dest.position - dest.arrive))
	if not ok then
		return { success = false, code = Codes.InvalidState }
	end
	lastTravel[player] = now
	deps.AnalyticsService.count("travel_" .. source .. "_to_" .. dest.id)
	deps.StateService.notice(player, "travel", dest.displayName, { stationId = dest.id })
	return { success = true, code = Codes.Ok, details = { from = source, stationId = dest.id, cooldown = RegionConfig.Travel.CooldownSeconds } }
end

function TrailTravelService.Start()
	game:GetService("Players").PlayerRemoving:Connect(function(player)
		lastTravel[player] = nil
	end)
end

return TrailTravelService
