--!strict
-- Session-only plot tenancy (never persisted). UserId <-> plot mapping with
-- no double assignment; signs show the platform display name only.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local ZoneConfig = require(Shared.Config.ZoneConfig)

local PlotService = {}
local deps: any

local ownerByPlot: { [string]: number } = {}
local plotByUser: { [number]: string } = {}
local nameByPlot: { [string]: string } = {}

function PlotService.Init(d)
	deps = d
end

local function plotModel(plotId: string): Instance?
	local world = workspace:FindFirstChild("World")
	local plots = world and world:FindFirstChild("Plots")
	return plots and plots:FindFirstChild(plotId)
end

local function setSign(plotId: string, text: string, owned: boolean)
	local model = plotModel(plotId)
	if not model then
		return
	end
	model:SetAttribute("OwnerUserId", if owned then ownerByPlot[plotId] else 0)
	model:SetAttribute("OwnerName", if owned then text else "")
	for _, d in model:GetDescendants() do
		if d:IsA("TextLabel") and d.Name == "OwnerLabel" then
			d.Text = if owned then text .. "'s Sanctuary" else "Available Sanctuary"
		elseif d:IsA("TextLabel") and d.Name == "StatusLabel" then
			d.Text = if owned then "Private" else "Open"
		end
	end
end

-- Not yielding: check-and-set is atomic within the Luau scheduler.
function PlotService.assign(player: Player): string?
	local existing = plotByUser[player.UserId]
	if existing then
		return existing
	end
	for _, def in ZoneConfig.Plots do
		if ownerByPlot[def.id] == nil and plotModel(def.id) ~= nil then
			ownerByPlot[def.id] = player.UserId
			plotByUser[player.UserId] = def.id
			nameByPlot[def.id] = player.DisplayName
			setSign(def.id, player.DisplayName, true)
			return def.id
		end
	end
	return nil
end

function PlotService.release(player: Player)
	local plotId = plotByUser[player.UserId]
	if not plotId then
		return
	end
	plotByUser[player.UserId] = nil
	ownerByPlot[plotId] = nil
	nameByPlot[plotId] = nil
	setSign(plotId, "", false)
end

function PlotService.plotOf(player: Player): string?
	return plotByUser[player.UserId]
end

function PlotService.ownerOf(plotId: string): number?
	return ownerByPlot[plotId]
end

function PlotService.def(plotId: string): ZoneConfig.PlotDef?
	for _, d in ZoneConfig.Plots do
		if d.id == plotId then
			return d
		end
	end
	return nil
end

function PlotService.worldPoint(plotId: string, localPos: Vector3): Vector3
	local d = PlotService.def(plotId)
	assert(d, "unknown plot")
	return ZoneConfig.plotToWorld(d, localPos)
end

function PlotService.respawnCFrame(plotId: string): CFrame
	local d = PlotService.def(plotId)
	assert(d, "unknown plot")
	local pos = ZoneConfig.plotToWorld(d, ZoneConfig.PlotLayout.RespawnAnchor)
	local center = ZoneConfig.plotToWorld(d, Vector3.zero)
	return CFrame.lookAt(pos, Vector3.new(center.X, pos.Y, center.Z))
end

function PlotService.publicOwners(): { [string]: { userId: number, name: string } }
	local out = {}
	for plotId, uid in ownerByPlot do
		out[plotId] = { userId = uid, name = nameByPlot[plotId] or "" }
	end
	return out
end

function PlotService.model(plotId: string): Instance?
	return plotModel(plotId)
end

function PlotService.Start()
	for _, def in ZoneConfig.Plots do
		setSign(def.id, "", false)
	end
	Players.PlayerRemoving:Connect(function() end)
end

return PlotService
