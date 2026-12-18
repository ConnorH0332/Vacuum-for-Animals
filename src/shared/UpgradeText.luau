--!strict
-- Workshop text (V08). Pure functions so they can be tested on the server.
--   statLine: the unit is written once, and never when it repeats the label
--             ("Slots: 12 → 16", not "Slots 12 slots → 16 slots").
--   motorPreview: species newly catchable at the next motor level come first.

local SpeciesConfig = require(script.Parent.Config.SpeciesConfig)

local UpgradeText = {}

function UpgradeText.unitFor(track: any): string
	local u = track.unit or ""
	local bare = string.lower((string.gsub(u, "^%s+", "")))
	if bare == string.lower(track.statLabel) then
		return ""
	end
	return u
end

function UpgradeText.num(track: any, v: number): string
	if track.id == "motor" then
		return string.format("%.2f", v)
	end
	return tostring(v)
end

function UpgradeText.fmt(track: any, v: number): string
	return UpgradeText.num(track, v) .. UpgradeText.unitFor(track)
end

function UpgradeText.statLine(track: any, from: number, to: number?): string
	if to then
		return string.format("%s: %s → %s%s", track.statLabel, UpgradeText.num(track, from), UpgradeText.num(track, to), UpgradeText.unitFor(track))
	end
	return string.format("%s: %s", track.statLabel, UpgradeText.fmt(track, from))
end

function UpgradeText.newlyCatchable(fromPower: number, toPower: number): { string }
	local newly = {}
	for _, s in SpeciesConfig.List do
		if s.minPower > fromPower + 1e-6 and s.minPower <= toPower + 1e-6 then
			table.insert(newly, s.displayName)
		end
	end
	return newly
end

function UpgradeText.motorPreview(fromPower: number, toPower: number): string
	local newly = UpgradeText.newlyCatchable(fromPower, toPower)
	local already = {}
	for _, s in SpeciesConfig.List do
		if s.minPower <= fromPower + 1e-6 then
			table.insert(already, s.displayName)
		end
	end
	local head = if #newly > 0 then "New: " .. table.concat(newly, ", ") .. "." else "No new species at this level."
	return head .. " Already catches " .. table.concat(already, ", ") .. "."
end

return UpgradeText
