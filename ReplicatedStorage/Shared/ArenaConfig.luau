--!strict
-- ArenaConfig: arena dimensions, goals, boost pads, kickoff & respawn spots.
-- Blue defends -Z (attacks +Z). Orange defends +Z (attacks -Z).

local ArenaConfig = {
	HalfWidth = 256, -- X
	HalfLength = 320, -- Z
	Height = 128, -- Y ceiling
	FilletRadius = 16, -- floor/wall and wall/ceiling curve radius
	CornerCut = 64, -- 45 degree bevel leg length at the 4 vertical corners
	CornerBlend = 16, -- smooth blend radius where bevels meet floor/walls

	Goal = {
		HalfWidth = 55.8,
		Height = 40.2,
		Depth = 55.0,
		PostRadius = 1.6,
		InteriorRound = 2.0,
	},

	BigPad = { Radius = 13.0, Height = 10.5, Amount = 100, Respawn = 10 },
	SmallPad = { Radius = 9.0, Height = 10.3, Amount = 12, Respawn = 4 },

	BigPads = {
		Vector2.new(-224, 0), Vector2.new(224, 0),
		Vector2.new(-192, -256), Vector2.new(192, -256),
		Vector2.new(-192, 256), Vector2.new(192, 256),
	},
	SmallPads = {} :: { Vector2 },

	-- Kickoff spots for Blue (X, Z) and yaw target; Orange mirrors (-X, -Z).
	KickoffSpots = {
		{ Name = "RightCorner", Pos = Vector2.new(-128, -160) },
		{ Name = "LeftCorner", Pos = Vector2.new(128, -160) },
		{ Name = "BackRight", Pos = Vector2.new(-16, -240) },
		{ Name = "BackLeft", Pos = Vector2.new(16, -240) },
		{ Name = "FarBack", Pos = Vector2.new(0, -288) },
	},
	-- Respawn spots for Blue; Orange mirrors Z.
	RespawnSpots = {
		Vector2.new(-144, -288), Vector2.new(144, -288),
		Vector2.new(-168, -288), Vector2.new(168, -288),
	},

	TeamColors = {
		Blue = Color3.fromRGB(0, 200, 255), -- electric cyan
		Orange = Color3.fromRGB(255, 140, 20), -- solar orange
	},
}

-- 28 small pads: original symmetric layout (lane diamonds, backfield boxes, midfield lanes).
do
	local half = {
		Vector2.new(0, 96),
		Vector2.new(-112, 72), Vector2.new(112, 72),
		Vector2.new(-200, 128), Vector2.new(200, 128),
		Vector2.new(-64, 184), Vector2.new(64, 184),
		Vector2.new(-150, 216), Vector2.new(150, 216),
		Vector2.new(0, 268),
		Vector2.new(-96, 280), Vector2.new(96, 280),
	}
	for _, p in half do
		table.insert(ArenaConfig.SmallPads, p)
		table.insert(ArenaConfig.SmallPads, Vector2.new(-p.X, -p.Y))
	end
	for _, x in { -96, 96, -160, 160 } do
		table.insert(ArenaConfig.SmallPads, Vector2.new(x, 0))
	end
end

-- Kickoff spot assignment per team size (indices into KickoffSpots).
ArenaConfig.KickoffSets = {
	[1] = { { 1 }, { 2 }, { 3 }, { 4 }, { 5 } },
	[2] = { { 1, 2 }, { 3, 4 }, { 1, 5 }, { 2, 5 } },
	[3] = { { 1, 2, 5 }, { 1, 3, 5 }, { 2, 4, 5 } },
}

function ArenaConfig.GoalZ(team: string): number
	-- Z of the goal line a team DEFENDS
	return if team == "Blue" then -ArenaConfig.HalfLength else ArenaConfig.HalfLength
end

return ArenaConfig
