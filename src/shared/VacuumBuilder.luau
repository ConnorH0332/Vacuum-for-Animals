--!strict
-- Builds the original vacuum equipment from primitives: a handheld nozzle Tool
-- and a backpack unit. Appearance tiers follow the motor level:
--   1 Starter (teal), 2 Turbo (orange reinforcement bands),
--   3 Industrial (blue fins), 4 Amber Coil (amber coil rings).
-- Appearance is cosmetic; authoritative stats come from Stats.derive.

local VacuumBuilder = {}

local TEAL = Color3.fromRGB(39, 184, 161)
local DEEP_TEAL = Color3.fromRGB(20, 107, 103)
local ORANGE = Color3.fromRGB(242, 154, 66)
local CREAM = Color3.fromRGB(255, 244, 222)
local HOSE = Color3.fromRGB(62, 66, 70)
local BLUE = Color3.fromRGB(70, 130, 220)
local AMBER = Color3.fromRGB(255, 184, 60)

local function part(name: string, size: Vector3, color: Color3, shape: Enum.PartType?, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if shape then
		p.Shape = shape
	end
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

local function attach(base: BasePart, p: BasePart, offset: CFrame, parent: Instance)
	p.CFrame = base.CFrame * offset
	local w = Instance.new("WeldConstraint")
	w.Part0 = base
	w.Part1 = p
	w.Parent = p
	p.Parent = parent
end

-- Cylinder helper: axis along local Z (forward) for nozzle pieces.
local function cylZ(name: string, diameter: number, length: number, color: Color3, material: Enum.Material?): (Part, CFrame)
	local p = part(name, Vector3.new(length, diameter, diameter), color, Enum.PartType.Cylinder, material)
	return p, CFrame.Angles(0, math.rad(90), 0)
end

function VacuumBuilder.buildTool(motorLevel: number): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Vacuum"
	tool.ToolTip = "Hold to vacuum animals"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.ManualActivationOnly = true
	-- Grip: handle held in the right hand, nozzle pointing forward.
	tool.Grip = CFrame.new(0, 0, 0.4)
	tool:SetAttribute("MotorLevel", motorLevel)

	local handle = part("Handle", Vector3.new(0.45, 0.6, 1.1), ORANGE)
	handle.CFrame = CFrame.new()
	handle.Parent = tool

	local tube, rot = cylZ("Tube", 0.55, 2.0, TEAL)
	attach(handle, tube, CFrame.new(0, 0.1, -1.4) * rot, tool)
	local collar, rot2 = cylZ("Collar", 0.7, 0.3, DEEP_TEAL)
	attach(handle, collar, CFrame.new(0, 0.1, -0.5) * rot2, tool)
	local mouth, rot3 = cylZ("Mouth", 1.05, 0.4, ORANGE)
	attach(handle, mouth, CFrame.new(0, 0.1, -2.5) * rot3, tool)
	local inner, rot4 = cylZ("MouthInner", 0.8, 0.42, Color3.fromRGB(30, 40, 44))
	attach(handle, inner, CFrame.new(0, 0.1, -2.5) * rot4, tool)
	local trigger = part("Trigger", Vector3.new(0.15, 0.35, 0.2), CREAM)
	attach(handle, trigger, CFrame.new(0, -0.4, -0.2), tool)

	if motorLevel >= 2 then
		local band, r = cylZ("TurboBand", 0.66, 0.18, ORANGE)
		attach(handle, band, CFrame.new(0, 0.1, -1.9) * r, tool)
	end
	if motorLevel >= 3 then
		for i, x in { -0.42, 0.42 } do
			local fin = part("BlueFin" .. i, Vector3.new(0.1, 0.45, 0.9), BLUE)
			attach(handle, fin, CFrame.new(x, 0.1, -1.4), tool)
		end
	end
	if motorLevel >= 4 then
		local tip, r = cylZ("AmberTip", 1.15, 0.15, AMBER, Enum.Material.Neon)
		attach(handle, tip, CFrame.new(0, 0.1, -2.72) * r, tool)
	end

	local mouthAtt = Instance.new("Attachment")
	mouthAtt.Name = "MouthAttachment"
	mouthAtt.Position = Vector3.new(0, 0.1, -2.75)
	mouthAtt.Parent = handle
	local hoseAtt = Instance.new("Attachment")
	hoseAtt.Name = "HoseAttachment"
	hoseAtt.Position = Vector3.new(0, 0, 0.55)
	hoseAtt.Parent = handle
	return tool
end

-- Backpack unit; PrimaryPart "PackRoot" is welded to the torso by the server.
function VacuumBuilder.buildPack(motorLevel: number): Model
	local model = Instance.new("Model")
	model.Name = "VacuumPack"
	local root = part("PackRoot", Vector3.new(1.6, 1.9, 0.8), TEAL)
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root

	local lid = part("Lid", Vector3.new(1.7, 0.3, 0.9), DEEP_TEAL)
	attach(root, lid, CFrame.new(0, 1.05, 0), model)
	-- Motor housing (orange) with fan.
	local motor = part("Motor", Vector3.new(0.5, 1.1, 1.1), ORANGE, Enum.PartType.Cylinder)
	attach(root, motor, CFrame.new(0, 0.35, 0.55) * CFrame.Angles(0, math.rad(90), 0), model)
	local fan = part("Fan", Vector3.new(0.08, 0.9, 0.12), Color3.fromRGB(50, 56, 60))
	attach(root, fan, CFrame.new(0, 0.35, 0.82), model)
	local fan2 = part("Fan2", Vector3.new(0.9, 0.08, 0.12), Color3.fromRGB(50, 56, 60))
	attach(root, fan2, CFrame.new(0, 0.35, 0.82), model)
	-- Transparent transport chamber with fill indicator.
	local chamber = part("Chamber", Vector3.new(1.2, 0.65, 0.65), Color3.fromRGB(190, 240, 236), Enum.PartType.Cylinder, Enum.Material.Glass)
	chamber.Transparency = 0.45
	attach(root, chamber, CFrame.new(0.95, -0.2, 0.1) * CFrame.Angles(0, 0, math.rad(90)), model)
	local fill = part("ChamberFill", Vector3.new(0.4, 0.5, 0.5), Color3.fromRGB(255, 220, 120), Enum.PartType.Cylinder, Enum.Material.Neon)
	fill.Transparency = 0.2
	attach(root, fill, CFrame.new(0.95, -0.5, 0.1) * CFrame.Angles(0, 0, math.rad(90)), model)
	-- Battery lights on the back.
	for i = 1, 3 do
		local light = part("BatteryLight" .. i, Vector3.new(0.22, 0.22, 0.1), Color3.fromRGB(120, 255, 160), nil, Enum.Material.Neon)
		attach(root, light, CFrame.new(-0.45 + (i - 1) * 0.45, -0.6, 0.45), model)
	end
	-- Cream straps over the shoulders (front side of the pack).
	for i, x in { -0.5, 0.5 } do
		local strap = part("Strap" .. i, Vector3.new(0.25, 2.0, 0.12), CREAM)
		attach(root, strap, CFrame.new(x, 0, -0.45), model)
	end

	if motorLevel >= 2 then
		for i, y in { 0.55, -0.55 } do
			local band = part("TurboBand" .. i, Vector3.new(1.7, 0.16, 0.86), ORANGE)
			attach(root, band, CFrame.new(0, y, 0), model)
		end
	end
	if motorLevel >= 3 then
		for i, x in { -0.95, 0.95 } do
			local fin = part("IndustrialFin" .. i, Vector3.new(0.12, 1.3, 0.6), BLUE)
			attach(root, fin, CFrame.new(x * (if x < 0 then 1 else 1.25), 0.3, 0.2), model)
		end
	end
	if motorLevel >= 4 then
		for i = 1, 3 do
			local ring = part("AmberCoil" .. i, Vector3.new(0.12, 1.25, 1.25), AMBER, Enum.PartType.Cylinder, Enum.Material.Neon)
			attach(root, ring, CFrame.new(0, 0.35, 0.45 + i * 0.12) * CFrame.Angles(0, math.rad(90), 0), model)
		end
	end

	local hoseStart = Instance.new("Attachment")
	hoseStart.Name = "HoseStart"
	hoseStart.Position = Vector3.new(0.7, -0.85, -0.2)
	hoseStart.Parent = root
	model:SetAttribute("MotorLevel", motorLevel)
	return model
end

-- Builds the hose beam between the pack and the nozzle.
function VacuumBuilder.buildHose(packRoot: BasePart, handle: BasePart): Beam?
	local a0 = packRoot:FindFirstChild("HoseStart") :: Attachment?
	local a1 = handle:FindFirstChild("HoseAttachment") :: Attachment?
	if not a0 or not a1 then
		return nil
	end
	local beam = Instance.new("Beam")
	beam.Name = "Hose"
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Width0 = 0.32
	beam.Width1 = 0.32
	beam.Color = ColorSequence.new(HOSE)
	beam.LightInfluence = 1
	beam.Segments = 12
	beam.CurveSize0 = -1.2
	beam.CurveSize1 = 0.8
	beam.FaceCamera = true
	beam.Texture = ""
	beam.Transparency = NumberSequence.new(0)
	beam.Parent = packRoot
	return beam
end

return VacuumBuilder
