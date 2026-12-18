--!strict
-- Shows the current tutorial objective (derived on the server) with dynamic
-- detail text and a guide beam toward the target. Hiding guidance never
-- changes the step or the one-time bonus.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local TutorialConfig = require(Shared.Config.TutorialConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ResourceConfig = require(Shared.Config.ResourceConfig)
local GameConfig = require(Shared.Config.GameConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local MathUtil = require(Shared.MathUtil)

local StateController = require(script.Parent.StateController)
local HUD = require(script.Parent.Parent.UI.HUD)

local TutorialController = {}

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local beamHolder: Part? = nil
local beam: Beam? = nil
local a0: Attachment? = nil
local a1: Attachment? = nil

local function plotDef(): any?
	local id = StateController.myPlotId()
	for _, d in ZoneConfig.Plots do
		if d.id == id then
			return d
		end
	end
	return nil
end

local function firstAnimal(p: any, location: string, needState: string?): any?
	for _, id in ProfileSchema.sortedIds(p.animals) do
		local a = p.animals[id]
		if a.location == location and (needState == nil or a.careState == needState) then
			return a
		end
	end
	return nil
end

local function targetPosition(target: string?): Vector3?
	local def = plotDef()
	if target == "MeadowArch" then
		return ZoneConfig.Meadow.arch + Vector3.new(0, 4, 0)
	elseif target == "Shrubs" then
		return ZoneConfig.PocketById.Shrubs.center + Vector3.new(0, 3, 0)
	elseif target == "Hill" then
		return ZoneConfig.PocketById.Hill.center + Vector3.new(0, 3, 0)
	elseif target == "Exchange" then
		return ZoneConfig.Hub.exchange.counter + Vector3.new(0, 3, 0)
	elseif target == "Workshop" then
		return ZoneConfig.Hub.workshop.counter + Vector3.new(0, 3, 0)
	elseif def and target == "OwnPlot" then
		return ZoneConfig.plotToWorld(def, ZoneConfig.PlotLayout.Entrance + Vector3.new(0, 4, 0))
	elseif def and target == "OwnPen" then
		return ZoneConfig.plotToWorld(def, ZoneConfig.PlotLayout.Pens.pen_1.gate + Vector3.new(0, 3, 0))
	elseif def and target == "OwnCollector" then
		return ZoneConfig.plotToWorld(def, ZoneConfig.PlotLayout.Collector + Vector3.new(0, 3, -3))
	end
	return nil
end

-- Objective text with live details (slots, timers, amounts).
function TutorialController.objective(): (string?, string?)
	local p = StateController.profile
	if not p then
		return nil, nil
	end
	local t = p.tutorial
	if t.guidanceHidden or t.step == "Done" then
		return nil, nil
	end
	local idx = TutorialConfig.Index[t.step]
	local step = idx and TutorialConfig.Steps[idx]
	if not step then
		return nil, nil
	end
	local text = step.text
	local now = StateController.serverNow()
	if t.step == "ReturnToPlot" then
		text = string.format("Backpack slots: %d/%d. Return to your sanctuary.", StateController.slotsUsed(), StateController.capacity())
	elseif t.step == "PlaceAnimal" then
		text = "Open the pen manager, choose your Cottonbun, then place it into a pen."
	elseif t.step == "FeedAnimal" then
		local a = firstAnimal(p, "Habitat", "NeedsFeed")
		if a then
			local sp = SpeciesConfig.ById[a.speciesId]
			text = string.format("Feed your %s. Produce ready in %d seconds.", sp.displayName, sp.productionSeconds)
		else
			local prod = firstAnimal(p, "Habitat", "Producing")
			if prod and prod.readyAt then
				local sp = SpeciesConfig.ById[prod.speciesId]
				local r = ResourceConfig.ById[sp.outputResourceId]
				text = string.format("%s ready in %s.", r.pluralName, MathUtil.formatSeconds(prod.readyAt - now))
			end
		end
	elseif t.step == "CollectResource" then
		local prod = firstAnimal(p, "Habitat", nil)
		if prod then
			local sp = SpeciesConfig.ById[prod.speciesId]
			local r = ResourceConfig.ById[sp.outputResourceId]
			if prod.readyAt and prod.readyAt > now and prod.careState == "Producing" then
				text = string.format("%s ready in %s.", r.pluralName, MathUtil.formatSeconds(prod.readyAt - now))
			else
				text = string.format("Collect your %s.", r.pluralName)
			end
		end
	elseif t.step == "SellResource" then
		local total = 0
		local value = 0
		for id, n in p.resources do
			local r = ResourceConfig.ById[id]
			if r and n > 0 then
				total += n
				value += n * r.unitPrice
			end
		end
		if total > 0 then
			text = string.format("Sell at the Resource Exchange: +%d Coins", value)
			if not t.bonusClaimed then
				text ..= string.format(" · First-cycle bonus +%d Coins", GameConfig.Tutorial.BonusCoins)
			end
		end
	elseif t.step == "BuyMotor2" then
		text = string.format("Upgrade to Motor Level 2 to catch Woolbleat. (%d Coins)", p.coins)
	end
	return text, step.target
end

local function ensureBeam()
	if beamHolder and beamHolder.Parent then
		return
	end
	local h = Instance.new("Part")
	h.Name = "TutorialGuide"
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
	b.Color = ColorSequence.new(Color3.fromRGB(242, 154, 66))
	b.LightEmission = 0.6
	b.Width0 = 0.6
	b.Width1 = 0.6
	b.FaceCamera = true
	b.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	b.TextureMode = Enum.TextureMode.Static
	b.TextureLength = 2
	b.TextureSpeed = 1.5
	b.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(0.2, 0.2), NumberSequenceKeypoint.new(1, 0.4) })
	b.Parent = h
	beamHolder, beam, a0, a1 = h, b, att0, att1
end

function TutorialController.Start()
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.25 then
			return
		end
		acc = 0
		local text, target = TutorialController.objective()
		HUD.setObjective(text)
		local pos = if text then targetPosition(target) else nil
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if pos and root and (root.Position - pos).Magnitude > 14 then
			ensureBeam()
			local from = root.Position + Vector3.new(0, -1.5, 0)
			-- Short guide segment pointing toward the target (not a full line).
			local dir = (pos - from)
			local len = math.min(dir.Magnitude, 18)
			local to = from + dir.Unit * len
			;(a0 :: Attachment).WorldPosition = from + dir.Unit * 2
			;(a1 :: Attachment).WorldPosition = to
			;(beam :: Beam).Enabled = true
		elseif beam then
			beam.Enabled = false
		end
	end)
end

return TutorialController
