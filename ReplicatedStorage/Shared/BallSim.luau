--!strict
-- BallSim: custom ball integrator (gravity, drag, restitution, friction/spin) against the
-- analytic ArenaField, plus the signature car->ball hit model (rigid impulse + "fun hit" impulse).
-- Shared so the server is authoritative and clients can predict identically.

local Shared = script.Parent
local PhysicsConfig = require(Shared.PhysicsConfig)
local ArenaField = require(Shared.ArenaField)
local MathUtil = require(Shared.MathUtil)

local B = PhysicsConfig.Ball
local HIT = PhysicsConfig.Hit
local CAR_MASS = PhysicsConfig.Car.Mass

export type BallState = {
	Position: Vector3,
	Velocity: Vector3,
	AngVel: Vector3,
	GravityScale: number,
	SpeedScale: number,
	TouchedFloor: boolean, -- set when the ball touches the floor this step (zero-second rule)
	LastWallHitSpeed: number,
}

export type CarBody = {
	CFrame: CFrame,
	Velocity: Vector3,
	AngVel: Vector3,
	Hitbox: { Size: Vector3, Offset: Vector3 },
}

export type HitInfo = {
	Point: Vector3,
	Normal: Vector3,
	Strength: number, -- relative speed at impact
	CarDeltaV: Vector3,
}

local BallSim = {}

function BallSim.New(pos: Vector3): BallState
	return {
		Position = pos,
		Velocity = Vector3.zero,
		AngVel = Vector3.zero,
		GravityScale = 1,
		SpeedScale = 1,
		TouchedFloor = false,
		LastWallHitSpeed = 0,
	}
end

local function substep(b: BallState, dt: number)
	local R = B.Radius
	local vel = b.Velocity
	vel += Vector3.new(0, -PhysicsConfig.Gravity * b.GravityScale, 0) * dt
	vel *= (1 - B.Drag * dt)
	local pos = b.Position + vel * dt
	local w = b.AngVel

	local d = ArenaField.Distance(pos) - R
	if d < 0 then
		local n = ArenaField.Normal(pos)
		pos += n * (-d)
		local vn = vel:Dot(n)
		if vn < 0 then
			local vt = vel - n * vn
			local newVn = if -vn < B.RestThreshold then 0 else -vn * B.Restitution
			if -vn > 8 then
				b.LastWallHitSpeed = math.max(b.LastWallHitSpeed, -vn)
			end
			-- Friction drives contact slip toward rolling (sphere: I = 0.4 m R^2)
			local r = -n * R
			local slip = vt + w:Cross(r)
			local slipMag = slip.Magnitude
			if slipMag > 1e-4 then
				local maxDv = if newVn > 0
					then B.SurfaceFriction * (-vn - newVn * -1)
					else B.SurfaceFriction * PhysicsConfig.Gravity * dt * 4
				local dvMag = math.min(slipMag / 3.5, math.abs(maxDv))
				local dv = -slip.Unit * dvMag
				vt += dv
				w += r:Cross(dv) / (0.4 * R * R)
			end
			if newVn == 0 then
				vt *= (1 - B.RollingResistance * dt)
			end
			vel = vt + n * newVn
		end
		if n.Y > 0.7 then
			b.TouchedFloor = true
		end
	end

	b.Position = pos
	b.Velocity = MathUtil.ClampMagnitude(vel, B.MaxSpeed * b.SpeedScale)
	b.AngVel = MathUtil.ClampMagnitude(w, B.MaxAngularSpeed)
end

function BallSim.Step(b: BallState, dt: number)
	local n = PhysicsConfig.BallSubsteps
	local h = dt / n
	for _ = 1, n do
		substep(b, h)
	end
end

-- Predict future positions (used by bots, ground indicator and save detection).
function BallSim.Predict(b: BallState, seconds: number, step: number?): { Vector3 }
	local dt = step or (1 / 30)
	local copy = BallSim.New(b.Position)
	copy.Velocity = b.Velocity
	copy.AngVel = b.AngVel
	copy.GravityScale = b.GravityScale
	copy.SpeedScale = b.SpeedScale
	local out = {}
	local t = 0
	while t < seconds do
		substep(copy, dt)
		t += dt
		table.insert(out, copy.Position)
	end
	return out
end

-- OBB (car hitbox) vs sphere (ball). Mutates the ball; returns HitInfo on an approaching contact.
function BallSim.CollideCar(b: BallState, car: CarBody, allowFunImpulse: boolean): HitInfo?
	local R = B.Radius
	local half = car.Hitbox.Size / 2
	local hcf = car.CFrame * CFrame.new(car.Hitbox.Offset)
	local lc = hcf:PointToObjectSpace(b.Position)
	local q = Vector3.new(
		math.clamp(lc.X, -half.X, half.X),
		math.clamp(lc.Y, -half.Y, half.Y),
		math.clamp(lc.Z, -half.Z, half.Z)
	)
	local diff = lc - q
	local dist = diff.Magnitude
	if dist >= R then
		return nil
	end

	local nLocal: Vector3
	local pen: number
	if dist < 1e-4 then
		-- ball centre inside the box: push out along the axis of least penetration
		local px, py, pz = half.X - math.abs(lc.X), half.Y - math.abs(lc.Y), half.Z - math.abs(lc.Z)
		if px <= py and px <= pz then
			nLocal = Vector3.new(math.sign(lc.X) ~= 0 and math.sign(lc.X) or 1, 0, 0)
			pen = px + R
		elseif py <= pz then
			nLocal = Vector3.new(0, math.sign(lc.Y) ~= 0 and math.sign(lc.Y) or 1, 0)
			pen = py + R
		else
			nLocal = Vector3.new(0, 0, math.sign(lc.Z) ~= 0 and math.sign(lc.Z) or 1)
			pen = pz + R
		end
	else
		nLocal = diff / dist
		pen = R - dist
	end
	local n = hcf:VectorToWorldSpace(nLocal)
	local point = hcf * q
	b.Position += n * pen

	local rCar = point - car.CFrame.Position
	local vCar = car.Velocity + car.AngVel:Cross(rCar)
	local vRel = b.Velocity - vCar
	local vn = vRel:Dot(n)
	if vn >= 0 then
		return nil
	end

	local mb = B.Mass
	local reduced = CAR_MASS / (mb + CAR_MASS)
	local dvBall = -(1 + HIT.Restitution) * vn * reduced
	local before = b.Velocity
	local vel = b.Velocity + n * dvBall

	-- Tangential spin transfer (side swipes put english on the ball)
	local vt = vRel - n * vn
	local r = -n * R
	b.AngVel = MathUtil.ClampMagnitude(b.AngVel + r:Cross(-vt) * (HIT.SpinTransfer / (R * R)), B.MaxAngularSpeed)
	vel -= vt * 0.12

	-- "Fun hit" extra impulse: predictable, satisfying shots
	local relSpeed = math.min((before - car.Velocity).Magnitude, HIT.MaxRelSpeed)
	if allowFunImpulse then
		local fwd = car.CFrame.LookVector
		local fn = b.Position - car.CFrame.Position
		fn = Vector3.new(fn.X, fn.Y * HIT.VerticalFlatten, fn.Z)
		fn = fn - fwd * (HIT.ForwardDamp * fn:Dot(fwd))
		if fn.Magnitude > 1e-4 then
			vel += fn.Unit * relSpeed * MathUtil.Curve(HIT.PowerCurve, relSpeed)
		end
	end

	b.Velocity = MathUtil.ClampMagnitude(vel, B.MaxSpeed * b.SpeedScale)
	return {
		Point = point,
		Normal = n,
		Strength = relSpeed,
		CarDeltaV = -n * dvBall * (mb / CAR_MASS),
	}
end

return BallSim
