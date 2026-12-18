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
local SanctuaryStats = require(Shared.SanctuaryStats)
local Protocol = require(Shared.Protocol)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local Objective = require(Shared.Objective)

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
	local footerText = Kit.text(panel.footer, "", { Size = UDim2.fromScale(1, 1), Font = Kit.Theme.BoldFont, TextSize = 15, TextScaled = true })
	local fts = Instance.new("UITextSizeConstraint")
	fts.MaxTextSize = 15
	fts.MinTextSize = 10
	fts.Parent = footerText

	local tabButtons: { [string]: TextButton } = {}
	local api: any = {}

	local function setTab(name: string)
		tab = name
		for n, b in tabButtons do
			Kit.setBase(b, if n == name then Col.DeepTeal else Col.Teal)
		end
		api.refresh()
	end
	-- Equal-width tabs that always fit the panel (V04).
	for i, name in { "Animals", "Food", "Resources" } do
		tabButtons[name] = Kit.button(tabs, name, { Size = UDim2.new(1 / 3, -6, 0, 36), LayoutOrder = i }, function()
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

	-- Release guidance (V14): name the pocket and its current availability
	-- before confirming, and offer a feasible alternative when it is full.
	local function pocketAvailability(pocketId: string): (number, number)
		local status = ReplicatedStorage:FindFirstChild("WildlifeStatus")
		if not status then
			return 0, 0
		end
		local cap = (status:GetAttribute(pocketId .. "Cap") :: number?) or 0
		local active = (status:GetAttribute(pocketId .. "Active") :: number?) or 0
		local globalRoom = ((status:GetAttribute("GlobalCap") :: number?) or 0) - ((status:GetAttribute("GlobalActive") :: number?) or 0)
		return math.max(0, math.min(cap - active, globalRoom)), cap
	end

	local function freePen(p: any): string?
		for _, penId in GameConfig.Pens.Ids do
			if #ProfileSchema.penOccupants(p, penId) < SanctuaryStats.penCapacity(p, penId) then
				return penId
			end
		end
		return nil
	end

	local function confirmRelease(animalId: string, speciesId: string)
		local s = SpeciesConfig.ById[speciesId]
		local pocket = ZoneConfig.PocketById[s.pocketId]
		local room, cap = pocketAvailability(s.pocketId)
		local p = State.profile
		local pen = p and freePen(p)
		local where = string.format("Release it at the %s (%s).", pocket.displayName, s.biome)
		local availability = if room > 0
			then string.format("The %s has room for %d more right now (%d/%d).", pocket.displayName, room, cap - room, cap)
			else string.format("The %s is full right now (%d/%d), so a release there would be refused.", pocket.displayName, cap, cap)
		local alternative = if room > 0 then "" elseif pen then string.format(" You can place it in %s instead, or wait for a vacancy (an animal there gets caught).", Objective.penLabel(pen)) else " Both pens are full: wait for a vacancy there (an animal gets caught), or keep it for now."
		deps.Confirm.ask({
			title = "Release " .. s.displayName .. "?",
			body = "This animal leaves your collection permanently; its journal entry stays and you get no coins. " .. where .. " " .. availability .. alternative,
			confirmText = if room > 0 then "Release" else "Try anyway",
			danger = true,
		}, function()
			Net.request(Protocol.Actions.ReleaseAnimal, { animalId = animalId }, function(res)
				if not res.success and res.details and res.details.pocket then
					UI.toast(string.format("%s (%s)", res.message or Protocol.message(res.code), res.details.pocket), "error")
				else
					UI.showResult(res, s.displayName .. " released back to the " .. pocket.displayName .. ".")
				end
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
				local meta = string.format("%s · %d slot%s each · eats %s", s.rarity, s.packSlots, if s.packSlots > 1 then "s" else "", FoodConfig.ById[s.acceptedFoods[1]].displayName)
				local function toggleDetails()
					selectedSpecies = if selectedSpecies == s.id then nil else s.id
					api.refresh()
				end
				if panel.compact then
					-- Narrow: name beside the preview, metadata below, Details on its own row.
					local card = Kit.card(list, order)
					local top = Kit.frame(card, { Size = UDim2.new(1, 0, 0, 48), BackgroundTransparency = 1, LayoutOrder = 1 })
					Kit.creatureViewport(top, s.id, UDim2.fromOffset(48, 48))
					Kit.autoText(top, string.format("%s ×%d", s.displayName, #ids), {
						Position = UDim2.fromOffset(56, 12),
						Size = UDim2.new(1, -56, 0, 0),
						Font = Kit.Theme.Font,
						TextSize = 18,
					})
					Kit.autoText(card, meta, { TextSize = 14, LayoutOrder = 2, TextColor3 = (Kit.Theme.Rarity :: any)[s.rarity] })
					Kit.button(card, if selectedSpecies == s.id then "Hide" else "Details", { Size = UDim2.new(1, 0, 0, 36), LayoutOrder = 3 }, toggleDetails)
				else
					local r = row(list, order, 64)
					local vp = Kit.creatureViewport(r, s.id, UDim2.fromOffset(56, 56))
					vp.Position = UDim2.fromOffset(4, 4)
					Kit.text(r, string.format("%s ×%d", s.displayName, #ids), {
						Position = UDim2.fromOffset(68, 6),
						Size = UDim2.new(1, -190, 0, 24),
						Font = Kit.Theme.Font,
						TextSize = 20,
						TextTruncate = Enum.TextTruncate.AtEnd,
					})
					Kit.text(r, meta, {
						Position = UDim2.fromOffset(68, 32),
						Size = UDim2.new(1, -190, 0, 20),
						TextSize = 14,
						TextColor3 = (Kit.Theme.Rarity :: any)[s.rarity],
						TextScaled = true,
					})
					Kit.button(r, if selectedSpecies == s.id then "Hide" else "Details", {
						Size = UDim2.fromOffset(100, 36),
						Position = UDim2.new(1, -110, 0.5, -18),
					}, toggleDetails)
				end
				if selectedSpecies == s.id then
					for i, id in ids do
						order += 1
						local a = p.animals[id]
						local ago = math.max(0, math.floor((State.serverNow() - a.acquiredAt) / 60))
						local desc = string.format("#%d · caught %s · ready to place", i, if ago < 1 then "just now" else tostring(ago) .. " min ago")
						if panel.compact then
							local card = Kit.card(list, order, Col.Cream)
							Kit.autoText(card, desc, { TextSize = 14, LayoutOrder = 1 })
							Kit.button(card, "Release…", { Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = Col.Error, TextSize = 15, LayoutOrder = 2 }, function()
								confirmRelease(id, s.id)
							end)
						else
							local ir = row(list, order, 44)
							ir.BackgroundColor3 = Col.Cream
							Kit.text(ir, "  " .. desc, {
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
			local count = if kind == "Food" then p.food[item.id] or 0 else p.resources[item.id] or 0
			local extra = if kind == "Resources" then string.format("  ·  %d¢ each", item.unitPrice) else ""
			if panel.compact then
				-- Narrow: count and price wrap under the name instead of clipping.
				local r = Kit.card(list, i)
				local top = Kit.frame(r, { Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, LayoutOrder = 1 })
				Kit.icon(top, item.icon, item.color, 28)
				Kit.text(top, item.displayName, { Position = UDim2.fromOffset(36, 0), Size = UDim2.new(1, -36, 1, 0), Font = Kit.Theme.Font, TextSize = 17 })
				Kit.autoText(r, string.format("×%d%s", count, extra), { Font = Kit.Theme.BoldFont, TextSize = 15, LayoutOrder = 2 })
			else
				local r = row(list, i, 46)
				Kit.icon(r, item.icon, item.color, 34).Position = UDim2.fromOffset(6, 6)
				Kit.text(r, item.displayName, { Position = UDim2.fromOffset(50, 0), Size = UDim2.new(0.5, -50, 1, 0), Font = Kit.Theme.Font, TextSize = 18 })
				Kit.text(r, string.format("×%d%s", count, extra), {
					Position = UDim2.new(0.5, 0, 0, 0),
					Size = UDim2.new(0.5, -12, 1, 0),
					TextXAlignment = Enum.TextXAlignment.Right,
					Font = Kit.Theme.BoldFont,
					TextSize = 17,
				})
			end
		end
		if kind == "Food" then
			footerText.Text = string.format("Food storage: %d/%d portions · Harvest free food in your garden.", ProfileSchema.foodTotal(p), SanctuaryStats.foodCapacity(p))
		else
			footerText.Text = string.format("Resource storage: %d/%d units · Sell at the Resource Exchange.", ProfileSchema.resourceTotal(p), SanctuaryStats.resourceCapacity(p))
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
	panel.onReflow = function()
		api.refresh()
	end
	api.root = panel.root
	return api
end
