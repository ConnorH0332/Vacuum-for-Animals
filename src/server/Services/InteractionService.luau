--!strict
-- Resolves stations to authoritative world positions and validates range,
-- ownership and character state. A ProximityPrompt trigger is never treated
-- as authorization: every mutation re-checks here.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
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

-- Returns the caller's own plot or a NoPlot code.
function InteractionService.ownPlot(player: Player): (string?, string)
	local plotId = deps.PlotService.plotOf(player)
	if not plotId then
		return nil, Codes.NoPlot
	end
	return plotId, Codes.Ok
end

return InteractionService
