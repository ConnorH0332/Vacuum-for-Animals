--!strict
-- Server bootstrap. Order:
--   config/schema validation -> world contract -> remotes -> data/state/tx ->
--   zones/plots -> gameplay services -> tutorial -> router -> player lifecycle
-- Critical problems stop the boot before any player can transact.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Protocol = require(Shared.Protocol)
local SpeciesConfig = require(Shared.Config.SpeciesConfig)
local UpgradeConfig = require(Shared.Config.UpgradeConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local ResourceConfig = require(Shared.Config.ResourceConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local GameConfig = require(Shared.Config.GameConfig)
local CreatureBuilder = require(Shared.CreatureBuilder)

local Server = script.Parent
local Services = Server.Services

---------------------------------------------------------------------------
-- 1) Config validation (fail fast).
---------------------------------------------------------------------------
local function validateConfig(): { string }
	local errors = {}
	local function check(cond: boolean, msg: string)
		if not cond then
			table.insert(errors, msg)
		end
	end
	for _, s in SpeciesConfig.List do
		check(ResourceConfig.ById[s.outputResourceId] ~= nil, "species output unknown: " .. s.id)
		for _, f in s.acceptedFoods do
			check(FoodConfig.ById[f] ~= nil, "species food unknown: " .. s.id .. "/" .. f)
		end
		check(ZoneConfig.PocketById[s.pocketId] ~= nil, "species pocket unknown: " .. s.id)
		local ok, model = pcall(CreatureBuilder.build, s.id)
		check(ok and model.PrimaryPart ~= nil, "creature model failed: " .. s.id)
		if ok then
			model:Destroy()
		end
	end
	for _, t in UpgradeConfig.Tracks do
		check(t.levels[1].cost == 0, "track level 1 must be free: " .. t.id)
		for i = 2, #t.levels do
			check(t.levels[i].cost > 0 and t.levels[i].value > t.levels[i - 1].value, "track not monotonic: " .. t.id)
		end
	end
	local total = 0
	for _, p in ZoneConfig.Pockets do
		total += p.targetCount
		for _, sp in p.species do
			check(SpeciesConfig.ById[sp.id] ~= nil, "pocket species unknown: " .. p.id)
		end
	end
	check(total <= GameConfig.Wildlife.GlobalCap, "pocket targets exceed global cap")
	check(#ZoneConfig.Plots >= GameConfig.MaxPlayers, "fewer plots than MaxPlayers")
	for _, nodeId in FoodConfig.GardenNodeIds do
		check(FoodConfig.ByGardenNode[nodeId] ~= nil, "garden node has no food: " .. nodeId)
	end
	return errors
end

local configErrors = validateConfig()
if #configErrors > 0 then
	for _, e in configErrors do
		warn("[Boot] CONFIG ERROR: " .. e)
	end
	error("[Boot] Critical config errors; refusing to start gameplay.")
end

---------------------------------------------------------------------------
-- 2) World contract. The authored world normally ships in the place file;
-- if it is missing (fresh Rojo sync) the idempotent builder creates it once.
---------------------------------------------------------------------------
local WorldBuilder = require(Server.World.WorldBuilder)
if not workspace:FindFirstChild("World") then
	warn("[Boot] Workspace.World missing; building prototype world (one-time, idempotent).")
	WorldBuilder.build()
end
local worldErrors = WorldBuilder.verify()
if #worldErrors > 0 then
	for _, e in worldErrors do
		warn("[Boot] WORLD ERROR: " .. e)
	end
	error("[Boot] World contract incomplete; refusing to start gameplay.")
end

-- Collision groups: owned/wild animals never collide with players.
pcall(function()
	PhysicsService:RegisterCollisionGroup("Animals")
	PhysicsService:CollisionGroupSetCollidable("Animals", "Default", false)
end)

---------------------------------------------------------------------------
-- 3) Remotes (idempotent).
---------------------------------------------------------------------------
local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
if not remotesFolder then
	remotesFolder = Instance.new("Folder")
	remotesFolder.Name = "Remotes"
	remotesFolder.Parent = ReplicatedStorage
end
local Remotes: { [string]: any } = {}
for name in Protocol.Remotes do
	local cls = if Protocol.UnreliableRemotes[name] then "UnreliableRemoteEvent" else "RemoteEvent"
	local r = remotesFolder:FindFirstChild(name)
	if r and r.ClassName ~= cls then
		r:Destroy()
		r = nil
	end
	if not r then
		r = Instance.new(cls)
		r.Name = name
		r.Parent = remotesFolder
	end
	Remotes[name] = r
end

---------------------------------------------------------------------------
-- 4) Services in dependency order.
---------------------------------------------------------------------------

local order = {
	"RateLimiter",
	"AnalyticsService",
	"DataService",
	"StateService",
	"TransactionService",
	"ZoneService",
	"PlotService",
	"InteractionService",
	"WildlifeService",
	"EquipmentService",
	"VacuumService",
	"HabitatService",
	"InventoryService",
	"ProductionService",
	"GardenService",
	"EconomyService",
	"UpgradeService",
	"TutorialService",
	"RemoteRouterService",
	"PlayerSessionService",
}

local deps: { [string]: any } = { Remotes = Remotes }
for _, name in order do
	deps[name] = require(Services:FindFirstChild(name) :: ModuleScript)
end
for _, name in order do
	local svc = deps[name]
	if svc.Init then
		svc.Init(deps)
	end
end
for _, name in order do
	local svc = deps[name]
	if svc.Start then
		svc.Start()
	end
end

-- Expose for the guarded Studio test harness only.
if game:GetService("RunService"):IsStudio() then
	_G.VacuumDeps = deps
	-- Studio-only debug bridge for tooling (the plugin VM has its own _G and
	-- require cache): Invoke(service, method, ...) calls deps[service][method].
	-- The string "@1" stands for the first player. Never created in live games.
	local bridge = Instance.new("BindableFunction")
	bridge.Name = "VacuumDebugBridge"
	bridge.OnInvoke = function(service: string, method: string, ...)
		local args = table.pack(...)
		for i = 1, args.n do
			if args[i] == "@1" then
				args[i] = game:GetService("Players"):GetPlayers()[1]
			end
		end
		if service == "preset" then
			-- Studio-only test setup on the mock (non-persistent) profile.
			local preset = method
			return deps.TransactionService.run(game:GetService("Players"):GetPlayers()[1], "studio_preset", function(d)
				if not deps.DataService.isMock() then
					return "Forbidden", nil
				end
				if preset == "multitarget" then
					d.upgrades.motor, d.upgrades.multiTarget, d.upgrades.capacity = 3, 2, 2
				elseif preset == "coins" then
					d.coins = 5000
				elseif preset == "animals" then
					-- Layout checks: a few backpack records through the real domain path.
					local Animals = require(script.Parent.Domain.Animals)
					local HttpService = game:GetService("HttpService")
					for _, sp in { "cottonbun", "cottonbun", "pebblechick" } do
						local code = Animals.commitCapture(d, sp, HttpService:GenerateGUID(false), os.time())
						if code ~= "Ok" then
							return code, nil
						end
					end
				end
				return "Ok", nil
			end)
		end
		if service == "tests" then
			return require(script.Parent.Tests.AcceptanceTests).run(deps)
		end
		if service == "profile" then
			local s = deps.StateService.get(game:GetService("Players"):GetPlayers()[1])
			return s and s.profile, s and { battery = s.battery, plotId = s.plotId, frozen = s.frozen }
		end
		local svc = (deps :: any)[service]
		return svc[method](table.unpack(args, 1, args.n))
	end
	bridge.Parent = game:GetService("ServerStorage")
end

print("[Boot] Vacuum for Animals! server ready.")
