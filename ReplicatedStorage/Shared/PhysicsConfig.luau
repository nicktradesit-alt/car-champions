--!strict
-- PhysicsConfig: every tunable physics number for Car Champions lives here.
-- Scale: 1 stud = 16 uu. Axes: X = width, Y = up, Z = length.

local PhysicsConfig = {
	-- Simulation
	TickRate = 60,
	Dt = 1 / 60,
	BallSubsteps = 2, -- 120 Hz internal ball step
	SnapshotRate = 30, -- server -> client snapshots per second
	ClientSendRate = 30, -- client -> server car states per second
	InterpDelay = 0.1, -- seconds remote cars render behind server time

	Gravity = 40.6,

	-- Ball
	Ball = {
		Radius = 5.70,
		Mass = 30,
		MaxSpeed = 375,
		Restitution = 0.60,
		MaxAngularSpeed = 6.0,
		Drag = 0.0306, -- linear drag per second (ball only)
		SurfaceFriction = 0.35, -- tangential friction coefficient on bounce
		RestThreshold = 2.0, -- normal speeds below this do not bounce (kills micro-jitter)
		RollingResistance = 0.08,
	},

	-- Car
	Car = {
		Mass = 180,
		MaxDriveSpeed = 88.1,
		SupersonicSpeed = 137.5,
		SupersonicExitSpeed = 131.0, -- hysteresis so FX do not flicker
		MaxSpeed = 143.8,
		BoostStart = 33,
		BoostMax = 100,
		BoostUseRate = 33.3,
		BoostAccelGround = 62.0,
		BoostAccelAir = 66.1,
		BrakeAccel = 218.8,
		CoastDecel = 32.8,
		ThrottleAccelZero = 100.0, -- accel at standstill, tapers to 0 at MaxDriveSpeed
		ThrottleAccelTop = 10.0,
		AirThrottleFwd = 4.17,
		AirThrottleRev = 2.08,

		-- Suspension (semi-kinematic raycast model)
		RideHeight = 0.55, -- gap below the hitbox at rest
		RayExtra = 1.4, -- extra ray length beyond rest for contact detection
		SpringK = 320,
		SpringC = 36, -- ~critical damping (2*sqrt(K))
		StickyAccel = 20.3,
		StickyDisableTicks = 3,
		AlignRate = 22, -- how fast the car aligns its up vector to the surface (1/s)
		GroundGrip = 14, -- lateral velocity decay (1/s)
		SlideGrip = 1.6,
		SlideTurnBoost = 1.35,
		WheelInsetX = 0.82, -- wheel anchors as fraction of half width
		WheelInsetZ = 0.74, -- wheel anchors as fraction of half length

		-- Speed-sensitive steering curvature table: {speed studs/s, curvature 1/stud}
		SteerCurve = {
			{ 0, 0.1104 },
			{ 31.25, 0.0637 },
			{ 62.5, 0.0376 },
			{ 93.75, 0.0220 },
			{ 109.4, 0.0176 },
			{ 143.8, 0.0141 },
		},
		MinTurnSpeed = 6, -- below this, steering still rotates slowly so cars never feel stuck

		-- Jumps & flips
		JumpImpulse = 18.25,
		JumpHoldBonus = 18.25, -- total extra up-velocity from holding
		JumpHoldTime = 0.20,
		JumpMinHoldTicks = 3,
		DoubleJumpWindow = 1.25,
		DoubleJumpWindowMaxHold = 1.45,
		DoubleJumpImpulse = 18.25,
		DodgeImpulse = 31.0,
		DodgeBackImpulse = 33.3,
		DodgeDeadzone = 0.5,
		FlipDuration = 0.65,
		FlipRate = 9.67, -- rad/s (one full turn in ~0.65 s)
		FlipVerticalDamp = 0.35, -- multiply falling speed on dodge start
		FlipDampTime = 0.15,
		JumpBuffer = 0.10,
		CoyoteTime = 0.08,

		-- Aerial
		MaxAngularSpeed = 5.5,
		PitchAccel = 12.46,
		YawAccel = 9.11,
		RollAccel = 38.34,
		PitchDamp = 2.8,
		YawDamp = 1.9,
		RollDamp = 4.75,

		-- Car-car
		BumpImpulse = 22,
		DemoConeDot = 0.6,
		RespawnTime = 3.0,
	},

	-- Car -> ball hit model
	Hit = {
		Restitution = 0.25,
		SpinTransfer = 0.35,
		VerticalFlatten = 0.35,
		ForwardDamp = 0.35,
		MaxRelSpeed = 287.5,
		-- {relative speed studs/s, extra impulse scale}
		PowerCurve = {
			{ 0, 0.65 },
			{ 31.25, 0.65 },
			{ 143.75, 0.55 },
			{ 287.5, 0.30 },
		},
		TouchCooldown = 0.08,
	},
}

return PhysicsConfig
