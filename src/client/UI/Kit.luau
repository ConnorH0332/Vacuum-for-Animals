--!strict
-- Small UI kit: consistent rounded cream/teal components, icon+text buttons,
-- gamepad-selectable controls and creature ViewportFrame previews.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared.Config.UITheme)
local CreatureBuilder = require(Shared.CreatureBuilder)

local Kit = {}
Kit.Theme = Theme
local Col = Theme.Colors

function Kit.corner(inst: Instance, radius: UDim?)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius or Theme.Corner
	c.Parent = inst
	return c
end

function Kit.stroke(inst: Instance, color: Color3?, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = color or Col.DeepTeal
	s.Thickness = thickness or 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = inst
	return s
end

function Kit.padding(inst: Instance, px: number)
	local p = Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(0, px)
	p.PaddingRight = UDim.new(0, px)
	p.PaddingTop = UDim.new(0, px)
	p.PaddingBottom = UDim.new(0, px)
	p.Parent = inst
	return p
end

function Kit.list(inst: Instance, dir: Enum.FillDirection?, gap: number?, align: Enum.HorizontalAlignment?)
	local l = Instance.new("UIListLayout")
	l.FillDirection = dir or Enum.FillDirection.Vertical
	l.Padding = UDim.new(0, gap or 6)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	if align then
		l.HorizontalAlignment = align
	end
	l.Parent = inst
	return l
end

function Kit.frame(parent: Instance?, props: { [string]: any }?): Frame
	local f = Instance.new("Frame")
	f.BackgroundColor3 = Col.Cream
	f.BorderSizePixel = 0
	if props then
		for k, v in props do
			(f :: any)[k] = v
		end
	end
	f.Parent = parent
	return f
end

function Kit.text(parent: Instance?, text: string, props: { [string]: any }?): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Text = text
	t.Font = Theme.BodyFont
	t.TextColor3 = Col.Charcoal
	t.TextSize = 16
	t.TextWrapped = true
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.Size = UDim2.new(1, 0, 0, 22)
	if props then
		for k, v in props do
			(t :: any)[k] = v
		end
	end
	t.Parent = parent
	return t
end

export type Button = TextButton & { setEnabled: (boolean) -> () }

-- Fires once per activation; disabled buttons explain via their label.
function Kit.button(parent: Instance?, text: string, props: { [string]: any }?, onActivated: (() -> ())?): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = false
	b.BackgroundColor3 = Col.Teal
	b.TextColor3 = Col.White
	b.Font = Theme.Font
	b.TextSize = 18
	b.Text = text
	b.Size = UDim2.new(0, 140, 0, 40)
	b.Selectable = true
	b.BorderSizePixel = 0
	if props then
		for k, v in props do
			(b :: any)[k] = v
		end
	end
	Kit.corner(b, Theme.SmallCorner)
	local base = b.BackgroundColor3
	b:SetAttribute("BaseColor", base)
	b.MouseEnter:Connect(function()
		if b.Active then
			b.BackgroundColor3 = (b:GetAttribute("BaseColor") :: Color3):Lerp(Color3.new(1, 1, 1), 0.15)
		end
	end)
	b.MouseLeave:Connect(function()
		b.BackgroundColor3 = if b.Active then b:GetAttribute("BaseColor") :: Color3 else Col.Disabled
	end)
	if onActivated then
		b.Activated:Connect(function()
			if b.Active then
				onActivated()
			end
		end)
	end
	b.Parent = parent
	return b
end

function Kit.setEnabled(b: TextButton, enabled: boolean)
	b.Active = enabled
	b.AutoButtonColor = false
	b.BackgroundColor3 = if enabled then (b:GetAttribute("BaseColor") :: Color3? or Col.Teal) else Col.Disabled
end

function Kit.setBase(b: TextButton, color: Color3)
	b:SetAttribute("BaseColor", color)
	if b.Active then
		b.BackgroundColor3 = color
	end
end

-- Round flat icon with a glyph (original, no external images).
function Kit.icon(parent: Instance?, glyph: string, color: Color3, size: number?): Frame
	local s = size or 32
	local f = Kit.frame(parent, { Size = UDim2.fromOffset(s, s), BackgroundColor3 = color })
	Kit.corner(f, UDim.new(1, 0))
	Kit.stroke(f, color:Lerp(Color3.new(0, 0, 0), 0.35), 2)
	Kit.text(f, glyph, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Theme.Font,
		TextScaled = true,
		TextColor3 = if color:ToHSV() and select(3, color:ToHSV()) > 0.7 then Col.Charcoal else Col.White,
	})
	return f
end

-- Creature preview. Caller must keep active previews bounded and destroy them.
function Kit.creatureViewport(parent: Instance?, speciesId: string, size: UDim2, silhouette: boolean?): ViewportFrame
	local vp = Instance.new("ViewportFrame")
	vp.Size = size
	vp.BackgroundColor3 = Col.CreamDark
	vp.BorderSizePixel = 0
	vp.Ambient = Color3.fromRGB(200, 200, 200)
	vp.LightColor = Color3.fromRGB(255, 250, 240)
	vp.LightDirection = Vector3.new(-1, -2, -1)
	Kit.corner(vp, Theme.SmallCorner)
	local ok, model = pcall(CreatureBuilder.build, speciesId)
	if ok then
		model:PivotTo(CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(200), 0))
		if silhouette then
			for _, d in model:GetDescendants() do
				if d:IsA("SurfaceAppearance") then
					d:Destroy()
				elseif d:IsA("BasePart") then
					d.Color = Color3.fromRGB(60, 70, 74)
				end
			end
		end
		model.Parent = vp
		local cam = Instance.new("Camera")
		local _, sz = model:GetBoundingBox()
		local dist = math.max(sz.X, sz.Y, sz.Z) * 1.7 + 1
		cam.FieldOfView = 40
		cam.CFrame = CFrame.lookAt(Vector3.new(dist * 0.55, sz.Y * 0.55, -dist), Vector3.new(0, 0, 0))
		cam.Parent = vp
		vp.CurrentCamera = cam
	end
	vp.Parent = parent
	return vp
end

export type Panel = {
	root: Frame,
	body: Frame,
	title: TextLabel,
	close: TextButton,
	footer: Frame,
	compact: boolean,
	onReflow: (() -> ())?,
}

-- Phones and small windows (V04). Measured on the safe-area layer, so device
-- insets, rotation and window resizes all go through the same check.
Kit.CompactWidth = 720
Kit.CompactHeight = 480
function Kit.isCompact(size: Vector2): boolean
	return size.X < Kit.CompactWidth or size.Y < Kit.CompactHeight
end

-- Wrapping label that grows to fit its text (no clipping at narrow widths).
function Kit.autoText(parent: Instance?, text: string, props: { [string]: any }?): TextLabel
	local t = Kit.text(nil, text, props)
	t.AutomaticSize = Enum.AutomaticSize.Y
	t.TextWrapped = true
	if not (props and props.Size) then
		t.Size = UDim2.new(1, 0, 0, 0)
	else
		t.Size = UDim2.new(t.Size.X.Scale, t.Size.X.Offset, 0, 0)
	end
	t.Parent = parent
	return t
end

-- Auto-height card with padding and a vertical list (rows that reflow).
function Kit.card(parent: Instance?, order: number, color: Color3?, gap: number?): Frame
	local f = Kit.frame(nil, {
		Size = UDim2.new(1, -10, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = color or Col.CreamDark,
		LayoutOrder = order,
	})
	Kit.corner(f, Theme.SmallCorner)
	Kit.padding(f, 8)
	Kit.list(f, Enum.FillDirection.Vertical, gap or 4)
	f.Parent = parent
	return f
end

-- Standard modal panel: title bar, scrolling-safe body, footer, close button.
function Kit.panel(parent: Instance, name: string, title: string, size: UDim2): Panel
	local root = Kit.frame(parent, {
		Name = name,
		Size = size,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Visible = false,
		BackgroundColor3 = Col.Cream,
	})
	Kit.corner(root)
	Kit.stroke(root, Col.DeepTeal, 3)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(760, 560)
	limit.MinSize = Vector2.new(300, 220)
	limit.Parent = root
	local header = Kit.frame(root, { Size = UDim2.new(1, 0, 0, 48), BackgroundColor3 = Col.DeepTeal })
	Kit.corner(header)
	Kit.frame(header, { Size = UDim2.new(1, 0, 0, 14), Position = UDim2.new(0, 0, 1, -14), BackgroundColor3 = Col.DeepTeal })
	local t = Kit.text(header, title, {
		Size = UDim2.new(1, -70, 1, 0),
		Position = UDim2.fromOffset(16, 0),
		Font = Theme.Font,
		TextSize = 24,
		TextColor3 = Col.Cream,
	})
	local close = Kit.button(header, "X", {
		Size = UDim2.fromOffset(38, 38),
		Position = UDim2.new(1, -44, 0, 5),
		BackgroundColor3 = Col.Orange,
		Name = "Close",
	})
	local body = Kit.frame(root, {
		Name = "Body",
		Size = UDim2.new(1, -24, 1, -112),
		Position = UDim2.fromOffset(12, 56),
		BackgroundTransparency = 1,
	})
	local footer = Kit.frame(root, {
		Name = "Footer",
		Size = UDim2.new(1, -24, 0, 46),
		Position = UDim2.new(0, 12, 1, -52),
		BackgroundTransparency = 1,
	})
	local p: Panel = { root = root, body = body, title = t, close = close, footer = footer, compact = false, onReflow = nil }
	-- Responsive layout (V04): compact panels fill the safe area with slimmer
	-- chrome; the owner re-renders rows through onReflow.
	local lastW = -1
	local function reflow()
		local layer = root.Parent :: GuiObject?
		if not layer or not layer:IsA("GuiObject") then
			return
		end
		local sz = layer.AbsoluteSize
		local compact = Kit.isCompact(sz)
		local changed = compact ~= p.compact or math.abs(sz.X - lastW) >= 40
		p.compact = compact
		lastW = sz.X
		if compact then
			root.Size = UDim2.new(1, -12, 1, -12)
			root.Position = UDim2.fromScale(0.5, 0.5)
			limit.MinSize = Vector2.new(0, 0)
			header.Size = UDim2.new(1, 0, 0, 40)
			close.Position = UDim2.new(1, -42, 0, 2)
			close.Size = UDim2.fromOffset(36, 36)
			t.TextSize = 20
			body.Position = UDim2.fromOffset(8, 46)
			body.Size = UDim2.new(1, -16, 1, -46 - 44)
			footer.Size = UDim2.new(1, -16, 0, 38)
			footer.Position = UDim2.new(0, 8, 1, -42)
		else
			root.Size = size
			root.Position = UDim2.fromScale(0.5, 0.52)
			limit.MinSize = Vector2.new(300, 220)
			header.Size = UDim2.new(1, 0, 0, 48)
			close.Position = UDim2.new(1, -44, 0, 5)
			close.Size = UDim2.fromOffset(38, 38)
			t.TextSize = 24
			body.Position = UDim2.fromOffset(12, 56)
			body.Size = UDim2.new(1, -24, 1, -112)
			footer.Size = UDim2.new(1, -24, 0, 46)
			footer.Position = UDim2.new(0, 12, 1, -52)
		end
		if changed and root.Visible and p.onReflow then
			task.defer(p.onReflow :: () -> ())
		end
	end
	local conn: RBXScriptConnection? = nil
	local function bind()
		if conn then
			conn:Disconnect()
			conn = nil
		end
		local layer = root.Parent
		if layer and layer:IsA("GuiObject") then
			conn = layer:GetPropertyChangedSignal("AbsoluteSize"):Connect(reflow)
		end
		reflow()
	end
	root:GetPropertyChangedSignal("Parent"):Connect(bind)
	root:GetPropertyChangedSignal("Visible"):Connect(function()
		if root.Visible then
			reflow()
		end
	end)
	bind()
	return p
end

function Kit.scroll(parent: Instance, props: { [string]: any }?): ScrollingFrame
	local s = Instance.new("ScrollingFrame")
	s.BackgroundTransparency = 1
	s.BorderSizePixel = 0
	s.Size = UDim2.fromScale(1, 1)
	s.ScrollBarThickness = 8
	s.ScrollBarImageColor3 = Col.DeepTeal
	s.CanvasSize = UDim2.new()
	s.AutomaticCanvasSize = Enum.AutomaticSize.Y
	s.ScrollingDirection = Enum.ScrollingDirection.Y
	s.Selectable = false
	if props then
		for k, v in props do
			(s :: any)[k] = v
		end
	end
	s.Parent = parent
	return s
end

function Kit.clear(container: Instance)
	for _, c in container:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIGridLayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
end

function Kit.pop(inst: GuiObject, reducedMotion: boolean)
	if reducedMotion then
		return
	end
	local scale = inst:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	scale.Parent = inst
	scale.Scale = 0.9
	TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

return Kit
