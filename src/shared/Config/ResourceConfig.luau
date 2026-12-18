--!strict
-- Resources produced by owned animals and sold at the Resource Exchange.
-- Prices are read only from here (server quotes and UI previews alike).

export type Resource = {
	id: string,
	displayName: string,
	pluralName: string,
	unitPrice: number,
	order: number,
	color: Color3,
	icon: string, -- short glyph used on flat icons
}

local list: { Resource } = {
	{ id = "cotton_tuft", displayName = "Cotton Tuft", pluralName = "Cotton Tufts", unitPrice = 12, order = 1, color = Color3.fromRGB(250, 246, 236), icon = "☁" },
	{ id = "speckled_egg", displayName = "Speckled Egg", pluralName = "Speckled Eggs", unitPrice = 18, order = 2, color = Color3.fromRGB(240, 214, 160), icon = "◒" },
	{ id = "wool_bundle", displayName = "Wool Bundle", pluralName = "Wool Bundles", unitPrice = 35, order = 3, color = Color3.fromRGB(236, 232, 245), icon = "❀" },
	{ id = "amber_resin", displayName = "Amber Resin", pluralName = "Amber Resin", unitPrice = 75, order = 4, color = Color3.fromRGB(242, 154, 66), icon = "◆" },
	{ id = "milk_bottle", displayName = "Milk Bottle", pluralName = "Milk Bottles", unitPrice = 105, order = 5, color = Color3.fromRGB(230, 245, 250), icon = "▮" },
	{ id = "reed_plume", displayName = "Reed Plume", pluralName = "Reed Plumes", unitPrice = 28, order = 6, color = Color3.fromRGB(90, 196, 170), icon = "⸙" },
	{ id = "river_pearl", displayName = "River Pearl", pluralName = "River Pearls", unitPrice = 55, order = 7, color = Color3.fromRGB(245, 248, 250), icon = "◉" },
	{ id = "lily_nectar", displayName = "Lily Nectar", pluralName = "Lily Nectar", unitPrice = 68, order = 8, color = Color3.fromRGB(246, 200, 70), icon = "◖" },
	{ id = "glow_drop", displayName = "Glow Drop", pluralName = "Glow Drops", unitPrice = 120, order = 9, color = Color3.fromRGB(226, 150, 214), icon = "✦" },
	{ id = "sandstone_flake", displayName = "Sandstone Flake", pluralName = "Sandstone Flakes", unitPrice = 125, order = 10, color = Color3.fromRGB(214, 164, 96), icon = "▤" },
	{ id = "sun_fiber", displayName = "Sun Fiber", pluralName = "Sun Fiber", unitPrice = 165, order = 11, color = Color3.fromRGB(244, 190, 60), icon = "§" },
	{ id = "prism_shard", displayName = "Prism Shard", pluralName = "Prism Shards", unitPrice = 190, order = 12, color = Color3.fromRGB(64, 210, 200), icon = "◇" },
	{ id = "cloud_silk", displayName = "Cloud Silk", pluralName = "Cloud Silk", unitPrice = 260, order = 13, color = Color3.fromRGB(250, 240, 210), icon = "∞" },
}

local byId: { [string]: Resource } = {}
for _, r in list do
	byId[r.id] = r
end

return {
	List = list,
	ById = byId,
}
