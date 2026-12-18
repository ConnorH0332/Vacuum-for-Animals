--!strict
-- Local UI/feedback audio. No third-party game audio is used. Cues map to
-- engine-bundled placeholder sounds (rbxasset://) or to "" (silent). Replace
-- the IDs in CUES with approved/owned audio assets; missing or failing assets
-- never break gameplay (all playback is pcall-guarded and rate limited).

local SoundService = game:GetService("SoundService")

local StateController = require(script.Parent.StateController)

local AudioController = {}

local CUES: { [string]: { id: string, volume: number, pitch: number? } } = {
	motorLoop = { id = "rbxasset://sounds/swoosh.wav", volume = 0.35, pitch = 0.6 },
	capturePop = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.6, pitch = 1.4 },
	rareChime = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.7, pitch = 1.9 },
	bagFull = { id = "rbxasset://sounds/clickfast.wav", volume = 0.5 },
	batteryLow = { id = "rbxasset://sounds/clickfast.wav", volume = 0.4, pitch = 0.7 },
	feed = { id = "rbxasset://sounds/button.wav", volume = 0.5, pitch = 0.8 },
	collect = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.5, pitch = 1.1 },
	sell = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.6, pitch = 1.6 },
	purchase = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.6, pitch = 2.0 },
	error = { id = "rbxasset://sounds/clickfast.wav", volume = 0.35, pitch = 0.5 },
	release = { id = "rbxasset://sounds/swoosh.wav", volume = 0.5, pitch = 1.2 },
	harvest = { id = "rbxasset://sounds/button.wav", volume = 0.5, pitch = 1.2 },
	click = { id = "rbxasset://sounds/button.wav", volume = 0.3 },
	music = { id = "", volume = 0.3 }, -- no approved music asset yet (silent)
}

local group: SoundGroup
local sounds: { [string]: Sound } = {}
local lastPlayed: { [string]: number } = {}
local loop: Sound? = nil

local function sfxVolume(): number
	local p = StateController.profile
	return if p then p.settings.sfxVolume else 0.8
end

function AudioController.applySettings()
	if group then
		group.Volume = sfxVolume()
	end
end

function AudioController.play(cue: string, pitchMul: number?)
	local c = CUES[cue]
	if not c or c.id == "" then
		return
	end
	local now = os.clock()
	if lastPlayed[cue] and now - lastPlayed[cue] < 0.08 then
		return
	end
	lastPlayed[cue] = now
	local s = sounds[cue]
	if not s then
		return
	end
	s.PlaybackSpeed = (c.pitch or 1) * (pitchMul or 1)
	pcall(function()
		s:Play()
	end)
end

-- Suction motor loop with fade and pitch that rises with capture progress.
function AudioController.setMotor(active: boolean, progress: number?)
	local s = loop
	if not s then
		return
	end
	if active then
		if not s.IsPlaying then
			s.Volume = 0
			pcall(function()
				s:Play()
			end)
		end
		s.Volume = math.min(CUES.motorLoop.volume, s.Volume + 0.08)
		s.PlaybackSpeed = 0.6 + (progress or 0) * 0.35
	else
		s.Volume = math.max(0, s.Volume - 0.15)
		if s.Volume <= 0 and s.IsPlaying then
			s:Stop()
		end
	end
end

function AudioController.Start()
	group = Instance.new("SoundGroup")
	group.Name = "VacuumSfx"
	group.Parent = SoundService
	for name, c in CUES do
		if c.id ~= "" then
			local s = Instance.new("Sound")
			s.Name = name
			s.SoundId = c.id
			s.Volume = c.volume
			s.SoundGroup = group
			s.Looped = name == "motorLoop"
			s.Parent = SoundService
			sounds[name] = s
		end
	end
	loop = sounds.motorLoop
	AudioController.applySettings()
	StateController.Changed:Connect(AudioController.applySettings)
end

return AudioController
