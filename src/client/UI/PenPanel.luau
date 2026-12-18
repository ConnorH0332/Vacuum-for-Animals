--!strict
-- Pen manager: occupants, care status/timers, food picker, Feed / Collect /
-- Take Back, Feed All Eligible and Place From Backpack. Read-only when
-- visiting another player's plot (server still validates everything).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local ResourceConfig = require(Shared.Config.ResourceConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local GameConfig = require(Shared.Config.GameConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local SanctuaryStats = require(Shared.SanctuaryStats)
local MathUtil = require(Shared.MathUtil)
local Protocol = require(Shared.Protocol)

local Kit = require(script.Parent.Kit)
local Col = Kit.Theme.Colors
local A = Protocol.Actions

return function(deps: any)
	local UI, State, Net = deps.UIController, deps.StateController, deps.Net
	local panel = Kit.panel(UI.modalLayer, "PenManager", "Pen", UDim2.new(0.66, 0, 0.72, 0))
	local api: any = {}
	local ctx: any = {}
	local mode = "occupants" -- or "place"
	local busy = false
	local foodChoice: { [string]: string } = {}
	local timerLabels: { [string]: TextLabel } = {}

	local header = Kit.text(panel.body, "", { Size = UDim2.new(1, 0, 0, 24), Font = Kit.Theme.BoldFont, TextSize = 16 })
	local content = Kit.frame(panel.body, { Size = UDim2.new(1, 0, 1, -30), Position = UDim2.fromOffset(0, 30), BackgroundTransparency = 1 })
	Kit.list(panel.footer, Enum.FillDirection.Horizontal, 10)
	local feedAllBtn = Kit.button(panel.footer, "Feed All Eligible", { Size = UDim2.fromOffset(190, 42), LayoutOrder = 1 })
	local placeBtn = Kit.button(panel.footer, "Place From Backpack", { Size = UDim2.fromOffset(210, 42), LayoutOrder = 2, BackgroundColor3 = Col.Orange })

	local function careText(a: any): (string, Color3)
		local now = State.serverNow()
		local res = a.pendingResourceId and ResourceConfig.ById[a.pendingResourceId]
		if a.careState == "Producing" and (a.readyAt or 0) > now then
			return string.format("Producing · %s · %d %s", MathUtil.formatSeconds(a.readyAt - now), a.pendingUnits, res and res.pluralName or ""), Col.DeepTeal
		elseif a.careState == "Producing" or a.careState == "Ready" then
			return string.format("Ready · %d %s", a.pendingUnits, res and res.pluralName or ""), Col.Forest
		end
		return "Needs Feed", Col.Orange
	end

	local function run(action: string, args: any, success: string?)
		if busy then
			return
		end
		busy = true
		api.refresh()
		Net.request(action, args, function(res)
			busy = false
			if res.success and action == A.FeedAll and res.details then
				local d = res.details
				local msg = string.format("Fed %d/%d", d.fed, d.eligible)
				if d.missing and #d.missing > 0 then
					local names = {}
					for _, f in d.missing do
						table.insert(names, FoodConfig.ById[f].displayName)
					end
					msg ..= " — need " .. table.concat(names, ", ")
				end
				UI.toast(msg, "success")
				deps.Audio.play("feed")
			elseif res.success and (action == A.CollectAnimal) and res.details then
				for rid, n in res.details.collected do
					UI.toast(string.format("+%d %s", n, ResourceConfig.ById[rid].pluralName), "success")
				end
				deps.Audio.play("collect")
			elseif res.success and action == A.FeedAnimal and res.details then
				local s = SpeciesConfig.ById[res.details.speciesId]
				UI.toast(string.format("Fed your %s. Produce ready in %d seconds.", s.displayName, s.productionSeconds), "success")
				deps.Audio.play("feed")
			elseif not res.success and res.code == "NoFood" then
				UI.toast(Protocol.message("NoFood"), "error")
			else
				UI.showResult(res, success)
			end
			api.refresh()
		end)
	end

	local function occupantRow(list: Instance, order: number, id: string, a: any, readOnly: boolean)
		local s = SpeciesConfig.ById[a.speciesId]
		local r = Kit.frame(list, { Size = UDim2.new(1, -10, 0, 78), BackgroundColor3 = Col.CreamDark, LayoutOrder = order })
		Kit.corner(r, Kit.Theme.SmallCorner)
		local vp = Kit.creatureViewport(r, s.id, UDim2.fromOffset(68, 68))
		vp.Position = UDim2.fromOffset(5, 5)
		Kit.text(r, s.displayName, { Position = UDim2.fromOffset(82, 6), Size = UDim2.new(0.35, 0, 0, 24), Font = Kit.Theme.Font, TextSize = 19 })
		local txt, col = careText(a)
		local status = Kit.text(r, txt, { Position = UDim2.fromOffset(82, 32), Size = UDim2.new(0.42, 0, 0, 20), Font = Kit.Theme.BoldFont, TextSize = 14, TextColor3 = col })
		timerLabels[id] = status
		local res = ResourceConfig.ById[s.outputResourceId]
		Kit.text(r, string.format("Makes %d %s / %ds", s.unitsPerCycle, res.pluralName, s.productionSeconds), {
			Position = UDim2.fromOffset(82, 52),
			Size = UDim2.new(0.42, 0, 0, 18),
			TextSize = 12,
		})
		if readOnly then
			return
		end
		local actions = Kit.frame(r, { Size = UDim2.new(0.5, -10, 1, -12), Position = UDim2.new(0.5, 0, 0, 6), BackgroundTransparency = 1 })
		local l = Kit.list(actions, Enum.FillDirection.Horizontal, 6)
		l.HorizontalAlignment = Enum.HorizontalAlignment.Right
		l.VerticalAlignment = Enum.VerticalAlignment.Center
		local now = State.serverNow()
		local ready = a.careState == "Ready" or (a.careState == "Producing" and (a.readyAt or math.huge) <= now)
		if a.careState == "NeedsFeed" then
			-- Food picker: accepted foods with actual counts.
			local choice = foodChoice[id]
			if not choice or (State.profile.food[choice] or 0) <= 0 then
				choice = nil
				for _, f in s.acceptedFoods do
					if (State.profile.food[f] or 0) > 0 then
						choice = f
						break
					end
				end
				foodChoice[id] = choice :: any
			end
			local label = if choice then string.format("%s ×%d", FoodConfig.ById[choice].displayName, State.profile.food[choice]) else "No food"
			local picker = Kit.button(actions, label .. " ▾", { Size = UDim2.fromOffset(150, 36), BackgroundColor3 = Col.Forest, TextSize = 14, LayoutOrder = 1 }, function()
				local opts = {}
				for _, f in s.acceptedFoods do
					if (State.profile.food[f] or 0) > 0 then
						table.insert(opts, f)
					end
				end
				if #opts > 0 then
					local idx = (table.find(opts, foodChoice[id]) or 0) % #opts + 1
					foodChoice[id] = opts[idx]
					api.refresh()
				end
			end)
			Kit.setEnabled(picker, choice ~= nil)
			local feed = Kit.button(actions, "Feed", { Size = UDim2.fromOffset(80, 36), LayoutOrder = 2 }, function()
				run(A.FeedAnimal, { animalId = id, penId = ctx.penId, foodId = foodChoice[id] })
			end)
			Kit.setEnabled(feed, choice ~= nil and not busy)
			local take = Kit.button(actions, "Take Back", { Size = UDim2.fromOffset(110, 36), BackgroundColor3 = Col.DeepTeal, LayoutOrder = 3 }, function()
				run(A.TakeBackAnimal, { animalId = id, penId = ctx.penId }, s.displayName .. " is back in your backpack.")
			end)
			Kit.setEnabled(take, not busy)
		else
			local collect = Kit.button(actions, "Collect", { Size = UDim2.fromOffset(110, 36), BackgroundColor3 = Col.Orange, LayoutOrder = 1 }, function()
				run(A.CollectAnimal, { animalId = id, penId = ctx.penId })
			end)
			Kit.setEnabled(collect, ready and not busy)
		end
	end

	local function buildOccupants()
		local p = State.profile
		local list = Kit.scroll(content)
		Kit.list(list, Enum.FillDirection.Vertical, 6)
		local ids = ProfileSchema.penOccupants(p, ctx.penId)
		for i, id in ids do
			occupantRow(list, i, id, p.animals[id], false)
		end
		if #ids == 0 then
			Kit.text(list, "This pen is empty. Use Place From Backpack to move an animal in.", { Size = UDim2.new(1, -10, 0, 44), TextSize = 16 })
		end
		local layout = (ZoneConfig.PlotLayout.Pens :: any)[ctx.penId]
		panel.title.Text = layout.displayName
		header.Text = string.format("%d/%d animals · Food %d/%d · Resources %d/%d", #ids, SanctuaryStats.penCapacity(p, ctx.penId), ProfileSchema.foodTotal(p), SanctuaryStats.foodCapacity(p), ProfileSchema.resourceTotal(p), SanctuaryStats.resourceCapacity(p))
		local anyHungry = false
		for _, id in ids do
			if p.animals[id].careState == "NeedsFeed" then
				anyHungry = true
			end
		end
		Kit.setEnabled(feedAllBtn, anyHungry and not busy)
		Kit.setEnabled(placeBtn, ProfileSchema.backpackCount(p) > 0 and #ids < SanctuaryStats.penCapacity(p, ctx.penId) and not busy)
		placeBtn.Text = if #ids >= SanctuaryStats.penCapacity(p, ctx.penId) then "Pen Full" else "Place From Backpack"
	end

	local function buildPlace()
		local p = State.profile
		local list = Kit.scroll(content)
		Kit.list(list, Enum.FillDirection.Vertical, 6)
		local ids = ProfileSchema.sortedIds(p, function(_, a)
			return a.location == "Backpack"
		end)
		Kit.button(list, "← Back to pen", { Size = UDim2.fromOffset(150, 34), BackgroundColor3 = Col.DeepTeal, LayoutOrder = 0 }, function()
			mode = "occupants"
			api.refresh()
		end)
		for i, id in ids do
			local a = p.animals[id]
			local s = SpeciesConfig.ById[a.speciesId]
			local r = Kit.frame(list, { Size = UDim2.new(1, -10, 0, 48), BackgroundColor3 = Col.CreamDark, LayoutOrder = i })
			Kit.corner(r, Kit.Theme.SmallCorner)
			Kit.text(r, string.format("  %s · %s · %d slot%s", s.displayName, s.rarity, s.packSlots, if s.packSlots > 1 then "s" else ""), { Size = UDim2.new(1, -130, 1, 0), Font = Kit.Theme.BoldFont, TextSize = 16 })
			local b = Kit.button(r, "Place", { Size = UDim2.fromOffset(100, 36), Position = UDim2.new(1, -108, 0.5, -18), BackgroundColor3 = Col.Orange }, function()
				mode = "occupants"
				run(A.PlaceAnimal, { animalId = id, penId = ctx.penId }, s.displayName .. " moved into the pen!")
			end)
			Kit.setEnabled(b, not busy)
		end
		if #ids == 0 then
			Kit.text(list, "Your backpack has no animals.", { Size = UDim2.new(1, -10, 0, 30), LayoutOrder = 99 })
		end
		header.Text = "Choose an animal, then place it into the pen."
	end

	local function buildReadOnly()
		Kit.clear(content)
		header.Text = string.format("%s's sanctuary — view only", ctx.ownerName or "Another player")
		panel.title.Text = "Pen"
		Kit.text(content, "This plot belongs to another player.", { Size = UDim2.new(1, 0, 0, 30), TextSize = 16 })
		Kit.setEnabled(feedAllBtn, false)
		Kit.setEnabled(placeBtn, false)
	end

	function api.refresh()
		if not panel.root.Visible or not State.profile then
			return
		end
		timerLabels = {}
		Kit.clear(content)
		if ctx.readOnly then
			buildReadOnly()
		elseif mode == "place" then
			buildPlace()
		else
			buildOccupants()
		end
	end

	feedAllBtn.Activated:Connect(function()
		if feedAllBtn.Active and not ctx.readOnly then
			run(A.FeedAll, { penId = ctx.penId })
		end
	end)
	placeBtn.Activated:Connect(function()
		if placeBtn.Active and not ctx.readOnly then
			mode = "place"
			api.refresh()
		end
	end)

	-- Timer text derives from server time; full rebuild only on state change.
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		if not panel.root.Visible or ctx.readOnly then
			return
		end
		acc += dt
		if acc < 0.25 then
			return
		end
		acc = 0
		local p = State.profile
		local needRebuild = false
		for id, label in timerLabels do
			local a = p and p.animals[id]
			if a then
				local t, c = careText(a)
				if label.Text ~= t then
					if string.sub(label.Text, 1, 5) ~= string.sub(t, 1, 5) then
						needRebuild = true -- state flipped to Ready: show Collect
					end
					label.Text = t
					label.TextColor3 = c
				end
			end
		end
		if needRebuild then
			api.refresh()
		end
	end)

	function api.open(c: any)
		ctx = c
		ctx.penId = ctx.penId or "pen_1"
		mode = "occupants"
		busy = false
		panel.root.Visible = true
		api.refresh()
	end

	function api.close()
		panel.root.Visible = false
		Kit.clear(content)
		timerLabels = {}
	end

	function api.firstSelectable()
		return feedAllBtn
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
