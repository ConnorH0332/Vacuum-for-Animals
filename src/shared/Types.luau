--!strict
-- Shared type declarations for the profile and protocol payloads.

export type Location = "Backpack" | "Habitat"
export type CareState = "NeedsFeed" | "Producing" | "Ready"

export type AnimalRecord = {
	speciesId: string,
	variantId: string,
	acquiredAt: number,
	location: Location,
	penId: string?,
	careState: CareState,
	fedAt: number?,
	readyAt: number?,
	pendingUnits: number?,
	pendingResourceId: string?,
}

export type Profile = {
	schemaVersion: number,
	coins: number,
	upgrades: { [string]: number },
	animals: { [string]: AnimalRecord },
	pens: { [string]: { unlocked: boolean } },
	food: { [string]: number },
	resources: { [string]: number },
	garden: { [string]: number },
	journal: { [string]: { firstDiscoveredAt: number, lifetimeCaptured: number } },
	tutorial: {
		step: string,
		bonusClaimed: boolean,
		guidanceHidden: boolean,
		milestones: { [string]: boolean },
		welcomed: boolean,
	},
	settings: { sfxVolume: number, musicVolume: number, reducedMotion: boolean, showHints: boolean },
	stats: { [string]: number },
	saveVersion: number,
}

export type ActionResult = {
	success: boolean,
	code: string,
	requestId: string?,
	revision: number?,
	message: string?,
	details: { [string]: any }?,
}

return {}
