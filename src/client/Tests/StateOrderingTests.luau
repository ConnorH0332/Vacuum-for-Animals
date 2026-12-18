--!strict
-- Studio-only check of client state ordering (V10). Pass a fresh instance of
-- StateController (e.g. a required clone) so the live mirror is untouched.

local Tests = {}

function Tests.run(SC: any): string
	local lines = {}
	local pass, total = 0, 0
	local function check(id: string, name: string, cond: boolean, detail: string?)
		total += 1
		if cond then
			pass += 1
		end
		table.insert(lines, string.format("%s %s %s%s", if cond then "PASS" else "FAIL", id, name, if detail then ("  [" .. detail .. "]") else ""))
	end
	local fired = {}
	SC.Changed:Connect(function(reason)
		table.insert(fired, reason)
	end)
	local resyncs = 0
	SC.requestResync = function()
		resyncs += 1
	end
	local function msg(epoch: string, seq: number, rev: number, coins: number, reason: string?, battery: number?, bseq: number?)
		return {
			epoch = epoch,
			seq = seq,
			revision = rev,
			reason = reason,
			profile = { coins = coins },
			runtime = { battery = battery or 100, batteryMax = 100, batterySeq = bseq or 0 },
		}
	end
	local A = SC._apply
	A(msg("E1", 1, 10, 100, nil), true) -- initial snapshot
	local r12 = A(msg("E1", 3, 12, 120, "sell"), false) -- delta 12
	local r11 = A(msg("E1", 2, 11, 110, nil), true) -- delayed snapshot 11
	check("V10a", "Delayed older snapshot is ignored", r12 and not r11 and SC.profile.coins == 120 and SC.revision == 12, tostring(SC.profile.coins))
	task.wait() -- Changed may be deferred
	local nBefore = #fired
	local dup = A(msg("E1", 3, 12, 120, "sell"), false)
	task.wait()
	check("V10b", "Duplicate delta is ignored (no repeated reward effect)", not dup and #fired == nBefore, "")
	local rt = A(msg("E1", 4, 12, 120, "respawn", 50, 9), false)
	task.wait()
	check("V10c", "Same-revision runtime refresh applies with its own ordering and is tagged runtime", rt and fired[#fired] == "runtime" and SC.runtime.battery == 50, tostring(fired[#fired]))
	local r13 = A(msg("E1", 5, 13, 130, nil), true)
	check("V10d", "Newer snapshot 13 applies", r13 and SC.profile.coins == 130 and SC.revision == 13, "")
	local lowerRev = A(msg("E1", 6, 12, 1, "x"), false)
	check("V10e", "Lower revision with higher seq is still rejected", not lowerRev and SC.profile.coins == 130, "")
	local foreignDelta = A(msg("E2", 1, 1, 5, "x"), false)
	check("V10f", "Delta from an unknown session is dropped and asks for a resync (no loop)", not foreignDelta and resyncs == 1 and SC.profile.coins == 130, tostring(resyncs))
	local newSession = A(msg("E2", 1, 0, 0, nil), true)
	check("V10g", "Snapshot from a verified new session resets ordering", newSession and SC.epoch == "E2" and SC.revision == 0, "")
	-- Battery ordering (V07): an older battery value never replaces a newer one.
	SC.setBattery(80, 100, 20)
	A(msg("E2", 2, 1, 0, "feed", 60, 15), false)
	local keptNewer = SC.runtime.battery == 80
	SC.setBattery(70, 100, 18)
	check("V07a", "Battery sequence: older values (delta or stream) never replace newer ones", keptNewer and SC.runtime.battery == 80, tostring(SC.runtime.battery))
	SC.setBattery(100, 100, 21)
	check("V07b", "Newest battery value (full) applies", SC.runtime.battery == 100, "")
	table.insert(lines, 1, string.format("Client ordering checks: %d/%d passed", pass, total))
	return table.concat(lines, "\n")
end

return Tests
