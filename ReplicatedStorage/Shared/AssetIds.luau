--!strict
-- AssetIds: one place for every swappable art and audio id.
-- 0 means "not made yet". Call AssetIds.Get(id) and it returns nil for 0, so code can
-- fall back to what it uses today instead of loading a blank id.
-- Live sounds today: AudioController (free Creator Store sounds). They are copied here as
-- the current values so later phases can move AudioController onto this table.

local AssetIds = {}

-- Current free sounds in use (Roblox, ProSoundEffects, APM on the Creator Store)
AssetIds.Audio = {
	Engine = 80317022777602,
	BoostLoop = 73745610993816,
	BoostStart = 12222095,
	Jump = 15675028888,
	Dodge = 15674975792,
	Bounce = 9119322058,
	Post = 9116673678,
	Bump = 9116547012,
	Demo = 9116546326,
	Pad = 15675055424,
	Beep = 15675085146,
	GoalBlast = 9119783907,
	GoalSting = 9038652624,
	Cheer = 9120973900,
	CrowdBed = 9119562527,
	Click = 15675032796,
	Hover = 15675059323,
	Pulse = 9120769331,
	Success = 15675043410,
}

-- ElevenLabs slots (announcer lines and custom SFX). 0 = not made yet.
AssetIds.ElevenLabs = {
	AnnouncerKickoff = 0,
	AnnouncerGoal = 0,
	AnnouncerOvertime = 0,
	AnnouncerVictory = 0,
	CrateOpen = 0,
	CrateReveal = 0,
}

-- ForgeGUI art slots (icons, UI images, thumbnails). 0 = not made yet.
AssetIds.ForgeGUI = {
	Logo = 0,
	IconCoins = 0,
	IconBoost = 0,
	IconGarage = 0,
	IconCrates = 0,
	CrateGift = 0,
	CrateTurbo = 0,
	CrateRoyal = 0,
	MenuBackground = 0,
}

-- Mesh slots for Blender exports uploaded to Roblox (confirm with Nick before any upload).
AssetIds.Meshes = {
	Ball = 0,
	BoostPad = 0,
}

function AssetIds.Get(n: number?): string?
	if n == nil or n == 0 then
		return nil
	end
	return "rbxassetid://" .. tostring(n)
end

return AssetIds
