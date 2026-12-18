--!strict
-- Studio-only automated checks for the Phase 1 acceptance cases that can be
-- exercised without extra clients. Domain cases run on throwaway profiles with
-- a fixed mock clock; service cases use the MockStore and the router with a
-- live test player when one is present. Run from the Studio command bar
-- during Play (Server view):
--   game.ServerStorage.VacuumDebugBridge:Invoke("tests")
-- Never runs in live servers (the bridge only exists in Studio).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local Stats = require(Shared.Stats)
local Codes = require(Shared.Protocol).Codes

local Domain = script.Parent.Parent.Domain
local Animals = require(Domain.Animals)
local Care = require(Domain.Care)
local Economy = require(Domain.Economy)

local Tests = {}

type Result = { id: string, name: string, ok: boolean, detail: string }

local T0 = 1_000_000

local function fresh(): any
	return ProfileSchema.defaults(T0)
end

local function same(a: any, b: any): boolean
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b or (a ~= a and b ~= b)
	end
	for k, v in a do
		if not same(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

-- Runs a domain mutation the way TransactionService does: on a copy, kept
-- only on Ok + valid. Returns code, details, newProfile (or the old one).
local function tx(p: any, fn: (any) -> (string, any)): (string, any, any)
	local draft = ProfileSchema.deepCopy(p)
	local code, details = fn(draft)
	if code ~= Codes.Ok then
		return code, details, p
	end
	local ok, err = ProfileSchema.validate(draft)
	if not ok then
		return "Invalid:" .. tostring(err), nil, p
	end
	return code, details, draft
end

local function capture(p: any, speciesId: string, n: number?): (any, { string })
	local ids = {}
	for i = 1, n or 1 do
		local id = string.format("t_%s_%d_%d", speciesId, i, math.random(1, 1e9))
		local code
		code, _, p = tx(p, function(d)
			return Animals.commitCapture(d, speciesId, id, T0)
		end)
		if code == Codes.Ok then
			table.insert(ids, id)
		end
	end
	return p, ids
end

function Tests.domain(): { Result }
	local out: { Result } = {}
	local function check(id: string, name: string, cond: boolean, detail: string?)
		table.insert(out, { id = id, name = name, ok = cond, detail = detail or "" })
	end

	-- T01 new player
	do
		local p = fresh()
		local st = Stats.derive(p.upgrades)
		local foodOk = true
		for k, v in FoodConfig.StartingFood do
			if (p.food[k] or 0) ~= v then
				foodOk = false
			end
		end
		local valid = ProfileSchema.validate(p)
		check("T01", "New player defaults", p.coins == 0 and foodOk and ProfileSchema.backpackSlotsUsed(p) == 0 and st.capacity == 12 and st.batteryMax == 100 and #ProfileSchema.penOccupants(p, "pen_1") == 0 and #ProfileSchema.penOccupants(p, "pen_2") == 0 and p.tutorial.step == "VisitMeadow" and valid,
			string.format("coins=%d cap=%d battery=%d step=%s", p.coins, st.capacity, st.batteryMax, p.tutorial.step))
	end

	-- T02 (domain part) capture grants one record, one slot
	do
		local p, ids = capture(fresh(), "cottonbun")
		check("T02", "Capture commits one record (1 slot)", #ids == 1 and ProfileSchema.backpackSlotsUsed(p) == 1 and p.animals[ids[1]].location == "Backpack", "")
	end

	-- T07 weighted backpack cap
	do
		local p = capture(fresh(), "cottonbun", 11)
		local before = ProfileSchema.deepCopy(p)
		local code1, _, p2 = tx(p, function(d)
			return Animals.commitCapture(d, "woolbleat", "x_w", T0)
		end)
		local code2, _, p3 = tx(p2, function(d)
			return Animals.commitCapture(d, "cottonbun", "x_c", T0)
		end)
		local code3 = tx(p3, function(d)
			return Animals.commitCapture(d, "cottonbun", "x_c2", T0)
		end)
		check("T07", "Weighted cap 11/12: 2-slot denied, 1-slot fits, then full", code1 == Codes.NoCapacity and same(p2, before) and code2 == Codes.Ok and ProfileSchema.backpackSlotsUsed(p3) == 12 and code3 == Codes.NoCapacity,
			string.format("%s / %s / %s", code1, code2, tostring(code3)))
	end

	-- T10 place, T12 pen cap, T13 take back
	do
		local p, ids = capture(fresh(), "cottonbun", 4)
		local c
		for i = 1, 3 do
			c, _, p = tx(p, function(d)
				return Animals.place(d, ids[i], "pen_1")
			end)
		end
		check("T10", "Place moves the same ID into the pen", c == Codes.Ok and p.animals[ids[1]].location == "Habitat" and p.animals[ids[1]].penId == "pen_1" and ProfileSchema.backpackSlotsUsed(p) == 1, "")
		local before = ProfileSchema.deepCopy(p)
		local c4, _, p4 = tx(p, function(d)
			return Animals.place(d, ids[4], "pen_1")
		end)
		check("T12", "Fourth animal refused (pen 3/3)", c4 == Codes.PenFull and same(p4, before) and p4.animals[ids[4]].location == "Backpack", c4)
		local cb, _, p5 = tx(p, function(d)
			return Animals.takeBack(d, ids[1], "pen_1")
		end)
		-- Producing animals are refused.
		local _, _, p6 = tx(p5, function(d)
			return Care.feed(d, ids[2], "pen_1", nil, T0)
		end)
		local cb2 = tx(p6, function(d)
			return Animals.takeBack(d, ids[2], "pen_1")
		end)
		check("T13", "Take back NeedsFeed ok; Producing refused", cb == Codes.Ok and p5.animals[ids[1]].location == "Backpack" and cb2 == Codes.CareCycleActive, cb .. " / " .. tostring(cb2))
	end

	-- T14 release (domain part)
	do
		local p, ids = capture(fresh(), "cottonbun")
		local c, _, p2 = tx(p, function(d)
			return Animals.removeForRelease(d, ids[1])
		end)
		check("T14", "Release removes record; journal stays; no coins", c == Codes.Ok and p2.animals[ids[1]] == nil and p2.journal.cottonbun ~= nil and p2.journal.cottonbun.lifetimeCaptured == 1 and p2.coins == 0, c)
	end

	-- T15 feed once, T16 wrong food, T17 early collect, T18 double collect
	do
		local p, ids = capture(fresh(), "cottonbun")
		local id = ids[1]
		local _, _, p1 = tx(p, function(d)
			return Animals.place(d, id, "pen_1")
		end)
		local before16 = ProfileSchema.deepCopy(p1)
		local w1 = tx(p1, function(d)
			return Care.feed(d, id, "pen_1", "grain", T0)
		end)
		local empty = ProfileSchema.deepCopy(p1)
		empty.food.carrot, empty.food.forage_leaves, empty.food.feed_sack = 0, 0, 0
		local w2 = tx(empty, function(d)
			return Care.feed(d, id, "pen_1", nil, T0)
		end)
		check("T16", "Unaccepted / unavailable food refused, nothing consumed", w1 == Codes.FoodNotAccepted and w2 == Codes.NoFood and same(p1, before16), w1 .. " / " .. w2)
		local foodBefore = ProfileSchema.foodTotal(p1)
		local f1, d1, p2 = tx(p1, function(d)
			return Care.feed(d, id, "pen_1", nil, T0)
		end)
		local f2, _, p3 = tx(p2, function(d)
			return Care.feed(d, id, "pen_1", nil, T0)
		end)
		check("T15", "Feed once: one portion, ready at +20s; repeat refused", f1 == Codes.Ok and f2 == Codes.NotNeedsFeed and ProfileSchema.foodTotal(p3) == foodBefore - 1 and d1.readyAt == T0 + 20, f1 .. " / " .. f2)
		local e1 = tx(p3, function(d)
			return Care.collect(d, id, "pen_1", T0 + 19)
		end)
		local c1, _, p4 = tx(p3, function(d)
			return Care.collect(d, id, "pen_1", T0 + 20)
		end)
		check("T17", "Early collect refused; at ready two units", e1 == Codes.NotReadyYet and c1 == Codes.Ok and p4.resources.cotton_tuft == 2, e1 .. " / " .. c1)
		local c2, _, p5 = tx(p4, function(d)
			return Care.collect(d, id, "pen_1", T0 + 21)
		end)
		local c3 = tx(p4, function(d)
			return Care.collectAll(d, T0 + 21)
		end)
		check("T18", "Second collect (pen or collector) mints nothing", c2 == Codes.NothingReady and c3 == Codes.NothingReady and p5.resources.cotton_tuft == 2 and p4.animals[id].careState == "NeedsFeed", c2 .. " / " .. c3)
	end

	-- T19 partial batch
	do
		local p, ids = capture(fresh(), "cottonbun", 2)
		for _, id in ids do
			_, _, p = tx(p, function(d)
				return Animals.place(d, id, "pen_1")
			end)
			_, _, p = tx(p, function(d)
				return Care.feed(d, id, "pen_1", nil, T0)
			end)
		end
		p.resources.wool_bundle = GameConfig.Storage.ResourceCapacity - 3
		local c, d, p2 = tx(p, function(dr)
			return Care.collectAll(dr, T0 + 30)
		end)
		local readyLeft = 0
		for _, id in ids do
			if p2.animals[id].careState == "Ready" or (p2.animals[id].careState == "Producing") then
				readyLeft += 1
			end
		end
		check("T19", "Storage 3 free: one 2-unit cycle collected, other stays", c == Codes.Ok and d.cycles == 1 and d.remaining == 1 and p2.resources.cotton_tuft == 2 and readyLeft == 1, c)
	end

	-- T20 garden harvest
	do
		local p = fresh()
		local h1, d1, p1 = tx(p, function(d)
			return Care.harvest(d, "carrot_node", T0)
		end)
		local h2 = tx(p1, function(d)
			return Care.harvest(d, "carrot_node", T0 + 1)
		end)
		local h3, _, p3 = tx(p1, function(d)
			return Care.harvest(d, "carrot_node", T0 + 45)
		end)
		local full = ProfileSchema.deepCopy(fresh())
		full.food.feed_sack = GameConfig.Storage.FoodCapacity - ProfileSchema.foodTotal(full) - 1
		local h4, d4 = tx(full, function(d)
			return Care.harvest(d, "grain_node", T0)
		end)
		check("T20", "Harvest 3, 45s cooldown, partial when nearly full", h1 == Codes.Ok and d1.amount == 3 and h2 == Codes.Cooldown and h3 == Codes.Ok and p3.food.carrot == p.food.carrot + 6 and h4 == Codes.Ok and d4.amount == 1,
			string.format("%s %s %s %s amt=%s", h1, h2, h3, h4, tostring(d4 and d4.amount)))
	end

	-- T21 sale, T22 bad sale, T23 tutorial bonus, T24 Motor 2, T25 prerequisites
	do
		local p = fresh()
		p.tutorial.bonusClaimed = true
		p.resources.cotton_tuft = 2
		local c, d, p2 = tx(p, function(dr)
			return Economy.sellSelected(dr, { { resourceId = "cotton_tuft", quantity = 2 } })
		end)
		check("T21", "Sell 2 Cotton Tufts = +24", c == Codes.Ok and p2.coins == 24 and p2.resources.cotton_tuft == 0 and d.earned == 24 and d.bonus == 0, c)
		local bad = {}
		for _, lines in { { { resourceId = "cotton_tuft", quantity = -1 } }, { { resourceId = "cotton_tuft", quantity = 1e9 } }, { { resourceId = "gold", quantity = 1 } }, { { resourceId = "cotton_tuft", quantity = 0 / 0 } } } do
			local bc, _, bp = tx(p, function(dr)
				return Economy.sellSelected(dr, lines)
			end)
			table.insert(bad, bc)
			if bc == Codes.Ok or not same(bp, p) then
				table.insert(bad, "MUTATED")
			end
		end
		check("T22", "Negative / huge / unknown / NaN sale refused, no change", not table.find(bad, "MUTATED") and not table.find(bad, Codes.Ok), table.concat(bad, ","))
	end
	do
		local p, ids = capture(fresh(), "cottonbun")
		local id = ids[1]
		_, _, p = tx(p, function(d)
			return Animals.place(d, id, "pen_1")
		end)
		_, _, p = tx(p, function(d)
			return Care.feed(d, id, "pen_1", nil, T0)
		end)
		_, _, p = tx(p, function(d)
			return Care.collectAll(d, T0 + 20)
		end)
		local c, d, p2 = tx(p, function(dr)
			return Economy.sellAll(dr)
		end)
		p2.resources.cotton_tuft = 2
		local c2, d2, p3 = tx(p2, function(dr)
			return Economy.sellAll(dr)
		end)
		check("T23", "First sale 24 + 80 bonus = 104; repeat sale no bonus", c == Codes.Ok and p2.coins == 104 and d.bonus == 80 and p2.tutorial.bonusClaimed and c2 == Codes.Ok and d2.bonus == 0 and p3.coins == 128, string.format("coins=%d then %d", p2.coins, p3.coins))
		local u1, _, p4 = tx(p2, function(dr)
			return Economy.purchaseUpgrade(dr, "motor", 2)
		end)
		local u2, _, p5 = tx(p4, function(dr)
			return Economy.purchaseUpgrade(dr, "motor", 2)
		end)
		local st = Stats.derive(p4.upgrades)
		check("T24", "Motor 2 from 104: coins 4, power 1.65; replay not charged", u1 == Codes.Ok and p4.coins == 4 and math.abs(st.power - 1.65) < 1e-6 and u2 == Codes.LevelMismatch and p5.coins == 4, u1 .. " / " .. u2)
		local rich = ProfileSchema.deepCopy(p4)
		rich.coins = 100000
		local s1 = tx(rich, function(dr)
			return Economy.purchaseUpgrade(dr, "motor", 4)
		end)
		local s2 = tx(p4, function(dr)
			return Economy.purchaseUpgrade(dr, "range", 2)
		end)
		local s3 = tx(rich, function(dr)
			return Economy.purchaseUpgrade(dr, "multiTarget", 2)
		end)
		local maxed = ProfileSchema.deepCopy(rich)
		maxed.upgrades.motor = 4
		local s4 = tx(maxed, function(dr)
			return Economy.purchaseUpgrade(dr, "motor", 5)
		end)
		check("T25", "Skip level / insufficient coins / nozzle without Motor 3 / max refused", s1 ~= Codes.Ok and s2 == Codes.InsufficientCoins and s3 == Codes.RequiresMotor and s4 ~= Codes.Ok, string.format("%s %s %s %s", s1, s2, s3, s4))
	end

	-- T29 offline cycle
	do
		local p, ids = capture(fresh(), "cottonbun")
		local id = ids[1]
		_, _, p = tx(p, function(d)
			return Animals.place(d, id, "pen_1")
		end)
		_, _, p = tx(p, function(d)
			return Care.feed(d, id, "pen_1", nil, T0)
		end)
		ProfileSchema.reconcileCare(p, T0 + 86400)
		ProfileSchema.reconcileCare(p, T0 + 86400 * 2)
		local a = p.animals[id]
		check("T29", "Offline: exactly one cycle ready, nothing paid automatically", a.careState == "Ready" and a.pendingUnits == 2 and (p.resources.cotton_tuft or 0) == 0, a.careState)
	end

	-- T35 economy recovery
	do
		local p, ids = capture(fresh(), "cottonbun")
		for k in p.food do
			p.food[k] = 0
		end
		local id = ids[1]
		_, _, p = tx(p, function(d)
			return Animals.place(d, id, "pen_1")
		end)
		local f0 = tx(p, function(d)
			return Care.feed(d, id, "pen_1", nil, T0)
		end)
		local h, _, p2 = tx(p, function(d)
			return Care.harvest(d, "carrot_node", T0)
		end)
		local f1, _, p3 = tx(p2, function(d)
			return Care.feed(d, id, "pen_1", nil, T0)
		end)
		local c, _, p4 = tx(p3, function(d)
			return Care.collectAll(d, T0 + 20)
		end)
		local s, _, p5 = tx(p4, function(d)
			return Economy.sellAll(d)
		end)
		check("T35", "0 coins + no food: harvest -> feed -> collect -> sell", f0 == Codes.NoFood and h == Codes.Ok and f1 == Codes.Ok and c == Codes.Ok and s == Codes.Ok and p5.coins > 0, string.format("%s %s %s %s %s", f0, h, f1, c, s))
	end

	-- T38 migration
	do
		local old = fresh()
		old.schemaVersion = nil
		local ok1, m1 = ProfileSchema.migrate(old, T0)
		local future = fresh()
		future.schemaVersion = ProfileSchema.CurrentVersion + 1
		local ok2 = ProfileSchema.migrate(future, T0)
		local corrupt = fresh()
		corrupt.animals = "oops"
		local ok3 = ProfileSchema.migrate(corrupt, T0)
		check("T38", "v0 migrates; future version and corrupt data rejected", ok1 and m1.schemaVersion == ProfileSchema.CurrentVersion and not ok2 and not ok3, string.format("%s %s %s", tostring(ok1), tostring(ok2), tostring(ok3)))
	end

	-- T38b: animals saved before variantId existed load as "normal"
	do
		local p, ids = capture(fresh(), "cottonbun", 1)
		p.animals[ids[1]].variantId = nil
		local ok, m = ProfileSchema.migrate(p, T0)
		check("T38b", "Animal without variantId loads as normal", ok and m.animals[ids[1]].variantId == "normal", tostring(ok) .. " " .. tostring(if ok then nil else m))
	end

	-- T39 journal
	do
		local p, ids = capture(fresh(), "cottonbun", 2)
		_, _, p = tx(p, function(d)
			return Animals.place(d, ids[1], "pen_1")
		end)
		_, _, p = tx(p, function(d)
			return Animals.removeForRelease(d, ids[2])
		end)
		check("T39", "Journal: lifetime 2 after capture; place/release don't change it; owned derives", p.journal.cottonbun.lifetimeCaptured == 2 and ProfileSchema.ownedCount(p, "cottonbun") == 1, tostring(p.journal.cottonbun.lifetimeCaptured))
	end

	-- Invariant guard: corrupt states never validate.
	do
		local p = fresh()
		p.coins = -5
		local ok1 = ProfileSchema.validate(p)
		local q = fresh()
		q.food.carrot = 0.5
		local ok2 = ProfileSchema.validate(q)
		check("INV", "Validator rejects negative coins / fractional food", not ok1 and not ok2, "")
	end
	return out
end

-- Service-level checks (MockStore, router). deps from Main.
function Tests.services(deps: any): { Result }
	local out: { Result } = {}
	local function check(id: string, name: string, cond: boolean, detail: string?)
		table.insert(out, { id = id, name = name, ok = cond, detail = detail or "" })
	end
	local DS = deps.DataService
	if DS.isMock() and DS._tryLoadForTests then
		local MockStore = DS._mockStore
		local uid = -4242
		local tokA, tokB = "A:" .. math.random(), "B:" .. math.random()
		-- T30 load failure
		MockStore.failNext.read = 1
		local r1 = DS._tryLoadForTests(uid, tokA)
		check("T30", "Store read failure -> no profile, no default overwrite", not r1.ok and string.find(r1.reason or "", "read_failed") ~= nil, r1.reason)
		-- T32 lease conflict
		local r2 = DS._tryLoadForTests(uid, tokA)
		local snap = r2.profile
		snap.saveVersion = 5
		local s1 = DS.save(uid, tokA, snap, false)
		local r3 = DS._tryLoadForTests(uid, tokB)
		local older = ProfileSchema.deepCopy(snap)
		older.saveVersion = 3
		local s2 = DS.save(uid, tokA, older, false)
		check("T32", "Second session rejected; stale snapshot can't overwrite", r2.ok and s1.ok and not r3.ok and r3.reason == "lease_held" and not s2.ok and s2.reason == "stale", tostring(r3.reason) .. " / " .. tostring(s2.reason))
		-- T31 save failure
		MockStore.failNext.write = 1
		snap.saveVersion = 6
		local s3 = DS.save(uid, tokA, snap, false)
		local s4 = DS.save(uid, tokA, snap, true)
		check("T31", "Write failure reported (not 'saved'); retry succeeds", not s3.ok and s4.ok, tostring(s3.reason))
	else
		check("T30", "MockStore checks", false, "not in mock mode")
	end

	-- T33 client integrity through the router (needs a ready player).
	local player = game:GetService("Players"):GetPlayers()[1]
	local s = player and deps.StateService.get(player)
	if s and s.ready then
		local rev = s.revision
		local coins = s.profile.coins
		local R = deps.RemoteRouterService
		local junk = {
			"hello",
			{ requestId = 5, action = "SellAll" },
			{ requestId = "t1", action = "GiveCoins", args = {} },
			{ requestId = "t2", action = "SellSelected", args = { lines = { { resourceId = "cotton_tuft", quantity = 0 / 0 } } } },
			{ requestId = "t3", action = "PurchaseUpgrade", args = { trackId = "motor", toLevel = math.huge } },
			{ requestId = "t4", action = "PlaceAnimal", args = { animalId = "guessed-id", penId = "pen_1" } },
			{ requestId = "t5", action = "PurchaseFood", args = { quantity = -10 } },
			{ requestId = string.rep("x", 500), action = "SellAll" },
		}
		for _, payload in junk do
			pcall(R.handleAction, player, payload)
		end
		pcall(R.handleSuction, player, { op = "Begin", sessionId = 0 / 0, aim = Vector3.new(0 / 0, 0, 0) })
		pcall(R.handleAim, player, { sessionId = 1, seq = 1, dir = Vector3.new(1e308, 1e308, 0) })
		check("T33", "Junk / NaN / guessed-ID remotes change nothing", s.revision == rev and s.profile.coins == coins and not deps.VacuumService.isActive(player), string.format("rev %d->%d", rev, s.revision))
		deps.RateLimiter.clear(player)
	else
		check("T33", "Router junk input", false, "no ready player (start Play first)")
	end

	-- T40 idempotent world setup / remotes
	do
		local WB = require(script.Parent.Parent.World.WorldBuilder)
		local before = #workspace.World:GetDescendants()
		WB.build()
		local after = #workspace.World:GetDescendants()
		local names = {}
		local dup = false
		for _, r in ReplicatedStorage.Remotes:GetChildren() do
			if names[r.Name] then
				dup = true
			end
			names[r.Name] = true
		end
		local plots = #workspace.World.Plots:GetChildren()
		check("T40", "World build is idempotent; no duplicate remotes/plots", before == after and not dup and plots == GameConfig.PlotCount, string.format("%d -> %d parts, plots=%d", before, after, plots))
	end
	return out
end

function Tests.run(deps: any): string
	local lines = {}
	local pass, total = 0, 0
	for _, group in { Tests.domain(), Tests.services(deps) } do
		for _, r in group do
			total += 1
			if r.ok then
				pass += 1
			end
			table.insert(lines, string.format("%s %-4s %s%s", if r.ok then "PASS" else "FAIL", r.id, r.name, if r.detail ~= "" then ("  [" .. r.detail .. "]") else ""))
		end
	end
	table.insert(lines, 1, string.format("Acceptance checks: %d/%d passed", pass, total))
	local text = table.concat(lines, "\n")
	print(text)
	return text
end

return Tests
