--!strict
-- Sanctuary expansion (Phase 2): purchases at the owner's planning table,
-- plot-wide feeding, garden-wide harvest and direct pen-to-pen moves, plus
-- the per-plot projection of unlocked modules (pens, greenhouses, storage).
--
-- Projection: each module model under the plot has a "Built" and a "Locked"
-- folder. The server shows exactly one of them for the current owner's
-- profile; prompts inside a hidden folder are disabled, so a locked module
-- never shows a working prompt. Visual projection is idempotent and retried
-- on every profile change; it never charges anything.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local SanctuaryUpgradeConfig = require(Shared.Config.SanctuaryUpgradeConfig)
local SanctuaryStats = require(Shared.SanctuaryStats)
local ProfileSchema = require(Shared.ProfileSchema)
local Codes = require(Shared.Protocol).Codes

local Progression = require(script.Parent.Parent.Domain.Progression)
local Care = require(script.Parent.Parent.Domain.Care)
local Animals = require(script.Parent.Parent.Domain.Animals)

local SanctuaryService = {}
local deps: any

function SanctuaryService.Init(d)
	deps = d
end

local function fail(code: string, details: any?)
	return { success = false, code = code, details = details }
end

---------------------------------------------------------------------------
-- Projection
---------------------------------------------------------------------------
local function showFolder(f: Instance?, visible: boolean)
	if not f then
		return
	end
	for _, d in f:GetDescendants() do
		if d:IsA("BasePart") then
			local t = d:GetAttribute("BaseTransparency")
			if t == nil then
				t = d.Transparency
				d:SetAttribute("BaseTransparency", t)
				d:SetAttribute("BaseCollide", d.CanCollide)
				d:SetAttribute("BaseQuery", d.CanQuery)
			end
			d.Transparency = if visible then t :: number else 1
			d.CanCollide = visible and d:GetAttribute("BaseCollide") == true
			d.CanQuery = visible and d:GetAttribute("BaseQuery") == true
		elseif d:IsA("ProximityPrompt") then
			d.Enabled = visible
		elseif d:IsA("SurfaceGui") or d:IsA("BillboardGui") then
			d.Enabled = visible
		elseif d:IsA("Decal") or d:IsA("Texture") then
			local t = d:GetAttribute("BaseTransparency")
			if t == nil then
				t = d.Transparency
				d:SetAttribute("BaseTransparency", t)
			end
			d.Transparency = if visible then t :: number else 1
		end
	end
end

local function setModule(module: Instance?, built: boolean, rank: number?)
	if not module then
		return
	end
	showFolder(module:FindFirstChild("Built"), built)
	showFolder(module:FindFirstChild("Locked"), not built)
	showFolder(module:FindFirstChild("Rank2"), built and (rank or 1) >= 2)
	module:SetAttribute("Built", built)
	module:SetAttribute("Rank", rank or 1)
end

-- Applies a profile (or nil = unowned plot defaults) to a plot's modules.
function SanctuaryService.projectPlot(plotId: string, p: any?)
	local plot = deps.PlotService.model(plotId)
	if not plot then
		return
	end
	local pens = plot:FindFirstChild("Pens")
	for _, def in SanctuaryUpgradeConfig.Pens do
		local m = pens and pens:FindFirstChild(def.id)
		local unlocked = if p then SanctuaryStats.penUnlocked(p, def.id) else def.free
		local rank = if p then SanctuaryStats.penRank(p, def.id) else 1
		setModule(m, unlocked, rank)
		if m then
			m:SetAttribute("Capacity", if p then SanctuaryStats.penCapacity(p, def.id) else (if def.free then def.capacities[1] else 0))
		end
	end
	local modules = plot:FindFirstChild("Modules")
	for _, g in SanctuaryUpgradeConfig.Greenhouses do
		setModule(modules and modules:FindFirstChild(g.id), p ~= nil and SanctuaryStats.greenhouseOwned(p, g.id), 1)
	end
	for _, st in SanctuaryUpgradeConfig.Storage do
		local m = modules and modules:FindFirstChild(st.id)
		if m then
			local rank = if p then SanctuaryStats.storageRank(p, st.id) else 1
			m:SetAttribute("Rank", rank)
			showFolder(m:FindFirstChild("Rank2"), rank >= 2)
			showFolder(m:FindFirstChild("Rank3"), rank >= 3)
		end
	end
end

function SanctuaryService.project(player: Player)
	local s = deps.StateService.getReady(player)
	if s and s.plotId and s.profile then
		local ok, err = pcall(SanctuaryService.projectPlot, s.plotId, s.profile)
		if not ok then
			warn("[Sanctuary] projection failed; will retry on next change:", err)
		end
	end
end

function SanctuaryService.resetPlot(plotId: string)
	pcall(SanctuaryService.projectPlot, plotId, nil)
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------
local function atTable(player: Player): (string?, string?)
	local plotId, code = deps.InteractionService.ownPlot(player)
	if not plotId then
		return nil, code
	end
	local near = deps.InteractionService.checkPlanning(player, plotId)
	if near ~= Codes.Ok then
		return nil, near
	end
	return plotId, nil
end

-- args: { upgradeId, toRank }
function SanctuaryService.purchase(player: Player, args: any)
	local plotId, code = atTable(player)
	if not plotId then
		return fail(code :: string)
	end
	local res = deps.TransactionService.run(player, "sanctuaryUpgrade", function(draft)
		return Progression.purchaseSanctuary(draft, args.upgradeId, args.toRank)
	end, { critical = true })
	if res.success then
		SanctuaryService.project(player)
		deps.HabitatService.reconcile(player)
		deps.GardenService.refresh(player)
		deps.AnalyticsService.count("sanctuary_" .. args.upgradeId .. "_" .. args.toRank)
		deps.AnalyticsService.count("coins_spent_sanctuary", res.details.cost)
		if args.upgradeId == "pen_3_unlock" or args.upgradeId == "pen_4_unlock" then
			deps.AnalyticsService.first(player, "first_new_pen_seconds")
		elseif args.upgradeId == "food_storage" or args.upgradeId == "resource_storage" then
			deps.AnalyticsService.first(player, "first_storage_upgrade_seconds")
		end
	end
	return res
end

-- args: {} at the planning table.
function SanctuaryService.feedAllPlot(player: Player, _args: any)
	local plotId, code = atTable(player)
	if not plotId then
		return fail(code :: string)
	end
	local res = deps.TransactionService.run(player, "feedAllPlot", function(draft, now)
		return Care.feedAllPlot(draft, now)
	end)
	if res.success then
		deps.HabitatService.reconcile(player)
		deps.AnalyticsService.count("feed_all_plot_fed", res.details.fed)
		deps.AnalyticsService.first(player, "first_all_feed_seconds")
	end
	return res
end

-- args: {} at the garden board or any owned garden bed.
function SanctuaryService.harvestAllGarden(player: Player, _args: any)
	local plotId, code = deps.InteractionService.ownPlot(player)
	if not plotId then
		return fail(code)
	end
	local near = deps.InteractionService.checkGardenArea(player, plotId)
	if near ~= Codes.Ok then
		return fail(near)
	end
	local res = deps.TransactionService.run(player, "harvestAllGarden", function(draft, now)
		return Care.harvestAllGarden(draft, now)
	end)
	if res.success then
		deps.GardenService.refresh(player)
		for _, r in res.details.nodes do
			if r.amount > 0 then
				deps.AnalyticsService.count("food_garden_" .. r.foodId, r.amount)
			end
		end
	end
	return res
end

-- args: { animalId, sourcePenId, targetPenId } at the planning table.
function SanctuaryService.moveAnimal(player: Player, args: any)
	local plotId, code = atTable(player)
	if not plotId then
		return fail(code :: string)
	end
	local res = deps.TransactionService.run(player, "moveAnimal", function(draft)
		return Animals.move(draft, args.animalId, args.sourcePenId, args.targetPenId)
	end, { critical = true })
	if res.success then
		deps.HabitatService.reconcile(player)
	end
	return res
end

function SanctuaryService.Start()
	local ZoneConfig = require(Shared.Config.ZoneConfig)
	for _, def in ZoneConfig.Plots do
		SanctuaryService.resetPlot(def.id)
	end
end

-- Read-only overview numbers (also derivable on the client).
function SanctuaryService.overview(p: any): any
	local ready, hungry, producing = 0, 0, 0
	for _, a in p.animals do
		if a.location == "Habitat" then
			if a.careState == "Ready" then
				ready += 1
			elseif a.careState == "NeedsFeed" then
				hungry += 1
			else
				producing += 1
			end
		end
	end
	return { ready = ready, hungry = hungry, producing = producing, capacity = SanctuaryStats.totalPenCapacity(p), animals = ProfileSchema.backpackCount(p) }
end

return SanctuaryService
