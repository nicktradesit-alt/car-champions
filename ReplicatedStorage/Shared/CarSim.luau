--!strict
-- CarSim: deterministic custom raycast car simulation used by the owning client (prediction)
-- and by the server (bots, validation). No Roblox VehicleSeats or physics constraints.
--
-- Model: 4 wheel rays against the analytic ArenaField. With 2+ wheels in contact the car is
-- "grounded": a critically damped spring holds ride height along the averaged surface normal,
-- the chassis aligns to that normal (floor, curved ramp, wall or ceiling), and planar
-- throttle/brake/steer/grip rules apply. Otherwise the car is airborne with RL-style
-- angular acceleration + damping, double jump, dodge flips, flip cancel and flip resets.

local Shared = script.Parent
local PhysicsConfig = require(Shared.PhysicsConfig)
local HitboxConfig = require(Shared.HitboxConfig)
local ArenaField = require(Shared.ArenaField)
local MathUtil = require(Shared.MathUtil)

local C = PhysicsConfig.Car
local G = PhysicsConfig.Gravity
local GRAVITY = Vector3.new(0, -G, 0)

export type CarInput = {
	Throttle: number, -- -1..1
	Steer: number, -- -1..1 (ground steer, air yaw)
	Pitch: number, -- -1..1 (+1 = nose down / forward flip)
	Roll: number, -- -1..1 (+1 = roll right)
	Jump: boolean,
	Boost: boolean,
	Slide: boolean,
}

export type CarState = {
	CFrame: CFrame,
	Velocity: Vector3,
	AngVel: Vector3,
	Boost: number,
	HitboxName: string,
	Hitbox: HitboxConfig.Hitbox,

	Grounded: boolean,
	Contacts: number,
	SurfaceNormal: Vector3,
	BodyContact: boolean,

	JumpHeldPrev: boolean,
	Jumping: boolean,
	JumpTime: number,
	HoldTime: number,
	HoldDone: boolean,
	HasFlip: boolean,
	LeftWithoutJump: boolean,
	AirTime: number,
	FlipTimer: number,
	FlipLocal: Vector3,
	FlipDampTimer: number,
	GroundIgnore: number,
	StickyDisable: number,
	Coyote: number,
	JumpBuffer: number,
	StuckTime: number,

	Boosting: boolean,
	Sliding: boolean,
	Supersonic: boolean,
	Demolished: boolean,
	Locked: boolean,
	UnlimitedBoost: boolean,
	GravityScale: number,

	Events: { string }, -- one-shot events produced this step (Jump, DoubleJump, Dodge, FlipReset, Land)
}

export type BallProbe = { Position: Vector3, Radius: number }

local CarSim = {}

function CarSim.EmptyInput(): CarInput
	return { Throttle = 0, Steer = 0, Pitch = 0, Roll = 0, Jump = false, Boost = false, Slide = false }
end

function CarSim.New(cf: CFrame, hitboxName: string?): CarState
	local hb = HitboxConfig.Get(hitboxName)
	return {
		CFrame = cf,
		Velocity = Vector3.zero,
		AngVel = Vector3.zero,
		Boost = C.BoostStart,
		HitboxName = hb.Name,
		Hitbox = hb,
		Grounded = false,
		Contacts = 0,
		SurfaceNormal = Vector3.yAxis,
		BodyContact = false,
		JumpHeldPrev = false,
		Jumping = false,
		JumpTime = 0,
		HoldTime = 0,
		HoldDone = true,
		HasFlip = true,
		LeftWithoutJump = false,
		AirTime = 0,
		FlipTimer = 0,
		FlipLocal = Vector3.zero,
		FlipDampTimer = 0,
		GroundIgnore = 0,
		StickyDisable = 0,
		Coyote = 0,
		JumpBuffer = 0,
		StuckTime = 0,
		Boosting = false,
		Sliding = false,
		Supersonic = false,
		Demolished = false,
		Locked = false,
		UnlimitedBoost = false,
		GravityScale = 1,
		Events = {},
	}
end

-- Spawn height so the car rests on its suspension.
function CarSim.SpawnCFrame(x: number, z: number, lookAt: Vector3, hitboxName: string?): CFrame
	local hb = HitboxConfig.Get(hitboxName)
	local y = hb.Size.Y / 2 + C.RideHeight - 0.15
	return MathUtil.FlatLook(Vector3.new(x, y, z), Vector3.new(lookAt.X, y, lookAt.Z))
end

function CarSim.Place(s: CarState, cf: CFrame)
	s.CFrame = cf
	s.Velocity = Vector3.zero
	s.AngVel = Vector3.zero
	s.FlipTimer = 0
	s.Jumping = false
	s.HasFlip = true
	s.LeftWithoutJump = false
	s.Demolished = false
	s.Supersonic = false
end

-- Hitbox world CFrame (OBB centre)
function CarSim.HitboxCFrame(s: CarState): CFrame
	return s.CFrame * CFrame.new(s.Hitbox.Offset)
end

local function raySphere(o: Vector3, d: Vector3, c: Vector3, r: number): number?
	local oc = o - c
	local b = oc:Dot(d)
	local cc = oc:Dot(oc) - r * r
	local disc = b * b - cc
	if disc < 0 then
		return nil
	end
	local t = -b - math.sqrt(disc)
	if t < 0 then
		return nil
	end
	return t
end

-- Resolve chassis penetration against the arena using OBB sample points.
local function resolveBody(s: CarState): (boolean, Vector3)
	local hb = s.Hitbox
	local half = hb.Size / 2
	local hcf = s.CFrame * CFrame.new(hb.Offset)
	local touched = false
	local lastN = Vector3.yAxis
	for _ = 1, 2 do
		local worst = 0
		local worstN = Vector3.zero
		for ix = -1, 1, 2 do
			for iy = -1, 1, 2 do
				for iz = -1, 1, 2 do
					local p = hcf * Vector3.new(half.X * ix, half.Y * iy, half.Z * iz)
					local d = ArenaField.Distance(p)
					if d < worst then
						worst = d
						worstN = ArenaField.Normal(p)
					end
				end
			end
		end
		-- nose / tail / roof centres catch thin edges like the crossbar
		for _, lp in { Vector3.new(0, 0, -half.Z), Vector3.new(0, 0, half.Z), Vector3.new(0, half.Y, 0), Vector3.new(0, -half.Y, 0) } do
			local p = hcf * lp
			local d = ArenaField.Distance(p)
			if d < worst then
				worst = d
				worstN = ArenaField.Normal(p)
			end
		end
		if worst >= 0 then
			break
		end
		touched = true
		lastN = worstN
		local push = worstN * (-worst + 0.01)
		s.CFrame = s.CFrame + push
		hcf = hcf + push
		local vn = s.Velocity:Dot(worstN)
		if vn < 0 then
			if not (s.Grounded and worstN:Dot(s.SurfaceNormal) > 0.3) then
				-- grounded cars brushing a curved transition keep their momentum (ground step redirects it)
				s.Velocity -= worstN * vn * 1.05
			end
		end
	end
	return touched, lastN
end

function CarSim.Step(s: CarState, input: CarInput, dt: number, ball: BallProbe?)
	table.clear(s.Events)
	if s.Demolished then
		return
	end
	if s.Locked then
		s.Velocity = Vector3.zero
		s.AngVel = Vector3.zero
		s.JumpHeldPrev = input.Jump
		return
	end

	local cf = s.CFrame
	local up = cf.UpVector
	local look = cf.LookVector
	local hb = s.Hitbox
	local half = hb.Size / 2
	local grav = GRAVITY * s.GravityScale

	-- Input edges & timers
	local jumpPressed = input.Jump and not s.JumpHeldPrev
	s.JumpHeldPrev = input.Jump
	if jumpPressed then
		s.JumpBuffer = C.JumpBuffer
	else
		s.JumpBuffer = math.max(0, s.JumpBuffer - dt)
	end
	s.GroundIgnore = math.max(0, s.GroundIgnore - dt)
	s.StickyDisable = math.max(0, s.StickyDisable - 1)

	-- Boost
	local boosting = input.Boost and (s.Boost > 0 or s.UnlimitedBoost)
	s.Boosting = boosting
	if boosting and not s.UnlimitedBoost then
		s.Boost = math.max(0, s.Boost - C.BoostUseRate * dt)
	end
	s.Sliding = input.Slide

	-- Wheel rays
	local restLen = half.Y + C.RideHeight
	local maxLen = restLen + C.RayExtra
	local contacts, ballContacts = 0, 0
	local sumN, sumD = Vector3.zero, 0
	local down = -up
	for ix = -1, 1, 2 do
		for iz = -1, 1, 2 do
			local anchor = cf * (hb.Offset + Vector3.new(half.X * C.WheelInsetX * ix, 0, half.Z * C.WheelInsetZ * iz))
			local t, n = ArenaField.Raycast(anchor, down, maxLen)
			if t and n then
				contacts += 1
				sumN += n
				sumD += t
			end
			if ball then
				local tb = raySphere(anchor, down, ball.Position, ball.Radius)
				if tb and tb < maxLen + 0.3 then
					ballContacts += 1
				end
			end
		end
	end
	s.Contacts = contacts

	local wasGrounded = s.Grounded
	local grounded = contacts >= 2 and s.GroundIgnore <= 0 and sumN.Magnitude > 0.1
	s.Grounded = grounded
	if grounded then
		s.Coyote = C.CoyoteTime
	else
		s.Coyote = math.max(0, s.Coyote - dt)
	end

	local vel = s.Velocity

	if grounded then
		-------------------------------------------------------------- GROUND
		local n = sumN.Unit
		local h = sumD / contacts
		local prevN = s.SurfaceNormal
		s.SurfaceNormal = n
		if not wasGrounded then
			table.insert(s.Events, "Land")
		end
		s.HasFlip = true
		s.Jumping = false
		s.LeftWithoutJump = false
		s.FlipTimer = 0
		s.AirTime = 0
		s.StuckTime = 0

		local fwd = MathUtil.ProjectOnPlane(look, n)
		fwd = if fwd.Magnitude > 1e-3 then fwd.Unit else look
		local right = fwd:Cross(n)

		local vn = vel:Dot(n)
		local vf = vel:Dot(fwd)
		local vl = vel:Dot(right)
		-- Curved transitions: velocity pointing into a surface that is curving up toward us is
		-- redirected along it (keeps momentum through ramps, wall and ceiling curves).
		if wasGrounded and vn < 0 and n:Dot(prevN) < 0.99999 and math.abs(vf) > 1 then
			vf = math.sign(vf) * math.sqrt(vf * vf + vn * vn * 0.97)
			vn = 0
		end

		-- Normal axis (semi-kinematic suspension): ride height is corrected directly with a
		-- critically damped blend, so curved ramps never "launch" the car and waste momentum.
		local gN = grav:Dot(n)
		local away = gN
		if s.StickyDisable <= 0 then
			away -= C.StickyAccel
			if (math.abs(input.Throttle) > 0.01 or boosting) and gN > 0 then
				away -= gN -- driving on walls/ceiling: cancel the pull away from the surface
			end
		end
		local falling = away > 0 -- e.g. idling on the ceiling: gravity wins, let the car peel off
		if vn > 0 then
			if not falling then
				vn *= math.exp(-C.SpringC * 0.4 * dt)
			end
		else
			vn = 0 -- surface absorbs into-surface motion (landings are soft, no bounce jitter)
		end
		local accN = math.max(0, away)
		local heightErr = restLen - h
		if not falling or heightErr > 0 then
			s.CFrame = s.CFrame + n * heightErr * math.min(1, C.SpringK * 0.04 * dt)
		end
		local gT = grav - n * gN

		-- Throttle
		local throttle = if boosting then 1 else input.Throttle
		local a = 0
		local speedAbs = math.abs(vf)
		if math.abs(throttle) < 0.01 then
			a = -math.sign(vf) * math.min(C.CoastDecel, speedAbs / dt)
		elseif vf * throttle < 0 and speedAbs > 0.5 then
			a = math.sign(throttle) * math.min(C.BrakeAccel, speedAbs / dt)
		elseif speedAbs < C.MaxDriveSpeed then
			local ta = C.ThrottleAccelZero + (C.ThrottleAccelTop - C.ThrottleAccelZero) * (speedAbs / C.MaxDriveSpeed)
			a = throttle * ta
		end
		vf += a * dt
		if boosting then
			vf += C.BoostAccelGround * dt
		end

		-- Lateral grip (powerslide lowers it)
		local grip = if input.Slide then C.SlideGrip else C.GroundGrip
		vl *= math.exp(-grip * dt)

		vel = fwd * vf + right * vl + n * (vn + accN * dt) + gT * dt

		-- Steering (speed sensitive curvature)
		local kappa = MathUtil.Curve(C.SteerCurve, speedAbs)
		local turnSpeed = math.max(speedAbs, C.MinTurnSpeed * math.abs(throttle)) * (if vf < -0.5 then -1 else 1)
		local yawRate = input.Steer * kappa * turnSpeed * (if input.Slide then C.SlideTurnBoost else 1)
		local wYaw = -n * yawRate

		-- Align chassis to surface
		local axis = up:Cross(n)
		local sinA = axis.Magnitude
		local wAlign = Vector3.zero
		if sinA > 1e-5 then
			local angle = math.atan2(sinA, up:Dot(n))
			-- near-instant alignment (capped per tick) so the nose never digs into curves
			wAlign = axis.Unit * math.min(angle / dt, C.AlignRate * 3)
		end
		s.AngVel = wYaw + wAlign

		-- Jump (buffered)
		if s.JumpBuffer > 0 then
			s.JumpBuffer = 0
			vel += up * C.JumpImpulse
			s.Jumping = true
			s.JumpTime = 0
			s.HoldTime = 0
			s.HoldDone = false
			s.GroundIgnore = 0.12
			s.StickyDisable = C.StickyDisableTicks
			s.Grounded = false
			table.insert(s.Events, "Jump")
		end
	else
		-------------------------------------------------------------- AIR
		if wasGrounded and not s.Jumping then
			s.LeftWithoutJump = true -- drove off a surface: unlimited flip window
		end
		s.AirTime += dt

		-- Coyote jump (bumpy transitions)
		if s.JumpBuffer > 0 and s.Coyote > 0 and not s.Jumping then
			s.JumpBuffer = 0
			vel += up * C.JumpImpulse
			s.Jumping = true
			s.JumpTime = 0
			s.HoldTime = 0
			s.HoldDone = false
			s.LeftWithoutJump = false
			s.Coyote = 0
			s.GroundIgnore = 0.12
			table.insert(s.Events, "Jump")
			jumpPressed = false
		end

		if s.FlipDampTimer > 0 then
			s.FlipDampTimer -= dt
			if vel.Y < 0 then
				vel = Vector3.new(vel.X, vel.Y * 0.9, vel.Z)
			end
		else
			vel += grav * dt
		end

		-- Jump hold bonus
		if s.Jumping then
			s.JumpTime += dt
			if not s.HoldDone then
				local minHold = C.JumpMinHoldTicks * PhysicsConfig.Dt
				if (input.Jump or s.HoldTime < minHold) and s.HoldTime < C.JumpHoldTime then
					vel += up * (C.JumpHoldBonus / C.JumpHoldTime) * dt
					s.HoldTime += dt
				else
					s.HoldDone = true
				end
			end
		end

		-- Air throttle
		local thr = if boosting then 0 else input.Throttle
		if thr > 0 then
			vel += look * C.AirThrottleFwd * thr * dt
		elseif thr < 0 then
			vel += look * C.AirThrottleRev * thr * dt
		end
		if boosting then
			vel += look * C.BoostAccelAir * dt
		end

		-- Second jump: double jump or dodge
		if jumpPressed and s.HasFlip and s.HoldDone then
			local window = C.DoubleJumpWindow + math.min(s.HoldTime, C.JumpHoldTime)
			local inWindow = s.LeftWithoutJump or (s.Jumping and s.JumpTime <= window)
			if inWindow then
				local stick = Vector2.new(input.Steer, input.Pitch)
				if stick.Magnitude >= C.DodgeDeadzone then
					local dir = stick.Unit
					local flatF = Vector3.new(look.X, 0, look.Z)
					if flatF.Magnitude < 0.2 then
						flatF = Vector3.new(up.X, 0, up.Z) * (if look.Y > 0 then -1 else 1)
					end
					flatF = if flatF.Magnitude > 1e-3 then flatF.Unit else Vector3.new(0, 0, -1)
					local flatR = flatF:Cross(Vector3.yAxis)
					local fwdImp = if dir.Y >= 0 then C.DodgeImpulse else C.DodgeBackImpulse
					vel += flatF * dir.Y * fwdImp + flatR * dir.X * C.DodgeImpulse
					if vel.Y < 0 then
						vel = Vector3.new(vel.X, vel.Y * C.FlipVerticalDamp, vel.Z)
					end
					s.FlipDampTimer = C.FlipDampTime
					s.FlipTimer = C.FlipDuration
					s.FlipLocal = Vector3.new(-dir.Y * C.FlipRate, 0, -dir.X * C.FlipRate)
					table.insert(s.Events, "Dodge")
				else
					vel += up * C.DoubleJumpImpulse
					table.insert(s.Events, "DoubleJump")
				end
				s.HasFlip = false
				s.LeftWithoutJump = false
			end
		end

		-- Angular control (car-local: X = pitch, Y = yaw, Z = roll)
		local wl = cf:VectorToObjectSpace(s.AngVel)
		local pitchIn, yawIn, rollIn = input.Pitch, (if input.Slide then 0 else input.Steer), input.Roll
		if s.FlipTimer > 0 then
			s.FlipTimer -= dt
			local fl = s.FlipLocal
			-- Flip cancel: pitch held opposite the flip direction stops the flip pitch torque
			if fl.X ~= 0 and pitchIn * fl.X > 0 and math.abs(pitchIn) > 0.5 then
				fl = Vector3.new(0, fl.Y, fl.Z)
				s.FlipLocal = fl
			end
			local x = if fl.X ~= 0 then fl.X else wl.X + (-pitchIn * C.PitchAccel) * dt
			local z = if fl.Z ~= 0 then fl.Z + (-rollIn * C.RollAccel) * dt * 0.3 else wl.Z + (-rollIn * C.RollAccel) * dt
			local y = wl.Y + (-yawIn * C.YawAccel) * dt
			wl = Vector3.new(x, y, z)
			if s.FlipTimer <= 0 then
				-- flip finished a full rotation: bleed the flip spin so the car lands wheels-down
				wl = Vector3.new(if fl.X ~= 0 then wl.X * 0.15 else wl.X, wl.Y, if fl.Z ~= 0 then wl.Z * 0.15 else wl.Z)
				wl = MathUtil.ClampMagnitude(wl, C.MaxAngularSpeed)
			end
		else
			local acc = Vector3.new(-pitchIn * C.PitchAccel, -yawIn * C.YawAccel, -rollIn * C.RollAccel)
			wl += acc * dt
			local dx = C.PitchDamp * (1 - math.min(1, math.abs(pitchIn))) * dt
			local dy = C.YawDamp * (1 - math.min(1, math.abs(yawIn))) * dt
			local dz = C.RollDamp * dt
			wl = Vector3.new(wl.X * (1 - dx), wl.Y * (1 - dy), wl.Z * (1 - math.min(1, dz)))
			wl = MathUtil.ClampMagnitude(wl, C.MaxAngularSpeed)
		end
		s.AngVel = cf:VectorToWorldSpace(wl)

		-- Flip reset: all four wheels touching the ball while airborne
		if ballContacts >= 4 and not s.HasFlip then
			s.HasFlip = true
			s.LeftWithoutJump = true
			s.Jumping = false
			table.insert(s.Events, "FlipReset")
		end
	end

	-- Speed cap & integrate
	vel = MathUtil.ClampMagnitude(vel, C.MaxSpeed)
	s.Velocity = vel
	s.CFrame = MathUtil.IntegrateRotation(s.CFrame, s.AngVel, dt) + vel * dt

	-- Chassis collision
	local touched, bodyN = resolveBody(s)
	s.BodyContact = touched
	if touched and not s.Grounded and contacts < 2 then
		-- On the roof or side: allow a recovery hop and self-right after a moment
		if s.CFrame.UpVector:Dot(bodyN) < 0.5 then
			s.StuckTime += dt
			if jumpPressed or s.StuckTime > 1.2 then
				s.StuckTime = 0
				s.Velocity += bodyN * C.JumpImpulse * 0.9
				local axis = s.CFrame.UpVector:Cross(bodyN)
				if axis.Magnitude < 1e-3 then
					axis = s.CFrame.LookVector
				end
				s.AngVel = axis.Unit * 7
				s.HasFlip = true
			end
		end
	end

	-- Supersonic with hysteresis
	local speed = s.Velocity.Magnitude
	if s.Supersonic then
		s.Supersonic = speed >= C.SupersonicExitSpeed
	else
		s.Supersonic = speed >= C.SupersonicSpeed
	end
end

return CarSim
