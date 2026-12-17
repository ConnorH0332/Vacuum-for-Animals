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
}

local byId: { [string]: Resource } = {}
for _, r in list do
	byId[r.id] = r
end

return {
	List = list,
	ById = byId,
}
