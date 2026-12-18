--!strict
-- Backpack: Animals / Food / Resources tabs. Animals are shown as species
-- stacks; selecting a stack lists individual records with a guarded Release.
-- Placement happens at an owned pen manager (server-validated).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local ResourceConfig = require(Shared.Config.ResourceConfig)
local GameConfig = require(Shared.Config.GameConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local Protocol = require(Shared.Protocol)

local Kit = require(script.Parent.Kit)
local Col = Kit.Theme.Colors

return function(deps: any)
	local UI, State, Net = deps.UIController, deps.StateController, deps.Net
	local panel = Kit.panel(UI.modalLayer, "Inventory", "Backpack", UDim2.new(0.7, 0, 0.75, 0))
	local tab = "Animals"
	local selectedSpecies: string? = nil
	local busy = false

	local tabs = Kit.frame(panel.body, { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1 })
	Kit.list(tabs, Enum.FillDirection.Horizontal, 8)
	local content = Kit.frame(panel.body, {
		Size = UDim2.new(1, 0, 1, -48),
		Position = UDim2.fromOffset(0, 48),
		BackgroundTransparency = 1,
	})
	local footerText = Kit.text(panel.footer, "", { Size = UDim2.fromScale(1, 1), Font = Kit.Theme.BoldFont, TextSize = 15 })

	local tabButtons: { [string]: TextButton } = {}
	local api: any = {}

	local function setTab(name: string)
		tab = name
		for n, b in tabButtons do
			Kit.setBase(b, if n == name then Col.DeepTeal else Col.Teal)
		end
		api.refresh()
	end
	for i, name in { "Animals", "Food", "Resources" } do
		tabButtons[name] = Kit.button(tabs, name, { Size = UDim2.fromOffset(130, 36), LayoutOrder = i }, function()
			setTab(name)
		end)
	end

	local function row(parent: Instance, order: number, height: number?): Frame
		local r = Kit.frame(parent, {
			Size = UDim2.new(1, -10, 0, height or 52),
			BackgroundColor3 = Col.CreamDark,
			LayoutOrder = order,
		})
		Kit.corner(r, Kit.Theme.SmallCorner)
		return r
	end

	local function confirmRelease(animalId: string, speciesId: string)
		local s = SpeciesConfig.ById[speciesId]
		deps.Confirm.ask({
			title = "Release " .. s.displayName .. "?",
			body = "This animal leaves your collection permanently (journal entry stays). Release it in the " .. s.biome .. " near its home: " .. s.pocketId .. ".",
			confirmText = "Release",
			danger = true,
		}, function()
			Net.request(Protocol.Actions.ReleaseAnimal, { animalId = animalId }, function(res)
				UI.showResult(res, s.displayName .. " released back to the meadow.")
				if res.success then
					deps.Audio.play("release")
				end
			end)
		end)
	end

	local function buildAnimals()
		local p = State.profile
		local list = Kit.scroll(content)
		Kit.list(list, Enum.FillDirection.Vertical, 6)
		local order = 0
		for _, s in SpeciesConfig.List do
			local ids = ProfileSchema.sortedIds(p, function(_, a)
				return a.location == "Backpack" and a.speciesId == s.id
			end)
			if #ids > 0 then
				order += 1
				local r = row(list, order, 64)
				local vp = Kit.creatureViewport(r, s.id, UDim2.fromOffset(56, 56))
				vp.Position = UDim2.fromOffset(4, 4)
				Kit.text(r, string.format("%s ×%d", s.displayName, #ids), {
					Position = UDim2.fromOffset(68, 6),
					Size = UDim2.new(0.5, 0, 0, 24),
					Font = Kit.Theme.Font,
					TextSize = 20,
				})
				Kit.text(r, string.format("%s · %d slot%s each · eats %s", s.rarity, s.packSlots, if s.packSlots > 1 then "s" else "", FoodConfig.ById[s.acceptedFoods[1]].displayName), {
					Position = UDim2.fromOffset(68, 32),
					Size = UDim2.new(0.6, 0, 0, 20),
					TextSize = 14,
					TextColor3 = (Kit.Theme.Rarity :: any)[s.rarity],
				})
				Kit.button(r, if selectedSpecies == s.id then "Hide" else "Details", {
					Size = UDim2.fromOffset(100, 36),
					Position = UDim2.new(1, -110, 0.5, -18),
				}, function()
					selectedSpecies = if selectedSpecies == s.id then nil else s.id
					api.refresh()
				end)
				if selectedSpecies == s.id then
					for i, id in ids do
						order += 1
						local a = p.animals[id]
						local ir = row(list, order, 44)
						ir.BackgroundColor3 = Col.Cream
						local ago = math.max(0, math.floor((State.serverNow() - a.acquiredAt) / 60))
						Kit.text(ir, string.format("  #%d · caught %s · %s", i, if ago < 1 then "just now" else tostring(ago) .. " min ago", "ready to place"), {
							Size = UDim2.new(1, -140, 1, 0),
							TextSize = 14,
						})
						Kit.button(ir, "Release…", {
							Size = UDim2.fromOffset(110, 32),
							Position = UDim2.new(1, -118, 0.5, -16),
							BackgroundColor3 = Col.Error,
							TextSize = 15,
						}, function()
							confirmRelease(id, s.id)
						end)
					end
				end
			end
		end
		if order == 0 then
			Kit.text(list, "Your backpack is empty. Head to the meadow and hold suction on an animal!", { Size = UDim2.new(1, -10, 0, 50), TextSize = 16 })
		else
			order += 1
			Kit.text(list, "Place animals from your pen's manager at your sanctuary.", { Size = UDim2.new(1, -10, 0, 28), TextSize = 14, LayoutOrder = order, TextColor3 = Col.DeepTeal })
		end
		local cnt = ProfileSchema.backpackCount(p)
		footerText.Text = string.format("Backpack: %d/%d slots · %d animal%s", State.slotsUsed(), State.capacity(), cnt, if cnt == 1 then "" else "s")
	end

	local function buildCounts(kind: string)
		local p = State.profile
		local list = Kit.scroll(content)
		Kit.list(list, Enum.FillDirection.Vertical, 6)
		local items = if kind == "Food" then FoodConfig.List else ResourceConfig.List
		for i, item in items :: { any } do
			local r = row(list, i, 46)
			Kit.icon(r, item.icon, item.color, 34).Position = UDim2.fromOffset(6, 6)
			local count = if kind == "Food" then p.food[item.id] or 0 else p.resources[item.id] or 0
			Kit.text(r, item.displayName, { Position = UDim2.fromOffset(50, 0), Size = UDim2.new(0.5, 0, 1, 0), Font = Kit.Theme.Font, TextSize = 18 })
			local extra = if kind == "Resources" then string.format("  ·  %d¢ each", item.unitPrice) else ""
			Kit.text(r, string.format("×%d%s", count, extra), {
				Position = UDim2.new(0.5, 0, 0, 0),
				Size = UDim2.new(0.5, -12, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Right,
				Font = Kit.Theme.BoldFont,
				TextSize = 17,
			})
		end
		if kind == "Food" then
			footerText.Text = string.format("Food storage: %d/%d portions · Harvest free food in your garden.", ProfileSchema.foodTotal(p), GameConfig.Storage.FoodCapacity)
		else
			footerText.Text = string.format("Resource storage: %d/%d units · Sell at the Resource Exchange.", ProfileSchema.resourceTotal(p), GameConfig.Storage.ResourceCapacity)
		end
	end

	function api.refresh()
		if not panel.root.Visible or not State.profile then
			return
		end
		Kit.clear(content)
		if tab == "Animals" then
			buildAnimals()
		else
			buildCounts(tab)
		end
		local _ = busy
	end

	function api.open(_ctx: any)
		panel.root.Visible = true
		setTab(tab)
	end

	function api.close()
		panel.root.Visible = false
		Kit.clear(content) -- destroys viewport previews (bounded render count)
	end

	function api.firstSelectable()
		return tabButtons.Animals
	end

	panel.close.Activated:Connect(function()
		UI.close()
	end)
	api.root = panel.root
	return api
end
