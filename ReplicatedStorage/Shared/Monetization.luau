--!strict
-- Monetization: every Robux product in one place. Ids stay 0 until the game is published and
-- the passes are created on the Creator Dashboard; an id of 0 means "not on sale yet" and the
-- item is NEVER granted for free (in Studio too).
local Monetization = {}

Monetization.GamePasses = {
	PushPulse = 0, -- Push Pulse: one button nudges nearby cars away (cooldown, never wrecks)
}

Monetization.PushPulse = {
	Radius = 30, -- studs
	Push = 48, -- sideways speed added at the centre (studs/s), fades with distance
	Lift = 14, -- small hop so cars slide away instead of grinding
	Cooldown = 12, -- seconds
}

return Monetization
