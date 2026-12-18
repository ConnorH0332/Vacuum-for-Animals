-- Builds a CreatureBuilder template from an imported Blender model.
-- DATA = { id, envelope = {x,y,z}, parts = { name = {center, size, weld?, joint?} } }
local HttpService = game:GetService("HttpService")
local RS = game:GetService("ReplicatedStorage")
local DATA = HttpService:JSONDecode(DATA_JSON)
local SRC_NAME = SOURCE_NAME
local src = workspace:FindFirstChild(SRC_NAME)
assert(src, "no imported model " .. SRC_NAME)
local folder = RS:FindFirstChild("CreatureModels") or Instance.new("Folder")
folder.Name = "CreatureModels"
folder.Parent = RS
local old = folder:FindFirstChild(DATA.id)
if old then old:Destroy() end

local env = Vector3.new(DATA.envelope[1], DATA.envelope[2], DATA.envelope[3])
local model = Instance.new("Model")
model.Name = DATA.id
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
local pivot = Instance.new("Part")
pivot.Name = "BodyPivot"
pivot.Size = Vector3.new(0.2, 0.2, 0.2)
pivot.Transparency = 1
pivot.Anchored = false
pivot.CanCollide = false
pivot.CanQuery = false
pivot.CanTouch = false
pivot.Massless = true
pivot.CFrame = root.CFrame
local bw = Instance.new("Weld")
bw.Name = "BodyWeld"
bw.Part0 = root
bw.Part1 = pivot
bw.Parent = pivot
pivot.Parent = model

local R180 = CFrame.Angles(0, math.pi, 0)
local lift = Vector3.new(0, env.Y / 2, 0)
local found = {}
for _, d in src:GetDescendants() do
	if d:IsA("MeshPart") then
		-- importer names: "<id>_<Part>.001" or "<id>__<Part>"
		local nm = d.Name:gsub("%.%d+$", "")
		nm = nm:gsub("^" .. DATA.id .. "_+", "")
		found[nm] = d
	end
end
local made = 0
for name, p in DATA.parts do
	local mp = found[name]
	assert(mp, "missing mesh part " .. name)
	local c = mp:Clone()
	for _, ch in c:GetChildren() do ch:Destroy() end
	c.Name = name
	c.Size = Vector3.new(p.size[1], p.size[2], p.size[3])
	local off = Vector3.new(p.center[1], p.center[2], p.center[3]) - lift
	local rel = CFrame.new(off) * R180
	c.CFrame = pivot.CFrame * rel
	c.Anchored = false
	c.CanCollide = false
	c.CanQuery = false
	c.CanTouch = false
	c.Massless = true
	c.CollisionFidelity = Enum.CollisionFidelity.Box
	c.CastShadow = true
	c.Material = Enum.Material.SmoothPlastic
	if c.TextureID ~= "" then
		local sa = Instance.new("SurfaceAppearance")
		sa.ColorMap = c.TextureID
		sa.Parent = c
		c.TextureID = ""
	end
	local w = Instance.new("Weld")
	w.Part0 = pivot
	w.Part1 = c
	if p.weld then
		local jo = Vector3.new(p.joint[1], p.joint[2], p.joint[3]) - lift
		w.Name = p.weld
		w.C0 = CFrame.new(jo)
		w.C1 = (CFrame.new(off - jo) * R180):Inverse()
	else
		w.Name = name .. "Weld"
		w.C0 = rel
	end
	w.Parent = c
	c.Parent = model
	made += 1
end
model:SetAttribute("SpeciesId", DATA.id)
model:SetAttribute("MeshSource", "blender")
model.Parent = folder
return { id = DATA.id, parts = made }
