--!strict
-- Resolves stations to authoritative world positions and validates range,
-- ownership and character state. A ProximityPrompt trigger is never treated
-- as authorization: every mutation re-checks here.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local RegionConfig = require(Shared.Config.RegionConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local Codes = require(Shared.Protocol).Codes

local InteractionService = {}
local deps: any

local RANGE = GameConfig.Interaction.StationRange + GameConfig.Interaction.RangeTolerance

function InteractionService.Init(d)
	deps = d
end

function InteractionService.rootPosition(player: Player): Vector3?
	local char = player.Character
	if not char then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not hrp or hum.Health <= 0 then
		return nil
	end
	return hrp.Position
end

local function flatDist(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

function InteractionService.hubStationPosition(station: string): Vector3?
	if station == "workshop" then
		return ZoneConfig.Hub.workshop.counter
	elseif station == "exchange" then
		return ZoneConfig.Hub.exchange.counter
	elseif station == "board" then
		return ZoneConfig.Hub.board.counter
	end
	return nil
end

function InteractionService.checkHub(player: Player, station: string): string
	local pos = InteractionService.rootPosition(player)
	local target = InteractionService.hubStationPosition(station)
	if not pos or not target then
		return Codes.TooFar
	end
	if flatDist(pos, target) > RANGE then
		return Codes.TooFar
	end
	return Codes.Ok
end

-- Pen management is allowed near the gate, the feeder, or inside the pen.
function InteractionService.checkPen(player: Player, plotId: string, penId: string): string
	local layout = (ZoneConfig.PlotLayout.Pens :: any)[penId]
	if not layout then
		return Codes.BadRequest
	end
	local pos = InteractionService.rootPosition(player)
	if not pos then
		return Codes.TooFar
	end
	local d = deps.PlotService
	local gate = d.worldPoint(plotId, layout.gate)
	local feeder = d.worldPoint(plotId, layout.feeder)
	local center = d.worldPoint(plotId, layout.center)
	if flatDist(pos, gate) <= RANGE or flatDist(pos, feeder) <= RANGE or flatDist(pos, center) <= ZoneConfig.PlotLayout.PenStationRadius then
		return Codes.Ok
	end
	return Codes.TooFar
end

function InteractionService.checkCollector(player: Player, plotId: string): string
	local pos = InteractionService.rootPosition(player)
	if not pos then
		return Codes.TooFar
	end
	local p = deps.PlotService.worldPoint(plotId, ZoneConfig.PlotLayout.Collector)
	return if flatDist(pos, p) <= RANGE then Codes.Ok else Codes.TooFar
end

function InteractionService.checkGarden(player: Player, plotId: string, nodeId: string): string
	local localPos = (ZoneConfig.PlotLayout.Garden :: any)[nodeId]
	if not localPos then
		return Codes.BadRequest
	end
	local pos = InteractionService.rootPosition(player)
	if not pos then
		return Codes.TooFar
	end
	local p = deps.PlotService.worldPoint(plotId, localPos)
	return if flatDist(pos, p) <= RANGE then Codes.Ok else Codes.TooFar
end

-- Phase 2 -----------------------------------------------------------------

local function near(player: Player, target: Vector3, range: number?, vertical: number?): string
	local pos = InteractionService.rootPosition(player)
	if not pos then
		return Codes.TooFar
	end
	if flatDist(pos, target) > (range or RANGE) then
		return Codes.TooFar
	end
	if vertical and math.abs(pos.Y - target.Y) > vertical then
		return Codes.TooFar
	end
	return Codes.Ok
end
InteractionService.near = near

-- Sanctuary planning table (own plot only; callers pass the owner's plot).
function InteractionService.checkPlanning(player: Player, plotId: string): string
	return near(player, deps.PlotService.worldPoint(plotId, ZoneConfig.PlotLayout.PlanningTable))
end

-- Garden overview: the garden board or any owned garden bed of the plot.
function InteractionService.checkGardenArea(player: Player, plotId: string): string
	if near(player, deps.PlotService.worldPoint(plotId, ZoneConfig.PlotLayout.GardenBoard)) == Codes.Ok then
		return Codes.Ok
	end
	for _, nodeId in FoodConfig.AllGardenNodeIds do
		local lp = (ZoneConfig.PlotLayout.Garden :: any)[nodeId]
		if lp and near(player, deps.PlotService.worldPoint(plotId, lp)) == Codes.Ok then
			return Codes.Ok
		end
	end
	return Codes.TooFar
end

-- Region gate panel (outside side of the gate).
function InteractionService.checkGate(player: Player, regionId: string): string
	local r = RegionConfig.ById[regionId]
	if not r or not r.gate then
		return Codes.BadRequest
	end
	local pos = InteractionService.rootPosition(player)
	if not pos then
		return Codes.TooFar
	end
	if flatDist(pos, r.gate.panel) <= RANGE + 4 or flatDist(pos, r.gate.position) <= RANGE + 6 then
		return Codes.Ok
	end
	return Codes.TooFar
end

function InteractionService.checkTrailStation(player: Player, stationId: string): string
	local st = RegionConfig.StationById[stationId]
	if not st then
		return Codes.BadRequest
	end
	return near(player, st.position, st.radius + GameConfig.Interaction.RangeTolerance, 12)
end

function InteractionService.checkWildNode(player: Player, nodeId: string): string
	local n = FoodConfig.WildNodeById[nodeId]
	if not n then
		return Codes.BadRequest
	end
	return near(player, n.position, FoodConfig.WildRange + GameConfig.Interaction.RangeTolerance, 10)
end

-- Returns the caller's own plot or a NoPlot code.
function InteractionService.ownPlot(player: Player): (string?, string)
	local plotId = deps.PlotService.plotOf(player)
	if not plotId then
		return nil, Codes.NoPlot
	end
	return plotId, Codes.Ok
end

return InteractionService
