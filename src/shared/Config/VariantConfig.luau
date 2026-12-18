--!strict
-- Rare cosmetic wild variants (Phase 2). Purely visual: identical slots,
-- power, capture time, food, output and price. One server roll per natural
-- wild spawn; never rolled on preview, purchase, release or reconnect.

export type Variant = {
	id: string,
	displayName: string,
	regionId: string?, -- nil for "normal"
	icon: string, -- shape glyph paired with text (colorblind-safe)
	accent: Color3,
	glint: Color3,
	tint: Color3, -- blended into body colours
	tintAlpha: number,
}

local list: { Variant } = {
	{ id = "normal", displayName = "Normal", regionId = nil, icon = "", accent = Color3.new(1, 1, 1), glint = Color3.new(1, 1, 1), tint = Color3.new(1, 1, 1), tintAlpha = 0 },
	{ id = "dawn", displayName = "Dawn", regionId = "meadow", icon = "☀", accent = Color3.fromRGB(255, 196, 160), glint = Color3.fromRGB(255, 222, 170), tint = Color3.fromRGB(255, 210, 180), tintAlpha = 0.35 },
	{ id = "moonlit", displayName = "Moonlit", regionId = "ripplewater", icon = "☾", accent = Color3.fromRGB(190, 170, 240), glint = Color3.fromRGB(170, 240, 240), tint = Color3.fromRGB(196, 180, 246), tintAlpha = 0.4 },
	{ id = "sunlit", displayName = "Sunlit", regionId = "sunstone", icon = "✸", accent = Color3.fromRGB(250, 220, 140), glint = Color3.fromRGB(80, 220, 210), tint = Color3.fromRGB(252, 226, 150), tintAlpha = 0.35 },
}

local byId: { [string]: Variant } = {}
local byRegion: { [string]: string } = {}
for _, v in list do
	byId[v.id] = v
	if v.regionId then
		byRegion[v.regionId] = v.id
	end
end

local VariantConfig = {
	List = list,
	ById = byId,
	ByRegion = byRegion,
	Chance = 0.02, -- per eligible natural wild spawn
	ProtectSeconds = 5, -- released animals cannot be captured for this long
}

-- Allowed variant ids for a species home region: normal + that region's.
function VariantConfig.allowedFor(regionId: string): { string }
	local out = { "normal" }
	local v = byRegion[regionId]
	if v then
		table.insert(out, v)
	end
	return out
end

-- Deterministic roll: value in [0,1) from an injected RNG. Strictly below
-- Chance is a variant (so 0.0199.. is rare and 0.02 is normal).
function VariantConfig.rollFor(regionId: string, roll: number): string
	if roll < VariantConfig.Chance and byRegion[regionId] then
		return byRegion[regionId]
	end
	return "normal"
end

return VariantConfig
