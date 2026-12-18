--!strict
-- Collection Journal and Settings panels.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local ResourceConfig = require(Shared.Config.ResourceConfig)
local UpgradeConfig = require(Shared.Config.UpgradeConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local Protocol = require(Shared.Protocol)

local Kit = require(script.Parent.Kit)
local Col = Kit.Theme.Colors

local M = {}

function M.journal(deps: any)
	local UI, State = deps.UIController, deps.StateController
	local panel = Kit.panel(UI.modalLayer, "Journal", "Collection Journal", UDim2.new(0.74, 0, 0.78, 0))
	local api: any = {}
	local grid = Kit.scroll(panel.body)
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(0.5, -8, 0, 150)
	layout.CellPadding = UDim2.fromOffset(8, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	local function ZoneLabel(pocketId: string): string
		local pk = ZoneConfig.PocketById[pocketId]
		return pk and pk.displayName or pocketId
	end
	local summary = Kit.text(panel.footer, "", { Size = UDim2.fromScale(1, 1), Font = Kit.Theme.Font, TextSize = 18 })

	function api.refresh()
		if not panel.root.Visible or not State.profile then
			return
		end
		Kit.clear(grid)
		local p = State.profile
		local found = 0
		for i, s in SpeciesConfig.List do
			local j = p.journal[s.id]
			local tile = Kit.frame(grid, { BackgroundColor3 = Col.CreamDark, LayoutOrder = i })
			Kit.corner(tile, Kit.Theme.SmallCorner)
			Kit.stroke(tile, (Kit.Theme.Rarity :: any)[s.rarity], 2)
			local vp = Kit.creatureViewport(tile, s.id, UDim2.fromOffset(110, 110), j == nil)
			vp.Position = UDim2.fromOffset(8, 8)
			local x = 126
			if j then
				found += 1
				Kit.text(tile, s.displayName, { Position = UDim2.fromOffset(x, 6), Size = UDim2.new(1, -x - 8, 0, 24), Font = Kit.Theme.Font, TextSize = 20 })
				local foods = {}
				for _, f in s.acceptedFoods do
					table.insert(foods, FoodConfig.ById[f].displayName)
				end
				local res = ResourceConfig.ById[s.outputResourceId]
				local motorName = (UpgradeConfig.ById.motor.levelNames :: { string })[s.requiredMotorLevel]
				Kit.text(tile, string.format(
					"%s · %s\nEats: %s\nMakes: %s\nNeeds: Motor Lv %d (%s)\nOwned now: %d · Caught: %d",
					s.rarity, s.biome, table.concat(foods, ", "), res.pluralName, s.requiredMotorLevel, motorName,
					ProfileSchema.ownedCount(p, s.id), j.lifetimeCaptured
				), {
					Position = UDim2.fromOffset(x, 32),
					Size = UDim2.new(1, -x - 8, 1, -38),
					TextSize = 13,
					TextYAlignment = Enum.TextYAlignment.Top,
				})
			else
				Kit.text(tile, "??? (" .. s.rarity .. ")", { Position = UDim2.fromOffset(x, 6), Size = UDim2.new(1, -x - 8, 0, 24), Font = Kit.Theme.Font, TextSize = 20 })
				Kit.text(tile, string.format("Not yet discovered.\nFound in: %s\nNeeds: Motor Lv %d", ZoneLabel(s.pocketId), s.requiredMotorLevel), {
					Position = UDim2.fromOffset(x, 32),
					Size = UDim2.new(1, -x - 8, 1, -38),
					TextSize = 13,
					TextYAlignment = Enum.TextYAlignment.Top,
				})
			end
		end
		summary.Text = string.format("Discovered %d/%d species%s", found, #SpeciesConfig.List, if found == #SpeciesConfig.List then "  ·  ★ Journal complete!" else "")
	end

	function api.open(_c: any)
		panel.root.Visible = true
		api.refresh()
	end
	function api.close()
		panel.root.Visible = false
		Kit.clear(grid)
	end
	function api.firstSelectable()
		return panel.close
	end
	panel.close.Activated:Connect(function()
		UI.close()
	end)
	panel.onReflow = function()
		api.refresh()
	end
	api.root = panel.root
	return api
end

function M.settings(deps: any)
	local UI, State, Net = deps.UIController, deps.StateController, deps.Net
	local panel = Kit.panel(UI.modalLayer, "Settings", "Settings", UDim2.new(0.46, 0, 0.6, 0))
	local api: any = {}
	local list = Kit.frame(panel.body, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	Kit.list(list, Enum.FillDirection.Vertical, 10)
	local note = Kit.text(panel.footer, "Settings are saved to your profile.", { Size = UDim2.fromScale(1, 1), TextSize = 13 })
	local _ = note

	local function send(args: any)
		Net.request(Protocol.Actions.UpdateSettings, args, function(res)
			if not res.success then
				UI.showResult(res)
			end
			deps.Audio.applySettings()
		end)
	end

	local function volumeRow(order: number, label: string, key: string)
		local row = Kit.frame(list, { Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = Col.CreamDark, LayoutOrder = order })
		Kit.corner(row, Kit.Theme.SmallCorner)
		local v = State.profile.settings[key]
		Kit.text(row, string.format("  %s: %d%%", label, math.floor(v * 100 + 0.5)), { Size = UDim2.new(0.5, 0, 1, 0), Font = Kit.Theme.BoldFont })
		Kit.button(row, "−", { Size = UDim2.fromOffset(44, 34), Position = UDim2.new(1, -150, 0.5, -17) }, function()
			send({ [key] = math.max(0, math.floor((v - 0.1) * 10 + 0.5) / 10) })
		end)
		Kit.button(row, "+", { Size = UDim2.fromOffset(44, 34), Position = UDim2.new(1, -100, 0.5, -17) }, function()
			send({ [key] = math.min(1, math.floor((v + 0.1) * 10 + 0.5) / 10) })
		end)
	end

	local function toggleRow(order: number, label: string, key: string)
		local row = Kit.frame(list, { Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = Col.CreamDark, LayoutOrder = order })
		Kit.corner(row, Kit.Theme.SmallCorner)
		local v = State.profile.settings[key] == true
		Kit.text(row, "  " .. label, { Size = UDim2.new(0.6, 0, 1, 0), Font = Kit.Theme.BoldFont })
		Kit.button(row, if v then "On" else "Off", {
			Size = UDim2.fromOffset(90, 34),
			Position = UDim2.new(1, -100, 0.5, -17),
			BackgroundColor3 = if v then Col.Forest else Col.Disabled,
		}, function()
			send({ [key] = not v })
		end)
	end

	function api.refresh()
		if not panel.root.Visible or not State.profile then
			return
		end
		Kit.clear(list)
		volumeRow(1, "Sound effects", "sfxVolume")
		-- V12: no licensed music loop ships yet, so no music control is shown.
		if deps.Audio.hasMusic() then
			volumeRow(2, "Music", "musicVolume")
		end
		toggleRow(3, "Reduced motion", "reducedMotion")
		toggleRow(4, "Show input hints", "showHints")
		local p = State.profile
		Kit.button(list, if p.tutorial.guidanceHidden then "Show tutorial guidance" else "Hide tutorial guidance", {
			Size = UDim2.fromOffset(260, 40),
			LayoutOrder = 5,
			BackgroundColor3 = Col.DeepTeal,
		}, function()
			Net.request(Protocol.Actions.HideTutorial, { hidden = not p.tutorial.guidanceHidden }, function(res)
				UI.showResult(res)
			end)
		end)
	end
	function api.open(_c: any)
		panel.root.Visible = true
		api.refresh()
	end
	function api.close()
		panel.root.Visible = false
	end
	function api.firstSelectable()
		return panel.close
	end
	panel.close.Activated:Connect(function()
		UI.close()
	end)
	panel.onReflow = function()
		api.refresh()
	end
	api.root = panel.root
	return api
end

return M
