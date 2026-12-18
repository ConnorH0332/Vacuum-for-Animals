--!strict
-- Confirmation dialog for destructive actions (release). Sits above modals.

local Kit = require(script.Parent.Kit)
local Col = Kit.Theme.Colors

local Confirm = {}
local root: Frame
local titleLabel: TextLabel
local bodyLabel: TextLabel
local okBtn: TextButton
local cancelBtn: TextButton
local pending: (() -> ())? = nil

function Confirm.build(gui: ScreenGui)
	local shade = Kit.frame(gui, {
		Name = "ConfirmShade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.5,
		Visible = false,
		ZIndex = 40,
	})
	root = shade
	-- Auto-height box that fits narrow screens (V04): body text wraps and
	-- the buttons share the width.
	local box = Kit.frame(shade, {
		Size = UDim2.new(1, -24, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = 41,
	})
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(460, math.huge)
	limit.Parent = box
	Kit.corner(box)
	Kit.stroke(box, Col.Error, 3)
	Kit.padding(box, 16)
	Kit.list(box, Enum.FillDirection.Vertical, 10)
	titleLabel = Kit.autoText(box, "", { Font = Kit.Theme.Font, TextSize = 24, ZIndex = 42, LayoutOrder = 1 })
	bodyLabel = Kit.autoText(box, "", { TextSize = 16, ZIndex = 42, LayoutOrder = 2, TextYAlignment = Enum.TextYAlignment.Top })
	local row = Kit.frame(box, { Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1, ZIndex = 42, LayoutOrder = 3 })
	cancelBtn = Kit.button(row, "Cancel", { Size = UDim2.new(0.5, -6, 1, 0), BackgroundColor3 = Col.DeepTeal, ZIndex = 42 }, function()
		Confirm.hide()
	end)
	okBtn = Kit.button(row, "Confirm", { Size = UDim2.new(0.5, -6, 1, 0), Position = UDim2.new(0.5, 6, 0, 0), BackgroundColor3 = Col.Error, ZIndex = 42 }, function()
		local fn = pending
		Confirm.hide()
		if fn then
			fn()
		end
	end)
end

function Confirm.ask(opts: { title: string, body: string, confirmText: string?, danger: boolean? }, onConfirm: () -> ())
	titleLabel.Text = opts.title
	bodyLabel.Text = opts.body
	okBtn.Text = opts.confirmText or "Confirm"
	Kit.setBase(okBtn, if opts.danger then Col.Error else Col.Teal)
	pending = onConfirm
	root.Visible = true
	game:GetService("GuiService").SelectedObject = cancelBtn
end

function Confirm.hide()
	pending = nil
	root.Visible = false
end

function Confirm.isOpen(): boolean
	return root ~= nil and root.Visible
end

return Confirm
