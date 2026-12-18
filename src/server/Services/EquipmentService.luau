--!strict
-- Equipment: gives exactly one Vacuum tool per character, welds the backpack
-- unit, rebuilds visuals on motor upgrades and runs the transient battery.
-- Battery is runtime state only: full on load/respawn; only the battery
-- upgrade level persists.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local VacuumBuilder = require(Shared.VacuumBuilder)
local ProfileSchema = require(Shared.ProfileSchema)
local Stats = require(Shared.Stats)

local EquipmentService = {}
local deps: any

type Gear = { tool: Tool?, pack: Model?, motorLevel: number, conns: { RBXScriptConnection } }
local gear: { [Player]: Gear } = {}
-- Equip intent survives death (V09): set when the player equips, cleared only
-- when a living character puts the vacuum away.
local intent: { [Player]: boolean } = {}

function EquipmentService.Init(d)
	deps = d
end

local function torsoOf(char: Model): BasePart?
	return (char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")) :: BasePart?
end

local function clearGear(player: Player)
	local g = gear[player]
	if not g then
		return
	end
	for _, c in g.conns do
		c:Disconnect()
	end
	if g.tool then
		g.tool:Destroy()
	end
	if g.pack then
		g.pack:Destroy()
	end
	gear[player] = nil
end

function EquipmentService.isEquipped(player: Player): boolean
	local g = gear[player]
	local char = player.Character
	return g ~= nil and g.tool ~= nil and char ~= nil and g.tool.Parent == char
end

function EquipmentService.mouthPosition(player: Player): Vector3?
	local g = gear[player]
	if not g or not g.tool then
		return nil
	end
	local handle = g.tool:FindFirstChild("Handle") :: BasePart?
	local att = handle and handle:FindFirstChild("MouthAttachment") :: Attachment?
	return att and att.WorldPosition
end

-- Builds (or rebuilds) tool + pack for the current character. Never duplicates.
function EquipmentService.equipCharacter(player: Player)
	local s = deps.StateService.getReady(player)
	local char = player.Character
	if not s or not char then
		return
	end
	local wasEquipped = EquipmentService.isEquipped(player) or intent[player] == true
	clearGear(player)
	-- Remove stray copies (e.g. from an earlier character) defensively.
	local backpack = player:FindFirstChildOfClass("Backpack")
	for _, container in { backpack, char } do
		if container then
			for _, c in container:GetChildren() do
				if c:IsA("Tool") and c.Name == "Vacuum" then
					c:Destroy()
				end
			end
		end
	end
	local old = char:FindFirstChild("VacuumPack")
	if old then
		old:Destroy()
	end

	local motor = s.profile.upgrades.motor
	local g: Gear = { tool = nil, pack = nil, motorLevel = motor, conns = {} }
	gear[player] = g

	local torso = torsoOf(char)
	if torso then
		local pack = VacuumBuilder.buildPack(motor)
		local root = pack.PrimaryPart :: BasePart
		pack:PivotTo(torso.CFrame * CFrame.new(0, 0, torso.Size.Z / 2 + 0.45))
		local weld = Instance.new("Weld")
		weld.Part0 = torso
		weld.Part1 = root
		weld.C0 = CFrame.new(0, 0, torso.Size.Z / 2 + 0.45)
		weld.Parent = root
		pack.Parent = char
		g.pack = pack
	end

	local tool = VacuumBuilder.buildTool(motor)
	g.tool = tool
	if g.pack then
		VacuumBuilder.buildHose(g.pack.PrimaryPart :: BasePart, tool:FindFirstChild("Handle") :: BasePart)
	end
	table.insert(g.conns, tool.AncestryChanged:Connect(function()
		local hum = char:FindFirstChildOfClass("Humanoid")
		if tool.Parent ~= char then
			deps.VacuumService.cancel(player, "Unequip")
			if hum then
				hum:SetAttribute("VacuumEquipped", false)
			end
			-- Only a deliberate put-away by a living character clears intent;
			-- death or character teardown keeps it for the next life.
			local alive = hum ~= nil and hum.Health > 0 and char.Parent ~= nil
			if alive and tool.Parent ~= nil then
				intent[player] = false
			end
		else
			intent[player] = true
			if hum then
				hum:SetAttribute("VacuumEquipped", true)
			end
		end
	end))
	if wasEquipped then
		tool.Parent = char
	else
		tool.Parent = backpack or player:WaitForChild("Backpack")
	end
	EquipmentService.refreshIndicators(player)
end

-- Rebuild visuals only if the motor tier changed.
function EquipmentService.onProfileChanged(player: Player)
	local s = deps.StateService.getReady(player)
	local g = gear[player]
	if not s then
		return
	end
	local st = Stats.derive(s.profile.upgrades)
	deps.StateService.setBattery(s, math.min(s.battery, st.batteryMax))
	if g and g.motorLevel ~= s.profile.upgrades.motor then
		deps.VacuumService.cancel(player, "Upgrade")
		EquipmentService.equipCharacter(player)
	else
		EquipmentService.refreshIndicators(player)
	end
end

function EquipmentService.refreshIndicators(player: Player)
	local s = deps.StateService.getReady(player)
	local g = gear[player]
	if not s or not g or not g.pack then
		return
	end
	local st = Stats.derive(s.profile.upgrades)
	local fill = g.pack:FindFirstChild("ChamberFill") :: BasePart?
	if fill then
		local frac = math.clamp(ProfileSchema.backpackSlotsUsed(s.profile) / st.capacity, 0, 1)
		fill.Transparency = if frac <= 0 then 1 else 0.2
		fill.Color = if frac >= 1 then Color3.fromRGB(255, 120, 90) else Color3.fromRGB(255, 220, 120)
	end
	local bf = s.battery / st.batteryMax
	for i = 1, 3 do
		local light = g.pack:FindFirstChild("BatteryLight" .. i) :: BasePart?
		if light then
			local on = bf > (i - 1) / 3 + 0.01
			light.Color = if not on then Color3.fromRGB(60, 60, 60) elseif bf < 0.34 then Color3.fromRGB(255, 120, 80) else Color3.fromRGB(120, 255, 160)
		end
	end
end

function EquipmentService.removePlayer(player: Player)
	intent[player] = nil
	clearGear(player)
end

function EquipmentService.Start()
	local acc = 0
	local indicatorAcc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		indicatorAcc += dt
		if acc < 0.1 then
			return
		end
		local step = acc
		acc = 0
		local sendNow = indicatorAcc >= 0.5
		if sendNow then
			indicatorAcc = 0
		end
		for player, s in deps.StateService.all() do
			if s.ready and s.profile then
				local st = Stats.derive(s.profile.upgrades)
				if not deps.VacuumService.isActive(player) and s.battery < st.batteryMax then
					if os.clock() - s.lastSuctionEnd >= GameConfig.Battery.RegenDelay then
						local pos = deps.InteractionService.rootPosition(player)
						local safe = pos ~= nil and deps.ZoneService.isSafeFor(pos, s.plotId)
						local rate = if safe then GameConfig.Battery.SafeRegenRate else GameConfig.Battery.RegenRate
						deps.StateService.setBattery(s, math.min(st.batteryMax, s.battery + rate * step))
						-- Periodic updates are gated; reaching full always sends one
						-- guaranteed final update so the HUD never sticks below max (V07).
						if sendNow or s.battery >= st.batteryMax then
							deps.Remotes.CaptureFeedback:FireClient(player, { kind = "battery", battery = s.battery, batteryMax = st.batteryMax, batterySeq = s.batterySeq })
						end
					end
				end
				if sendNow then
					EquipmentService.refreshIndicators(player)
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(clearGear)
end

return EquipmentService
