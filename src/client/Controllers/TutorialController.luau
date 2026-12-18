--!strict
-- Guidance display (V05, V06, V11).
-- * The objective is derived locally from the private state by the shared
--   Objective module (no server polling); milestones and the bonus stay on the
--   server and are never changed here.
-- * A guide beam plus a world marker point at the objective's real target,
--   resolved through the player's actual plot transform.
-- * Home is an independent local waypoint to the assigned plot entrance. It
--   works when guidance is hidden or Done, shows direction and distance, clears
--   on arrival or plot reassignment, and then the previous guidance resumes.
-- * The welcome is shown once the client has state, then acknowledged.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ZoneConfig = require(Shared.Config.ZoneConfig)
local Objective = require(Shared.Objective)
local Protocol = require(Shared.Protocol)

local StateController = require(script.Parent.StateController)
local UIController = require(script.Parent.UIController)
local Net = require(script.Parent.Net)
local HUD = require(script.Parent.Parent.UI.HUD)

local TutorialController = {}

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local GUIDE_COLOR = Color3.fromRGB(14, 92, 99) -- dark teal: readable on sand and grass
local HOME_COLOR = Color3.fromRGB(242, 154, 66)
local ARRIVE_DISTANCE = 12

local holder: Part? = nil
local beam: Beam? = nil
local a0: Attachment? = nil
local a1: Attachment? = nil
local marker: BillboardGui? = nil
local markerLabel: TextLabel? = nil

local home = { active = false, plotId = nil :: string? }

local function plotDef(id: string?): any?
	for _, d in ZoneConfig.Plots do
		if d.id == id then
			return d
		end
	end
	return nil
end

local function homePosition(plotId: string?): Vector3?
	local def = plotDef(plotId)
	return def and ZoneConfig.plotToWorld(def, ZoneConfig.PlotLayout.Entrance + Vector3.new(0, 4, 0))
end

-- Resolves an objective target to a world position using real plot transforms.
function TutorialController.targetPosition(kind: string?, id: string?): Vector3?
	local def = plotDef(StateController.myPlotId())
	if kind == "Arch" then
		return ZoneConfig.Meadow.arch + Vector3.new(0, 4, 0)
	elseif kind == "Pocket" then
		local pocket = id and ZoneConfig.PocketById[id]
		return pocket and pocket.center + Vector3.new(0, 3, 0)
	elseif kind == "Exchange" then
		return ZoneConfig.Hub.exchange.counter + Vector3.new(0, 3, 0)
	elseif kind == "Workshop" then
		return ZoneConfig.Hub.workshop.counter + Vector3.new(0, 3, 0)
	elseif not def then
		return nil
	elseif kind == "Plot" then
		return ZoneConfig.plotToWorld(def, ZoneConfig.PlotLayout.Entrance + Vector3.new(0, 4, 0))
	elseif kind == "Pen" then
		local pen = id and ZoneConfig.PlotLayout.Pens[id]
		return pen and ZoneConfig.plotToWorld(def, pen.gate + Vector3.new(0, 3, 0))
	elseif kind == "Collector" then
		return ZoneConfig.plotToWorld(def, ZoneConfig.PlotLayout.Collector + Vector3.new(0, 3, -3))
	elseif kind == "Garden" then
		local node = id and ZoneConfig.PlotLayout.Garden[id]
		return node and ZoneConfig.plotToWorld(def, node + Vector3.new(0, 3, 0))
	end
	return nil
end

local function inputKind(): string
	local mode = UserInputService.PreferredInput
	if mode == Enum.PreferredInput.Touch then
		return "Touch"
	elseif mode == Enum.PreferredInput.Gamepad then
		return "Gamepad"
	end
	return "KeyboardMouse"
end

local function isEquipped(): boolean
	local char = player.Character
	return char ~= nil and char:FindFirstChild("Vacuum") ~= nil
end

function TutorialController.objective(): any?
	local p = StateController.profile
	if not p then
		return nil
	end
	return Objective.compute(p, {
		now = StateController.serverNow(),
		input = inputKind(),
		equipped = isEquipped(),
	})
end

local function ensureGuide()
	if holder and holder.Parent and marker and marker.Parent then
		return
	end
	-- Rebuild cleanly if either half was removed (respawn, camera swap).
	if holder then
		holder:Destroy()
	end
	if marker then
		marker:Destroy()
	end
	local h = Instance.new("Part")
	h.Name = "GuidanceMarker"
	h.Anchored = true
	h.CanCollide = false
	h.CanQuery = false
	h.CanTouch = false
	h.Transparency = 1
	h.Size = Vector3.new(0.2, 0.2, 0.2)
	h.Parent = camera
	local att0 = Instance.new("Attachment")
	att0.Parent = h
	local att1 = Instance.new("Attachment")
	att1.Parent = h
	local b = Instance.new("Beam")
	b.Attachment0 = att0
	b.Attachment1 = att1
	b.LightEmission = 0.2
	b.Width0 = 1.1
	b.Width1 = 0.5
	b.FaceCamera = true
	b.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	b.TextureMode = Enum.TextureMode.Static
	b.TextureLength = 2
	b.TextureSpeed = 1.5
	b.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(0.2, 0.05), NumberSequenceKeypoint.new(1, 0.3) })
	b.Parent = h
	-- World marker at the target: label + live distance, visible through walls.
	local bb = Instance.new("BillboardGui")
	bb.Name = "TargetMarker"
	bb.Size = UDim2.fromOffset(180, 46)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 600
	bb.ResetOnSpawn = false
	local frame = Instance.new("TextLabel")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(255, 244, 222)
	frame.BackgroundTransparency = 0.05
	frame.Font = Enum.Font.GothamBold
	frame.TextSize = 16
	frame.TextWrapped = true
	frame.TextColor3 = Color3.fromRGB(41, 54, 58)
	frame.Parent = bb
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = GUIDE_COLOR
	stroke.Parent = frame
	bb.Parent = player:WaitForChild("PlayerGui")
	holder, beam, a0, a1, marker, markerLabel = h, b, att0, att1, bb, frame
end

local function hideGuide()
	if beam then
		beam.Enabled = false
	end
	if marker then
		marker.Enabled = false
	end
end

local function showGuide(target: Vector3, label: string, color: Color3, root: BasePart)
	ensureGuide()
	local from = root.Position + Vector3.new(0, -1.5, 0)
	local dir = target - from
	local dist = dir.Magnitude
	if dist < 1 then
		hideGuide()
		return
	end
	local len = math.min(dist, 18)
	;(a0 :: Attachment).WorldPosition = from + dir.Unit * 2
	;(a1 :: Attachment).WorldPosition = from + dir.Unit * len
	local b = beam :: Beam
	b.Color = ColorSequence.new(color)
	b.Enabled = dist > 14
	local m = marker :: BillboardGui
	;(holder :: Part).Position = target
	m.Adornee = holder
	m.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
	m.Enabled = dist > 10
	local l = markerLabel :: TextLabel
	l.Text = string.format("%s\n%d studs", label, math.floor(dist + 0.5))
	;(l:FindFirstChildOfClass("UIStroke") :: UIStroke).Color = color
end

local TARGET_LABEL = {
	Arch = "Meadow Entrance",
	Collector = "Resource Collector",
	Exchange = "Resource Exchange",
	Workshop = "Upgrade Workshop",
	Plot = "Your Sanctuary",
}

local function labelFor(o: any): string
	if o.targetKind == "Pocket" then
		local pocket = ZoneConfig.PocketById[o.targetId]
		return pocket and pocket.displayName or "Meadow"
	elseif o.targetKind == "Pen" then
		return Objective.penLabel(o.targetId)
	elseif o.targetKind == "Garden" then
		return "Garden"
	end
	return TARGET_LABEL[o.targetKind] or "Objective"
end

-- Home waypoint (V06). Never mutates tutorial state.
function TutorialController.toggleHome()
	if home.active then
		home.active = false
		UIController.toast("Home marker cleared.", "info")
		return
	end
	local plotId = StateController.myPlotId()
	if not homePosition(plotId) then
		UIController.toast("Your sanctuary isn't assigned yet.", "error")
		return
	end
	home.active = true
	home.plotId = plotId
	UIController.toast("Home marker set: follow the orange beam to your sanctuary entrance.", "info")
end

-- Clears the independent waypoint shown on the objective card, if any.
-- Returns true when something was cleared. Tutorial preferences are untouched.
function TutorialController.clearIndependentWaypoint(): boolean
	if home.active then
		home.active = false
		UIController.toast("Home marker cleared.", "info")
		return true
	end
	return false
end

function TutorialController.homeActive(): boolean
	return home.active
end

local function updateHome(root: BasePart): boolean
	if not home.active then
		return false
	end
	local plotId = StateController.myPlotId()
	if plotId ~= home.plotId then
		home.active = false
		UIController.toast("Your sanctuary changed; the old home marker was cleared.", "info")
		return false
	end
	local pos = homePosition(plotId)
	if not pos then
		home.active = false
		return false
	end
	local flat = Vector3.new(root.Position.X - pos.X, 0, root.Position.Z - pos.Z)
	if flat.Magnitude <= ARRIVE_DISTANCE then
		home.active = false
		UIController.toast("You're home!", "success")
		return false
	end
	showGuide(pos, "Home", HOME_COLOR, root)
	HUD.setObjective(string.format("Walking home: %d studs to your sanctuary entrance.", math.floor(flat.Magnitude)))
	return true
end

-- Welcome once the client has state; acknowledged so it never repeats (V11).
local welcomeShown = false
local function maybeWelcome()
	local p = StateController.profile
	if welcomeShown or not StateController.ready or not p or p.tutorial.welcomed then
		return
	end
	welcomeShown = true
	local input = inputKind()
	local how = if input == "Touch"
		then "Tap the Vacuum in your toolbar, then hold the Suction button on an animal."
		elseif input == "Gamepad" then "Equip the Vacuum from your toolbar, then hold RT on an animal."
		else "Press 1 to equip the Vacuum, then hold the left mouse button on an animal."
	UIController.toast("Welcome to your sanctuary! Find animals, bring them home, care for them and upgrade your vacuum. " .. how, "info")
	Net.request(Protocol.Actions.AckWelcome, {}, function(res)
		if not res.success then
			welcomeShown = false -- try again on the next state change
		end
	end)
end

-- Owner accent (V15): your own entrance is tinted locally so it stands out
-- from the other sanctuaries. Only this client's view changes.
local OWN_ROOF = Color3.fromRGB(46, 196, 182)
local accented: Instance? = nil
local function refreshOwnerAccent()
	local plotId = StateController.myPlotId()
	local world = workspace:FindFirstChild("World")
	local plots = world and world:FindFirstChild("Plots")
	local m = plots and plotId and plots:FindFirstChild(plotId)
	if m == accented then
		return
	end
	if accented then
		for _, d in accented:GetDescendants() do
			if d:IsA("BasePart") and d.Name == "ArchRoof" then
				d.Color = Color3.fromRGB(242, 154, 66)
			end
		end
	end
	accented = m
	if m then
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") and d.Name == "ArchRoof" then
				d.Color = OWN_ROOF
			end
		end
	end
end

function TutorialController.Start()
	StateController.Changed:Connect(refreshOwnerAccent)
	refreshOwnerAccent()
	StateController.Changed:Connect(maybeWelcome)
	maybeWelcome()
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.25 then
			return
		end
		acc = 0
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and updateHome(root) then
			return
		end
		local o = TutorialController.objective()
		HUD.setObjective(o and o.text)
		local pos = if o then TutorialController.targetPosition(o.targetKind, o.targetId) else nil
		if o and pos and root then
			showGuide(pos, labelFor(o), GUIDE_COLOR, root)
		else
			hideGuide()
		end
	end)
end

return TutorialController
