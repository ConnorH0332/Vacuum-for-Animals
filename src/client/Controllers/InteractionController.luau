--!strict
-- Routes ProximityPrompts (tagged with a StationKind attribute) to panels or
-- requests. Range/ownership are re-checked on the server for every action.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Protocol = require(Shared.Protocol)
local FoodConfig = require(Shared.Config.FoodConfig)

local Net = require(script.Parent.Net)
local StateController = require(script.Parent.StateController)
local UIController = require(script.Parent.UIController)
local AudioController = require(script.Parent.AudioController)

local InteractionController = {}

local player = Players.LocalPlayer

local function onTriggered(pp: ProximityPrompt, who: Player)
	if who ~= player then
		return
	end
	local kind = pp:GetAttribute("StationKind")
	if not kind or not StateController.ready then
		return
	end
	if kind == "workshop" or kind == "exchange" then
		UIController.openStation(kind)
	elseif kind == "pen" then
		UIController.openStation("pen", { plotId = pp:GetAttribute("PlotId"), penId = pp:GetAttribute("PenId") })
	elseif kind == "collector" then
		UIController.openStation("collector", { plotId = pp:GetAttribute("PlotId") })
	elseif kind == "garden" then
		if pp:GetAttribute("PlotId") ~= StateController.myPlotId() then
			UIController.toast("This garden belongs to another sanctuary.", "error")
			return
		end
		local nodeId = pp:GetAttribute("NodeId")
		Net.request(Protocol.Actions.HarvestFood, { nodeId = nodeId }, function(res)
			if res.success then
				local d = res.details or {}
				local food = FoodConfig.ById[d.foodId or ""] or (FoodConfig.ByGardenNode :: any)[nodeId]
				local amount = d.amount or d.quantity or 0
				UIController.toast(string.format("+%d %s", amount, if food then food.displayName else "Food"), "success")
				AudioController.play("harvest")
			else
				UIController.toast(res.message or Protocol.message(res.code), "error")
				AudioController.play("error")
			end
		end)
	elseif kind == "expansion" then
		UIController.toast("New regions are coming in a future update!", "info")
	end
end

-- Other players' garden prompts are hidden locally (read-only plots).
local function refreshPromptVisibility()
	local world = workspace:FindFirstChild("World")
	local plots = world and world:FindFirstChild("Plots")
	if not plots then
		return
	end
	local mine = StateController.myPlotId()
	for _, plot in plots:GetChildren() do
		local garden = plot:FindFirstChild("Garden")
		if garden then
			for _, d in garden:GetDescendants() do
				if d:IsA("ProximityPrompt") then
					d.Enabled = plot.Name == mine
				end
			end
		end
		local col = plot:FindFirstChild("Collector")
		if col then
			for _, d in col:GetDescendants() do
				if d:IsA("ProximityPrompt") then
					d.Enabled = plot.Name == mine
				end
			end
		end
	end
end

function InteractionController.Start()
	ProximityPromptService.PromptTriggered:Connect(onTriggered)
	StateController.Changed:Connect(function(reason)
		if reason == "snapshot" or reason == "plots" then
			refreshPromptVisibility()
		end
	end)
	-- Suppress prompts while a modal is open.
	UIController.ModalChanged:Connect(function(open)
		ProximityPromptService.Enabled = not open
	end)
end

return InteractionController
