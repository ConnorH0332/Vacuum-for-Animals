--!strict
-- Light over-the-shoulder offset while the vacuum is equipped so the nozzle
-- and reticle stay readable. Default third-person camera otherwise.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local CameraController = {}

local player = Players.LocalPlayer
local EQUIPPED_OFFSET = Vector3.new(1.4, 0.4, 0)

function CameraController.Start()
	local current = Vector3.zero
	RunService.RenderStepped:Connect(function(dt)
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum then
			return
		end
		local target = if char:FindFirstChild("Vacuum") then EQUIPPED_OFFSET else Vector3.zero
		current = current:Lerp(target, math.clamp(dt * 8, 0, 1))
		if (hum.CameraOffset - current).Magnitude > 1e-3 then
			hum.CameraOffset = current
		end
	end)
end

return CameraController
