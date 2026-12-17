--!strict
-- Builds original primitive-based creature models from code (no external
-- assets). Shared so the server spawns them and the client can build journal
-- / inventory previews from the same recipe.
--
-- Model contract (also used by templates swapped in later):
--   Model "<speciesId>" with PrimaryPart "Root": invisible, anchored, sized to
--   the species envelope (W x H x L), CanQuery = true, CanCollide = false.
--   Root center sits envelope.Y / 2 above the floor; forward is -Z.
--   "BodyPivot" (invisible) is welded to Root by Weld "BodyWeld"; visual parts
--   are welded to BodyPivot. Welds named Ear*/Tail*/Leg* are wiggled by the
--   client animator. Visual parts never collide or block queries.
--
-- Replacement point: to use authored meshes, put a Model named by species ID
-- under ServerStorage.Templates.CreatureModels following the same contract;
-- CreatureBuilder.build prefers a template when one exists (server only).

local SpeciesConfig = require(script.Parent.Config.SpeciesConfig)

local CreatureBuilder = {}

type Ctx = { model: Model, pivot: BasePart, root: BasePart }

local SMOOTH = Enum.Material.SmoothPlastic

local function newPart(name: string, size: Vector3, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material or SMOOTH
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

-- Adds a welded part. kind: "ball" (ellipsoid), "cyl" (cylinder along Y),
-- "block", "wedge".
local function add(ctx: Ctx, name: string, kind: string, size: Vector3, color: Color3, offset: CFrame, weldName: string?, material: Enum.Material?): BasePart
	local part: BasePart
	if kind == "wedge" then
		local w = Instance.new("WedgePart")
		w.Name = name
		w.Size = size
		w.Color = color
		w.Material = material or SMOOTH
		w.Anchored = false
		w.CanCollide = false
		w.CanQuery = false
		w.CanTouch = false
		w.Massless = true
		part = w
	else
		local p = newPart(name, size, color, material)
		if kind == "ball" then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = p
		elseif kind == "cyl" then
			-- Cylinder parts run along X; rotate so our size.Y is the length.
			p.Shape = Enum.PartType.Cylinder
			p.Size = Vector3.new(size.Y, size.X, size.Z)
			offset = offset * CFrame.Angles(0, 0, math.rad(90))
		end
		part = p
	end
	part.CFrame = ctx.pivot.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Name = weldName or (name .. "Weld")
	weld.Part0 = ctx.pivot
	weld.Part1 = part
	weld.C0 = offset
	weld.Parent = part
	part.Parent = ctx.model
	return part
end

local function eyes(ctx: Ctx, y: number, z: number, spread: number, size: number)
	local black = Color3.fromRGB(34, 30, 34)
	add(ctx, "EyeL", "ball", Vector3.new(size, size * 1.2, size * 0.6), black, CFrame.new(-spread, y, z))
	add(ctx, "EyeR", "ball", Vector3.new(size, size * 1.2, size * 0.6), black, CFrame.new(spread, y, z))
	local shine = Color3.fromRGB(255, 255, 255)
	add(ctx, "ShineL", "ball", Vector3.new(size * 0.35, size * 0.35, size * 0.2), shine, CFrame.new(-spread + size * 0.15, y + size * 0.2, z - size * 0.28))
	add(ctx, "ShineR", "ball", Vector3.new(size * 0.35, size * 0.35, size * 0.2), shine, CFrame.new(spread + size * 0.15, y + size * 0.2, z - size * 0.28))
end

local recipes: { [string]: (Ctx, number) -> () } = {}

-- Cottonbun: cream, round, leaf-green ears, coral nose, cotton tail.
recipes.cottonbun = function(ctx, f)
	local cream = Color3.fromRGB(250, 238, 214)
	local leaf = Color3.fromRGB(110, 190, 90)
	add(ctx, "Body", "ball", Vector3.new(2.0, 1.9, 2.1), cream, CFrame.new(0, f + 0.95, 0.15))
	add(ctx, "Head", "ball", Vector3.new(1.45, 1.35, 1.35), cream, CFrame.new(0, f + 1.75, -0.6))
	add(ctx, "Cheek", "ball", Vector3.new(0.95, 0.6, 0.6), Color3.fromRGB(255, 246, 232), CFrame.new(0, f + 1.5, -1.1))
	add(ctx, "Nose", "ball", Vector3.new(0.28, 0.22, 0.2), Color3.fromRGB(240, 120, 110), CFrame.new(0, f + 1.62, -1.38))
	eyes(ctx, f + 1.9, -1.2, 0.32, 0.2)
	add(ctx, "EarL", "ball", Vector3.new(0.42, 1.05, 0.2), leaf, CFrame.new(-0.32, f + 2.55, -0.5) * CFrame.Angles(0, 0, math.rad(14)), "EarL")
	add(ctx, "EarR", "ball", Vector3.new(0.42, 1.05, 0.2), leaf, CFrame.new(0.32, f + 2.55, -0.5) * CFrame.Angles(0, 0, math.rad(-14)), "EarR")
	add(ctx, "Tail", "ball", Vector3.new(0.75, 0.75, 0.75), Color3.fromRGB(255, 255, 255), CFrame.new(0, f + 0.95, 1.2), "Tail")
	add(ctx, "FootL", "ball", Vector3.new(0.5, 0.3, 0.7), cream, CFrame.new(-0.5, f + 0.15, -0.55), "LegFL")
	add(ctx, "FootR", "ball", Vector3.new(0.5, 0.3, 0.7), cream, CFrame.new(0.5, f + 0.15, -0.55), "LegFR")
end

-- Pebblechick: gold body, orange beak and feet, crest, tiny wings.
recipes.pebblechick = function(ctx, f)
	local gold = Color3.fromRGB(250, 204, 70)
	local orange = Color3.fromRGB(240, 130, 40)
	add(ctx, "Body", "ball", Vector3.new(1.6, 1.5, 1.7), gold, CFrame.new(0, f + 1.05, 0.1))
	add(ctx, "Head", "ball", Vector3.new(1.05, 1.0, 1.0), gold, CFrame.new(0, f + 1.75, -0.35))
	add(ctx, "Beak", "wedge", Vector3.new(0.3, 0.22, 0.45), orange, CFrame.new(0, f + 1.68, -0.98) * CFrame.Angles(0, math.rad(180), 0))
	eyes(ctx, f + 1.85, -0.8, 0.24, 0.16)
	add(ctx, "Crest1", "ball", Vector3.new(0.18, 0.45, 0.3), Color3.fromRGB(240, 110, 60), CFrame.new(0, f + 2.3, -0.4) * CFrame.Angles(math.rad(-15), 0, 0))
	add(ctx, "Crest2", "ball", Vector3.new(0.16, 0.35, 0.28), Color3.fromRGB(240, 110, 60), CFrame.new(0, f + 2.25, -0.18) * CFrame.Angles(math.rad(20), 0, 0))
	add(ctx, "WingL", "ball", Vector3.new(0.25, 0.75, 1.0), Color3.fromRGB(236, 180, 50), CFrame.new(-0.8, f + 1.1, 0.1) * CFrame.Angles(0, 0, math.rad(10)), "EarL")
	add(ctx, "WingR", "ball", Vector3.new(0.25, 0.75, 1.0), Color3.fromRGB(236, 180, 50), CFrame.new(0.8, f + 1.1, 0.1) * CFrame.Angles(0, 0, math.rad(-10)), "EarR")
	add(ctx, "TailFeathers", "wedge", Vector3.new(0.6, 0.5, 0.5), Color3.fromRGB(236, 180, 50), CFrame.new(0, f + 1.25, 0.95), "Tail")
	add(ctx, "LegL", "cyl", Vector3.new(0.12, 0.35, 0.12), orange, CFrame.new(-0.3, f + 0.2, 0.05), "LegFL")
	add(ctx, "LegR", "cyl", Vector3.new(0.12, 0.35, 0.12), orange, CFrame.new(0.3, f + 0.2, 0.05), "LegFR")
	add(ctx, "FootL", "block", Vector3.new(0.35, 0.08, 0.45), orange, CFrame.new(-0.3, f + 0.04, -0.1))
	add(ctx, "FootR", "block", Vector3.new(0.35, 0.08, 0.45), orange, CFrame.new(0.3, f + 0.04, -0.1))
end

-- Woolbleat: cream wool lobes, mint face and legs, drooping ears.
recipes.woolbleat = function(ctx, f)
	local wool = Color3.fromRGB(250, 246, 234)
	local mint = Color3.fromRGB(150, 214, 190)
	local lobes = {
		Vector3.new(0, 1.55, 0.2), Vector3.new(-0.65, 1.35, -0.5), Vector3.new(0.65, 1.35, -0.5),
		Vector3.new(-0.65, 1.35, 0.8), Vector3.new(0.65, 1.35, 0.8), Vector3.new(0, 1.9, -0.3), Vector3.new(0, 1.85, 0.7),
	}
	for i, p in lobes do
		add(ctx, "Wool" .. i, "ball", Vector3.new(1.5, 1.35, 1.5), wool, CFrame.new(p.X, f + p.Y, p.Z))
	end
	for i, p in { Vector3.new(-0.65, 0, -0.9), Vector3.new(0.65, 0, -0.9), Vector3.new(-0.65, 0, 1.0), Vector3.new(0.65, 0, 1.0) } do
		local wname = if i <= 2 then (if i == 1 then "LegFL" else "LegFR") else (if i == 3 then "LegBL" else "LegBR")
		add(ctx, "Leg" .. i, "cyl", Vector3.new(0.38, 0.85, 0.38), mint, CFrame.new(p.X, f + 0.43, p.Z), wname)
	end
	add(ctx, "Head", "ball", Vector3.new(1.0, 1.05, 1.15), mint, CFrame.new(0, f + 1.6, -1.45))
	add(ctx, "WoolCap", "ball", Vector3.new(0.9, 0.55, 0.8), wool, CFrame.new(0, f + 2.12, -1.35))
	eyes(ctx, f + 1.72, -1.97, 0.27, 0.16)
	add(ctx, "Nose", "ball", Vector3.new(0.35, 0.18, 0.15), Color3.fromRGB(110, 160, 140), CFrame.new(0, f + 1.38, -2.02))
	add(ctx, "EarL", "ball", Vector3.new(0.6, 0.22, 0.32), mint, CFrame.new(-0.6, f + 1.6, -1.35) * CFrame.Angles(0, 0, math.rad(-30)), "EarL")
	add(ctx, "EarR", "ball", Vector3.new(0.6, 0.22, 0.32), mint, CFrame.new(0.6, f + 1.6, -1.35) * CFrame.Angles(0, 0, math.rad(30)), "EarR")
	add(ctx, "Tail", "ball", Vector3.new(0.5, 0.5, 0.5), wool, CFrame.new(0, f + 1.6, 1.55), "Tail")
end

-- Amberfox: copper body, big leafy amber tail, dark paws, cream muzzle.
recipes.amberfox = function(ctx, f)
	local copper = Color3.fromRGB(222, 116, 46)
	local cream = Color3.fromRGB(250, 236, 212)
	local dark = Color3.fromRGB(70, 46, 38)
	local amber = Color3.fromRGB(244, 166, 52)
	add(ctx, "Body", "ball", Vector3.new(1.35, 1.35, 2.5), copper, CFrame.new(0, f + 1.45, 0.15))
	add(ctx, "Chest", "ball", Vector3.new(0.95, 1.0, 0.9), cream, CFrame.new(0, f + 1.45, -0.85))
	for i, p in { Vector3.new(-0.38, 0, -0.75), Vector3.new(0.38, 0, -0.75), Vector3.new(-0.38, 0, 0.95), Vector3.new(0.38, 0, 0.95) } do
		local wname = ({ "LegFL", "LegFR", "LegBL", "LegBR" })[i]
		add(ctx, "Leg" .. i, "cyl", Vector3.new(0.3, 0.95, 0.3), copper, CFrame.new(p.X, f + 0.55, p.Z), wname)
		add(ctx, "Paw" .. i, "ball", Vector3.new(0.36, 0.25, 0.45), dark, CFrame.new(p.X, f + 0.12, p.Z - 0.05))
	end
	add(ctx, "Head", "ball", Vector3.new(1.15, 1.05, 1.1), copper, CFrame.new(0, f + 2.2, -1.25))
	add(ctx, "Muzzle", "ball", Vector3.new(0.55, 0.42, 0.75), cream, CFrame.new(0, f + 1.98, -1.85))
	add(ctx, "Nose", "ball", Vector3.new(0.2, 0.16, 0.16), dark, CFrame.new(0, f + 2.08, -2.22))
	eyes(ctx, f + 2.35, -1.72, 0.28, 0.16)
	add(ctx, "EarL", "wedge", Vector3.new(0.18, 0.6, 0.4), copper, CFrame.new(-0.36, f + 2.9, -1.2) * CFrame.Angles(0, 0, math.rad(10)), "EarL")
	add(ctx, "EarR", "wedge", Vector3.new(0.18, 0.6, 0.4), copper, CFrame.new(0.36, f + 2.9, -1.2) * CFrame.Angles(0, 0, math.rad(-10)), "EarR")
	add(ctx, "Tail", "ball", Vector3.new(0.95, 0.95, 2.0), amber, CFrame.new(0, f + 2.0, 1.75) * CFrame.Angles(math.rad(35), 0, 0), "Tail")
	add(ctx, "TailLeaf", "ball", Vector3.new(0.5, 0.15, 1.0), Color3.fromRGB(120, 170, 70), CFrame.new(0, f + 2.55, 2.15) * CFrame.Angles(math.rad(35), 0, 0), "TailTip")
	add(ctx, "TailTip", "ball", Vector3.new(0.6, 0.6, 0.6), cream, CFrame.new(0, f + 2.6, 2.5), "TailTip2")
end

-- Clovercalf: large cream/brown patched body, horn nubs, teal clover tuft.
recipes.clovercalf = function(ctx, f)
	local cream = Color3.fromRGB(246, 236, 218)
	local brown = Color3.fromRGB(132, 86, 56)
	local teal = Color3.fromRGB(39, 184, 161)
	add(ctx, "Body", "ball", Vector3.new(2.5, 2.0, 3.4), cream, CFrame.new(0, f + 2.0, 0.35))
	add(ctx, "Patch1", "ball", Vector3.new(0.4, 1.0, 1.2), brown, CFrame.new(1.12, f + 2.2, 0.7))
	add(ctx, "Patch2", "ball", Vector3.new(0.4, 0.9, 0.9), brown, CFrame.new(-1.12, f + 1.9, -0.1))
	add(ctx, "Patch3", "ball", Vector3.new(1.2, 0.3, 1.0), brown, CFrame.new(0.2, f + 2.98, 1.0))
	for i, p in { Vector3.new(-0.75, 0, -0.85), Vector3.new(0.75, 0, -0.85), Vector3.new(-0.75, 0, 1.4), Vector3.new(0.75, 0, 1.4) } do
		local wname = ({ "LegFL", "LegFR", "LegBL", "LegBR" })[i]
		add(ctx, "Leg" .. i, "cyl", Vector3.new(0.55, 1.2, 0.55), cream, CFrame.new(p.X, f + 0.75, p.Z), wname)
		add(ctx, "Hoof" .. i, "cyl", Vector3.new(0.6, 0.25, 0.6), brown, CFrame.new(p.X, f + 0.13, p.Z))
	end
	add(ctx, "Head", "ball", Vector3.new(1.5, 1.4, 1.5), cream, CFrame.new(0, f + 2.75, -1.65))
	add(ctx, "Muzzle", "ball", Vector3.new(1.1, 0.65, 0.6), Color3.fromRGB(244, 186, 178), CFrame.new(0, f + 2.45, -2.3))
	add(ctx, "NostrilL", "ball", Vector3.new(0.14, 0.14, 0.08), brown, CFrame.new(-0.2, f + 2.5, -2.6))
	add(ctx, "NostrilR", "ball", Vector3.new(0.14, 0.14, 0.08), brown, CFrame.new(0.2, f + 2.5, -2.6))
	eyes(ctx, f + 3.0, -2.3, 0.38, 0.2)
	add(ctx, "HornL", "cyl", Vector3.new(0.22, 0.3, 0.22), Color3.fromRGB(226, 200, 150), CFrame.new(-0.38, f + 3.5, -1.6))
	add(ctx, "HornR", "cyl", Vector3.new(0.22, 0.3, 0.22), Color3.fromRGB(226, 200, 150), CFrame.new(0.38, f + 3.5, -1.6))
	add(ctx, "EarL", "ball", Vector3.new(0.7, 0.3, 0.42), brown, CFrame.new(-0.92, f + 3.05, -1.55) * CFrame.Angles(0, 0, math.rad(-15)), "EarL")
	add(ctx, "EarR", "ball", Vector3.new(0.7, 0.3, 0.42), brown, CFrame.new(0.92, f + 3.05, -1.55) * CFrame.Angles(0, 0, math.rad(15)), "EarR")
	for i, p in { Vector3.new(0, 2.1, -1.2), Vector3.new(-0.4, 2.2, -1.05), Vector3.new(0.4, 2.2, -1.05) } do
		add(ctx, "Clover" .. i, "ball", Vector3.new(0.45, 0.45, 0.2), teal, CFrame.new(p.X, f + p.Y, p.Z))
	end
	add(ctx, "Tail", "cyl", Vector3.new(0.14, 1.0, 0.14), brown, CFrame.new(0, f + 2.2, 2.1) * CFrame.Angles(math.rad(25), 0, 0), "Tail")
end

local templateFolder: Instance? = nil

function CreatureBuilder.setTemplateFolder(folder: Instance?)
	templateFolder = folder
end

function CreatureBuilder.build(speciesId: string): Model
	local species = SpeciesConfig.ById[speciesId]
	assert(species, "unknown species " .. tostring(speciesId))
	if templateFolder then
		local tpl = templateFolder:FindFirstChild(speciesId)
		if tpl and tpl:IsA("Model") and tpl.PrimaryPart then
			return tpl:Clone()
		end
	end
	local env = species.envelope
	local model = Instance.new("Model")
	model.Name = speciesId
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = env
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = true
	root.CFrame = CFrame.new(0, env.Y / 2, 0)
	root.Parent = model
	model.PrimaryPart = root

	local pivot = newPart("BodyPivot", Vector3.new(0.2, 0.2, 0.2), Color3.new(1, 1, 1))
	pivot.Transparency = 1
	pivot.CFrame = root.CFrame
	local bw = Instance.new("Weld")
	bw.Name = "BodyWeld"
	bw.Part0 = root
	bw.Part1 = pivot
	bw.Parent = pivot
	pivot.Parent = model

	local ctx: Ctx = { model = model, pivot = pivot, root = root }
	-- f = floor height relative to the pivot (root center).
	recipes[speciesId](ctx, -env.Y / 2)
	model:SetAttribute("SpeciesId", speciesId)
	return model
end

-- Feet-on-floor CFrame for a model whose root is centered on its envelope.
function CreatureBuilder.rootCFrameAt(speciesId: string, floorPos: Vector3, yaw: number): CFrame
	local env = SpeciesConfig.ById[speciesId].envelope
	return CFrame.new(floorPos + Vector3.new(0, env.Y / 2, 0)) * CFrame.Angles(0, yaw, 0)
end

return CreatureBuilder
