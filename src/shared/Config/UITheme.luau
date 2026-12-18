--!strict
-- Shared UI tokens (colors, radii, fonts). Suggested design colors from the
-- spec; text on cream uses charcoal for contrast.

return {
	Colors = {
		Cream = Color3.fromHex("#FFF4DE"),
		CreamDark = Color3.fromHex("#F3E2BF"),
		Charcoal = Color3.fromHex("#29363A"),
		DeepTeal = Color3.fromHex("#146B67"),
		Teal = Color3.fromHex("#27B8A1"),
		Orange = Color3.fromHex("#F29A42"),
		Forest = Color3.fromHex("#2F7952"),
		Error = Color3.fromHex("#B94242"),
		White = Color3.new(1, 1, 1),
		Disabled = Color3.fromRGB(170, 166, 156),
		Timber = Color3.fromRGB(176, 122, 74),
		Coin = Color3.fromRGB(246, 196, 64),
	},
	Rarity = {
		Common = Color3.fromRGB(128, 136, 138),
		Uncommon = Color3.fromRGB(64, 160, 84),
		Rare = Color3.fromRGB(226, 146, 36),
	},
	Corner = UDim.new(0, 14),
	SmallCorner = UDim.new(0, 8),
	Font = Enum.Font.FredokaOne,
	BodyFont = Enum.Font.GothamMedium,
	BoldFont = Enum.Font.GothamBold,
}
