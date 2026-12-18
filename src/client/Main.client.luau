--!strict
-- Client bootstrap: wires controllers, HUD and panels. All gameplay authority
-- stays on the server; the client renders state and sends intents.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")

local Controllers = script.Parent:WaitForChild("Controllers")
local UIFolder = script.Parent:WaitForChild("UI")

local Net = require(Controllers.Net)
local StateController = require(Controllers.StateController)
local UIController = require(Controllers.UIController)
local AudioController = require(Controllers.AudioController)
local InputController = require(Controllers.InputController)
local FXController = require(Controllers.FXController)
local VacuumController = require(Controllers.VacuumController)
local CameraController = require(Controllers.CameraController)
local InteractionController = require(Controllers.InteractionController)
local TutorialController = require(Controllers.TutorialController)

local HUD = require(UIFolder.HUD)
local Confirm = require(UIFolder.Confirm)
local InventoryPanel = require(UIFolder.InventoryPanel)
local PenPanel = require(UIFolder.PenPanel)
local StationPanels = require(UIFolder.StationPanels)
local JSPanels = require(UIFolder.JournalSettingsPanels)

local player = Players.LocalPlayer

-- The default backpack hotbar stays enabled so the Vacuum tool can be
-- equipped with 1 / gamepad / tap like any tool.
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, true)
end)

Net.Start()
StateController.Start()
UIController.Init()
local gui = UIController.gui :: ScreenGui

local function returnHome()
	-- Toggles a local waypoint to the assigned plot entrance (V06).
	TutorialController.toggleHome()
end

local refs = HUD.build(gui, {
	onBackpack = function()
		UIController.toggle("inventory")
	end,
	onJournal = function()
		UIController.toggle("journal")
	end,
	onHome = returnHome,
	onSettings = function()
		UIController.toggle("settings")
	end,
	onHideTutorial = function()
		-- The objective card's Hide button acts on whatever the card shows: an
		-- active independent waypoint (Home / map guide) is cleared without
		-- touching the saved tutorial-guidance preference.
		if TutorialController.clearIndependentWaypoint() then
			return
		end
		local p = StateController.profile
		if p then
			Net.request("HideTutorial", { hidden = not p.tutorial.guidanceHidden }, function(res)
				UIController.showResult(res)
			end)
		end
	end,
})
Confirm.build(gui)

local deps = {
	UIController = UIController,
	StateController = StateController,
	Net = Net,
	Confirm = Confirm,
	Audio = AudioController,
}
UIController.register("inventory", InventoryPanel(deps))
UIController.register("pen", PenPanel(deps))
UIController.register("collector", StationPanels.collector(deps))
UIController.register("exchange", StationPanels.exchange(deps))
UIController.register("workshop", StationPanels.workshop(deps))
UIController.register("journal", JSPanels.journal(deps))
UIController.register("settings", JSPanels.settings(deps))

UIController.Start()
AudioController.Start()
InputController.Start(refs.hold)
FXController.Start()
VacuumController.Start()
CameraController.Start()
InteractionController.Start()
TutorialController.Start()

InputController.Pressed:Connect(function(name)
	if name == "Backpack" then
		UIController.toggle("inventory")
	elseif name == "Journal" then
		UIController.toggle("journal")
	elseif name == "Close" then
		if Confirm.isOpen() then
			Confirm.hide()
		else
			UIController.close()
		end
	end
end)

-- HUD from state.
local function refreshHUD()
	local p = StateController.profile
	local rt = StateController.runtime
	if not p or not rt then
		return
	end
	HUD.setCoins(p.coins)
	local count = 0
	for _, a in p.animals do
		if a.location == "Backpack" then
			count += 1
		end
	end
	HUD.setSlots(StateController.slotsUsed(), StateController.capacity(), count)
	HUD.setBattery(rt.battery, rt.batteryMax, VacuumController.state == "BatteryDepleted")
end
StateController.Changed:Connect(refreshHUD)

-- Battery streams separately at a low rate; refresh the bar each frame-ish.
task.spawn(function()
	while true do
		task.wait(0.15)
		local rt = StateController.runtime
		if rt then
			HUD.setBattery(rt.battery, rt.batteryMax, VacuumController.state == "BatteryDepleted")
		end
	end
end)

-- Input hints + touch hold button by preferred input.
local function refreshInputMode()
	local mode = UserInputService.PreferredInput
	local equipped = VacuumController.isEquipped()
	HUD.showHold(mode == Enum.PreferredInput.Touch)
	local hintsOn = not StateController.profile or StateController.profile.settings.showHints ~= false
	if not hintsOn then
		HUD.setHints("")
	elseif mode == Enum.PreferredInput.Gamepad then
		HUD.setHints(if equipped then "RT Hold suction · X Interact · Y Backpack · B Close" else "Equip the vacuum (DPad) · Y Backpack")
	elseif mode == Enum.PreferredInput.Touch then
		HUD.setHints("")
	else
		HUD.setHints(if equipped then "Hold LMB: Suction · E: Interact · B: Backpack · J: Journal" else "Press 1 to equip the vacuum · B: Backpack · J: Journal")
	end
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refreshInputMode)
StateController.Changed:Connect(refreshInputMode)
local function watchCharacter(char: Model)
	char.ChildAdded:Connect(refreshInputMode)
	char.ChildRemoved:Connect(refreshInputMode)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	if hum then
		-- V09: death closes any confirm / modal / station and clears focus.
		hum.Died:Connect(function()
			Confirm.hide()
			UIController.resetForDeath()
		end)
	end
end
player.CharacterAdded:Connect(function(char)
	-- A new life always starts without a modal (covers resets without Died).
	Confirm.hide()
	UIController.resetForDeath()
	watchCharacter(char)
end)
if player.Character then
	task.spawn(watchCharacter, player.Character)
end
refreshInputMode()

-- V04: responsive HUD on safe-area size, input mode and modal changes.
local function relayout()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local modal = UIController.isModalOpen() or Confirm.isOpen()
	HUD.layout(gui.AbsoluteSize, touch, modal)
	-- Touch thumbstick / jump would sit on top of a full-screen panel.
	UserInputService.ModalEnabled = touch and modal and HUD.isCompact()
	UIController.layoutBanner(HUD.isCompact(), gui.AbsoluteSize)
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(relayout)
UIController.ModalChanged:Connect(function()
	task.defer(relayout)
end)
relayout()

UIController.banner("info", "Loading your sanctuary…")
