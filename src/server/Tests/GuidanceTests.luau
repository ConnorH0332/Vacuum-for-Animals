--!strict
-- Studio-only checks for derived guidance (V05) and release help data (V14).
-- Pure domain fixtures on a fixed clock; nothing touches live sessions.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local ZoneConfig = require(Shared.Config.ZoneConfig)
local FoodConfig = require(Shared.Config.FoodConfig)
local ProfileSchema = require(Shared.ProfileSchema)
local SanctuaryStats = require(Shared.SanctuaryStats)
local Objective = require(Shared.Objective)
local Codes = require(Shared.Protocol).Codes

local Domain = script.Parent.Parent.Domain
local Animals = require(Domain.Animals)
local Care = require(Domain.Care)
local Economy = require(Domain.Economy)

local Tests = {}

type Result = { id: string, name: string, ok: boolean, detail: string }

local T0 = 2_000_000

local function tx(p: any, fn: (any) -> (string, any)): (string, any)
	local draft = ProfileSchema.deepCopy(p)
	local code, details = fn(draft)
	if code ~= Codes.Ok then
		return code, details
	end
	assert(ProfileSchema.validate(draft))
	for k in p do
		p[k] = nil
	end
	for k, v in draft do
		p[k] = v
	end
	return code, details
end

local seq = 0
local function catch(p: any, speciesId: string): string
	seq += 1
	local id = string.format("g_%s_%d", speciesId, seq)
	assert(tx(p, function(d)
		return Animals.commitCapture(d, speciesId, id, T0 + seq)
	end) == Codes.Ok)
	return id
end

-- Every objective must point at something that exists and is actionable.
local function feasible(o: any): boolean
	if not o then
		return false
	end
	local k = o.targetKind
	if k == "Pocket" then
		return ZoneConfig.PocketById[o.targetId] ~= nil
	elseif k == "Pen" then
		return table.find(GameConfig.Pens.Ids, o.targetId) ~= nil
	elseif k == "Garden" then
		return FoodConfig.ByGardenNode[o.targetId] ~= nil
	end
	return k == "Arch" or k == "Collector" or k == "Exchange" or k == "Workshop" or k == "Plot"
end

function Tests.run(): { Result }
	local out: { Result } = {}
	local function check(id: string, name: string, cond: boolean, detail: string?)
		table.insert(out, { id = id, name = name, ok = cond == true, detail = detail or "" })
	end
	local function obj(p: any, now: number?): any
		return Objective.compute(p, { now = now or T0, input = "KeyboardMouse", equipped = false })
	end

	do -- clean start
		local p = ProfileSchema.defaults(T0)
		local o1 = obj(p)
		p.tutorial.milestones.visitedMeadow = true
		local o2 = obj(p)
		check("G01", "Clean start: go to the meadow, then a feasible capture with equip + hold instructions", o1.key == "GoMeadow" and o2.key == "Capture" and o2.targetId == "Shrubs" and string.find(o2.text, "press 1") ~= nil and string.find(o2.text, "hold the left mouse") ~= nil and feasible(o2), o2.text)
	end

	do -- Pebblechick first, pen_2, take back, release last animal
		local p = ProfileSchema.defaults(T0)
		local id = catch(p, "pebblechick")
		local a = obj(p)
		assert(tx(p, function(d)
			return Animals.place(d, id, "pen_2")
		end) == Codes.Ok)
		local b = obj(p)
		assert(tx(p, function(d)
			return Animals.takeBack(d, id, "pen_2")
		end) == Codes.Ok)
		local c = obj(p)
		assert(tx(p, function(d)
			return Animals.removeForRelease(d, id)
		end) == Codes.Ok)
		local d = obj(p)
		check("G02", "Pebblechick first: place (never names Cottonbun) -> feed in Pen 2 -> place again after take-back -> capture after releasing the last animal",
			a.key == "Place" and string.find(a.text, "Pebblechick") ~= nil and string.find(a.text, "Cottonbun") == nil
				and b.key == "Feed" and b.targetId == "pen_2" and string.find(b.text, "Pen 2") ~= nil
				and c.key == "Place" and d.key == "Capture" and feasible(a) and feasible(b) and feasible(c) and feasible(d),
			string.format("%s | %s | %s | %s", a.key, b.key .. ":" .. tostring(b.targetId), c.key, d.key))
	end

	do -- pen_1 full -> place targets pen_2
		local p = ProfileSchema.defaults(T0)
		for _ = 1, 3 do
			local id = catch(p, "cottonbun")
			tx(p, function(d)
				return Animals.place(d, id, "pen_1")
			end)
			-- keep them producing so the feed step doesn't take priority
			tx(p, function(d)
				return Care.feed(d, id, "pen_1", nil, T0)
			end)
		end
		catch(p, "cottonbun")
		local o = obj(p, T0 + 1)
		check("G03", "Pen 1 full: place guidance targets Pen 2", o.key == "Place" and o.targetId == "pen_2", o.key .. ":" .. tostring(o.targetId))
	end

	do -- mixed hungry + ready: ready first; then hungry
		local p = ProfileSchema.defaults(T0)
		local a = catch(p, "cottonbun")
		local b = catch(p, "cottonbun")
		tx(p, function(d)
			return Animals.place(d, a, "pen_1")
		end)
		tx(p, function(d)
			return Animals.place(d, b, "pen_1")
		end)
		tx(p, function(d)
			return Care.feed(d, a, "pen_1", nil, T0)
		end)
		local o1 = obj(p, T0 + 25)
		tx(p, function(d)
			return Care.collect(d, a, "pen_1", T0 + 25)
		end)
		local o2 = obj(p, T0 + 25)
		check("G04", "Mixed residents: ready output first, then the actual hungry resident and its pen", o1.key == "Collect" and o2.key == "Feed" and o2.targetId == "pen_1", o1.key .. " / " .. o2.key)
	end

	do -- producing: say what to do during the wait, never promise payout
		local p = ProfileSchema.defaults(T0)
		local a = catch(p, "cottonbun")
		tx(p, function(d)
			return Animals.place(d, a, "pen_1")
		end)
		tx(p, function(d)
			return Care.feed(d, a, "pen_1", nil, T0)
		end)
		local o = obj(p, T0 + 5)
		check("G05", "During the 20 s wait: timer plus something useful to do; no coin promise", o.key == "Producing" and string.find(o.text, "15s") ~= nil and string.find(o.text, "Meanwhile") ~= nil and string.find(o.text, "Coin") == nil and feasible(o), o.text)
	end

	do -- no accepted food -> garden; full resource storage -> sell first
		local p = ProfileSchema.defaults(T0)
		for k in p.food do
			p.food[k] = 0
		end
		local a = catch(p, "pebblechick")
		tx(p, function(d)
			return Animals.place(d, a, "pen_1")
		end)
		local o1 = obj(p)
		local q = ProfileSchema.defaults(T0)
		local b = catch(q, "cottonbun")
		tx(q, function(d)
			return Animals.place(d, b, "pen_1")
		end)
		tx(q, function(d)
			return Care.feed(d, b, "pen_1", nil, T0)
		end)
		q.resources.cotton_tuft = SanctuaryStats.resourceCapacity(q)
		local o2 = obj(q, T0 + 30)
		check("G06", "Recovery: no accepted food -> harvest the right garden node; storage full -> sell first", o1.key == "Harvest" and o1.targetId == "grain_node" and o2.key == "SellToMakeRoom" and o2.targetKind == "Exchange", o1.key .. ":" .. tostring(o1.targetId) .. " / " .. o2.key)
	end

	do -- saving up for the motor; affordable motor; backpack full
		local p = ProfileSchema.defaults(T0)
		p.tutorial.milestones = { captured = true, placed = true, fed = true, collected = true, sold = true, visitedMeadow = true, returnedHome = true }
		p.tutorial.bonusClaimed = true
		p.coins = 50
		require(Domain.Tutorial).recompute(p)
		local o1 = obj(p)
		p.coins = 104
		local o2 = obj(p)
		local q = ProfileSchema.defaults(T0)
		q.tutorial.milestones.visitedMeadow = true
		for _ = 1, 6 do
			catch(q, "cottonbun")
		end
		for _ = 1, 6 do
			catch(q, "pebblechick")
		end
		local ids = ProfileSchema.sortedIds(q, function(_, a)
			return a.location == "Backpack"
		end)
		for i = 1, 6 do
			tx(q, function(d)
				return Animals.place(d, ids[i], if i <= 3 then "pen_1" else "pen_2")
			end)
			tx(q, function(d)
				return Care.feed(d, ids[i], if i <= 3 then "pen_1" else "pen_2", nil, T0)
			end)
		end
		for _ = 1, 6 do
			catch(q, "cottonbun")
		end
		local o3 = obj(q, T0 + 1)
		check("G07", "Insufficient funds -> earn more with the coin gap shown; affordable -> Workshop; pack and pens full -> producing/full recovery", string.find(o1.text, "50/100") ~= nil and feasible(o1) and o2.key == "BuyMotor" and o2.targetKind == "Workshop" and o3.key == "Producing" and feasible(o3), string.format("%s | %s | %s", o1.text, o2.key, o3.key))
	end

	do -- bonus exactly once across detours
		local p = ProfileSchema.defaults(T0)
		local id = catch(p, "pebblechick")
		tx(p, function(d)
			return Animals.place(d, id, "pen_2")
		end)
		tx(p, function(d)
			return Animals.takeBack(d, id, "pen_2")
		end)
		tx(p, function(d)
			return Animals.place(d, id, "pen_1")
		end)
		tx(p, function(d)
			return Care.feed(d, id, "pen_1", nil, T0)
		end)
		tx(p, function(d)
			return Care.collect(d, id, "pen_1", T0 + 30)
		end)
		local _, s1 = tx(p, function(d)
			return Economy.sellAll(d)
		end)
		tx(p, function(d)
			return Care.feed(d, id, "pen_1", nil, T0 + 31)
		end)
		tx(p, function(d)
			return Care.collect(d, id, "pen_1", T0 + 60)
		end)
		local _, s2 = tx(p, function(d)
			return Economy.sellAll(d)
		end)
		check("G08", "Pebblechick-first with pen detours: bonus granted exactly once (36+80, then 36)", s1 and s1.bonus == 80 and s1.earned == 36 and s2 and s2.bonus == 0 and p.coins == 152 and p.tutorial.bonusClaimed, string.format("coins=%d", p.coins))
	end
	return out
end

return Tests
