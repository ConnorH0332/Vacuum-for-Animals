--!strict
-- Idempotent prototype world builder (reference board E / C direction).
--
-- build() creates Workspace.World only if it does not exist yet; it never
-- touches unrelated Workspace content. Run it once in Edit mode (see README)
-- and save the place, so the authored world ships in the place file. The
-- server boot calls it only as a fallback when World is missing.
--
-- Folder contract (used by ZoneService / InteractionService / clients):
--   World.Ground    walkable floors (paths, plaza, plot floors, bridge)
--   World.Blockers  collidable geometry that blocks suction line of sight
--   World.Decor     foliage/props: no collision, no queries
--   World.Hub       Workshop + Exchange (ProximityPrompts with StationKind)
--   World.Plots     Plot_01..Plot_04 (pens, feeders, collector, garden)
--   World.Zones     transparent zone marker boxes (authoring aid)
--   World.Landmarks windmill, arch, expansion gate

local Lighting = game:GetService("Lighting")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local ZoneConfig = require(Shared.Config.ZoneConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local GameConfig = require(Shared.Config.GameConfig)
local SanctuaryUpgradeConfig = require(Shared.Config.SanctuaryUpgradeConfig)

local WorldBuilder = {}

local C = {
	grass = Color3.fromRGB(120, 190, 92),
	grassDark = Color3.fromRGB(96, 168, 76),
	plotGrass = Color3.fromRGB(138, 200, 104),
	path = Color3.fromRGB(226, 196, 140),
	plaza = Color3.fromRGB(206, 200, 188),
	plazaDark = Color3.fromRGB(176, 170, 160),
	timber = Color3.fromRGB(176, 122, 74),
	timberDark = Color3.fromRGB(128, 86, 52),
	cream = Color3.fromRGB(255, 244, 222),
	teal = Color3.fromRGB(39, 184, 161),
	deepTeal = Color3.fromRGB(20, 107, 103),
	orange = Color3.fromRGB(242, 154, 66),
	roofRed = Color3.fromRGB(222, 104, 72),
	roofBlue = Color3.fromRGB(70, 120, 200),
	stone = Color3.fromRGB(150, 150, 156),
	rock = Color3.fromRGB(138, 140, 146),
	leaf = Color3.fromRGB(86, 170, 74),
	leafDark = Color3.fromRGB(56, 132, 66),
	lavender = Color3.fromRGB(182, 160, 232),
	paleYellow = Color3.fromRGB(250, 236, 140),
	soil = Color3.fromRGB(120, 84, 58),
	brass = Color3.fromRGB(226, 176, 72),
	forest = Color3.fromRGB(47, 121, 82),
}

local rng = Random.new(42)

type Opts = {
	shape: Enum.PartType?,
	material: Enum.Material?,
	collide: boolean?,
	query: boolean?,
	transparency: number?,
	shadow: boolean?,
}

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, o: Opts?): Part
	local opts = o or {}
	local p = Instance.new("Part")
	p.Name = name
	if opts.shape then
		p.Shape = opts.shape
	end
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = opts.material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = if opts.collide == nil then true else opts.collide
	p.CanQuery = if opts.query == nil then true else opts.query
	p.CanTouch = false
	p.Transparency = opts.transparency or 0
	p.CastShadow = if opts.shadow == nil then true else opts.shadow
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function wedge(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3): WedgePart
	local w = Instance.new("WedgePart")
	w.Name = name
	w.Size = size
	w.CFrame = cf
	w.Color = color
	w.Material = Enum.Material.SmoothPlastic
	w.Anchored = true
	w.TopSurface = Enum.SurfaceType.Smooth
	w.BottomSurface = Enum.SurfaceType.Smooth
	w.Parent = parent
	return w
end

local function decor(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, shape: Enum.PartType?, material: Enum.Material?): Part
	return part(parent, name, size, cf, color, { shape = shape, collide = false, query = false, material = material, shadow = size.Magnitude > 2 })
end

local function folder(parent: Instance, name: string): Folder
	local f = parent:FindFirstChild(name)
	if f and f:IsA("Folder") then
		return f
	end
	local nf = Instance.new("Folder")
	nf.Name = name
	nf.Parent = parent
	return nf
end

local function model(parent: Instance, name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

-- Sign: a timber board with a SurfaceGui label on its front (-Z) face.
local function sign(parent: Instance, name: string, cf: CFrame, size: Vector2, text: string, labelName: string?, bg: Color3?, fg: Color3?): Part
	local board = part(parent, name, Vector3.new(size.X, size.Y, 0.4), cf, bg or C.timberDark, { material = Enum.Material.Wood })
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0.3
		gui.Parent = board
		local label = Instance.new("TextLabel")
		label.Name = labelName or "Label"
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Text = text
		label.TextScaled = true
		label.Font = Enum.Font.FredokaOne
		label.TextColor3 = fg or C.cream
		label.Parent = gui
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0.06, 0)
		pad.PaddingRight = UDim.new(0.06, 0)
		pad.PaddingTop = UDim.new(0.1, 0)
		pad.PaddingBottom = UDim.new(0.1, 0)
		pad.Parent = label
	end
	return board
end

-- One-sided sign so arrows always read the right way (V15).
local function arrowSign(parent: Instance, name: string, cf: CFrame, size: Vector2, text: string, bg: Color3?, fg: Color3?): Part
	local board = sign(parent, name, cf, size, text, "Label", bg, fg)
	for _, g in board:GetChildren() do
		if g:IsA("SurfaceGui") and g.Face == Enum.NormalId.Back then
			g:Destroy()
		end
	end
	return board
end

local function prompt(parent: Instance, kind: string, actionText: string, objectText: string, attrs: { [string]: any }?): ProximityPrompt
	local pp = Instance.new("ProximityPrompt")
	pp.Name = "Prompt"
	pp.ActionText = actionText
	pp.ObjectText = objectText
	pp.HoldDuration = 0
	pp.MaxActivationDistance = GameConfig.Interaction.StationRange - 2
	pp.RequiresLineOfSight = false
	pp:SetAttribute("StationKind", kind)
	if attrs then
		for k, v in attrs do
			pp:SetAttribute(k, v)
		end
	end
	pp.Parent = parent
	return pp
end

---------------------------------------------------------------------------
-- Foliage
---------------------------------------------------------------------------
local function roundTree(parent: Instance, pos: Vector3, scale: number)
	local m = model(parent, "Tree")
	part(m, "Trunk", Vector3.new(6 * scale, 1.6 * scale, 1.6 * scale), CFrame.new(pos + Vector3.new(0, 3 * scale, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.timberDark, { shape = Enum.PartType.Cylinder, material = Enum.Material.Wood })
	local leaf = if rng:NextNumber() < 0.5 then C.leaf else C.leafDark
	decor(m, "Canopy", Vector3.new(7, 7, 7) * scale, CFrame.new(pos + Vector3.new(0, 7.5 * scale, 0)), leaf, Enum.PartType.Ball)
	decor(m, "Canopy2", Vector3.new(5, 5, 5) * scale, CFrame.new(pos + Vector3.new(2 * scale, 6 * scale, 1.5 * scale)), leaf, Enum.PartType.Ball)
	decor(m, "Canopy3", Vector3.new(4.5, 4.5, 4.5) * scale, CFrame.new(pos + Vector3.new(-1.8 * scale, 6.5 * scale, -1.5 * scale)), leaf, Enum.PartType.Ball)
end

local function pineTree(parent: Instance, pos: Vector3, scale: number)
	local m = model(parent, "Pine")
	part(m, "Trunk", Vector3.new(3 * scale, 1.2 * scale, 1.2 * scale), CFrame.new(pos + Vector3.new(0, 1.5 * scale, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.timberDark, { shape = Enum.PartType.Cylinder, material = Enum.Material.Wood })
	for i, s in { 7, 5.2, 3.4 } do
		decor(m, "Tier" .. i, Vector3.new(s, 2.6, s) * scale, CFrame.new(pos + Vector3.new(0, (2 + i * 2.1) * scale, 0)) * CFrame.Angles(0, math.rad(45), 0), C.leafDark)
	end
end

local function shrub(parent: Instance, pos: Vector3, scale: number, flower: Color3?)
	decor(parent, "Shrub", Vector3.new(3.2, 2.6, 3.2) * scale, CFrame.new(pos + Vector3.new(0, 1 * scale, 0)), C.leaf, Enum.PartType.Ball)
	if flower then
		for i = 1, 3 do
			local off = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(1.6, 2.2), rng:NextNumber(-1, 1)) * scale
			decor(parent, "Flower", Vector3.new(0.5, 0.5, 0.5), CFrame.new(pos + off), flower, Enum.PartType.Ball, Enum.Material.Neon)
		end
	end
end

local function rock(parent: Instance, pos: Vector3, scale: number)
	part(parent, "Rock", Vector3.new(4, 3, 3.5) * scale, CFrame.new(pos + Vector3.new(0, 1 * scale, 0)) * CFrame.Angles(rng:NextNumber(-0.2, 0.2), rng:NextNumber(0, 6), rng:NextNumber(-0.2, 0.2)), C.rock, { material = Enum.Material.Slate })
end

local function flowers(parent: Instance, center: Vector3, radius: number, count: number)
	for _ = 1, count do
		local p = center + Vector3.new(rng:NextNumber(-radius, radius), 0.25, rng:NextNumber(-radius, radius))
		local col = if rng:NextNumber() < 0.5 then C.lavender else C.paleYellow
		decor(parent, "Flower", Vector3.new(0.6, 0.35, 0.6), CFrame.new(p), col, Enum.PartType.Ball)
	end
end

local function fenceLine(parent: Instance, a: Vector3, b: Vector3, height: number)
	local d = b - a
	local len = d.Magnitude
	if len < 0.5 then
		return
	end
	local mid = (a + b) / 2
	local cf = CFrame.lookAt(mid, b)
	part(parent, "Rail", Vector3.new(0.35, 0.4, len), cf + Vector3.new(0, height * 0.75, 0), C.timber, { material = Enum.Material.Wood })
	part(parent, "Rail", Vector3.new(0.35, 0.4, len), cf + Vector3.new(0, height * 0.4, 0), C.timber, { material = Enum.Material.Wood })
	local posts = math.max(2, math.floor(len / 6) + 1)
	for i = 0, posts - 1 do
		local p = a:Lerp(b, i / (posts - 1))
		part(parent, "Post", Vector3.new(height + 0.4, 0.7, 0.7), CFrame.new(p + Vector3.new(0, (height + 0.4) / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.timberDark, { shape = Enum.PartType.Cylinder, material = Enum.Material.Wood })
	end
end

---------------------------------------------------------------------------
-- Terrain
---------------------------------------------------------------------------
local function buildTerrain()
	local t = workspace.Terrain
	local b = ZoneConfig.WorldBounds
	-- Voxel smoothing puts the surface ~2 studs above a block's top face, so the
	-- block's top sits at y = -2 to land the walkable surface at y = 0 (the
	-- height every authored floor, path and prop assumes).
	t:FillBlock(CFrame.new(b.center.X, -6, b.center.Z), Vector3.new(b.size.X + 40, 8, b.size.Z + 40), Enum.Material.Grass)
	local hill = ZoneConfig.HillPeak
	t:FillBall(hill.center, hill.radius, Enum.Material.Grass)
	for _, bump in { Vector3.new(150, -34, 160), Vector3.new(-30, -36, 190), Vector3.new(185, -34, 40), Vector3.new(-190, -34, 20) } do
		t:FillBall(bump, 40, Enum.Material.Grass)
	end
	-- Creek: carve then fill shallow water (animals avoid Water floors).
	local cr = ZoneConfig.Creek
	local len = cr.zEnd - cr.zStart
	local cf = CFrame.new(cr.x, 0, cr.zStart + len / 2)
	t:FillBlock(cf + Vector3.new(0, -1, 0), Vector3.new(cr.width, 6, len), Enum.Material.Air)
	t:FillBlock(cf + Vector3.new(0, -6, 0), Vector3.new(cr.width + 4, 4, len), Enum.Material.Mud)
	t:FillBlock(cf + Vector3.new(0, -2.5, 0), Vector3.new(cr.width, 3, len), Enum.Material.Water)
	t:FillBall(Vector3.new(cr.x, -3, cr.zStart), 7, Enum.Material.Water)
end

---------------------------------------------------------------------------
-- Paths and hub
---------------------------------------------------------------------------
local function buildTrail(ground: Instance)
	local pts = ZoneConfig.Trail
	for i = 1, #pts - 1 do
		local a, b = pts[i], pts[i + 1]
		local mid = (a + b) / 2
		local len = (b - a).Magnitude
		part(ground, "Trail", Vector3.new(10, 0.4, len), CFrame.lookAt(mid, b) + Vector3.new(0, 0.05, 0), C.path, { material = Enum.Material.Sand })
		part(ground, "TrailJoint", Vector3.new(0.4, 10, 10), CFrame.new(b + Vector3.new(0, 0.05, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.path, { shape = Enum.PartType.Cylinder, material = Enum.Material.Sand })
	end
	-- Hub to meadow arch, hub to plots.
	part(ground, "HubPath", Vector3.new(12, 0.4, 50), CFrame.new(0, 0.05, 0), C.path, { material = Enum.Material.Sand })
	for _, def in ZoneConfig.Plots do
		local entrance = ZoneConfig.plotToWorld(def, ZoneConfig.PlotLayout.Entrance)
		local a = Vector3.new(entrance.X, 0, entrance.Z)
		local b = Vector3.new(math.sign(entrance.X) * 32, 0, entrance.Z)
		part(ground, "PlotPath", Vector3.new(10, 0.4, (b - a).Magnitude + 6), CFrame.lookAt((a + b) / 2, b) + Vector3.new(0, 0.05, 0), C.path, { material = Enum.Material.Sand })
	end
end

local function buildShop(parent: Instance, kind: string, cfg: any, roof: Color3, title: string, glyph: string)
	local m = model(parent, if kind == "workshop" then "UpgradeWorkshop" else "ResourceExchange")
	local blockers = m
	local base = CFrame.lookAt(cfg.position, cfg.position + cfg.facing)
	-- Floor, walls (back + sides), roof, counter. Front (-Z of base) is open.
	part(m, "Floor", Vector3.new(18, 1, 14), base * CFrame.new(0, 0.5, 0), C.timber, { material = Enum.Material.WoodPlanks })
	part(blockers, "BackWall", Vector3.new(18, 10, 1), base * CFrame.new(0, 5.5, 6.5), C.cream, { material = Enum.Material.Plaster })
	part(blockers, "SideWallL", Vector3.new(1, 10, 14), base * CFrame.new(-8.5, 5.5, 0), C.cream, { material = Enum.Material.Plaster })
	part(blockers, "SideWallR", Vector3.new(1, 10, 14), base * CFrame.new(8.5, 5.5, 0), C.cream, { material = Enum.Material.Plaster })
	for _, x in { -8.5, 8.5 } do
		part(blockers, "Beam", Vector3.new(1.2, 10.5, 1.2), base * CFrame.new(x, 5.5, -7), C.timberDark, { material = Enum.Material.Wood })
	end
	part(blockers, "Lintel", Vector3.new(18.5, 1.2, 1.2), base * CFrame.new(0, 10.4, -7), C.timberDark, { material = Enum.Material.Wood })
	wedge(blockers, "RoofFront", Vector3.new(20, 4, 9), base * CFrame.new(0, 13, -3.5), roof)
	wedge(blockers, "RoofBack", Vector3.new(20, 4, 9), base * CFrame.new(0, 13, 5.5) * CFrame.Angles(0, math.rad(180), 0), roof)
	if kind == "exchange" then
		-- Striped awning.
		for i = 0, 5 do
			decor(m, "Awning", Vector3.new(3, 0.3, 4), base * CFrame.new(-7.5 + i * 3, 9.2, -9) * CFrame.Angles(math.rad(-18), 0, 0), if i % 2 == 0 then roof else C.cream)
		end
		for i, x in { -5, -1.5, 2 } do
			local crate = part(m, "Crate" .. i, Vector3.new(2.6, 2, 2.6), base * CFrame.new(x, 2, 3.5), C.timber, { material = Enum.Material.WoodPlanks })
			decor(m, "Goods", Vector3.new(2.2, 0.8, 2.2), crate.CFrame * CFrame.new(0, 1.2, 0), ({ C.paleYellow, C.orange, Color3.fromRGB(230, 245, 250) })[i], Enum.PartType.Ball)
		end
	else
		-- Workbench + vacuum display + gear emblem.
		part(m, "Bench", Vector3.new(6, 3, 3), base * CFrame.new(-4, 2.5, 4), C.timberDark, { material = Enum.Material.Wood })
		local display = part(m, "DisplayStand", Vector3.new(2, 3, 2), base * CFrame.new(4, 2.5, 4), C.deepTeal)
		decor(m, "DisplayPack", Vector3.new(1.8, 2.2, 1.2), display.CFrame * CFrame.new(0, 2.6, 0), C.teal)
		decor(m, "DisplayMotor", Vector3.new(0.8, 1.2, 1.2), display.CFrame * CFrame.new(0, 3, 0.9), C.orange, Enum.PartType.Cylinder)
		decor(m, "Gear", Vector3.new(0.5, 3, 3), base * CFrame.new(0, 12, -7.8) * CFrame.Angles(0, math.rad(90), 0), C.brass, Enum.PartType.Cylinder, Enum.Material.Metal)
	end
	local counter = part(m, "Counter", Vector3.new(14, 3.4, 2.4), base * CFrame.new(0, 2.2, -5.2), C.timber, { material = Enum.Material.WoodPlanks })
	part(m, "CounterTop", Vector3.new(14.6, 0.4, 3), counter.CFrame * CFrame.new(0, 1.9, 0), C.timberDark, { material = Enum.Material.Wood })
	sign(m, "TitleSign", base * CFrame.new(0, 11.8, -8.2), Vector2.new(13, 3), glyph .. "  " .. title)
	-- Prompt anchor at the authoritative counter position.
	local anchor = part(m, "StationAnchor", Vector3.new(1, 1, 1), CFrame.new(cfg.counter + Vector3.new(0, 3, 0)), C.cream, { collide = false, query = false, transparency = 1 })
	local actionText = if kind == "workshop" then "Open Workshop" else "Sell Resources"
	prompt(anchor, kind, actionText, title)
	m:SetAttribute("StationKind", kind)
	return m
end

local function buildHub(world: Instance)
	local hub = folder(world, "Hub")
	local ground = world:FindFirstChild("Ground") :: Instance
	local blockers = world:FindFirstChild("Blockers") :: Instance
	local decorF = world:FindFirstChild("Decor") :: Instance
	local c = ZoneConfig.Hub.plazaCenter
	part(ground, "Plaza", Vector3.new(0.4, 74, 74), CFrame.new(c + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.plaza, { shape = Enum.PartType.Cylinder, material = Enum.Material.Cobblestone })
	part(ground, "PlazaRing", Vector3.new(0.45, 18, 18), CFrame.new(c + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.plazaDark, { shape = Enum.PartType.Cylinder, material = Enum.Material.Slate })
	-- Fountain-like centerpiece (teal basin).
	part(blockers, "Basin", Vector3.new(2, 9, 9), CFrame.new(c + Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.stone, { shape = Enum.PartType.Cylinder, material = Enum.Material.Slate })
	decor(decorF, "BasinWater", Vector3.new(0.3, 7.5, 7.5), CFrame.new(c + Vector3.new(0, 2.05, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.teal, Enum.PartType.Cylinder, Enum.Material.Glass)
	buildShop(hub, "workshop", ZoneConfig.Hub.workshop, C.roofRed, "UPGRADE WORKSHOP", "⚙")
	buildShop(hub, "exchange", ZoneConfig.Hub.exchange, C.roofBlue, "RESOURCE EXCHANGE", "⇄")
	-- Spawn arch.
	local sp = ZoneConfig.Hub.spawn
	local arch = model(world:FindFirstChild("Landmarks") :: Instance, "SpawnArch")
	for _, x in { -8, 8 } do
		part(arch, "Pillar", Vector3.new(2.4, 12, 2.4), CFrame.new(sp + Vector3.new(x, 6, -6)), C.stone, { material = Enum.Material.Slate })
		decor(arch, "Lantern", Vector3.new(1, 1.4, 1), CFrame.new(sp + Vector3.new(x, 9, -4.6)), C.paleYellow, nil, Enum.Material.Neon)
	end
	part(arch, "Top", Vector3.new(19, 2, 2.4), CFrame.new(sp + Vector3.new(0, 12.5, -6)), C.stone, { material = Enum.Material.Slate })
	sign(arch, "SpawnSign", CFrame.new(sp + Vector3.new(0, 15, -6)) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(10, 2.4), "SPAWN", "Label", C.deepTeal)
	local spawnLoc = Instance.new("SpawnLocation")
	spawnLoc.Name = "HubSpawn"
	spawnLoc.Anchored = true
	spawnLoc.Size = Vector3.new(8, 0.4, 8)
	spawnLoc.CFrame = CFrame.new(sp + Vector3.new(0, 0.2, 0))
	spawnLoc.Color = C.teal
	spawnLoc.Material = Enum.Material.SmoothPlastic
	spawnLoc.Neutral = true
	spawnLoc.Duration = 0
	spawnLoc.Parent = hub
	local decal = spawnLoc:FindFirstChildOfClass("Decal")
	if decal then
		decal:Destroy()
	end
	-- Signposts.
	local post = CFrame.new(Vector3.new(14, 0, -18))
	part(blockers, "SignPost", Vector3.new(0.8, 7, 0.8), post * CFrame.new(0, 3.5, 0), C.timberDark, { material = Enum.Material.Wood })
	sign(hub, "MeadowSign", post * CFrame.new(0, 6, 0) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(7, 1.4), "Meadow ↓", "Label", C.forest)
	sign(hub, "PlotsSign", post * CFrame.new(0, 4.4, 0) * CFrame.Angles(0, math.rad(90), 0), Vector2.new(7, 1.4), "Sanctuaries ↔")
	sign(hub, "ShopsSign", post * CFrame.new(0, 2.8, 0) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(7, 1.4), "Shops ↑")
	-- Directional sanctuary signs facing the spawn (V15). Seen from spawn
	-- (looking +Z), -X is to the right.
	local dirPost = CFrame.new(Vector3.new(-14, 0, -60))
	part(blockers, "SignPost", Vector3.new(0.8, 6, 0.8), dirPost * CFrame.new(0, 3, 0), C.timberDark, { material = Enum.Material.Wood })
	arrowSign(hub, "SanctuaryRightSign", dirPost * CFrame.new(0, 5.2, -0.5), Vector2.new(9, 1.4), "Sanctuaries 1 & 3 →", C.deepTeal)
	arrowSign(hub, "SanctuaryLeftSign", dirPost * CFrame.new(0, 3.6, -0.5), Vector2.new(9, 1.4), "← Sanctuaries 2 & 4", C.deepTeal)
	arrowSign(hub, "MeadowAheadSign", dirPost * CFrame.new(0, 2.0, -0.5), Vector2.new(9, 1.4), "↑ Meadow (ahead)", C.forest)
	-- Planters around the plaza.
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2 + math.pi / 8
		local p = c + Vector3.new(math.cos(a) * 31, 0, math.sin(a) * 31)
		if math.abs(p.X) > 12 or p.Z < c.Z then
			part(blockers, "Planter", Vector3.new(4, 1.4, 4), CFrame.new(p + Vector3.new(0, 0.7, 0)), C.timber, { material = Enum.Material.WoodPlanks })
			shrub(decorF, p + Vector3.new(0, 1, 0), 0.8, if i % 2 == 0 then C.lavender else C.paleYellow)
		end
	end
	-- Zone marker for the hub safe area.
	local zones = world:FindFirstChild("Zones") :: Instance
	local hz = part(zones, "Hub", ZoneConfig.Hub.size, CFrame.new(ZoneConfig.Hub.center + Vector3.new(0, ZoneConfig.Hub.size.Y / 2, 0)), C.teal, { collide = false, query = false, transparency = 1, shadow = false })
	hz:SetAttribute("ZoneId", "Hub")
	hz:SetAttribute("CaptureAllowed", false)
end

---------------------------------------------------------------------------
-- Plots (reference board C)
---------------------------------------------------------------------------
local function buildPlot(plots: Instance, def: any)
	local L = ZoneConfig.PlotLayout
	local cf = ZoneConfig.plotCFrame(def)
	local m = model(plots, def.id)
	m:SetAttribute("PlotId", def.id)
	m:SetAttribute("OwnerUserId", 0)
	local plotNumber = 0
	for i, d in ZoneConfig.Plots do
		if d.id == def.id then
			plotNumber = i
		end
	end
	m:SetAttribute("PlotNumber", plotNumber)
	local function at(localPos: Vector3): CFrame
		return cf * CFrame.new(localPos)
	end
	local floorFolder = folder(m, "Floor")
	-- Phase 2 footprint: local Z -40 (entrance) .. +90 (rear expansion).
	local fmin, fmax = L.FootprintMin, L.FootprintMax
	local depth = fmax.Z - fmin.Z
	local midZ = (fmax.Z + fmin.Z) / 2
	part(floorFolder, "PlotFloor", Vector3.new(L.Size.X, 0.4, depth), at(Vector3.new(0, 0.1, midZ)), C.plotGrass, { material = Enum.Material.Grass })
	part(floorFolder, "CenterPath", Vector3.new(12, 0.42, depth), at(Vector3.new(0, 0.12, midZ)), C.path, { material = Enum.Material.Sand })
	part(floorFolder, "BackPath", Vector3.new(44, 0.42, 8), at(Vector3.new(0, 0.12, 30)), C.path, { material = Enum.Material.Sand })
	part(floorFolder, "RearPath", Vector3.new(L.Size.X - 8, 0.42, 6), at(Vector3.new(0, 0.12, 85)), C.path, { material = Enum.Material.Sand })

	-- Perimeter fence with a wide entrance gap at local -Z.
	local fences = folder(m, "Fences")
	local hx, hz = L.Size.X / 2, -fmin.Z -- hz: entrance edge distance (40)
	local corners = {
		Vector3.new(-hx, 0, fmin.Z), Vector3.new(hx, 0, fmin.Z), Vector3.new(hx, 0, fmax.Z), Vector3.new(-hx, 0, fmax.Z),
	}
	local function w(v: Vector3): Vector3
		return (cf * CFrame.new(v)).Position
	end
	fenceLine(fences, w(Vector3.new(-hx, 0, -hz)), w(Vector3.new(-8, 0, -hz)), 3)
	fenceLine(fences, w(Vector3.new(8, 0, -hz)), w(Vector3.new(hx, 0, -hz)), 3)
	fenceLine(fences, w(corners[2]), w(corners[3]), 3)
	fenceLine(fences, w(corners[3]), w(corners[4]), 3)
	fenceLine(fences, w(corners[4]), w(corners[1]), 3)

	-- Entrance arch + owner sign.
	local arch = model(m, "EntranceArch")
	for _, x in { -7.5, 7.5 } do
		part(arch, "ArchPost", Vector3.new(1.4, 11, 1.4), at(Vector3.new(x, 5.5, -hz)), C.timberDark, { material = Enum.Material.Wood })
	end
	part(arch, "ArchBeam", Vector3.new(17, 1.4, 1.6), at(Vector3.new(0, 11, -hz)), C.timberDark, { material = Enum.Material.Wood })
	local ownerSign = sign(arch, "OwnerSign", at(Vector3.new(0, 13.2, -hz)) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(15, 2.8), "Available Sanctuary", "OwnerLabel", C.deepTeal)
	local _ = ownerSign
	sign(arch, "StatusSign", at(Vector3.new(0, 9.6, -hz - 0.3)) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(6, 1.2), "Open", "StatusLabel", C.cream, Color3.fromRGB(41, 54, 58))
	-- Distinctive entrance silhouette (V15): an orange gable roof over the
	-- beam and numbered post plaques visible from the hub path.
	for _, side in { -1, 1 } do
		local roof = Instance.new("WedgePart")
		roof.Name = "ArchRoof"
		roof.Anchored = true
		roof.Size = Vector3.new(2.4, 2.6, 9.2)
		roof.CFrame = at(Vector3.new(side * 4.4, 15.9, -hz)) * CFrame.Angles(0, math.rad(-side * 90), 0)
		roof.Color = C.orange
		roof.Material = Enum.Material.SmoothPlastic
		roof.TopSurface = Enum.SurfaceType.Smooth
		roof.BottomSurface = Enum.SurfaceType.Smooth
		roof.Parent = arch
	end
	for _, x in { -7.5, 7.5 } do
		sign(arch, "PlotNumberSign", at(Vector3.new(x, 7.2, -hz - 0.9)) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(1.4, 1.6), tostring(plotNumber), "Label", C.orange, C.cream)
	end
	local respawn = part(m, "RespawnAnchor", Vector3.new(2, 0.2, 2), at(L.RespawnAnchor), C.teal, { collide = false, query = false, transparency = 1, shadow = false })
	local _r = respawn

	-- Pens. Every pen keeps its working parts in "Built"; Phase 2 rear pens
	-- also have a "Locked" construction preview, and every pen has a "Rank2"
	-- dressing (wide gate arch + pennant) shown after its capacity upgrade.
	-- SanctuaryService shows exactly one of Built/Locked per owner profile.
	local pens = folder(m, "Pens")
	for _, penId in GameConfig.Pens.Ids do
		local pl = (L.Pens :: any)[penId]
		local pdef = SanctuaryUpgradeConfig.PenById[penId]
		local pen = model(pens, penId)
		pen:SetAttribute("PenId", penId)
		local built = folder(pen, "Built")
		local locked = folder(pen, "Locked")
		local rank2 = folder(pen, "Rank2")
		local c0, s = pl.center, pl.size
		local px, pz = s.X / 2, s.Z / 2
		local gateSide = if pl.gate.X > c0.X then 1 else -1 -- which X edge holds the gate
		part(floorFolder, "PenFloor_" .. penId, Vector3.new(s.X, 0.44, s.Z), at(c0 + Vector3.new(0, 0.14, 0)), C.grass, { material = Enum.Material.Grass })
		decor(built, "Stripe", Vector3.new(s.X - 2, 0.1, 1.2), at(c0 + Vector3.new(0, 0.4, -pz + 1.2)), pdef.stripe)
		local function pw(x: number, z: number): Vector3
			return w(c0 + Vector3.new(x, 0, z))
		end
		fenceLine(built, pw(-px, -pz), pw(px, -pz), 3.5)
		fenceLine(built, pw(-px, pz), pw(px, pz), 3.5)
		fenceLine(built, pw(-gateSide * px, -pz), pw(-gateSide * px, pz), 3.5)
		-- Gate side with a broad opening.
		fenceLine(built, pw(gateSide * px, -pz), pw(gateSide * px, -4), 3.5)
		fenceLine(built, pw(gateSide * px, 4), pw(gateSide * px, pz), 3.5)
		for _, z in { -4, 4 } do
			part(built, "GatePost", Vector3.new(1, 5, 1), at(c0 + Vector3.new(gateSide * px, 2.5, z)), pdef.stripe)
		end
		-- Pen sign (always visible; text reflects locked / occupancy).
		local signCF = at(Vector3.new(pl.gate.X + gateSide * 1.5, 4.2, pl.gate.Z - 6)) * CFrame.Angles(0, math.rad(gateSide * 90), 0)
		part(pen, "SignPost", Vector3.new(0.6, 3.6, 0.6), signCF * CFrame.new(0, -2.7, 0), C.timberDark, { material = Enum.Material.Wood })
		local penNumber = table.find(GameConfig.Pens.Ids, penId) or 0
		local initial = if pdef.free then string.format("Pen %d\n%s", penNumber, pl.displayName) else string.format("Pen %d · %s\nBuild at your planning table", penNumber, pl.displayName)
		sign(pen, "PenSign", signCF, Vector2.new(5, 1.8), initial, "PenLabel", C.timberDark)
		local gateAnchor = part(built, "GateAnchor", Vector3.new(1, 1, 1), at(pl.gate + Vector3.new(gateSide * 2, 3, 0)), C.cream, { collide = false, query = false, transparency = 1, shadow = false })
		prompt(gateAnchor, "pen", "Manage Pen", pl.displayName, { PlotId = def.id, PenId = penId })
		-- Feeder trough (cosmetic) with a prompt to the same pen manager.
		local feeder = model(built, "Feeder")
		part(feeder, "Trough", Vector3.new(6, 1.4, 2), at(pl.feeder + Vector3.new(0, 0.9, 0)), C.timber, { material = Enum.Material.WoodPlanks })
		decor(feeder, "Hay", Vector3.new(5.4, 0.4, 1.5), at(pl.feeder + Vector3.new(0, 1.65, 0)), C.paleYellow, nil, Enum.Material.Fabric)
		for i, x in { -1.8, 0, 1.8 } do
			decor(feeder, "Bowl" .. i, Vector3.new(0.4, 1.1, 1.1), at(pl.feeder + Vector3.new(x, 1.75, 0)) * CFrame.Angles(0, 0, math.rad(90)), C.teal, Enum.PartType.Cylinder)
		end
		prompt(feeder:FindFirstChild("Trough") :: Instance, "pen", "Feed Animals", pl.displayName, { PlotId = def.id, PenId = penId })
		-- Rank 2: covered feeder roof, wide gate arch and a pennant.
		part(rank2, "FeederRoof", Vector3.new(7, 0.4, 3), at(pl.feeder + Vector3.new(0, 4.2, 0)), pdef.stripe)
		for _, x in { -3.2, 3.2 } do
			part(rank2, "FeederRoofPost", Vector3.new(0.4, 3.6, 0.4), at(pl.feeder + Vector3.new(x, 2.2, 0.9)), C.timberDark, { material = Enum.Material.Wood })
		end
		part(rank2, "GateArch", Vector3.new(1, 0.8, 10), at(c0 + Vector3.new(gateSide * px, 6, 0)), pdef.stripe)
		part(rank2, "PennantPole", Vector3.new(0.3, 7, 0.3), at(c0 + Vector3.new(-gateSide * (px - 1), 3.5, -pz + 1)), C.timberDark, { material = Enum.Material.Wood })
		local flag = wedge(rank2, "Pennant", Vector3.new(0.15, 1.4, 2.4), at(c0 + Vector3.new(-gateSide * (px - 1), 6.2, -pz + 2.3)), pdef.stripe)
		flag.CanCollide = false
		-- Locked preview: construction posts, planters and a readable sign.
		if not pdef.free then
			for _, cz in { -pz + 1, pz - 1 } do
				for _, cx in { -px + 1, px - 1 } do
					part(locked, "StakePost", Vector3.new(0.5, 2.4, 0.5), at(c0 + Vector3.new(cx, 1.2, cz)), C.orange)
				end
			end
			for _, sideZ in { -pz + 1, pz - 1 } do
				decor(locked, "Tape", Vector3.new(s.X - 2, 0.2, 0.15), at(c0 + Vector3.new(0, 2.1, sideZ)), C.paleYellow)
			end
			for i = -1, 1 do
				part(locked, "Planter", Vector3.new(4, 1, 2.4), at(c0 + Vector3.new(i * 8, 0.5, 4)), C.timber, { material = Enum.Material.WoodPlanks })
				shrub(locked, w(c0 + Vector3.new(i * 8, 1, 4)), 0.5, if i == 0 then C.lavender else C.paleYellow)
			end
			local regionName = if pdef.unlockReq.region == "ripplewater" then "Ripplewater Marsh" else "Sunstone Highlands"
			sign(locked, "LockedSign", at(c0 + Vector3.new(0, 3.2, -4)) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(9, 2.2),
				string.format("🔒 %s\n%d coins · needs %s", pl.displayName, pdef.unlockCost, regionName), "Label", C.deepTeal)
		end
	end

	-- Collector machine (teal/cream, window, tray, ready light).
	local col = model(m, "Collector")
	local base = at(L.Collector)
	part(col, "Body", Vector3.new(5, 5, 4), base * CFrame.new(0, 2.5, 0), C.teal)
	part(col, "Cap", Vector3.new(5.4, 0.8, 4.4), base * CFrame.new(0, 5.4, 0), C.cream)
	decor(col, "Window", Vector3.new(3.2, 2.4, 0.2), base * CFrame.new(0, 3, -2.05), Color3.fromRGB(200, 240, 236), nil, Enum.Material.Glass).Transparency = 0.3
	part(col, "Tray", Vector3.new(4, 0.6, 1.6), base * CFrame.new(0, 1.2, -2.6), C.cream)
	for i = 1, 6 do
		local bin = decor(col, "BinItem" .. i, Vector3.new(0.7, 0.7, 0.7), base * CFrame.new(-1.2 + ((i - 1) % 3) * 1.2, 1.9 + math.floor((i - 1) / 3) * 0.8, -2.1), C.cream, Enum.PartType.Ball)
		bin.Transparency = 1
	end
	decor(col, "ReadyLight", Vector3.new(0.9, 0.9, 0.9), base * CFrame.new(0, 6.2, 0), Color3.fromRGB(90, 90, 90), Enum.PartType.Ball, Enum.Material.Neon)
	sign(col, "CollectorSign", base * CFrame.new(0, 4.6, -2.15) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(4, 0.9), "COLLECTOR", "Label", C.deepTeal)
	local colAnchor = part(col, "Anchor", Vector3.new(1, 1, 1), base * CFrame.new(0, 3, -3), C.cream, { collide = false, query = false, transparency = 1, shadow = false })
	prompt(colAnchor, "collector", "Collect", "Resource Collector", { PlotId = def.id })

	-- Shed (fast battery recharge; part of the plot safe zone).
	local shed = model(m, "Shed")
	local sc = L.Shed.center
	part(shed, "ShedFloor", Vector3.new(L.Shed.size.X, 0.5, L.Shed.size.Z), at(sc + Vector3.new(0, 0.3, 0)), C.timber, { material = Enum.Material.WoodPlanks })
	part(shed, "ShedBack", Vector3.new(L.Shed.size.X, 8, 0.8), at(sc + Vector3.new(0, 4, L.Shed.size.Z / 2)), C.cream, { material = Enum.Material.Plaster })
	part(shed, "ShedSide", Vector3.new(0.8, 8, L.Shed.size.Z), at(sc + Vector3.new(-L.Shed.size.X / 2, 4, 0)), C.cream, { material = Enum.Material.Plaster })
	wedge(shed, "ShedRoof", Vector3.new(L.Shed.size.X + 1, 2.5, L.Shed.size.Z + 1), at(sc + Vector3.new(0, 9.2, 0)) * CFrame.Angles(0, math.rad(180), 0), C.roofRed)
	decor(shed, "Charger", Vector3.new(1.4, 2.4, 1), at(sc + Vector3.new(-5, 1.8, 4.5)), C.teal)
	decor(shed, "ChargerLight", Vector3.new(0.5, 0.5, 0.2), at(sc + Vector3.new(-5, 2.6, 3.95)), Color3.fromRGB(120, 255, 160), nil, Enum.Material.Neon)

	-- Garden beds: five free beds + four greenhouse beds (Phase 2). A
	-- greenhouse bed only works once its greenhouse is owned (server check).
	local garden = folder(m, "Garden")
	for _, nodeId in FoodConfig.AllGardenNodeIds do
		local food = FoodConfig.ByGardenNode[nodeId]
		local lp = (L.Garden :: any)[nodeId]
		local node = model(garden, nodeId)
		node:SetAttribute("NodeId", nodeId)
		node:SetAttribute("FoodId", food.id)
		node:SetAttribute("NextReadyAt", 0)
		part(node, "Bed", Vector3.new(9, 1.2, 6), at(lp + Vector3.new(0, 0.6, 0)), C.timber, { material = Enum.Material.WoodPlanks })
		part(node, "Soil", Vector3.new(8.2, 0.3, 5.2), at(lp + Vector3.new(0, 1.25, 0)), C.soil, { material = Enum.Material.Ground })
		local plant = model(node, "Plant")
		for i = 1, 6 do
			local off = Vector3.new(-2.8 + ((i - 1) % 3) * 2.8, 1.4, -1.2 + math.floor((i - 1) / 3) * 2.4)
			local g = at(lp + off)
			if food.id == "carrot" then
				decor(plant, "Root", Vector3.new(0.6, 0.5, 0.6), g * CFrame.new(0, 0.1, 0), food.color, Enum.PartType.Ball)
				decor(plant, "Leaves", Vector3.new(0.5, 1.4, 0.5), g * CFrame.new(0, 0.9, 0), C.leaf)
			elseif food.id == "grain" then
				decor(plant, "Stalk", Vector3.new(0.25, 2.2, 0.25), g * CFrame.new(0, 1.1, 0), Color3.fromRGB(200, 170, 70))
				decor(plant, "Head", Vector3.new(0.5, 0.9, 0.5), g * CFrame.new(0, 2.3, 0), food.color, Enum.PartType.Ball)
			elseif food.id == "forage_leaves" then
				decor(plant, "LeafA", Vector3.new(1.2, 0.9, 0.3), g * CFrame.new(-0.3, 0.6, 0) * CFrame.Angles(0, 0, math.rad(30)), food.color, Enum.PartType.Ball)
				decor(plant, "LeafB", Vector3.new(1.2, 0.9, 0.3), g * CFrame.new(0.3, 0.6, 0) * CFrame.Angles(0, 0, math.rad(-30)), food.color, Enum.PartType.Ball)
			elseif food.id == "berries" then
				decor(plant, "Bush", Vector3.new(1.8, 1.5, 1.8), g * CFrame.new(0, 0.7, 0), C.leafDark, Enum.PartType.Ball)
				decor(plant, "Berry1", Vector3.new(0.45, 0.45, 0.45), g * CFrame.new(0.5, 1.1, -0.6), food.color, Enum.PartType.Ball)
				decor(plant, "Berry2", Vector3.new(0.45, 0.45, 0.45), g * CFrame.new(-0.5, 1.2, -0.5), food.color, Enum.PartType.Ball)
			elseif food.id == "reed_shoot" then
				for _, x in { -0.25, 0.25 } do
					decor(plant, "Stem", Vector3.new(0.18, 2.0, 0.18), g * CFrame.new(x, 1.0, 0) * CFrame.Angles(0, 0, math.rad(x * 30)), food.color)
					decor(plant, "Head", Vector3.new(0.3, 0.7, 0.3), g * CFrame.new(x * 1.4, 2.1, 0), Color3.fromRGB(170, 112, 60), Enum.PartType.Ball)
				end
			elseif food.id == "pond_berry" then
				decor(plant, "Leaf", Vector3.new(1.4, 0.2, 1.0), g * CFrame.new(0, 0.35, 0), C.leaf, Enum.PartType.Ball)
				decor(plant, "Berry1", Vector3.new(0.6, 0.6, 0.6), g * CFrame.new(0.2, 0.7, -0.1), food.color, Enum.PartType.Ball)
				decor(plant, "Berry2", Vector3.new(0.5, 0.5, 0.5), g * CFrame.new(-0.3, 0.65, 0.2), food.color, Enum.PartType.Ball)
			elseif food.id == "sunroot" then
				decor(plant, "Bulb", Vector3.new(0.8, 0.7, 0.8), g * CFrame.new(0, 0.3, 0), food.color, Enum.PartType.Ball)
				decor(plant, "Curl", Vector3.new(0.2, 0.9, 0.5), g * CFrame.new(0, 1.0, 0) * CFrame.Angles(math.rad(25), 0, 0), C.leaf, Enum.PartType.Ball)
			elseif food.id == "stoneleaf" then
				for j = 0, 2 do
					local a = j * math.pi * 2 / 3
					decor(plant, "Leaf", Vector3.new(0.5, 0.2, 0.9), g * CFrame.new(math.cos(a) * 0.35, 0.45, math.sin(a) * 0.35) * CFrame.Angles(0, -a, math.rad(15)), food.color, Enum.PartType.Ball)
					decor(plant, "Vein", Vector3.new(0.08, 0.22, 0.7), g * CFrame.new(math.cos(a) * 0.35, 0.5, math.sin(a) * 0.35) * CFrame.Angles(0, -a, math.rad(15)), C.cream)
				end
			else
				for j = 0, 3 do
					local a = j * math.pi / 2
					decor(plant, "CloverLeaf", Vector3.new(0.6, 0.15, 0.6), g * CFrame.new(math.cos(a) * 0.3, 0.6, math.sin(a) * 0.3), food.color, Enum.PartType.Ball)
				end
				decor(plant, "Stem", Vector3.new(0.12, 0.6, 0.12), g * CFrame.new(0, 0.3, 0), C.leafDark)
			end
		end
		local gh = FoodConfig.NodeGreenhouse[nodeId]
		if gh then
			node:SetAttribute("Greenhouse", gh)
		end
		local anchor = part(node, "Anchor", Vector3.new(1, 1, 1), at(lp + Vector3.new(0, 3, 0)), C.cream, { collide = false, query = false, transparency = 1, shadow = false })
		prompt(anchor, "garden", "Harvest " .. food.displayName, "Garden", { PlotId = def.id, NodeId = nodeId })
		sign(node, "BedSign", at(lp + Vector3.new(0, 1.3, -3.2)) * CFrame.Angles(0, math.rad(180), 0) * CFrame.Angles(math.rad(-20), 0, 0), Vector2.new(4, 0.8), food.displayName, "Label", C.cream, Color3.fromRGB(41, 54, 58))
	end

	-- Decorative flowers along the front fence (outside the pens).
	local d = folder(m, "Decor")
	for i = 0, 5 do
		local x = -45 + i * 18
		if math.abs(x) > 10 then
			shrub(d, w(Vector3.new(x, 0, -hz + 3)), 0.6, if i % 2 == 0 then C.lavender else C.paleYellow)
		end
	end
	-- Phase 2 modules: planning table, garden board, greenhouses, storage.
	local modules = folder(m, "Modules")
	local pt = model(modules, "PlanningTable")
	local ptc = at(L.PlanningTable)
	part(pt, "Desk", Vector3.new(6, 0.5, 3), ptc * CFrame.new(0, 2.6, 0), C.timber, { material = Enum.Material.WoodPlanks })
	for _, x in { -2.6, 2.6 } do
		for _, z in { -1.2, 1.2 } do
			part(pt, "Leg", Vector3.new(0.4, 2.4, 0.4), ptc * CFrame.new(x, 1.2, z), C.timberDark, { material = Enum.Material.Wood })
		end
	end
	decor(pt, "Blueprint", Vector3.new(4.4, 0.06, 2.2), ptc * CFrame.new(0, 2.9, 0), Color3.fromRGB(120, 170, 220))
	sign(pt, "PlanningSign", ptc * CFrame.new(0, 5.2, 1.4) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(6, 1.4), "Sanctuary Planner", "Label", C.deepTeal)
	part(pt, "SignPost", Vector3.new(0.4, 2.6, 0.4), ptc * CFrame.new(0, 3.8, 1.4), C.timberDark, { material = Enum.Material.Wood })
	local ptAnchor = part(pt, "Anchor", Vector3.new(1, 1, 1), ptc * CFrame.new(0, 3, -2), C.cream, { collide = false, query = false, transparency = 1, shadow = false })
	prompt(ptAnchor, "planning", "Plan Sanctuary", "Planning Table", { PlotId = def.id })
	local gb = model(modules, "GardenBoard")
	local gbc = at(L.GardenBoard)
	part(gb, "Post", Vector3.new(0.5, 4, 0.5), gbc * CFrame.new(0, 2, 0), C.timberDark, { material = Enum.Material.Wood })
	sign(gb, "GardenSign", gbc * CFrame.new(0, 3.8, -0.3) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(4.4, 1.2), "Harvest All", "Label", C.forest)
	local gbAnchor = part(gb, "Anchor", Vector3.new(1, 1, 1), gbc * CFrame.new(0, 3, -1.5), C.cream, { collide = false, query = false, transparency = 1, shadow = false })
	prompt(gbAnchor, "gardenall", "Harvest All Ready", "Garden", { PlotId = def.id })
	for _, gdef in SanctuaryUpgradeConfig.Greenhouses do
		local gl = (L.Greenhouses :: any)[gdef.id]
		local gm = model(modules, gdef.id)
		gm:SetAttribute("UpgradeId", gdef.id)
		local builtF = folder(gm, "Built")
		local lockedF = folder(gm, "Locked")
		local gc = gl.center
		local hx2, hz2 = gl.size.X / 2, gl.size.Z / 2
		for _, cx in { -hx2, hx2 } do
			for _, cz in { -hz2, hz2 } do
				part(builtF, "Post", Vector3.new(0.6, 7, 0.6), at(gc + Vector3.new(cx, 3.5, cz)), C.cream)
			end
		end
		part(builtF, "GlassRoof", Vector3.new(gl.size.X + 1, 0.3, gl.size.Z + 1), at(gc + Vector3.new(0, 7.2, 0)), Color3.fromRGB(200, 236, 236), { material = Enum.Material.Glass, transparency = 0.55, collide = false })
		part(builtF, "RoofBeam", Vector3.new(gl.size.X + 1, 0.5, 0.5), at(gc + Vector3.new(0, 7.5, 0)), C.teal)
		sign(builtF, "GreenhouseSign", at(gc + Vector3.new(0, 6, -hz2 - 0.2)) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(9, 1.4), gdef.displayName, "Label", C.forest)
		for _, cx in { -hx2, hx2 } do
			part(lockedF, "StakePost", Vector3.new(0.5, 2.4, 0.5), at(gc + Vector3.new(cx, 1.2, -hz2)), C.orange)
		end
		decor(lockedF, "Tape", Vector3.new(gl.size.X, 0.2, 0.15), at(gc + Vector3.new(0, 2.1, -hz2)), C.paleYellow)
		local regionName = if gdef.req.region == "ripplewater" then "Ripplewater Marsh" else "Sunstone Highlands"
		sign(lockedF, "LockedSign", at(gc + Vector3.new(0, 3.4, -hz2 - 0.3)) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(9, 2), string.format("🔒 %s\n%d coins · needs %s", gdef.displayName, gdef.cost, regionName), "Label", C.deepTeal)
	end
	for i, sdef in SanctuaryUpgradeConfig.Storage do
		local sm = model(modules, sdef.id)
		local base0 = at(Vector3.new(if i == 1 then -8 else 8, 0, 86))
		local r2 = folder(sm, "Rank2")
		local r3 = folder(sm, "Rank3")
		local col0 = if sdef.kind == "food" then Color3.fromRGB(200, 150, 90) else Color3.fromRGB(110, 150, 190)
		part(sm, "Crate", Vector3.new(3, 3, 3), base0 * CFrame.new(0, 1.5, 0), col0, { material = Enum.Material.WoodPlanks })
		part(r2, "Crate2", Vector3.new(3, 3, 3), base0 * CFrame.new(if i == 1 then -3.4 else 3.4, 1.5, 0), col0, { material = Enum.Material.WoodPlanks })
		part(r3, "Crate3", Vector3.new(3, 3, 3), base0 * CFrame.new(if i == 1 then -1.7 else 1.7, 4.5, 0), col0, { material = Enum.Material.WoodPlanks })
		sign(sm, "StorageSign", base0 * CFrame.new(0, 3.6, -1.6) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(4.6, 1), sdef.displayName, "Label", C.timberDark)
	end
end

---------------------------------------------------------------------------
-- Meadow dressing
---------------------------------------------------------------------------
local function buildMeadow(world: Instance)
	local blockers = world:FindFirstChild("Blockers") :: Instance
	local decorF = world:FindFirstChild("Decor") :: Instance
	local ground = world:FindFirstChild("Ground") :: Instance
	local landmarks = world:FindFirstChild("Landmarks") :: Instance
	local zones = world:FindFirstChild("Zones") :: Instance

	-- Meadow entrance arch and boundary fence between hub and meadow.
	local a = ZoneConfig.Meadow.arch
	local arch = model(landmarks, "MeadowArch")
	for _, x in { -7, 7 } do
		part(arch, "ArchPost", Vector3.new(1.6, 12, 1.6), CFrame.new(a + Vector3.new(x, 6, 0)), C.timberDark, { material = Enum.Material.Wood })
		part(arch, "Base", Vector3.new(2.6, 2, 2.6), CFrame.new(a + Vector3.new(x, 1, 0)), C.stone, { material = Enum.Material.Slate })
	end
	part(arch, "ArchBeam", Vector3.new(17, 1.6, 1.8), CFrame.new(a + Vector3.new(0, 12, 0)), C.timberDark, { material = Enum.Material.Wood })
	sign(arch, "MeadowSign", CFrame.new(a + Vector3.new(0, 14.4, 0)), Vector2.new(14, 3), "🌿 MEADOW ENTRANCE", "Label", C.forest)
	arch:SetAttribute("Landmark", "MeadowArch")
	-- Way back, readable from inside the meadow (front face toward +Z).
	arrowSign(arch, "ReturnSign", CFrame.new(a + Vector3.new(0, 9.4, 1.2)) * CFrame.Angles(0, math.rad(180), 0), Vector2.new(11, 1.6), "↑ Hub & Sanctuaries", C.deepTeal)
	fenceLine(blockers, Vector3.new(-72, 0, a.Z), Vector3.new(-8, 0, a.Z), 3)
	fenceLine(blockers, Vector3.new(8, 0, a.Z), Vector3.new(72, 0, a.Z), 3)

	-- Creek bridge.
	local cr = ZoneConfig.Creek
	local bridge = model(landmarks, "CreekBridge")
	part(ground, "BridgeDeck", Vector3.new(cr.width + 10, 0.8, 11), CFrame.new(cr.x, 0.5, cr.bridgeZ), C.timber, { material = Enum.Material.WoodPlanks })
	for _, z in { -5.2, 5.2 } do
		part(bridge, "Rail", Vector3.new(cr.width + 8, 0.5, 0.4), CFrame.new(cr.x, 2.6, cr.bridgeZ + z), C.timberDark, { material = Enum.Material.Wood })
		for _, x in { -6, 0, 6 } do
			part(bridge, "RailPost", Vector3.new(0.5, 2.4, 0.5), CFrame.new(cr.x + x, 1.6, cr.bridgeZ + z), C.timberDark, { material = Enum.Material.Wood })
		end
	end

	-- Pockets: dressing + zone markers.
	for _, p in ZoneConfig.Pockets do
		local zm = part(zones, p.id, Vector3.new(p.size.X, 40, p.size.Z), CFrame.new(p.center + Vector3.new(0, 20, 0)), C.teal, { collide = false, query = false, transparency = 1, shadow = false })
		zm:SetAttribute("ZoneId", p.id)
		zm:SetAttribute("CaptureAllowed", true)
		local hx, hz = p.size.X / 2, p.size.Z / 2
		if p.id == "Shrubs" then
			for _ = 1, 9 do
				shrub(decorF, p.center + Vector3.new(rng:NextNumber(-hx, hx), 0, rng:NextNumber(-hz, hz)), rng:NextNumber(0.8, 1.2), if rng:NextNumber() < 0.5 then Color3.fromRGB(240, 150, 190) else C.lavender)
			end
			flowers(decorF, p.center, hx, 30)
			-- Low open-sided fence (two short runs, wide openings).
			fenceLine(blockers, p.center + Vector3.new(-hx - 2, 0, -hz - 2), p.center + Vector3.new(-hx - 2, 0, hz + 2), 2.5)
		elseif p.id == "Grain" then
			for i = 1, 70 do
				local pos = p.center + Vector3.new(rng:NextNumber(-hx, hx), 0, rng:NextNumber(-hz, hz))
				decor(decorF, "GrainTuft", Vector3.new(0.6, rng:NextNumber(1.6, 2.4), 0.6), CFrame.new(pos + Vector3.new(0, 1, 0)), Color3.fromRGB(232, 196, 80), nil, Enum.Material.Grass)
				local _ = i
			end
			part(ground, "GrainDirt", Vector3.new(p.size.X, 0.3, p.size.Z), CFrame.new(p.center + Vector3.new(0, 0.05, 0)), Color3.fromRGB(196, 160, 110), { material = Enum.Material.Ground })
			fenceLine(blockers, p.center + Vector3.new(hx + 2, 0, -hz - 2), p.center + Vector3.new(hx + 2, 0, hz + 2), 2.5)
			fenceLine(blockers, p.center + Vector3.new(-hx + 6, 0, hz + 2), p.center + Vector3.new(hx + 2, 0, hz + 2), 2.5)
			-- Small coop (original).
			local coop = model(blockers, "Coop")
			local cc = p.center + Vector3.new(hx - 4, 0, -hz + 4)
			part(coop, "CoopBody", Vector3.new(6, 4, 5), CFrame.new(cc + Vector3.new(0, 2, 0)), C.cream, { material = Enum.Material.WoodPlanks })
			wedge(coop, "CoopRoof", Vector3.new(6.6, 2, 5.6), CFrame.new(cc + Vector3.new(0, 5, 0)), C.roofRed)
		elseif p.id == "Grove" then
			for _ = 1, 8 do
				roundTree(blockers, p.center + Vector3.new(rng:NextNumber(-hx, hx), 0, rng:NextNumber(-hz, hz)), rng:NextNumber(1.1, 1.5))
			end
			for _ = 1, 6 do
				shrub(decorF, p.center + Vector3.new(rng:NextNumber(-hx, hx), 0, rng:NextNumber(-hz, hz)), 0.9, Color3.fromRGB(200, 60, 120))
			end
		elseif p.id == "Clover" then
			for _ = 1, 60 do
				local pos = p.center + Vector3.new(rng:NextNumber(-hx, hx), 0.2, rng:NextNumber(-hz, hz))
				decor(decorF, "Clover", Vector3.new(1, 0.3, 1), CFrame.new(pos), Color3.fromRGB(70, 176, 96), Enum.PartType.Ball)
			end
			flowers(decorF, p.center, hx, 20)
		elseif p.id == "Hill" then
			flowers(decorF, p.center, hx, 25)
		end
	end
	-- The Shrubs/Grain/Clover flowers sit on flat ground; hill flowers may
	-- float slightly on slopes, acceptable for the prototype.

	-- Windmill landmark (original design) on the hill.
	local wm = ZoneConfig.Windmill
	local floorHit = workspace:Raycast(Vector3.new(wm.X, 80, wm.Z), Vector3.new(0, -200, 0))
	local wy = if floorHit then floorHit.Position.Y else 0
	local mill = model(landmarks, "Windmill")
	local wb = CFrame.new(wm.X, wy, wm.Z)
	part(mill, "Tower", Vector3.new(14, 7, 7), wb * CFrame.new(0, 7, 0) * CFrame.Angles(0, 0, math.rad(90)), C.cream, { shape = Enum.PartType.Cylinder, material = Enum.Material.Plaster })
	wedge(mill, "RoofA", Vector3.new(8, 4, 4), wb * CFrame.new(0, 16, -2), C.roofRed)
	wedge(mill, "RoofB", Vector3.new(8, 4, 4), wb * CFrame.new(0, 16, 2) * CFrame.Angles(0, math.rad(180), 0), C.roofRed)
	local hubCF = wb * CFrame.new(0, 12, -4.2)
	part(mill, "Hub", Vector3.new(1.2, 1.6, 1.6), hubCF * CFrame.Angles(0, math.rad(90), 0), C.timberDark, { shape = Enum.PartType.Cylinder })
	for i = 0, 3 do
		decor(mill, "Blade" .. i, Vector3.new(1.6, 9, 0.3), hubCF * CFrame.Angles(0, 0, i * math.pi / 2 + 0.3) * CFrame.new(0, 4.6, -0.4), C.cream, nil, Enum.Material.Fabric)
	end
	mill:SetAttribute("Landmark", "Windmill")

	-- Trees, rocks and invisible walls around the world edge.
	local b = ZoneConfig.WorldBounds
	local hx, hz = b.size.X / 2, b.size.Z / 2
	local edge = folder(world, "Edge")
	for i = 0, 70 do
		local t = i / 70
		local pts = {
			Vector3.new(-hx + t * b.size.X, 0, b.center.Z - hz),
			Vector3.new(-hx + t * b.size.X, 0, b.center.Z + hz),
			Vector3.new(-hx, 0, b.center.Z - hz + t * b.size.Z),
			Vector3.new(hx, 0, b.center.Z - hz + t * b.size.Z),
		}
		for _, p in pts do
			local jitter = p + Vector3.new(rng:NextNumber(-4, 4), 0, rng:NextNumber(-4, 4))
			if rng:NextNumber() < 0.55 then
				pineTree(blockers, jitter, rng:NextNumber(1.2, 1.8))
			else
				rock(blockers, jitter, rng:NextNumber(1.2, 2.2))
			end
		end
	end
	for _, spec in {
		{ Vector3.new(0, 20, b.center.Z - hz - 3), Vector3.new(b.size.X + 10, 40, 2) },
		{ Vector3.new(0, 20, b.center.Z + hz + 3), Vector3.new(b.size.X + 10, 40, 2) },
		{ Vector3.new(-hx - 3, 20, b.center.Z), Vector3.new(2, 40, b.size.Z + 10) },
		{ Vector3.new(hx + 3, 20, b.center.Z), Vector3.new(2, 40, b.size.Z + 10) },
	} do
		part(edge, "BoundaryWall", spec[2], CFrame.new(spec[1]), C.stone, { transparency = 1, query = false, shadow = false })
	end
	-- Scattered meadow trees away from pockets and paths.
	for _ = 1, 26 do
		local p = Vector3.new(rng:NextNumber(-200, 200), 0, rng:NextNumber(40, 205))
		local clear = true
		for _, pk in ZoneConfig.Pockets do
			if ZoneConfig.inBox(p, pk.center, pk.size + Vector3.new(10, 0, 10)) then
				clear = false
			end
		end
		for i = 1, #ZoneConfig.Trail - 1 do
			local a2, b2 = ZoneConfig.Trail[i], ZoneConfig.Trail[i + 1]
			local ab = b2 - a2
			local tt = math.clamp((p - a2):Dot(ab) / ab:Dot(ab), 0, 1)
			if (a2 + ab * tt - p).Magnitude < 12 then
				clear = false
			end
		end
		if math.abs(p.X - ZoneConfig.Creek.x) < 12 or (math.abs(p.X) > 70 and p.Z < 75) then
			clear = false
		end
		if clear then
			roundTree(blockers, p, rng:NextNumber(1, 1.4))
		end
	end
	-- Meadow zone marker.
	local mz = part(zones, "Meadow", ZoneConfig.Meadow.size, CFrame.new(ZoneConfig.Meadow.center + Vector3.new(0, ZoneConfig.Meadow.size.Y / 2, 0)), C.teal, { collide = false, query = false, transparency = 1, shadow = false })
	mz:SetAttribute("ZoneId", "Meadow")
	mz:SetAttribute("CaptureAllowed", true)
end

local function setupLighting()
	Lighting.ClockTime = 14.5
	Lighting.Brightness = 2.6
	Lighting.Ambient = Color3.fromRGB(110, 110, 120)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 140, 130)
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.3
	if not Lighting:FindFirstChildOfClass("Atmosphere") then
		local atm = Instance.new("Atmosphere")
		atm.Density = 0.25
		atm.Haze = 0.6
		atm.Color = Color3.fromRGB(220, 236, 255)
		atm.Decay = Color3.fromRGB(150, 190, 220)
		atm.Parent = Lighting
	end
	if not Lighting:FindFirstChild("VacuumColor") then
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "VacuumColor"
		cc.Saturation = 0.12
		cc.Contrast = 0.05
		cc.TintColor = Color3.fromRGB(255, 250, 240)
		cc.Parent = Lighting
	end
end

-- Idempotent: builds only when World is missing. Removes the default
-- Baseplate/SpawnLocation only if they are the untouched template objects.
function WorldBuilder.build()
	if workspace:FindFirstChild("World") then
		return
	end
	local bp = workspace:FindFirstChild("Baseplate")
	if bp and bp:IsA("BasePart") and bp.Size.X >= 512 then
		bp:Destroy()
	end
	local defaultSpawn = workspace:FindFirstChild("SpawnLocation")
	if defaultSpawn and defaultSpawn:IsA("SpawnLocation") then
		defaultSpawn:Destroy()
	end
	setupLighting()
	buildTerrain()
	task.wait()
	local world = Instance.new("Folder")
	world.Name = "World"
	for _, n in { "Ground", "Blockers", "Decor", "Hub", "Plots", "Zones", "Landmarks" } do
		folder(world, n)
	end
	world.Parent = workspace
	buildTrail(world.Ground)
	task.wait()
	buildHub(world)
	task.wait()
	for _, def in ZoneConfig.Plots do
		buildPlot(world.Plots, def)
		task.wait()
	end
	buildMeadow(world)
	world:SetAttribute("BuilderVersion", 1)
end

-- Verifies the authored world contract; returns a list of problems.
function WorldBuilder.verify(): { string }
	local errs = {}
	local world = workspace:FindFirstChild("World")
	if not world then
		return { "Workspace.World missing" }
	end
	for _, n in { "Ground", "Blockers", "Decor", "Hub", "Plots", "Zones", "Landmarks" } do
		if not world:FindFirstChild(n) then
			table.insert(errs, "World." .. n .. " missing")
		end
	end
	local hub = world:FindFirstChild("Hub")
	if hub then
		local kinds = {}
		for _, d in hub:GetDescendants() do
			if d:IsA("ProximityPrompt") then
				kinds[d:GetAttribute("StationKind") or "?"] = true
			end
		end
		for _, k in { "workshop", "exchange" } do
			if not kinds[k] then
				table.insert(errs, "Hub station prompt missing: " .. k)
			end
		end
	end
	local plots = world:FindFirstChild("Plots")
	for _, def in ZoneConfig.Plots do
		local p = plots and plots:FindFirstChild(def.id)
		if not p then
			table.insert(errs, "Plot missing: " .. def.id)
		else
			local garden = p:FindFirstChild("Garden")
			for _, nodeId in FoodConfig.GardenNodeIds do
				if not (garden and garden:FindFirstChild(nodeId)) then
					table.insert(errs, def.id .. " garden node missing: " .. nodeId)
				end
			end
			local pens = p:FindFirstChild("Pens")
			for _, penId in GameConfig.Pens.Ids do
				if not (pens and pens:FindFirstChild(penId)) then
					table.insert(errs, def.id .. " pen missing: " .. penId)
				end
			end
			if not p:FindFirstChild("Collector") then
				table.insert(errs, def.id .. " collector missing")
			end
		end
	end
	return errs
end

return WorldBuilder
