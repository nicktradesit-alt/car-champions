--!strict
-- Constants: match rules and general game constants.

local Constants = {
	GameName = "Car Champions",
	MatchLength = 300, -- seconds
	KickoffCountdown = 3,
	GoalCelebration = 3.0, -- explosion + slow-mo before replay
	ReplayLength = 5.0,
	PostMatchTime = 12,
	DefaultTeamSize = 2,
	RejoinHold = 60,
	Teams = { "Blue", "Orange" },
	Phases = {
		Waiting = "Waiting",
		Countdown = "Countdown",
		Playing = "Playing",
		Goal = "Goal",
		Replay = "Replay",
		Ended = "Ended",
	},
	BotNames = { "Nova", "Bolt", "Comet", "Rivet", "Pixel", "Turbo", "Echo", "Flare", "Vex", "Orbit", "Zippy", "Quasar" },
	BotPrefix = "[BOT] ",
	StudioDebug = true, -- debug overlay hotkey (F2) only works in Studio
}

return Constants
