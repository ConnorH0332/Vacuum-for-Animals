--!strict
-- Tutorial steps in order. Progress is derived on the server from verified
-- milestone flags, so a skipped or reopened tutorial never re-requires work.

export type Step = { id: string, text: string, target: string? }

local steps: { Step } = {
	{ id = "VisitMeadow", text = "Head through the Meadow Entrance to find animals.", target = "MeadowArch" },
	{ id = "CaptureCottonbun", text = "Hold suction on the Cottonbun.", target = "Shrubs" },
	{ id = "ReturnToPlot", text = "Return to your sanctuary.", target = "OwnPlot" },
	{ id = "PlaceAnimal", text = "Choose an animal, then place it into a pen.", target = "OwnPen" },
	{ id = "FeedAnimal", text = "Feed your animal at the pen manager.", target = "OwnPen" },
	{ id = "CollectResource", text = "Collect your resources when they're ready.", target = "OwnCollector" },
	{ id = "SellResource", text = "Sell at the Resource Exchange.", target = "Exchange" },
	{ id = "BuyMotor2", text = "Upgrade to Motor Level 2 to catch Woolbleat.", target = "Workshop" },
	{ id = "CaptureWoolbleat", text = "Capture a Woolbleat on Woolly Hill.", target = "Hill" },
	{ id = "Done", text = "Tutorial complete! Keep collecting and upgrading." },
}

local index: { [string]: number } = {}
for i, s in steps do
	index[s.id] = i
end

return {
	Steps = steps,
	Index = index,
	WelcomeText = "Find animals, bring them home, care for them, and upgrade your vacuum.",
	-- Ordered milestone flags that gate the one-time first-cycle bonus.
	BonusSequence = { "captured", "placed", "fed", "collected" },
}
