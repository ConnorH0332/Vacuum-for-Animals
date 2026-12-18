--!strict
-- Action layer built on the Input Action System (InputContext / InputAction /
-- InputBinding), with a UserInputService fallback if IAS is unavailable.
-- Actions: Suction (hold), Backpack, Journal, Close. Interaction uses native
-- ProximityPrompts (E / gamepad / touch) so nothing conflicts with defaults.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")

local InputController = {}

local suctionChanged = Instance.new("BindableEvent")
local pressed = Instance.new("BindableEvent")
InputController.SuctionChanged = suctionChanged.Event -- (held: boolean)
InputController.Pressed = pressed.Event -- (actionName: string)
InputController.usingIAS = false

local suctionHeld = false

local function setSuction(held: boolean)
	if held == suctionHeld then
		return
	end
	suctionHeld = held
	suctionChanged:Fire(held)
end

function InputController.isSuctionHeld(): boolean
	return suctionHeld
end

-- Cancels a held suction input (e.g. modal opened); a fresh press is needed.
function InputController.cancelSuction()
	setSuction(false)
end

-- Ignore mouse presses that land on interactive GUI.
local function overGui(): boolean
	local pos = UserInputService:GetMouseLocation()
	local gui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not gui then
		return false
	end
	local inset = game:GetService("GuiService"):GetGuiInset()
	for _, o in gui:GetGuiObjectsAtPosition(pos.X - inset.X, pos.Y - inset.Y) do
		if o:IsA("GuiButton") and o.Visible and o.Name ~= "SuctionButton" then
			return true
		end
	end
	return false
end

local function makeAction(ctx: Instance, name: string, bindings: { any }): any
	local action = Instance.new("InputAction")
	action.Name = name
	action.Parent = ctx
	for i, b in bindings do
		local binding = Instance.new("InputBinding")
		binding.Name = name .. "Binding" .. i
		for k, v in b do
			(binding :: any)[k] = v
		end
		binding.Parent = action
	end
	return action
end

function InputController.setupIAS(holdButton: GuiButton): boolean
	local ok, err = pcall(function()
		local folder = Instance.new("Folder")
		folder.Name = "VacuumInputs"
		local ctx = Instance.new("InputContext")
		ctx.Name = "PlayContext"
		ctx.Parent = folder
		local suction = makeAction(ctx, "Suction", {
			{ KeyCode = Enum.KeyCode.MouseLeftButton },
			{ KeyCode = Enum.KeyCode.ButtonR2 },
			{ UIButton = holdButton },
		})
		local backpack = makeAction(ctx, "Backpack", { { KeyCode = Enum.KeyCode.B }, { KeyCode = Enum.KeyCode.ButtonY } })
		local journal = makeAction(ctx, "Journal", { { KeyCode = Enum.KeyCode.J } })
		local close = makeAction(ctx, "Close", { { KeyCode = Enum.KeyCode.ButtonB } })
		folder.Parent = ReplicatedStorage
		suction.Pressed:Connect(function()
			if UserInputService:GetFocusedTextBox() then
				return
			end
			if UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse and overGui() then
				return
			end
			setSuction(true)
		end)
		suction.Released:Connect(function()
			setSuction(false)
		end)
		for _, a in { backpack, journal, close } do
			a.Pressed:Connect(function()
				if UserInputService:GetFocusedTextBox() then
					return
				end
				pressed:Fire(a.Name)
			end)
		end
	end)
	if not ok then
		warn("[Input] Input Action System unavailable, using fallback:", err)
	end
	return ok
end

function InputController.setupFallback(holdButton: GuiButton)
	UserInputService.InputBegan:Connect(function(input, processed)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and not processed then
			setSuction(true)
		elseif input.KeyCode == Enum.KeyCode.ButtonR2 then
			setSuction(true)
		elseif not processed then
			if input.KeyCode == Enum.KeyCode.B or input.KeyCode == Enum.KeyCode.ButtonY then
				pressed:Fire("Backpack")
			elseif input.KeyCode == Enum.KeyCode.J then
				pressed:Fire("Journal")
			elseif input.KeyCode == Enum.KeyCode.ButtonB then
				pressed:Fire("Close")
			end
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
			setSuction(false)
		end
	end)
	holdButton.MouseButton1Down:Connect(function()
		setSuction(true)
	end)
	holdButton.MouseButton1Up:Connect(function()
		setSuction(false)
	end)
	holdButton.MouseLeave:Connect(function()
		setSuction(false)
	end)
end

function InputController.Start(holdButton: GuiButton)
	InputController.usingIAS = InputController.setupIAS(holdButton)
	if not InputController.usingIAS then
		InputController.setupFallback(holdButton)
	end
	-- Focus loss must always stop suction.
	UserInputService.WindowFocusReleased:Connect(function()
		setSuction(false)
	end)
end

return InputController
