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
	local box = Kit.frame(shade, {
		Size = UDim2.fromOffset(440, 230),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = 41,
	})
	Kit.corner(box)
	Kit.stroke(box, Col.Error, 3)
	Kit.padding(box, 16)
	titleLabel = Kit.text(box, "", { Size = UDim2.new(1, 0, 0, 32), Font = Kit.Theme.Font, TextSize = 24, ZIndex = 42 })
	bodyLabel = Kit.text(box, "", { Size = UDim2.new(1, 0, 0, 100), Position = UDim2.fromOffset(0, 40), TextSize = 16, ZIndex = 42, TextYAlignment = Enum.TextYAlignment.Top })
	cancelBtn = Kit.button(box, "Cancel", { Size = UDim2.fromOffset(150, 42), Position = UDim2.new(0, 0, 1, -42), BackgroundColor3 = Col.DeepTeal, ZIndex = 42 }, function()
		Confirm.hide()
	end)
	okBtn = Kit.button(box, "Confirm", { Size = UDim2.fromOffset(150, 42), Position = UDim2.new(1, -150, 1, -42), BackgroundColor3 = Col.Error, ZIndex = 42 }, function()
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
