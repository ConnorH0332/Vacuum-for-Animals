--!strict
-- Main HUD: coins, weighted backpack slots, battery, tutorial objective,
-- menu buttons, reticle, capture HUD, mobile hold button and input hints.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MathUtil = require(Shared.MathUtil)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)

local Kit = require(script.Parent.Kit)
local Col = Kit.Theme.Colors

local HUD = {}

local refs: any = {}

local layoutState = { compact = false, touch = false, modal = false, wantHold = false }

local function applyVisibility()
	local st = layoutState
	refs.hold.Visible = st.wantHold and not st.modal
	refs.menu.Visible = not st.modal
	refs.hints.Visible = not st.modal and not (st.compact and st.touch)
	-- Compact panels cover the safe area; hide the rails underneath them.
	refs.stats.Visible = not (st.modal and st.compact)
	refs.objective.Visible = refs.objText.Text ~= "" and not (st.modal and st.compact)
end


local function pill(parent: Instance, order: number, glyph: string, color: Color3): (Frame, TextLabel)
	local f = Kit.frame(parent, {
		Size = UDim2.fromOffset(170, 38),
		BackgroundColor3 = Col.Cream,
		LayoutOrder = order,
	})
	Kit.corner(f, UDim.new(1, 0))
	Kit.stroke(f, Col.DeepTeal, 2)
	local icon = Kit.icon(f, glyph, color, 30)
	icon.Position = UDim2.fromOffset(4, 4)
	local label = Kit.text(f, "", {
		Size = UDim2.new(1, -44, 1, 0),
		Position = UDim2.fromOffset(40, 0),
		Font = Kit.Theme.Font,
		TextSize = 20,
	})
	return f, label
end

local function menuButton(parent: Instance, order: number, glyph: string, label: string, onClick: () -> ()): TextButton
	local b = Kit.button(parent, "", {
		Size = UDim2.fromOffset(64, 64),
		BackgroundColor3 = Col.Cream,
		LayoutOrder = order,
		Name = label,
	}, onClick)
	Kit.stroke(b, Col.DeepTeal, 2)
	Kit.text(b, glyph, {
		Size = UDim2.new(1, 0, 0, 34),
		Position = UDim2.fromOffset(0, 4),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Kit.Theme.Font,
		TextSize = 28,
		TextColor3 = Col.DeepTeal,
	})
	Kit.text(b, label, {
		Size = UDim2.new(1, 0, 0, 18),
		Position = UDim2.new(0, 0, 1, -22),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Kit.Theme.BoldFont,
		TextSize = 12,
	})
	return b
end

export type Callbacks = {
	onBackpack: () -> (),
	onJournal: () -> (),
	onHome: () -> (),
	onSettings: () -> (),
	onHideTutorial: () -> (),
}

function HUD.build(gui: ScreenGui, cb: Callbacks)
	-- Top-left status stack.
	local stats = Kit.frame(gui, {
		Name = "Stats",
		Size = UDim2.fromOffset(180, 140),
		Position = UDim2.fromOffset(12, 56),
		BackgroundTransparency = 1,
	})
	Kit.list(stats, Enum.FillDirection.Vertical, 6)
	local _, coins = pill(stats, 1, "¢", Col.Coin)
	local _, slots = pill(stats, 2, "▣", Col.Teal)
	local batt = Kit.frame(stats, { Size = UDim2.fromOffset(170, 38), LayoutOrder = 3 })
	Kit.corner(batt, UDim.new(1, 0))
	Kit.stroke(batt, Col.DeepTeal, 2)
	Kit.icon(batt, "⚡", Col.Orange, 30).Position = UDim2.fromOffset(4, 4)
	local barBg = Kit.frame(batt, {
		Size = UDim2.new(1, -52, 0, 14),
		Position = UDim2.fromOffset(42, 5),
		BackgroundColor3 = Col.CreamDark,
	})
	Kit.corner(barBg, UDim.new(1, 0))
	local barFill = Kit.frame(barBg, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Col.Teal })
	Kit.corner(barFill, UDim.new(1, 0))
	local battText = Kit.text(batt, "", {
		Size = UDim2.new(1, -52, 0, 16),
		Position = UDim2.fromOffset(42, 19),
		TextSize = 13,
		Font = Kit.Theme.BoldFont,
	})
	refs.coins, refs.slots, refs.barFill, refs.battText = coins, slots, barFill, battText
	refs.stats = stats

	-- Left menu buttons.
	local menu = Kit.frame(gui, {
		Name = "Menu",
		Size = UDim2.fromOffset(64, 300),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.55, 0),
		BackgroundTransparency = 1,
	})
	refs.menu = menu
	refs.menuLayout = Kit.list(menu, Enum.FillDirection.Vertical, 8)
	refs.backpackBtn = menuButton(menu, 1, "🎒", "Backpack", cb.onBackpack)
	refs.journalBtn = menuButton(menu, 2, "📖", "Journal", cb.onJournal)
	refs.homeBtn = menuButton(menu, 3, "⌂", "Home", cb.onHome)
	refs.settingsBtn = menuButton(menu, 4, "⚙", "Settings", cb.onSettings)

	-- Tutorial objective card (top center, below the Roblox top bar).
	local obj = Kit.frame(gui, {
		Name = "Objective",
		Size = UDim2.fromOffset(480, 56),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 40),
		BackgroundColor3 = Col.Cream,
		Visible = false,
	})
	Kit.corner(obj)
	Kit.stroke(obj, Col.Orange, 3)
	Kit.icon(obj, "★", Col.Orange, 32).Position = UDim2.fromOffset(10, 10)
	local objText = Kit.text(obj, "", {
		Size = UDim2.new(1, -124, 1, 0),
		Position = UDim2.fromOffset(50, 0),
		Font = Kit.Theme.BoldFont,
		TextSize = 16,
		TextWrapped = true,
	})
	local hide = Kit.button(obj, "Hide", {
		Size = UDim2.fromOffset(52, 28),
		Position = UDim2.new(1, -60, 0.5, -14),
		BackgroundColor3 = Col.DeepTeal,
		TextSize = 14,
	}, cb.onHideTutorial)
	refs.objective, refs.objText, refs.hideTutorial = obj, objText, hide

	-- Reticle + capture HUD live in their own full-screen layer so they line
	-- up with raw mouse / viewport coordinates (no inset math).
	local rgui = Instance.new("ScreenGui")
	rgui.Name = "VacuumReticle"
	rgui.ResetOnSpawn = false
	rgui.IgnoreGuiInset = true
	rgui.ScreenInsets = Enum.ScreenInsets.None
	rgui.DisplayOrder = -1
	rgui.Parent = gui.Parent
	local reticle = Kit.frame(rgui, {
		Name = "Reticle",
		Size = UDim2.fromOffset(28, 28),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1,
		Visible = false,
	})
	local ring = Kit.frame(reticle, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	Kit.corner(ring, UDim.new(1, 0))
	local ringStroke = Kit.stroke(ring, Col.White, 2.5)
	local dot = Kit.frame(reticle, {
		Size = UDim2.fromOffset(4, 4),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Col.White,
	})
	Kit.corner(dot, UDim.new(1, 0))
	refs.reticle, refs.ringStroke, refs.dot = reticle, ringStroke, dot

	local cap = Kit.frame(rgui, {
		Name = "CaptureHUD",
		Size = UDim2.fromOffset(260, 74),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0.5, -26),
		BackgroundColor3 = Col.Cream,
		BackgroundTransparency = 0.08,
		Visible = false,
	})
	Kit.corner(cap, Kit.Theme.SmallCorner)
	local capStroke = Kit.stroke(cap, Col.Teal, 2)
	local capName = Kit.text(cap, "", {
		Size = UDim2.new(1, -16, 0, 22),
		Position = UDim2.fromOffset(8, 4),
		Font = Kit.Theme.Font,
		TextSize = 18,
	})
	local rarity = Kit.text(cap, "", {
		Size = UDim2.new(0, 90, 0, 20),
		Position = UDim2.new(1, -96, 0, 5),
		Font = Kit.Theme.BoldFont,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Right,
	})
	local progBg = Kit.frame(cap, {
		Size = UDim2.new(1, -16, 0, 12),
		Position = UDim2.fromOffset(8, 30),
		BackgroundColor3 = Col.CreamDark,
	})
	Kit.corner(progBg, UDim.new(1, 0))
	local progFill = Kit.frame(progBg, { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Col.Teal })
	Kit.corner(progFill, UDim.new(1, 0))
	local capWarn = Kit.text(cap, "", {
		Size = UDim2.new(1, -16, 0, 24),
		Position = UDim2.fromOffset(8, 46),
		TextSize = 14,
		Font = Kit.Theme.BoldFont,
	})
	refs.cap, refs.capStroke, refs.capName, refs.rarity, refs.progFill, refs.capWarn = cap, capStroke, capName, rarity, progFill, capWarn

	-- Mobile hold button (touch only; native movement stays on the left).
	local hold = Kit.button(gui, "HOLD\nSUCTION", {
		Name = "SuctionButton",
		Size = UDim2.fromOffset(120, 120),
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -150, 1, -40),
		BackgroundColor3 = Col.Teal,
		TextSize = 18,
		Visible = false,
	})
	Kit.corner(hold, UDim.new(1, 0))
	Kit.stroke(hold, Col.DeepTeal, 4)
	refs.hold = hold

	-- Input hints (bottom left).
	local hints = Kit.text(gui, "", {
		Name = "Hints",
		Size = UDim2.new(0, 420, 0, 22),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -10),
		TextSize = 14,
		Font = Kit.Theme.BoldFont,
		TextColor3 = Col.White,
		TextStrokeTransparency = 0.4,
	})
	refs.hints = hints
	return refs
end

function HUD.setCoins(n: number)
	refs.coins.Text = MathUtil.formatInt(n)
end

function HUD.setSlots(used: number, cap: number, count: number)
	refs.slots.Text = string.format("%d/%d slots", used, cap)
	refs.slots.TextColor3 = if used >= cap then Col.Error else Col.Charcoal
	local _ = count
end

function HUD.setBattery(b: number, max: number, depleted: boolean)
	local f = math.clamp(b / math.max(max, 1), 0, 1)
	refs.barFill.Size = UDim2.fromScale(f, 1)
	refs.barFill.BackgroundColor3 = if f < 0.2 then Col.Error elseif f < 0.5 then Col.Orange else Col.Teal
	refs.battText.Text = if depleted then "Empty — release to recharge" else string.format("%d / %d", math.floor(math.min(b, max) + 1e-6), max)
end

-- Visual equivalent of the low-battery beep (V12): the battery pill pulses.
function HUD.flashBattery()
	local bar = refs.barFill :: Frame?
	local pill = bar and bar.Parent and bar.Parent.Parent :: Frame?
	local stroke = pill and pill:FindFirstChildOfClass("UIStroke")
	if not stroke then
		return
	end
	stroke.Color = Col.Error
	stroke.Thickness = 4
	task.delay(0.6, function()
		stroke.Color = Col.DeepTeal
		stroke.Thickness = 2
	end)
end

function HUD.setObjective(text: string?)
	refs.objText.Text = text or ""
	applyVisibility()
end

-- state: "idle" | "valid" | "invalid"
function HUD.setReticle(visible: boolean, pos: Vector2?, state: string?)
	refs.reticle.Visible = visible
	if pos then
		refs.reticle.Position = UDim2.fromOffset(pos.X, pos.Y)
	else
		refs.reticle.Position = UDim2.fromScale(0.5, 0.5)
	end
	local col = if state == "valid" then Col.Teal elseif state == "invalid" then Col.Orange else Col.White
	refs.ringStroke.Color = col
	refs.dot.BackgroundColor3 = col
	if pos then
		refs.cap.Position = UDim2.fromOffset(pos.X, pos.Y - 26)
	else
		refs.cap.Position = UDim2.new(0.5, 0, 0.5, -26)
	end
end

-- info: { speciesId, progress?, warning?, extra? } or nil to hide
function HUD.setCapture(info: any?)
	if not info then
		refs.cap.Visible = false
		return
	end
	local s = SpeciesConfig.ById[info.speciesId]
	refs.cap.Visible = true
	refs.capName.Text = (s and s.displayName or "?") .. (if info.extra and info.extra > 0 then string.format("  +%d", info.extra) else "")
	refs.rarity.Text = s and s.rarity or ""
	refs.rarity.TextColor3 = (Kit.Theme.Rarity :: any)[s and s.rarity or "Common"]
	local p = info.progress or 0
	refs.progFill.Size = UDim2.fromScale(math.clamp(p, 0, 1), 1)
	refs.capWarn.Text = info.warning or (if info.progress then string.format("Catching… %d%%", math.floor(p * 100)) else "Hold to catch")
	refs.capWarn.TextColor3 = if info.warning then Col.Error else Col.DeepTeal
	refs.capStroke.Color = if info.warning then Col.Orange else Col.Teal
end

function HUD.showHold(visible: boolean)
	layoutState.wantHold = visible
	applyVisibility()
end

-- V04: responsive HUD. Recomputed on safe-area size (rotation, insets,
-- window resizes), preferred input and modal open/close.
function HUD.layout(size: Vector2, touch: boolean, modalOpen: boolean)
	local compact = Kit.isCompact(size)
	layoutState.compact, layoutState.touch, layoutState.modal = compact, touch, modalOpen
	local menuBtns = { refs.backpackBtn, refs.journalBtn, refs.homeBtn, refs.settingsBtn }
	if compact then
		-- Stats top-left; menu as a row top-right; objective under the menu;
		-- the bottom corners stay free for the thumbstick and jump/hold.
		refs.stats.Position = UDim2.fromOffset(8, 8)
		refs.menuLayout.FillDirection = Enum.FillDirection.Horizontal
		refs.menuLayout.Padding = UDim.new(0, 6)
		for _, b in menuBtns do
			b.Size = UDim2.fromOffset(56, 52)
			for _, l in b:GetChildren() do
				if l:IsA("TextLabel") then
					l.TextSize = if l.Size.Y.Offset >= 30 then 24 else 10
				end
			end
		end
		refs.menu.AnchorPoint = Vector2.new(1, 0)
		refs.menu.Position = UDim2.new(1, -8, 0, 8)
		refs.menu.Size = UDim2.fromOffset(4 * 56 + 3 * 6, 52)
		local objW = math.clamp(size.X - 200, 220, 420)
		refs.objective.AnchorPoint = Vector2.new(1, 0)
		refs.objective.Position = UDim2.new(1, -8, 0, 68)
		refs.objective.Size = UDim2.fromOffset(objW, 64)
		refs.objText.TextSize = 14
		refs.hold.Size = UDim2.fromOffset(96, 96)
		refs.hold.Position = UDim2.new(1, -120, 1, -24)
		refs.hold.TextSize = 15
		refs.hints.Size = UDim2.new(1, -24, 0, 22)
	else
		refs.stats.Position = UDim2.fromOffset(12, 56)
		refs.menuLayout.FillDirection = Enum.FillDirection.Vertical
		refs.menuLayout.Padding = UDim.new(0, 8)
		for _, b in menuBtns do
			b.Size = UDim2.fromOffset(64, 64)
			for _, l in b:GetChildren() do
				if l:IsA("TextLabel") then
					l.TextSize = if l.Size.Y.Offset >= 30 then 28 else 12
				end
			end
		end
		refs.menu.AnchorPoint = Vector2.new(0, 0.5)
		refs.menu.Position = UDim2.new(0, 12, 0.55, 0)
		refs.menu.Size = UDim2.fromOffset(64, 300)
		refs.objective.AnchorPoint = Vector2.new(0.5, 0)
		refs.objective.Position = UDim2.new(0.5, 0, 0, 40)
		refs.objective.Size = UDim2.fromOffset(math.min(480, size.X - 260), 56)
		refs.objText.TextSize = 16
		refs.hold.Size = UDim2.fromOffset(120, 120)
		refs.hold.Position = UDim2.new(1, -150, 1, -40)
		refs.hold.TextSize = 18
		refs.hints.Size = UDim2.new(0, 420, 0, 22)
	end
	applyVisibility()
end

function HUD.isCompact(): boolean
	return layoutState.compact
end

function HUD.setHints(text: string)
	refs.hints.Text = text
end

function HUD.preferredInput(): Enum.PreferredInput
	return UserInputService.PreferredInput
end

return HUD
