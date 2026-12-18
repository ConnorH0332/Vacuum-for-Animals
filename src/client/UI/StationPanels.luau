--!strict
-- Resource Exchange, Upgrade Workshop and Collector panels.
-- All prices and stats displayed here are read from config; the server
-- recomputes every quote and the confirmed result is what the UI shows.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ResourceConfig = require(Shared.Config.ResourceConfig)
local UpgradeConfig = require(Shared.Config.UpgradeConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local GameConfig = require(Shared.Config.GameConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local SanctuaryStats = require(Shared.SanctuaryStats)
local MathUtil = require(Shared.MathUtil)
local Protocol = require(Shared.Protocol)

local UpgradeText = require(Shared.UpgradeText)
local Kit = require(script.Parent.Kit)
local Col = Kit.Theme.Colors
local A = Protocol.Actions

local StationPanels = {}

---------------------------------------------------------------------------
-- Resource Exchange
---------------------------------------------------------------------------
function StationPanels.exchange(deps: any)
	local UI, State, Net = deps.UIController, deps.StateController, deps.Net
	local panel = Kit.panel(UI.modalLayer, "Exchange", "Resource Exchange", UDim2.new(0.66, 0, 0.74, 0))
	local api: any = {}
	local qty: { [string]: number } = {}
	local busy = false
	local list = Kit.scroll(panel.body, { Size = UDim2.new(1, 0, 1, -40) })
	Kit.list(list, Enum.FillDirection.Vertical, 6)
	local totalLabel = Kit.text(panel.body, "", { Size = UDim2.new(1, 0, 0, 32), Position = UDim2.new(0, 0, 1, -34), Font = Kit.Theme.Font, TextSize = 20 })
	Kit.list(panel.footer, Enum.FillDirection.Horizontal, 10)
	local sellSel = Kit.button(panel.footer, "Sell Selected", { Size = UDim2.fromOffset(170, 42), LayoutOrder = 1 })
	local sellAll = Kit.button(panel.footer, "Sell All", { Size = UDim2.fromOffset(140, 42), LayoutOrder = 2, BackgroundColor3 = Col.Orange })
	local receipt = Kit.text(panel.footer, "", { Size = UDim2.new(1, -330, 1, 0), LayoutOrder = 3, TextSize = 14, Font = Kit.Theme.BoldFont, TextColor3 = Col.Forest })

	local function handle(res: any)
		busy = false
		if res.success then
			local d = res.details
			local parts = {}
			for rid, n in d.sold do
				table.insert(parts, string.format("%d %s", n, ResourceConfig.ById[rid].pluralName))
			end
			local msg = string.format("+%s Coins", MathUtil.formatInt(d.earned))
			if d.bonus > 0 then
				msg ..= string.format(" · First-cycle bonus +%d Coins", d.bonus)
			end
			UI.toast(msg, "success")
			receipt.Text = "Sold " .. table.concat(parts, ", ")
			deps.Audio.play("sell")
			qty = {}
		else
			UI.showResult(res)
		end
		api.refresh()
	end

	sellSel.Activated:Connect(function()
		if busy or not sellSel.Active then
			return
		end
		local lines = {}
		for _, r in ResourceConfig.List do
			local n = qty[r.id] or 0
			if n > 0 then
				table.insert(lines, { resourceId = r.id, quantity = n })
			end
		end
		if #lines == 0 then
			return
		end
		busy = true
		api.refresh()
		Net.request(A.SellSelected, { lines = lines }, handle)
	end)
	sellAll.Activated:Connect(function()
		if busy or not sellAll.Active then
			return
		end
		busy = true
		api.refresh()
		Net.request(A.SellAll, {}, handle)
	end)

	function api.refresh()
		if not panel.root.Visible or not State.profile then
			return
		end
		Kit.clear(list)
		local p = State.profile
		local total, any = 0, false
		for i, r in ResourceConfig.List do
			local owned = p.resources[r.id] or 0
			qty[r.id] = math.clamp(qty[r.id] or 0, 0, owned)
			local q = qty[r.id]
			total += q * r.unitPrice
			any = any or owned > 0
			local row = Kit.frame(list, { Size = UDim2.new(1, -10, 0, 50), BackgroundColor3 = Col.CreamDark, LayoutOrder = i })
			Kit.corner(row, Kit.Theme.SmallCorner)
			Kit.icon(row, r.icon, r.color, 36).Position = UDim2.fromOffset(6, 7)
			Kit.text(row, r.displayName, { Position = UDim2.fromOffset(50, 4), Size = UDim2.new(0.3, 0, 0, 22), Font = Kit.Theme.Font, TextSize = 18 })
			Kit.text(row, string.format("%d¢ each · own %d", r.unitPrice, owned), { Position = UDim2.fromOffset(50, 26), Size = UDim2.new(0.3, 0, 0, 18), TextSize = 13 })
			local ctrl = Kit.frame(row, { Size = UDim2.fromOffset(250, 40), Position = UDim2.new(1, -260, 0.5, -20), BackgroundTransparency = 1 })
			Kit.list(ctrl, Enum.FillDirection.Horizontal, 4).VerticalAlignment = Enum.VerticalAlignment.Center
			local minus = Kit.button(ctrl, "−", { Size = UDim2.fromOffset(36, 34), LayoutOrder = 1 }, function()
				qty[r.id] = math.max(0, (qty[r.id] or 0) - 1)
				api.refresh()
			end)
			Kit.text(ctrl, tostring(q), { Size = UDim2.fromOffset(40, 34), LayoutOrder = 2, TextXAlignment = Enum.TextXAlignment.Center, Font = Kit.Theme.Font, TextSize = 20 })
			local plus = Kit.button(ctrl, "+", { Size = UDim2.fromOffset(36, 34), LayoutOrder = 3 }, function()
				qty[r.id] = math.min(owned, (qty[r.id] or 0) + 1)
				api.refresh()
			end)
			local max = Kit.button(ctrl, "Max", { Size = UDim2.fromOffset(52, 34), LayoutOrder = 4, BackgroundColor3 = Col.DeepTeal, TextSize = 14 }, function()
				qty[r.id] = owned
				api.refresh()
			end)
			Kit.text(ctrl, string.format("%d¢", q * r.unitPrice), { Size = UDim2.fromOffset(60, 34), LayoutOrder = 5, TextXAlignment = Enum.TextXAlignment.Right, Font = Kit.Theme.BoldFont })
			Kit.setEnabled(minus, q > 0 and not busy)
			Kit.setEnabled(plus, q < owned and not busy)
			Kit.setEnabled(max, owned > 0 and not busy)
		end
		local all = 0
		for _, r in ResourceConfig.List do
			all += (p.resources[r.id] or 0) * r.unitPrice
		end
		totalLabel.Text = string.format("Selected: %s¢   ·   Sell All: %s¢   ·   Wallet: %s¢", MathUtil.formatInt(total), MathUtil.formatInt(all), MathUtil.formatInt(p.coins))
		Kit.setEnabled(sellSel, total > 0 and not busy)
		Kit.setEnabled(sellAll, any and not busy)
	end
	function api.open(_ctx: any)
		panel.root.Visible = true
		receipt.Text = ""
		qty = {}
		-- busy is left alone: a pending request always resolves (reply or Net timeout).
		api.refresh()
	end
	function api.close()
		panel.root.Visible = false
	end
	function api.firstSelectable()
		return sellAll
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

---------------------------------------------------------------------------
-- Upgrade Workshop
---------------------------------------------------------------------------
function StationPanels.workshop(deps: any)
	local UI, State, Net = deps.UIController, deps.StateController, deps.Net
	local panel = Kit.panel(UI.modalLayer, "Workshop", "Upgrade Workshop", UDim2.new(0.7, 0, 0.78, 0))
	local api: any = {}
	local busy = false
	local list = Kit.scroll(panel.body)
	Kit.list(list, Enum.FillDirection.Vertical, 6)
	local walletLabel = Kit.text(panel.footer, "", { Size = UDim2.fromScale(1, 1), Font = Kit.Theme.Font, TextSize = 20 })

	local num, fmt, statLine, motorPreview = UpgradeText.num, UpgradeText.fmt, UpgradeText.statLine, UpgradeText.motorPreview
	local _ = num
	local _f = fmt

	local function buy(track: any, toLevel: number)
		if busy then
			return
		end
		busy = true
		api.refresh()
		Net.request(A.PurchaseUpgrade, { trackId = track.id, toLevel = toLevel }, function(res)
			busy = false
			if res.success then
				local lv = track.levels[toLevel]
				UI.toast(string.format("%s Level %d! %s", track.displayName, toLevel, statLine(track, lv.value)), "success")
				deps.Audio.play("purchase")
				if track.id == "motor" then
					local newly = {}
					for _, s in SpeciesConfig.List do
						if s.minPower > track.levels[toLevel - 1].value and s.minPower <= lv.value then
							table.insert(newly, s.displayName)
						end
					end
					if #newly > 0 then
						UI.toast("You can now catch " .. table.concat(newly, ", ") .. "!", "rare")
					end
				end
			else
				UI.showResult(res)
			end
			api.refresh()
		end)
	end

	function api.refresh()
		if not panel.root.Visible or not State.profile then
			return
		end
		Kit.clear(list)
		local p = State.profile
		local compact = panel.compact
		for i, track in UpgradeConfig.Tracks do
			local cur = p.upgrades[track.id]
			-- Auto-height card: text wraps; the button sits right on wide
			-- panels and on its own row on narrow ones (V08 / V04).
			local row = Kit.card(list, i, Col.CreamDark, 6)
			local layout = row:FindFirstChildOfClass("UIListLayout") :: UIListLayout
			if not compact then
				layout.FillDirection = Enum.FillDirection.Horizontal
				layout.VerticalAlignment = Enum.VerticalAlignment.Center
			end
			local col = Kit.frame(row, {
				Size = if compact then UDim2.new(1, 0, 0, 0) else UDim2.new(1, -186, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = 1,
			})
			Kit.list(col, Enum.FillDirection.Vertical, 2)
			local nameText = track.displayName .. string.format("  ·  Lv %d/%d", cur, #track.levels)
			if track.levelNames then
				nameText ..= "  (" .. track.levelNames[cur] .. ")"
			end
			Kit.autoText(col, nameText, { Font = Kit.Theme.Font, TextSize = 18, LayoutOrder = 1 })
			local btnSize = if compact then UDim2.new(1, 0, 0, 40) else UDim2.fromOffset(170, 44)
			local btn
			if cur >= #track.levels then
				Kit.autoText(col, statLine(track, track.levels[cur].value), { TextSize = 14, LayoutOrder = 2 })
				btn = Kit.button(row, "Max Level", { Size = btnSize, LayoutOrder = 2 })
				Kit.setEnabled(btn, false)
			else
				local nxt = track.levels[cur + 1]
				Kit.autoText(col, statLine(track, track.levels[cur].value, nxt.value), { TextSize = 14, LayoutOrder = 2 })
				if track.id == "motor" then
					Kit.autoText(col, motorPreview(track.levels[cur].value, nxt.value), { TextSize = 14, LayoutOrder = 3, TextColor3 = Col.DeepTeal, Font = Kit.Theme.BoldFont })
				end
				local reqOk = not nxt.requiresMotor or p.upgrades.motor >= nxt.requiresMotor
				local afford = p.coins >= nxt.cost
				local reason = if not reqOk then string.format("Requires Motor Lv %d", nxt.requiresMotor) elseif not afford then string.format("Need %s more coins", MathUtil.formatInt(nxt.cost - p.coins)) else ""
				if reason ~= "" then
					Kit.autoText(col, reason, { TextSize = 13, Font = Kit.Theme.BoldFont, TextColor3 = Col.Error, LayoutOrder = 4 })
				end
				btn = Kit.button(row, string.format("Upgrade · %s¢", MathUtil.formatInt(nxt.cost)), {
					Size = btnSize,
					BackgroundColor3 = Col.Orange,
					TextSize = 16,
					LayoutOrder = 2,
				}, function()
					buy(track, cur + 1)
				end)
				Kit.setEnabled(btn, reqOk and afford and not busy)
			end
		end
		-- Supplies: Feed Sack only.
		local sup = Kit.card(list, 50, Col.Cream, 6)
		Kit.stroke(sup, Col.Forest, 2)
		local supLayout = sup:FindFirstChildOfClass("UIListLayout") :: UIListLayout
		if not compact then
			supLayout.FillDirection = Enum.FillDirection.Horizontal
			supLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		end
		local sack = FoodConfig.ById.feed_sack
		local supCol = Kit.frame(sup, {
			Size = if compact then UDim2.new(1, 0, 0, 0) else UDim2.new(1, -266, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			LayoutOrder = 1,
		})
		Kit.list(supCol, Enum.FillDirection.Vertical, 2)
		Kit.autoText(supCol, string.format("Supplies · Universal Feed Sack (%d¢ each)", sack.shopPrice :: number), { Font = Kit.Theme.Font, TextSize = 17, LayoutOrder = 1 })
		Kit.autoText(supCol, string.format("Every species eats it. You have %d. Food %d/%d.", p.food.feed_sack or 0, ProfileSchema.foodTotal(p), SanctuaryStats.foodCapacity(p)), { TextSize = 13, LayoutOrder = 2 })
		local btns = Kit.frame(sup, { Size = UDim2.fromOffset(250, 44), BackgroundTransparency = 1, LayoutOrder = 2 })
		Kit.list(btns, Enum.FillDirection.Horizontal, 6)
		for i, q in FoodConfig.FeedSackQuantities do
			local cost = q * (sack.shopPrice :: number)
			local b = Kit.button(btns, string.format("×%d · %d¢", q, cost), { Size = UDim2.fromOffset(78, 40), LayoutOrder = i, TextSize = 14, BackgroundColor3 = Col.Forest }, function()
				if busy then
					return
				end
				busy = true
				api.refresh()
				Net.request(A.PurchaseFood, { quantity = q }, function(res)
					busy = false
					if res.success then
						UI.toast(string.format("+%d Feed Sack", q), "success")
						deps.Audio.play("purchase")
					else
						UI.showResult(res)
					end
					api.refresh()
				end)
			end)
			Kit.setEnabled(b, p.coins >= cost and ProfileSchema.foodTotal(p) + q <= SanctuaryStats.foodCapacity(p) and not busy)
		end
		walletLabel.Text = "Wallet: " .. MathUtil.formatInt(p.coins) .. " Coins"
	end
	function api.open(_ctx: any)
		panel.root.Visible = true
		-- busy is left alone: a pending request always resolves (reply or Net timeout).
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

---------------------------------------------------------------------------
-- Collector
---------------------------------------------------------------------------
function StationPanels.collector(deps: any)
	local UI, State, Net = deps.UIController, deps.StateController, deps.Net
	local panel = Kit.panel(UI.modalLayer, "Collector", "Resource Collector", UDim2.new(0.5, 0, 0.55, 0))
	local api: any = {}
	local busy = false
	local list = Kit.scroll(panel.body)
	Kit.list(list, Enum.FillDirection.Vertical, 6)
	Kit.list(panel.footer, Enum.FillDirection.Horizontal, 10)
	local collectAll = Kit.button(panel.footer, "Collect All", { Size = UDim2.fromOffset(170, 42), BackgroundColor3 = Col.Orange, LayoutOrder = 1 })
	local result = Kit.text(panel.footer, "", { Size = UDim2.new(1, -190, 1, 0), LayoutOrder = 2, TextSize = 14, Font = Kit.Theme.BoldFont })
	local ctx: any = {}

	collectAll.Activated:Connect(function()
		if busy or not collectAll.Active then
			return
		end
		busy = true
		api.refresh()
		Net.request(A.CollectAll, {}, function(res)
			busy = false
			if res.success then
				local parts = {}
				for rid, n in res.details.collected do
					table.insert(parts, string.format("+%d %s", n, ResourceConfig.ById[rid].pluralName))
				end
				UI.toast(table.concat(parts, " · "), "success")
				result.Text = if (res.details.remaining or 0) > 0 then string.format("%d cycle(s) left — storage full.", res.details.remaining) else "All collected!"
				deps.Audio.play("collect")
			else
				UI.showResult(res)
			end
			api.refresh()
		end)
	end)

	function api.refresh()
		if not panel.root.Visible or not State.profile then
			return
		end
		Kit.clear(list)
		if ctx.readOnly then
			Kit.text(list, "This plot belongs to another player.", { Size = UDim2.new(1, 0, 0, 30) })
			Kit.setEnabled(collectAll, false)
			return
		end
		local p = State.profile
		local now = State.serverNow()
		local totals: { [string]: number } = {}
		local cycles, producing = 0, 0
		for _, a in p.animals do
			if a.location == "Habitat" and a.pendingResourceId then
				if a.careState == "Ready" or (a.readyAt or math.huge) <= now then
					totals[a.pendingResourceId] = (totals[a.pendingResourceId] or 0) + a.pendingUnits
					cycles += 1
				else
					producing += 1
				end
			end
		end
		local order = 0
		for _, r in ResourceConfig.List do
			if totals[r.id] then
				order += 1
				local row = Kit.frame(list, { Size = UDim2.new(1, -10, 0, 44), BackgroundColor3 = Col.CreamDark, LayoutOrder = order })
				Kit.corner(row, Kit.Theme.SmallCorner)
				Kit.icon(row, r.icon, r.color, 32).Position = UDim2.fromOffset(6, 6)
				Kit.text(row, string.format("%s  ×%d ready", r.pluralName, totals[r.id]), { Position = UDim2.fromOffset(48, 0), Size = UDim2.new(1, -56, 1, 0), Font = Kit.Theme.Font, TextSize = 18 })
			end
		end
		if order == 0 then
			Kit.text(list, if producing > 0 then string.format("%d animal(s) still producing…", producing) else "Nothing ready. Feed animals at their pen first.", { Size = UDim2.new(1, 0, 0, 30) })
		end
		order += 1
		Kit.text(list, string.format("Resource storage: %d/%d", ProfileSchema.resourceTotal(p), SanctuaryStats.resourceCapacity(p)), { Size = UDim2.new(1, 0, 0, 24), LayoutOrder = order, Font = Kit.Theme.BoldFont })
		Kit.setEnabled(collectAll, cycles > 0 and not busy)
	end
	function api.open(c: any)
		ctx = c
		-- busy is left alone: a pending request always resolves (reply or Net timeout).
		result.Text = ""
		panel.root.Visible = true
		api.refresh()
	end
	function api.close()
		panel.root.Visible = false
	end
	function api.firstSelectable()
		return collectAll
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

return StationPanels
