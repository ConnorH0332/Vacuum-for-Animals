--!strict
-- Cosmetic-only client visuals. Nothing here changes gameplay state.
--  * creature idle animation (bob + ear/tail/leg wiggle) near the camera
--  * suction stream particles for any character with the Suctioning attribute
--  * capture burst from WorldFx
--  * garden regrowth, pen signs, collector light/bins, habitat status badges
--  * own-plot beacon

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ZoneConfig = require(Shared.Config.ZoneConfig)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local ResourceConfig = require(Shared.Config.ResourceConfig)
local MathUtil = require(Shared.MathUtil)

local Net = require(script.Parent.Net)
local StateController = require(script.Parent.StateController)

local FXController = {}

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local reducedMotion = false

---------------------------------------------------------------------------
-- Creature animation
---------------------------------------------------------------------------
type Anim = { welds: { { weld: Weld, c0: CFrame, kind: string, phase: number } }, body: Weld?, bodyC0: CFrame?, phase: number }
local anims: { [Model]: Anim } = setmetatable({}, { __mode = "k" }) :: any
local pulling: { [string]: boolean } = {}

local function animFor(m: Model): Anim?
	local a = anims[m]
	if a then
		return a
	end
	local pivot = m:FindFirstChild("BodyPivot")
	if not pivot then
		return nil
	end
	a = { welds = {}, body = nil, bodyC0 = nil, phase = math.random() * 10 }
	for _, d in m:GetDescendants() do
		if d:IsA("Weld") then
			if d.Name == "BodyWeld" then
				a.body = d
				a.bodyC0 = d.C0
			else
				local n = d.Name
				local kind = if string.sub(n, 1, 3) == "Ear" then "ear" elseif string.sub(n, 1, 4) == "Tail" then "tail" elseif string.sub(n, 1, 3) == "Leg" then "leg" else nil
				if kind then
					table.insert(a.welds, { weld = d, c0 = d.C0, kind = kind, phase = #a.welds * 1.7 })
				end
			end
		end
	end
	anims[m] = a
	return a
end

local function animate(t: number)
	local runtime = workspace:FindFirstChild("Runtime")
	if not runtime then
		return
	end
	local camPos = camera.CFrame.Position
	local function step(m: Model, wild: boolean)
		local pp = m.PrimaryPart
		if not pp or (pp.Position - camPos).Magnitude > 140 then
			return
		end
		local a = animFor(m)
		if not a then
			return
		end
		local moving = m:GetAttribute("State") == "Wander" or m:GetAttribute("State") == "Flee"
		local pulled = wild and pulling[m:GetAttribute("EntityId") :: string] == true
		local speed = if pulled then 4 elseif moving then 2.2 else 1
		local amp = if reducedMotion then 0.3 else 1
		local tt = t * speed + a.phase
		if a.body and a.bodyC0 then
			local bob = math.abs(math.sin(tt * 3)) * 0.12 * amp * (if moving then 1.6 else 0.6)
			local shake = if pulled then CFrame.Angles(math.sin(t * 40) * 0.06 * amp, 0, math.cos(t * 37) * 0.06 * amp) else CFrame.identity
			a.body.C0 = (a.bodyC0 :: CFrame) * CFrame.new(0, bob, 0) * shake
		end
		for _, w in a.welds do
			local ang: CFrame
			if w.kind == "ear" then
				ang = CFrame.Angles(0, 0, math.sin(tt * 2 + w.phase) * 0.12 * amp)
			elseif w.kind == "tail" then
				ang = CFrame.Angles(0, math.sin(tt * 4 + w.phase) * 0.35 * amp, 0)
			else
				ang = CFrame.Angles(if moving or pulled then math.sin(tt * 8 + w.phase) * 0.45 * amp else 0, 0, 0)
			end
			w.weld.C0 = w.c0 * ang
		end
	end
	local wild = runtime:FindFirstChild("WildCreatures")
	if wild then
		for _, m in wild:GetChildren() do
			step(m :: Model, true)
		end
	end
	local hab = runtime:FindFirstChild("HabitatCreatures")
	if hab then
		for _, plotFolder in hab:GetChildren() do
			for _, m in plotFolder:GetChildren() do
				step(m :: Model, false)
			end
		end
	end
end

function FXController.setPulling(targets: { any }?)
	table.clear(pulling)
	if targets then
		for _, t in targets do
			pulling[t.entityId] = true
		end
	end
end

---------------------------------------------------------------------------
-- Suction stream (visible to everyone, from replicated character attributes)
---------------------------------------------------------------------------
type Stream = { far: Attachment, emitter: ParticleEmitter, cone: Part }
local streams: { [Model]: Stream } = {}
local localAimActive = false
local localAim = Vector3.new(0, 0, -1)

function FXController.setLocalAim(active: boolean, dir: Vector3)
	localAimActive = active
	localAim = dir
end

local function getStream(char: Model): Stream
	local s = streams[char]
	if s and s.cone.Parent then
		return s
	end
	local cone = Instance.new("Part")
	cone.Name = "SuctionCone"
	cone.Anchored = true
	cone.CanCollide = false
	cone.CanQuery = false
	cone.CanTouch = false
	cone.CastShadow = false
	cone.Transparency = 1
	cone.Size = Vector3.new(0.2, 0.2, 0.2)
	cone.Parent = camera
	local far = Instance.new("Attachment")
	far.Name = "Far"
	far.Parent = cone
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(Color3.fromRGB(200, 245, 238), Color3.fromRGB(39, 184, 161))
	e.LightEmission = 0.4
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0.1) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(0.3, 0.2), NumberSequenceKeypoint.new(1, 0.8) })
	e.Lifetime = NumberRange.new(0.35, 0.45)
	e.Rate = 40
	e.SpreadAngle = Vector2.new(18, 18)
	e.EmissionDirection = Enum.NormalId.Front
	e.Enabled = false
	e.Parent = far
	s = { far = far, emitter = e, cone = cone }
	streams[char] = s
	return s
end

local function updateStreams()
	for char, s in streams do
		if not char.Parent then
			s.cone:Destroy()
			streams[char] = nil
		end
	end
	for _, p in Players:GetPlayers() do
		local char = p.Character
		if char then
			local active = char:GetAttribute("Suctioning") == true
			local aim: Vector3? = char:GetAttribute("AimDir") :: Vector3?
			if p == player then
				active = active or localAimActive
				aim = if localAimActive then localAim else aim
			end
			local s = streams[char]
			if active and aim and aim.Magnitude > 0.1 then
				local t = char:FindFirstChild("Vacuum")
				local handle = t and t:FindFirstChild("Handle")
				local mouth = handle and handle:FindFirstChild("MouthAttachment") :: Attachment?
				if mouth then
					s = getStream(char)
					local origin = mouth.WorldPosition
					local dist = 7
					local farPos = origin + aim.Unit * dist
					s.cone.CFrame = CFrame.new(farPos)
					s.far.WorldCFrame = CFrame.lookAt(farPos, origin)
					s.emitter.Speed = NumberRange.new(dist / 0.4)
					s.emitter.Rate = if reducedMotion then 15 else 40
					s.emitter.Enabled = true
				end
			elseif s then
				s.emitter.Enabled = false
			end
		end
	end
end

local function captureBurst(pos: Vector3, speciesId: string?)
	local a = Instance.new("Part")
	a.Anchored = true
	a.CanCollide = false
	a.CanQuery = false
	a.Transparency = 1
	a.Size = Vector3.new(0.2, 0.2, 0.2)
	a.Position = pos
	a.Parent = camera
	local sp = speciesId and SpeciesConfig.ById[speciesId]
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(Color3.fromRGB(255, 244, 222), if sp and sp.rarity == "Rare" then Color3.fromRGB(242, 154, 66) else Color3.fromRGB(39, 184, 161))
	e.Speed = NumberRange.new(6, 12)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Lifetime = NumberRange.new(0.4, 0.7)
	e.Size = NumberSequence.new(0.6, 0)
	e.Enabled = false
	e.Parent = a
	e:Emit(if reducedMotion then 8 else 24)
	Debris:AddItem(a, 1.5)
end

---------------------------------------------------------------------------
-- World status (signs, collector, garden, habitat badges)
---------------------------------------------------------------------------
local badges: { [Model]: BillboardGui } = {}

local function badgeFor(m: Model): BillboardGui?
	local b = badges[m]
	if b and b.Parent then
		return b
	end
	local pp = m.PrimaryPart
	if not pp then
		return nil
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "StatusBadge"
	bb.Size = UDim2.fromOffset(130, 26)
	bb.StudsOffsetWorldSpace = Vector3.new(0, pp.Size.Y / 2 + 1.6, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 70
	bb.Adornee = pp
	local l = Instance.new("TextLabel")
	l.Name = "Text"
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundColor3 = Color3.fromRGB(255, 244, 222)
	l.BackgroundTransparency = 0.1
	l.Font = Enum.Font.GothamBold
	l.TextScaled = true
	l.TextColor3 = Color3.fromRGB(41, 54, 58)
	l.Parent = bb
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = l
	bb.Parent = player:WaitForChild("PlayerGui")
	badges[m] = bb
	return bb
end

local function updateHabitatBadges(now: number)
	for m, bb in badges do
		if not m.Parent then
			bb:Destroy()
			badges[m] = nil
		end
	end
	local runtime = workspace:FindFirstChild("Runtime")
	local hab = runtime and runtime:FindFirstChild("HabitatCreatures")
	if not hab then
		return
	end
	for _, plotFolder in hab:GetChildren() do
		for _, inst in plotFolder:GetChildren() do
			local m = inst :: Model
			local bb = badgeFor(m)
			if bb then
				local l = bb:FindFirstChild("Text") :: TextLabel
				local state = m:GetAttribute("CareState")
				local readyAt = (m:GetAttribute("ReadyAt") :: number?) or 0
				if state == "NeedsFeed" then
					l.Text = "🍽 Hungry"
					l.TextColor3 = Color3.fromRGB(196, 90, 40)
				elseif state == "Ready" or (state == "Producing" and now >= readyAt) then
					local rid = m:GetAttribute("ResourceId") :: string?
					local r = rid and ResourceConfig.ById[rid]
					l.Text = "✓ " .. (if r then r.pluralName .. " ready" else "Ready!")
					l.TextColor3 = Color3.fromRGB(46, 140, 80)
				else
					l.Text = "⏳ " .. MathUtil.formatSeconds(math.max(0, readyAt - now))
					l.TextColor3 = Color3.fromRGB(14, 92, 99)
				end
			end
		end
	end
end

local function updatePlots(now: number)
	local world = workspace:FindFirstChild("World")
	local plots = world and world:FindFirstChild("Plots")
	if not plots then
		return
	end
	for _, plot in plots:GetChildren() do
		-- Pen signs.
		local pens = plot:FindFirstChild("Pens")
		if pens then
			for _, pen in pens:GetChildren() do
				local penId = pen.Name
				local pl = (ZoneConfig.PlotLayout.Pens :: any)[penId]
				local n = (plot:GetAttribute("Occupancy_" .. penId) :: number?) or 0
				local signPart = pen:FindFirstChild("PenSign")
				if signPart and pl then
					local text = string.format("%s\n%d/3 animals", pl.displayName, n)
					for _, d in signPart:GetDescendants() do
						if d:IsA("TextLabel") and d.Text ~= text then
							d.Text = text
						end
					end
				end
			end
		end
		-- Collector light + bin items.
		local col = plot:FindFirstChild("Collector")
		if col then
			local units = (plot:GetAttribute("ReadyUnits") :: number?) or 0
			local light = col:FindFirstChild("ReadyLight") :: BasePart?
			if light then
				local pulse = 0.5 + 0.5 * math.sin(now * 4)
				light.Color = if units > 0 then Color3.fromRGB(80, 230 - 40 * pulse, 120) else Color3.fromRGB(90, 90, 90)
			end
			for i = 1, 6 do
				local b = col:FindFirstChild("BinItem" .. i) :: BasePart?
				if b then
					b.Transparency = if i <= math.min(6, units) then 0 else 1
				end
			end
		end
		-- Garden regrowth (shared visuals use node attributes; own data wins).
		local garden = plot:FindFirstChild("Garden")
		if garden then
			local mine = plot.Name == StateController.myPlotId()
			for _, node in garden:GetChildren() do
				local nodeId = node.Name
				local nextAt = (node:GetAttribute("NextReadyAt") :: number?) or 0
				if mine and StateController.profile and StateController.profile.garden then
					nextAt = StateController.profile.garden[nodeId] or nextAt
				end
				local ready = now >= nextAt
				local plant = node:FindFirstChild("Plant")
				if plant then
					local want = if ready then 0 else 0.75
					for _, p in plant:GetChildren() do
						if p:IsA("BasePart") and p.Transparency ~= want then
							p.Transparency = want
						end
					end
				end
				local anchor = node:FindFirstChild("Anchor") :: BasePart?
				if anchor then
					local bb = anchor:FindFirstChild("RegrowTimer") :: BillboardGui?
					if not bb then
						local g = Instance.new("BillboardGui")
						g.Name = "RegrowTimer"
						g.Size = UDim2.fromOffset(70, 22)
						g.StudsOffset = Vector3.new(0, 1.5, 0)
						g.MaxDistance = 50
						local l = Instance.new("TextLabel")
						l.Name = "Text"
						l.Size = UDim2.fromScale(1, 1)
						l.BackgroundTransparency = 0.2
						l.BackgroundColor3 = Color3.fromRGB(255, 244, 222)
						l.Font = Enum.Font.GothamBold
						l.TextScaled = true
						l.TextColor3 = Color3.fromRGB(14, 92, 99)
						l.Parent = g
						Instance.new("UICorner").Parent = l
						g.Parent = anchor
						bb = g
					end
					local g = bb :: BillboardGui
					g.Enabled = mine and not ready
					if not ready then
						(g:FindFirstChild("Text") :: TextLabel).Text = "🌱 " .. MathUtil.formatSeconds(nextAt - now)
					end
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Own plot beacon
---------------------------------------------------------------------------
local beacon: Part? = nil
local function updateBeacon()
	local plotId = StateController.myPlotId()
	if not plotId then
		if beacon then
			beacon.Transparency = 1
		end
		return
	end
	local def = nil
	for _, d in ZoneConfig.Plots do
		if d.id == plotId then
			def = d
		end
	end
	if not def then
		return
	end
	if not beacon then
		local b = Instance.new("Part")
		b.Name = "OwnPlotBeacon"
		b.Anchored = true
		b.CanCollide = false
		b.CanQuery = false
		b.CanTouch = false
		b.CastShadow = false
		b.Material = Enum.Material.Neon
		b.Color = Color3.fromRGB(39, 184, 161)
		b.Shape = Enum.PartType.Cylinder
		b.Size = Vector3.new(120, 2.2, 2.2)
		b.Parent = camera
		beacon = b
	end
	local b = beacon :: Part
	local pos = ZoneConfig.plotToWorld(def, Vector3.new(0, 60, -40))
	b.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
	-- Fade when the player is already home.
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local dist = if root then (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(pos.X, 0, pos.Z)).Magnitude else 999
	b.Transparency = if dist < 45 then 1 else 0.7
end

function FXController.Start()
	Net.Remotes.WorldFx.OnClientEvent:Connect(function(p)
		if type(p) == "table" and p.kind == "capture" and typeof(p.position) == "Vector3" then
			captureBurst(p.position, p.speciesId)
		end
	end)
	StateController.Changed:Connect(function()
		local prof = StateController.profile
		reducedMotion = prof ~= nil and prof.settings.reducedMotion == true
	end)
	local acc = 0
	RunService.RenderStepped:Connect(function(dt)
		local t = os.clock()
		animate(t)
		updateStreams()
		acc += dt
		if acc >= 0.2 then
			acc = 0
			local now = StateController.serverNow()
			local ok, err = pcall(function()
				updateHabitatBadges(now)
				updatePlots(now)
				updateBeacon()
			end)
			if not ok then
				warn("[FX]", err)
			end
		end
	end)
end

return FXController
