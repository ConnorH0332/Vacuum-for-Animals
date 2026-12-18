--!strict
-- Client side of suction: action state machine, aim intent (8-12 Hz),
-- reticle, local cosmetic hover preview, capture HUD and feedback.
-- Nothing here decides success; completion shows only on server confirmation.
--
-- States: Loading, Ready, SuctionActive, BatteryDepleted, MenuOpen, Respawning

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local Protocol = require(Shared.Protocol)

local Net = require(script.Parent.Net)
local StateController = require(script.Parent.StateController)
local InputController = require(script.Parent.InputController)
local UIController = require(script.Parent.UIController)
local AudioController = require(script.Parent.AudioController)
local FXController = require(script.Parent.FXController)
local HUD = require(script.Parent.Parent.UI.HUD)

local VacuumController = {}

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

VacuumController.state = "Loading"
local sessionId = 0
local aimSeq = 0
local needFreshHold = false
local lastFeedback: any = nil
local lastFeedbackAt = 0
local currentAim = Vector3.new(0, 0, -1)
local highlight: Highlight? = nil
local lastLowBeep = 0

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function setState(s: string)
	VacuumController.state = s
end

local function tool(): Tool?
	local char = player.Character
	local t = char and char:FindFirstChild("Vacuum")
	return if t and t:IsA("Tool") then t else nil
end

function VacuumController.isEquipped(): boolean
	return tool() ~= nil
end

local function hrp(): BasePart?
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Screen point used for aiming: the mouse on keyboard/mouse, center otherwise.
local function aimScreenPoint(): Vector2
	if UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse and UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter then
		return UserInputService:GetMouseLocation()
	end
	return camera.ViewportSize / 2
end

local function computeAim(): (Vector3, Vector3?)
	local root = hrp()
	local sp = aimScreenPoint()
	local ray = camera:ViewportPointToRay(sp.X, sp.Y)
	local char = player.Character
	rayParams.FilterDescendantsInstances = { char :: any }
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 250, rayParams)
	local point = if hit then hit.Position else ray.Origin + ray.Direction * 120
	local origin: Vector3
	local t = tool()
	local handle = t and t:FindFirstChild("Handle")
	local mouth = handle and handle:FindFirstChild("MouthAttachment") :: Attachment?
	if mouth then
		origin = mouth.WorldPosition
	elseif root then
		origin = root.Position + Vector3.new(0, 1.2, 0)
	else
		origin = ray.Origin
	end
	local dir = point - origin
	if dir.Magnitude < 0.5 then
		dir = ray.Direction
	end
	return dir.Unit, origin
end

local function sendBegin()
	-- Monotonic across respawns and client restarts (server rejects old ids).
	sessionId = math.max(sessionId + 1, math.floor(workspace:GetServerTimeNow() * 10) % 2 ^ 40)
	aimSeq = 0
	local aim = computeAim()
	currentAim = aim
	Net.Remotes.SuctionIntent:FireServer({ op = "Begin", sessionId = sessionId, aim = aim })
	setState("SuctionActive")
	lastFeedback = nil
	lastFeedbackAt = os.clock()
end

local function sendEnd()
	if VacuumController.state == "SuctionActive" then
		Net.Remotes.SuctionIntent:FireServer({ op = "End", sessionId = sessionId })
		setState("Ready")
	end
	-- V12: cancel / release / death stop the motor loop immediately.
	AudioController.stopLoops()
end

function VacuumController.stop(reason: string?)
	sendEnd()
	if InputController.isSuctionHeld() then
		needFreshHold = true
	end
	local _ = reason
end

local function onSuctionInput(held: boolean)
	if not held then
		needFreshHold = false
		sendEnd()
		if VacuumController.state == "BatteryDepleted" then
			setState("Ready") -- release lets it recharge; start still needs >= MinToStart
		end
		return
	end
	if needFreshHold or not StateController.ready then
		return
	end
	if UIController.isModalOpen() or VacuumController.state == "MenuOpen" then
		return
	end
	if not VacuumController.isEquipped() then
		if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
			-- The touch hold button equips automatically for convenience.
			local bp = player:FindFirstChildOfClass("Backpack")
			local t = bp and bp:FindFirstChild("Vacuum")
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if t and hum then
				hum:EquipTool(t :: Tool)
			end
		end
		return
	end
	local rt = StateController.runtime
	if rt and rt.battery < GameConfig.Battery.MinToStart then
		UIController.toast(Protocol.message("BatteryLow"), "error")
		AudioController.play("batteryLow")
		return
	end
	sendBegin()
end

local function findWildModel(entityId: string?): Model?
	if not entityId then
		return nil
	end
	local runtime = workspace:FindFirstChild("Runtime")
	local wild = runtime and runtime:FindFirstChild("WildCreatures")
	if not wild then
		return nil
	end
	for _, m in wild:GetChildren() do
		if m:GetAttribute("EntityId") == entityId then
			return m :: Model
		end
	end
	return nil
end

local function setHighlight(model: Model?, valid: boolean)
	if not model then
		if highlight then
			highlight.Adornee = nil
			highlight.Enabled = false
		end
		return
	end
	if not highlight then
		local h = Instance.new("Highlight")
		h.FillTransparency = 0.85
		h.OutlineTransparency = 0.1
		h.DepthMode = Enum.HighlightDepthMode.Occluded
		h.Parent = player:WaitForChild("PlayerGui")
		highlight = h
	end
	local h = highlight :: Highlight
	h.Adornee = model
	h.Enabled = true
	h.OutlineColor = if valid then Color3.fromRGB(39, 184, 161) else Color3.fromRGB(242, 154, 66)
	h.FillColor = h.OutlineColor
end

-- Cosmetic local preview while not suctioning (never authoritative).
local function localHover(): (Model?, string?, string?)
	local root = hrp()
	local runtime = workspace:FindFirstChild("Runtime")
	local wild = runtime and runtime:FindFirstChild("WildCreatures")
	if not root or not wild or not StateController.runtime then
		return nil, nil, nil
	end
	local aim, origin = computeAim()
	local o = origin or root.Position
	local stats = StateController.runtime.stats
	local best, bestScore, bestStatus = nil, math.huge, nil
	local cosCone = math.cos(math.rad(GameConfig.Capture.ConeHalfAngle))
	for _, m in wild:GetChildren() do
		local pp = (m :: Model).PrimaryPart
		if pp then
			local to = pp.Position - o
			local dist = to.Magnitude
			if dist > 0.1 and dist <= stats.range * 1.6 then
				local dot = to.Unit:Dot(aim)
				if dot >= cosCone then
					local score = math.deg(math.acos(math.clamp(dot, -1, 1))) * 10 + dist * 0.05
					if score < bestScore then
						local sp = SpeciesConfig.ById[m:GetAttribute("SpeciesId") :: string]
						local status: string? = nil
						if dist > stats.range then
							status = Protocol.message("OutOfRange")
						elseif sp and stats.power + 1e-6 < sp.minPower then
							status = Protocol.message("NeedsPower")
						elseif sp and StateController.profile and sp.packSlots > stats.capacity - ProfileSchema.backpackSlotsUsed(StateController.profile) then
							status = Protocol.message("NoCapacity")
						end
						best, bestScore, bestStatus = m, score, status
					end
				end
			end
		end
	end
	return best :: Model?, best and best:GetAttribute("SpeciesId") :: string?, bestStatus
end

local function onFeedback(fb: any)
	if type(fb) ~= "table" then
		return
	end
	local kind = fb.kind
	if fb.battery then
		StateController.setBattery(fb.battery, fb.batteryMax, fb.batterySeq)
		-- V07: a depleted notice that arrived after the player already let go
		-- must not pin the HUD at "Empty" while the battery recharges.
		if kind == "battery" and VacuumController.state == "BatteryDepleted" and not InputController.isSuctionHeld() then
			setState("Ready")
		end
	end
	if kind == "tick" then
		if fb.sessionId ~= sessionId then
			return
		end
		lastFeedback = fb
		lastFeedbackAt = os.clock()
	elseif kind == "ended" then
		if fb.sessionId == sessionId and VacuumController.state == "SuctionActive" then
			setState(if fb.reason == "BatteryDepleted" then "BatteryDepleted" else "Ready")
			needFreshHold = InputController.isSuctionHeld()
		end
		if fb.reason == "BatteryDepleted" then
			UIController.toast(Protocol.message("BatteryDepleted"), "error")
			AudioController.play("batteryLow")
		end
		lastFeedback = nil
		AudioController.setMotor(false)
	elseif kind == "rejected" then
		if fb.sessionId == sessionId then
			setState("Ready")
			needFreshHold = InputController.isSuctionHeld()
			if fb.message and fb.message ~= "" then
				UIController.toast(fb.message, "error")
			end
		end
	elseif kind == "success" then
		local s = SpeciesConfig.ById[fb.speciesId]
		local text = string.format("+1 %s · +%d slot%s", s.displayName, fb.slots, if fb.slots > 1 then "s" else "")
		if fb.firstDiscovery then
			text ..= " · New journal entry!"
		end
		UIController.toast(text, if s.rarity == "Rare" then "rare" else "success")
		AudioController.play(if s.rarity == "Rare" then "rareChime" else "capturePop")
		local cap = StateController.capacity()
		if fb.slotsUsed and fb.slotsUsed >= cap then
			UIController.toast("Backpack full! Return to your sanctuary.", "info")
			AudioController.play("bagFull")
		end
	elseif kind == "failed" then
		UIController.toast(fb.message or Protocol.message(fb.code), "error")
	end
end

function VacuumController.Start()
	InputController.SuctionChanged:Connect(onSuctionInput)
	Net.Remotes.CaptureFeedback.OnClientEvent:Connect(onFeedback)
	UIController.ModalChanged:Connect(function(open)
		if open then
			VacuumController.stop("MenuOpen")
			setState("MenuOpen")
		else
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if not StateController.ready then
				setState("Loading")
			elseif not hum or hum.Health <= 0 then
				setState("Respawning")
			else
				setState("Ready")
			end
			needFreshHold = InputController.isSuctionHeld()
		end
	end)
	StateController.Changed:Connect(function()
		if VacuumController.state == "Loading" and StateController.ready then
			setState("Ready")
		end
	end)
	player.CharacterAdded:Connect(function(char)
		setState(if StateController.ready then "Ready" else "Loading")
		needFreshHold = InputController.isSuctionHeld()
		local hum = char:WaitForChild("Humanoid") :: Humanoid
		hum.Died:Connect(function()
			sendEnd()
			setState("Respawning")
		end)
		char.ChildRemoved:Connect(function(c)
			if c.Name == "Vacuum" then
				VacuumController.stop("Unequip")
			end
		end)
	end)

	local aimAcc = 0
	RunService.RenderStepped:Connect(function(dt)
		local equipped = VacuumController.isEquipped()
		local active = VacuumController.state == "SuctionActive"
		-- Keepalive + aim updates at ~10 Hz while active.
		if active then
			aimAcc += dt
			currentAim = computeAim()
			if aimAcc >= 0.1 then
				aimAcc = 0
				aimSeq += 1
				Net.Remotes.AimUpdate:FireServer({ sessionId = sessionId, seq = aimSeq, dir = currentAim })
			end
			if os.clock() - lastFeedbackAt > 1.5 then
				-- Server went silent: stop rather than risk a stuck session.
				VacuumController.stop("Stale")
			end
		end
		FXController.setLocalAim(active, currentAim)

		-- Reticle + HUD.
		local pt = aimScreenPoint()
		local usePoint = UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
		local screenPos = if usePoint then pt else nil
		if not equipped or UIController.isModalOpen() then
			HUD.setReticle(false, screenPos, "idle")
			HUD.setCapture(nil)
			setHighlight(nil, false)
			return
		end
		if active and lastFeedback then
			local fb = lastFeedback
			local primary = nil
			local extra = 0
			for _, t in fb.targets or {} do
				if t.primary or not primary then
					primary = t
				end
			end
			extra = math.max(0, #(fb.targets or {}) - 1)
			local maxProg = 0
			for _, t in fb.targets or {} do
				maxProg = math.max(maxProg, t.progress)
			end
			AudioController.setMotor(true, maxProg)
			if primary then
				HUD.setReticle(true, screenPos, "valid")
				HUD.setCapture({ speciesId = primary.speciesId, progress = primary.progress, extra = extra })
				setHighlight(findWildModel(primary.entityId), true)
				FXController.setPulling(fb.targets)
			elseif fb.hover then
				local warn = if fb.warning and fb.warning ~= "" then Protocol.message(fb.warning) else nil
				HUD.setReticle(true, screenPos, if warn then "invalid" else "valid")
				HUD.setCapture({ speciesId = fb.hover.speciesId, warning = warn })
				setHighlight(findWildModel(fb.hover.entityId), warn == nil)
				FXController.setPulling(nil)
			else
				local warn = if fb.warning and fb.warning ~= "" then Protocol.message(fb.warning) else nil
				HUD.setReticle(true, screenPos, if warn then "invalid" else "idle")
				HUD.setCapture(nil)
				setHighlight(nil, false)
				FXController.setPulling(nil)
			end
		else
			if active then
				AudioController.setMotor(true, 0)
			else
				AudioController.setMotor(false)
			end
			FXController.setPulling(nil)
			local model, speciesId, status = localHover()
			if model and speciesId then
				HUD.setReticle(true, screenPos, if status then "invalid" else "valid")
				HUD.setCapture({ speciesId = speciesId, warning = status })
				setHighlight(model, status == nil)
			else
				HUD.setReticle(true, screenPos, "idle")
				HUD.setCapture(nil)
				setHighlight(nil, false)
			end
		end
		-- Low battery beep (rate limited).
		local rt = StateController.runtime
		if active and rt and rt.battery / math.max(1, rt.batteryMax) < GameConfig.Battery.LowWarningFraction and os.clock() - lastLowBeep > 2 then
			lastLowBeep = os.clock()
			AudioController.play("batteryLow")
			HUD.flashBattery() -- visual equivalent of the beep
		end
	end)
end

return VacuumController
