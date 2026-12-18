--!strict
-- Light over-the-shoulder offset while the vacuum is equipped so the nozzle
-- and reticle stay readable. Default third-person camera otherwise. The offset
-- comes from GameConfig.Camera (one shared value, V17) and is reduced on narrow
-- viewports. Unequip, death and respawn restore the default camera.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)

local CameraController = {}

local player = Players.LocalPlayer

function CameraController.equippedOffset(viewportWidth: number): Vector3
	local cfg = GameConfig.Camera
	if viewportWidth > 0 and viewportWidth < cfg.NarrowWidth then
		return cfg.NarrowEquippedOffset
	end
	return cfg.EquippedOffset
end

function CameraController.Start()
	local current = Vector3.zero
	local lastHum: Humanoid? = nil
	RunService.RenderStepped:Connect(function(dt)
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum then
			return
		end
		if hum ~= lastHum then
			-- New character: start from the default camera, never a stale offset.
			lastHum = hum
			current = Vector3.zero
			hum.CameraOffset = current
		end
		local cam = workspace.CurrentCamera
		local width = if cam then cam.ViewportSize.X else 0
		local equipped = (char :: Model):FindFirstChild("Vacuum") ~= nil and hum.Health > 0
		local target = if equipped then CameraController.equippedOffset(width) else Vector3.zero
		current = current:Lerp(target, math.clamp(dt * 8, 0, 1))
		if (hum.CameraOffset - current).Magnitude > 1e-3 then
			hum.CameraOffset = current
		end
	end)
end

return CameraController
