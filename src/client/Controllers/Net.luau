--!strict
-- Client networking: correlated action requests with timeouts. The client
-- never reports success before the server's ActionResult arrives.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Protocol = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Protocol"))

local Net = {}

local remotesFolder = ReplicatedStorage:WaitForChild("Remotes")
Net.Remotes = {} :: { [string]: any }
for name in Protocol.Remotes do
	Net.Remotes[name] = remotesFolder:WaitForChild(name)
end

type Pending = { callback: (any) -> (), timeoutThread: thread }
local pending: { [string]: Pending } = {}

local TIMEOUT = 8

-- Sends an action; callback receives the server result (or a Timeout result).
function Net.request(action: string, args: any?, callback: ((any) -> ())?)
	local requestId = string.sub(HttpService:GenerateGUID(false), 1, 36)
	local entry: Pending = {
		callback = callback or function() end,
		timeoutThread = task.delay(TIMEOUT, function()
			local p = pending[requestId]
			if p then
				pending[requestId] = nil
				p.callback({ success = false, code = "Timeout", message = "No response from the server. Refreshing…" })
				Net.Remotes.SnapshotRequest:FireServer()
			end
		end),
	}
	pending[requestId] = entry
	Net.Remotes.ActionRequest:FireServer({ requestId = requestId, action = action, args = args or {} })
	return requestId
end

-- Yielding helper for sequential UI flows.
function Net.requestAsync(action: string, args: any?): any
	local thread = coroutine.running()
	local done = false
	local result
	Net.request(action, args, function(r)
		result = r
		if not done then
			done = true
			task.spawn(thread)
		end
	end)
	if not done then
		coroutine.yield()
	end
	return result
end

function Net.Start()
	Net.Remotes.ActionResult.OnClientEvent:Connect(function(result)
		if type(result) ~= "table" or type(result.requestId) ~= "string" then
			return
		end
		local p = pending[result.requestId]
		if not p then
			return
		end
		pending[result.requestId] = nil
		pcall(task.cancel, p.timeoutThread)
		local ok, err = pcall(p.callback, result)
		if not ok then
			warn("[Net] callback error:", err)
		end
	end)
end

return Net
