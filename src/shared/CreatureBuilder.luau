--!strict
-- Builds creature models. The real models are sculpted in Blender
-- (tools/blender/creature_specs.py), imported as mesh assets and stored as
-- templates in ReplicatedStorage.CreatureModels (assets/CreatureModels.rbxmx),
-- so the server spawns them and the client builds journal / inventory
-- previews from the same templates. The code recipes below are only a
-- fallback for a place that lacks the template folder (and are reported).
--
-- Model contract (also used by templates swapped in later):
--   Model "<speciesId>" with PrimaryPart "Root": invisible, anchored, sized to
--   the species envelope (W x H x L), CanQuery = true, CanCollide = false.
--   Root center sits envelope.Y / 2 above the floor; forward is -Z.
--   "BodyPivot" (invisible) is welded to Root by Weld "BodyWeld"; visual parts
--   are welded to BodyPivot. Welds named Ear*/Tail*/Leg* are wiggled by the
--   client animator. Visual parts never collide or block queries.
--
-- Templates: Model named by species ID under ReplicatedStorage.CreatureModels
-- with MeshParts (SurfaceAppearance colour maps) following the same contract.
-- CreatureBuilder.build prefers a template when one exists.

local SpeciesConfig = require(script.Parent.Config.SpeciesConfig)
local VariantConfig = require(script.Parent.Config.VariantConfig)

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


local function legs4(ctx: Ctx, f: number, pts: { Vector3 }, size: Vector3, color: Color3, foot: Color3?, footSize: Vector3?)
	for i, p in pts do
		local wname = ({ "LegFL", "LegFR", "LegBL", "LegBR" })[i]
		add(ctx, "Leg" .. i, "cyl", size, color, CFrame.new(p.X, f + size.Y / 2 + 0.05, p.Z), wname)
		if foot then
			local fs = footSize or Vector3.new(size.X * 1.2, 0.25, size.Z * 1.4)
			add(ctx, "Foot" .. i, "ball", fs, foot, CFrame.new(p.X, f + fs.Y / 2, p.Z - 0.05))
		end
	end
end

-- Reedbill (marsh): mint-blue duckling, cream belly, wide orange bill,
-- cattail tuft, short webbed feet.
recipes.reedbill = function(ctx, f)
	local mint = Color3.fromRGB(140, 206, 214)
	local cream = Color3.fromRGB(252, 242, 220)
	local orange = Color3.fromRGB(244, 140, 48)
	local cattail = Color3.fromRGB(150, 96, 56)
	add(ctx, "Body", "ball", Vector3.new(1.8, 1.55, 2.2), mint, CFrame.new(0, f + 1.0, 0.2))
	add(ctx, "Belly", "ball", Vector3.new(1.4, 1.1, 1.6), cream, CFrame.new(0, f + 0.85, -0.05))
	add(ctx, "Head", "ball", Vector3.new(1.15, 1.1, 1.1), mint, CFrame.new(0, f + 1.85, -0.75))
	add(ctx, "Bill", "ball", Vector3.new(0.95, 0.28, 0.75), orange, CFrame.new(0, f + 1.68, -1.35))
	eyes(ctx, f + 1.98, -1.22, 0.28, 0.17)
	add(ctx, "TuftStem", "cyl", Vector3.new(0.1, 0.55, 0.1), Color3.fromRGB(110, 170, 90), CFrame.new(0, f + 2.55, -0.7), "EarL")
	add(ctx, "Tuft", "ball", Vector3.new(0.26, 0.55, 0.26), cattail, CFrame.new(0, f + 2.95, -0.7), "EarR")
	add(ctx, "WingL", "ball", Vector3.new(0.25, 0.8, 1.3), Color3.fromRGB(110, 186, 198), CFrame.new(-0.88, f + 1.1, 0.25), "WingL")
	add(ctx, "WingR", "ball", Vector3.new(0.25, 0.8, 1.3), Color3.fromRGB(110, 186, 198), CFrame.new(0.88, f + 1.1, 0.25), "WingR")
	add(ctx, "Tail", "wedge", Vector3.new(0.7, 0.45, 0.5), mint, CFrame.new(0, f + 1.3, 1.35), "Tail")
	add(ctx, "FootL", "block", Vector3.new(0.5, 0.1, 0.6), orange, CFrame.new(-0.4, f + 0.05, -0.15), "LegFL")
	add(ctx, "FootR", "block", Vector3.new(0.5, 0.1, 0.6), orange, CFrame.new(0.4, f + 0.05, -0.15), "LegFR")
end

-- Shellotter (marsh): long turquoise body, cream belly, dark paws, river-
-- stone medallion on the chest and a flat paddle tail.
recipes.shellotter = function(ctx, f)
	local teal = Color3.fromRGB(64, 176, 176)
	local cream = Color3.fromRGB(248, 236, 212)
	local dark = Color3.fromRGB(46, 60, 66)
	add(ctx, "Body", "ball", Vector3.new(1.5, 1.35, 2.9), teal, CFrame.new(0, f + 1.15, 0.25))
	add(ctx, "Belly", "ball", Vector3.new(1.1, 0.9, 2.2), cream, CFrame.new(0, f + 0.95, 0.15))
	add(ctx, "Head", "ball", Vector3.new(1.25, 1.15, 1.2), teal, CFrame.new(0, f + 1.9, -1.2))
	add(ctx, "Muzzle", "ball", Vector3.new(0.75, 0.5, 0.55), cream, CFrame.new(0, f + 1.72, -1.72))
	add(ctx, "Nose", "ball", Vector3.new(0.26, 0.18, 0.16), dark, CFrame.new(0, f + 1.85, -1.98))
	eyes(ctx, f + 2.05, -1.68, 0.3, 0.16)
	add(ctx, "EarL", "ball", Vector3.new(0.3, 0.3, 0.16), teal, CFrame.new(-0.5, f + 2.42, -1.1), "EarL")
	add(ctx, "EarR", "ball", Vector3.new(0.3, 0.3, 0.16), teal, CFrame.new(0.5, f + 2.42, -1.1), "EarR")
	add(ctx, "Medallion", "cyl", Vector3.new(0.6, 0.12, 0.6), Color3.fromRGB(170, 176, 170), CFrame.new(0, f + 1.35, -0.95) * CFrame.Angles(math.rad(80), 0, 0))
	add(ctx, "MedallionShell", "ball", Vector3.new(0.3, 0.3, 0.1), Color3.fromRGB(230, 236, 230), CFrame.new(0, f + 1.38, -1.02))
	legs4(ctx, f, { Vector3.new(-0.5, 0, -0.7), Vector3.new(0.5, 0, -0.7), Vector3.new(-0.5, 0, 1.0), Vector3.new(0.5, 0, 1.0) }, Vector3.new(0.32, 0.6, 0.32), teal, dark)
	add(ctx, "Tail", "block", Vector3.new(0.7, 0.18, 1.3), Color3.fromRGB(44, 140, 146), CFrame.new(0, f + 0.6, 2.05) * CFrame.Angles(math.rad(-12), 0, 0), "Tail")
end

-- Lilypadleap (marsh): round lavender frog, green lily collar, coral toes,
-- golden eyes, strong folded back legs.
recipes.lilypadleap = function(ctx, f)
	local lav = Color3.fromRGB(184, 156, 226)
	local leaf = Color3.fromRGB(90, 176, 96)
	local coral = Color3.fromRGB(246, 140, 140)
	local gold = Color3.fromRGB(250, 200, 60)
	add(ctx, "Body", "ball", Vector3.new(2.3, 1.8, 2.2), lav, CFrame.new(0, f + 1.05, 0.15))
	add(ctx, "Belly", "ball", Vector3.new(1.7, 1.2, 1.4), Color3.fromRGB(236, 224, 246), CFrame.new(0, f + 0.9, -0.35))
	add(ctx, "Collar", "cyl", Vector3.new(2.0, 0.2, 2.0), leaf, CFrame.new(0, f + 1.7, -0.2))
	add(ctx, "CollarNotch", "wedge", Vector3.new(0.5, 0.22, 0.5), Color3.fromRGB(200, 236, 190), CFrame.new(0, f + 1.71, -1.05))
	add(ctx, "Head", "ball", Vector3.new(1.8, 1.0, 1.5), lav, CFrame.new(0, f + 2.15, -0.35))
	for _, side in { -1, 1 } do
		add(ctx, if side < 0 then "EyeBulbL" else "EyeBulbR", "ball", Vector3.new(0.6, 0.6, 0.6), lav, CFrame.new(side * 0.55, f + 2.6, -0.65))
		add(ctx, if side < 0 then "IrisL" else "IrisR", "ball", Vector3.new(0.42, 0.42, 0.2), gold, CFrame.new(side * 0.55, f + 2.62, -0.92))
		add(ctx, if side < 0 then "PupilL" else "PupilR", "ball", Vector3.new(0.2, 0.26, 0.1), Color3.fromRGB(34, 30, 34), CFrame.new(side * 0.55, f + 2.62, -1.0))
		add(ctx, if side < 0 then "ThighL" else "ThighR", "ball", Vector3.new(0.75, 0.85, 1.2), lav, CFrame.new(side * 1.05, f + 0.6, 0.6), if side < 0 then "LegBL" else "LegBR")
		add(ctx, if side < 0 then "ToeBL" else "ToeBR", "ball", Vector3.new(0.6, 0.16, 0.5), coral, CFrame.new(side * 1.15, f + 0.08, 0.15))
		add(ctx, if side < 0 then "ArmL" else "ArmR", "cyl", Vector3.new(0.26, 0.6, 0.26), lav, CFrame.new(side * 0.6, f + 0.4, -0.9), if side < 0 then "LegFL" else "LegFR")
		add(ctx, if side < 0 then "ToeFL" else "ToeFR", "ball", Vector3.new(0.45, 0.12, 0.4), coral, CFrame.new(side * 0.6, f + 0.06, -1.05))
	end
	add(ctx, "Smile", "block", Vector3.new(0.8, 0.06, 0.06), Color3.fromRGB(120, 90, 150), CFrame.new(0, f + 1.98, -1.1))
	add(ctx, "Tail", "ball", Vector3.new(0.3, 0.3, 0.3), lav, CFrame.new(0, f + 1.0, 1.2), "Tail")
end

-- Glowfin (marsh): coral salamander, pale peach belly, lavender frilled gills,
-- three soft glowing tail marks, low four-legged stance.
recipes.glowfin = function(ctx, f)
	local coral = Color3.fromRGB(244, 136, 118)
	local peach = Color3.fromRGB(254, 220, 196)
	local lav = Color3.fromRGB(196, 160, 236)
	add(ctx, "Body", "ball", Vector3.new(1.6, 1.0, 2.4), coral, CFrame.new(0, f + 0.95, 0.05))
	add(ctx, "Belly", "ball", Vector3.new(1.2, 0.6, 2.0), peach, CFrame.new(0, f + 0.72, 0.0))
	add(ctx, "Head", "ball", Vector3.new(1.4, 0.95, 1.2), coral, CFrame.new(0, f + 1.25, -1.3))
	add(ctx, "Smile", "block", Vector3.new(0.7, 0.05, 0.05), Color3.fromRGB(150, 70, 70), CFrame.new(0, f + 1.05, -1.88))
	eyes(ctx, f + 1.5, -1.75, 0.35, 0.17)
	for _, side in { -1, 1 } do
		for k = 1, 3 do
			add(ctx, string.format("Gill%s%d", if side < 0 then "L" else "R", k), "ball", Vector3.new(0.18, 0.55, 0.3), lav,
				CFrame.new(side * 0.75, f + 1.25 + (k - 2) * 0.28, -1.05) * CFrame.Angles(0, 0, math.rad(side * (20 + k * 14))), if k == 2 then (if side < 0 then "EarL" else "EarR") else nil)
		end
	end
	legs4(ctx, f, { Vector3.new(-0.75, 0, -0.65), Vector3.new(0.75, 0, -0.65), Vector3.new(-0.75, 0, 0.75), Vector3.new(0.75, 0, 0.75) }, Vector3.new(0.3, 0.5, 0.3), coral, coral, Vector3.new(0.5, 0.16, 0.55))
	add(ctx, "Tail", "ball", Vector3.new(0.8, 0.6, 1.9), coral, CFrame.new(0, f + 0.85, 1.85), "Tail")
	add(ctx, "TailFin", "ball", Vector3.new(0.12, 0.7, 1.6), lav, CFrame.new(0, f + 1.2, 1.95), "TailTip")
	for k = 1, 3 do
		local mark = add(ctx, "GlowMark" .. k, "ball", Vector3.new(0.3, 0.12, 0.3), Color3.fromRGB(255, 220, 140), CFrame.new(0, f + 1.17, 1.2 + k * 0.42), nil, Enum.Material.Neon)
		mark:SetAttribute("Glow", true)
	end
end

-- Duneshell (highlands): beige low tortoise with an ochre sandstone mosaic
-- shell (rounded plates) and stubby limbs.
recipes.duneshell = function(ctx, f)
	local beige = Color3.fromRGB(226, 204, 160)
	local ochre = Color3.fromRGB(206, 148, 70)
	local sand = Color3.fromRGB(232, 184, 112)
	local teal = Color3.fromRGB(60, 170, 160)
	add(ctx, "Shell", "ball", Vector3.new(3.2, 1.9, 3.5), ochre, CFrame.new(0, f + 1.45, 0.25))
	add(ctx, "ShellRim", "cyl", Vector3.new(3.3, 0.3, 3.6), sand, CFrame.new(0, f + 0.85, 0.25))
	for i, pnt in { Vector3.new(0, 2.38, 0.25), Vector3.new(-0.85, 2.05, -0.5), Vector3.new(0.85, 2.05, -0.5), Vector3.new(-0.85, 2.05, 1.0), Vector3.new(0.85, 2.05, 1.0), Vector3.new(0, 2.15, -0.95), Vector3.new(0, 2.15, 1.45) } do
		add(ctx, "Plate" .. i, "cyl", Vector3.new(0.9, 0.12, 0.9), if i == 1 then teal else sand, CFrame.new(pnt.X, f + pnt.Y, pnt.Z) * CFrame.Angles(math.rad(pnt.Z * -12), 0, math.rad(pnt.X * 18)))
	end
	add(ctx, "Head", "ball", Vector3.new(1.0, 0.9, 1.1), beige, CFrame.new(0, f + 1.15, -1.75))
	eyes(ctx, f + 1.35, -2.22, 0.27, 0.15)
	legs4(ctx, f, { Vector3.new(-1.15, 0, -0.9), Vector3.new(1.15, 0, -0.9), Vector3.new(-1.15, 0, 1.3), Vector3.new(1.15, 0, 1.3) }, Vector3.new(0.6, 0.6, 0.6), beige, beige, Vector3.new(0.75, 0.2, 0.8))
	add(ctx, "Tail", "wedge", Vector3.new(0.35, 0.3, 0.5), beige, CFrame.new(0, f + 0.8, 2.15), "Tail")
end

-- Sunhorn (highlands): orange mountain goat, cream chest, blunt curled pale
-- horns, dark hooves and a tiny brass leaf on the forehead.
recipes.sunhorn = function(ctx, f)
	local orange = Color3.fromRGB(232, 140, 64)
	local cream = Color3.fromRGB(252, 236, 210)
	local horn = Color3.fromRGB(240, 226, 196)
	local hoof = Color3.fromRGB(90, 56, 40)
	add(ctx, "Body", "ball", Vector3.new(2.0, 1.75, 3.2), orange, CFrame.new(0, f + 2.15, 0.35))
	add(ctx, "Chest", "ball", Vector3.new(1.45, 1.4, 1.0), cream, CFrame.new(0, f + 2.15, -0.95))
	legs4(ctx, f, { Vector3.new(-0.6, 0, -0.85), Vector3.new(0.6, 0, -0.85), Vector3.new(-0.6, 0, 1.4), Vector3.new(0.6, 0, 1.4) }, Vector3.new(0.38, 1.4, 0.38), orange, hoof, Vector3.new(0.44, 0.24, 0.5))
	add(ctx, "Neck", "cyl", Vector3.new(0.75, 0.9, 0.75), orange, CFrame.new(0, f + 2.95, -1.2) * CFrame.Angles(math.rad(-25), 0, 0))
	add(ctx, "Head", "ball", Vector3.new(1.1, 1.05, 1.35), orange, CFrame.new(0, f + 3.35, -1.65))
	add(ctx, "Muzzle", "ball", Vector3.new(0.7, 0.55, 0.6), cream, CFrame.new(0, f + 3.1, -2.2))
	eyes(ctx, f + 3.5, -2.17, 0.33, 0.15)
	add(ctx, "LeafMark", "wedge", Vector3.new(0.12, 0.3, 0.22), Color3.fromRGB(226, 176, 72), CFrame.new(0, f + 3.75, -2.25), nil, Enum.Material.Metal)
	for _, side in { -1, 1 } do
		add(ctx, if side < 0 then "HornL1" else "HornR1", "ball", Vector3.new(0.34, 0.75, 0.34), horn, CFrame.new(side * 0.35, f + 4.0, -1.55) * CFrame.Angles(math.rad(-25), 0, math.rad(side * -15)))
		add(ctx, if side < 0 then "HornL2" else "HornR2", "ball", Vector3.new(0.3, 0.3, 0.6), horn, CFrame.new(side * 0.5, f + 4.22, -1.2))
		add(ctx, if side < 0 then "HornL3" else "HornR3", "ball", Vector3.new(0.28, 0.45, 0.28), horn, CFrame.new(side * 0.55, f + 3.98, -0.95))
		add(ctx, if side < 0 then "EarL" else "EarR", "ball", Vector3.new(0.6, 0.22, 0.3), orange, CFrame.new(side * 0.72, f + 3.55, -1.45) * CFrame.Angles(0, 0, math.rad(side * 20)), if side < 0 then "EarL" else "EarR")
	end
	add(ctx, "Tail", "ball", Vector3.new(0.35, 0.55, 0.35), cream, CFrame.new(0, f + 2.7, 1.95) * CFrame.Angles(math.rad(30), 0, 0), "Tail")
end

-- Prismtail (highlands): friendly slate-blue lizard with a rounded turquoise
-- crystal frill and a long segmented tail. No sharp points.
recipes.prismtail = function(ctx, f)
	local slate = Color3.fromRGB(96, 116, 150)
	local pale = Color3.fromRGB(200, 212, 228)
	local crystal = Color3.fromRGB(70, 214, 204)
	add(ctx, "Body", "ball", Vector3.new(1.7, 1.25, 2.4), slate, CFrame.new(0, f + 1.15, -0.1))
	add(ctx, "Belly", "ball", Vector3.new(1.25, 0.8, 1.9), pale, CFrame.new(0, f + 0.95, -0.15))
	add(ctx, "Head", "ball", Vector3.new(1.2, 1.0, 1.2), slate, CFrame.new(0, f + 1.6, -1.45))
	eyes(ctx, f + 1.78, -1.95, 0.32, 0.17)
	add(ctx, "Smile", "block", Vector3.new(0.55, 0.05, 0.05), Color3.fromRGB(60, 70, 96), CFrame.new(0, f + 1.38, -2.04))
	for k, ang in { -50, -20, 20, 50 } do
		local rad = math.rad(ang)
		add(ctx, "Frill" .. k, "ball", Vector3.new(0.55, 0.85, 0.2), crystal, CFrame.new(math.sin(rad) * 0.75, f + 1.95 + math.cos(rad) * 0.35, -1.05) * CFrame.Angles(0, 0, -rad), if k == 1 then "EarL" elseif k == 4 then "EarR" else nil, Enum.Material.Glass)
	end
	legs4(ctx, f, { Vector3.new(-0.8, 0, -0.75), Vector3.new(0.8, 0, -0.75), Vector3.new(-0.8, 0, 0.6), Vector3.new(0.8, 0, 0.6) }, Vector3.new(0.3, 0.7, 0.3), slate, slate, Vector3.new(0.45, 0.16, 0.5))
	for k = 1, 4 do
		local sz = 1.0 - k * 0.17
		add(ctx, "TailSeg" .. k, "ball", Vector3.new(sz, sz * 0.75, 0.9), if k % 2 == 0 then crystal else slate, CFrame.new(0, f + 1.05 - k * 0.12, 0.95 + k * 0.62), if k == 1 then "Tail" elseif k == 3 then "TailTip" else nil)
	end
end

-- Cloudmane (highlands): tall gentle alpaca, cream body, sculpted gold mane,
-- round ears, ochre boot feet and a fluffy tail.
recipes.cloudmane = function(ctx, f)
	local cream = Color3.fromRGB(252, 244, 226)
	local gold = Color3.fromRGB(244, 212, 140)
	local ochre = Color3.fromRGB(204, 140, 60)
	add(ctx, "Body", "ball", Vector3.new(2.4, 2.0, 3.2), cream, CFrame.new(0, f + 2.4, 0.4))
	for i, pnt in { Vector3.new(-0.7, 2.9, 0.9), Vector3.new(0.7, 2.9, 0.9), Vector3.new(0, 3.2, 0.2), Vector3.new(-0.7, 2.8, -0.3), Vector3.new(0.7, 2.8, -0.3) } do
		add(ctx, "Fluff" .. i, "ball", Vector3.new(1.1, 0.9, 1.1), cream, CFrame.new(pnt.X, f + pnt.Y, pnt.Z))
	end
	legs4(ctx, f, { Vector3.new(-0.7, 0, -0.8), Vector3.new(0.7, 0, -0.8), Vector3.new(-0.7, 0, 1.55), Vector3.new(0.7, 0, 1.55) }, Vector3.new(0.48, 1.6, 0.48), cream, ochre, Vector3.new(0.62, 0.45, 0.7))
	add(ctx, "Neck", "cyl", Vector3.new(0.95, 1.5, 0.95), cream, CFrame.new(0, f + 3.4, -1.05))
	for k = 1, 4 do
		add(ctx, "Mane" .. k, "ball", Vector3.new(1.15, 0.6, 0.85), gold, CFrame.new(0, f + 3.0 + k * 0.35, -0.82 + k * 0.03))
	end
	add(ctx, "Head", "ball", Vector3.new(1.15, 1.05, 1.3), cream, CFrame.new(0, f + 4.15, -1.35))
	add(ctx, "Topknot", "ball", Vector3.new(0.95, 0.55, 0.85), gold, CFrame.new(0, f + 4.68, -1.25))
	add(ctx, "Muzzle", "ball", Vector3.new(0.68, 0.5, 0.55), Color3.fromRGB(246, 226, 204), CFrame.new(0, f + 3.9, -1.95))
	eyes(ctx, f + 4.28, -1.93, 0.33, 0.16)
	add(ctx, "CheekL", "ball", Vector3.new(0.2, 0.14, 0.08), Color3.fromRGB(246, 170, 160), CFrame.new(-0.42, f + 4.02, -1.96))
	add(ctx, "CheekR", "ball", Vector3.new(0.2, 0.14, 0.08), Color3.fromRGB(246, 170, 160), CFrame.new(0.42, f + 4.02, -1.96))
	add(ctx, "EarL", "ball", Vector3.new(0.4, 0.5, 0.25), gold, CFrame.new(-0.55, f + 4.65, -1.35), "EarL")
	add(ctx, "EarR", "ball", Vector3.new(0.4, 0.5, 0.25), gold, CFrame.new(0.55, f + 4.65, -1.35), "EarR")
	add(ctx, "Tail", "ball", Vector3.new(0.75, 0.85, 0.75), gold, CFrame.new(0, f + 2.9, 2.05), "Tail")
end

-- Applies a cosmetic regional variant: a soft tint over the body colours and
-- a small accent charm with the variant glyph colour. Identical envelope.
local EXCLUDE_TINT = { EyeL = true, EyeR = true, ShineL = true, ShineR = true, PupilL = true, PupilR = true }
local function applyVariant(model: Model, variantId: string)
	local v = VariantConfig.ById[variantId]
	if not v or variantId == "normal" then
		return
	end
	local pivot = model:FindFirstChild("BodyPivot") :: BasePart?
	local root = model.PrimaryPart
	if not pivot or not root then
		return
	end
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and d ~= root and d ~= pivot and not EXCLUDE_TINT[d.Name] and d.Material ~= Enum.Material.Neon then
			local sa = d:FindFirstChildWhichIsA("SurfaceAppearance")
			if sa then
				-- Textured Blender meshes: tint the colour map.
				sa.Color = Color3.new(1, 1, 1):Lerp(v.tint, v.tintAlpha)
			else
				d.Color = d.Color:Lerp(v.tint, v.tintAlpha)
			end
		end
	end
	local env = root.Size
	local charm = newPart("VariantCharm", Vector3.new(0.45, 0.45, 0.45), v.glint, Enum.Material.Neon)
	local m = Instance.new("SpecialMesh")
	m.MeshType = Enum.MeshType.Sphere
	m.Parent = charm
	local off = CFrame.new(0, env.Y / 2 + 0.35, 0)
	charm.CFrame = pivot.CFrame * off
	local w = Instance.new("Weld")
	w.Name = "VariantWeld"
	w.Part0 = pivot
	w.Part1 = charm
	w.C0 = off
	w.Parent = charm
	charm.Parent = model
	model:SetAttribute("VariantId", variantId)
end

local templateFolder: Instance? = nil
local templateOverride = false
local warnedFallback: { [string]: boolean } = {}

-- Tests may point the builder at another folder (or nil to force recipes).
function CreatureBuilder.setTemplateFolder(folder: Instance?)
	templateFolder = folder
	templateOverride = true
end

local function templates(): Instance?
	if not templateOverride and templateFolder == nil then
		templateFolder = script.Parent.Parent:FindFirstChild("CreatureModels")
	end
	return templateFolder
end

function CreatureBuilder.template(speciesId: string): Model?
	local folder = templates()
	local tpl = folder and folder:FindFirstChild(speciesId)
	if tpl and tpl:IsA("Model") and tpl.PrimaryPart then
		return tpl
	end
	return nil
end

function CreatureBuilder.build(speciesId: string, variantId: string?): Model
	local species = SpeciesConfig.ById[speciesId]
	assert(species, "unknown species " .. tostring(speciesId))
	local tpl = CreatureBuilder.template(speciesId)
	if tpl then
		local c = tpl:Clone()
		c:SetAttribute("SpeciesId", speciesId)
		applyVariant(c, variantId or "normal")
		return c
	end
	if not templateOverride and not warnedFallback[speciesId] then
		warnedFallback[speciesId] = true
		warn("[CreatureBuilder] no Blender template for " .. speciesId .. "; using fallback recipe")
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
	applyVariant(model, variantId or "normal")
	return model
end

-- Feet-on-floor CFrame for a model whose root is centered on its envelope.
function CreatureBuilder.rootCFrameAt(speciesId: string, floorPos: Vector3, yaw: number): CFrame
	local env = SpeciesConfig.ById[speciesId].envelope
	return CFrame.new(floorPos + Vector3.new(0, env.Y / 2, 0)) * CFrame.Angles(0, yaw, 0)
end

return CreatureBuilder
