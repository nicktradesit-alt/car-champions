--!strict
-- BotAIService: bots drive with the same CarSim as players (no teleporting, no stat cheats).
-- They read a ball trajectory rollout, pick a role (kickoff / attacker / support / goalie),
-- steer with a pursuit controller, grab boost when low, jump/dodge into reachable balls,
-- and carry tier-based human imperfection (reaction delay, aim error, boost discipline).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local CarSim = require(Shared.CarSim)
local BallSim = require(Shared.BallSim)
local ArenaConfig = require(Shared.ArenaConfig)
local PhysicsConfig = require(Shared.PhysicsConfig)

local CarSpawnerService = require(script.Parent.CarSpawnerService)
local BallService = require(script.Parent.BallService)
local BoostPadService = require(script.Parent.BoostPadService)

type Tier = {
	Reaction: number, -- seconds of stale ball info
	AimError: number, -- studs of target noise
	BoostUse: number, -- 0..1 willingness to boost
	JumpSkill: number, -- 0..1 chance to attempt jump touches
	Dodge: boolean,
	MaxThrottle: number,
}

local TIERS: { [string]: Tier } = {
	Easy = { Reaction = 0.35, AimError = 9, BoostUse = 0.25, JumpSkill = 0.25, Dodge = false, MaxThrottle = 0.85 },
	Medium = { Reaction = 0.2, AimError = 5, BoostUse = 0.6, JumpSkill = 0.6, Dodge = true, MaxThrottle = 1 },
	Hard = { Reaction = 0.1, AimError = 2.5, BoostUse = 0.9, JumpSkill = 0.85, Dodge = true, MaxThrottle = 1 },
	Grand = { Reaction = 0.05, AimError = 1, BoostUse = 1, JumpSkill = 1, Dodge = true, MaxThrottle = 1 },
}

local BotAIService = {}
BotAIService.KickoffActive = false

local ballHistory: { { T: number, P: Vector3, V: Vector3 } } = {}
local prediction: { Vector3 } = {}
local predTime = 0
local R = PhysicsConfig.Ball.Radius

local function staleBall(now: number, delay: number): (Vector3, Vector3)
	for i = #ballHistory, 1, -1 do
		if now - ballHistory[i].T >= delay then
			return ballHistory[i].P, ballHistory[i].V
		end
	end
	local b = BallService.State
	return b.Position, b.Velocity
end

function BotAIService.Observe(now: number)
	local b = BallService.State
	table.insert(ballHistory, { T = now, P = b.Position, V = b.Velocity })
	while #ballHistory > 60 do
		table.remove(ballHistory, 1)
	end
	if now - predTime > 0.1 then
		predTime = now
		prediction = BallSim.Predict(b, 4, 1 / 20)
	end
end

-- First predicted ball point the car can reach in time (crude but physics-based).
local function interceptPoint(carPos: Vector3, speed: number, boost: number): (Vector3, number)
	local reachSpeed = math.max(speed, 40) + (if boost > 10 then 25 else 0)
	for i, p in prediction do
		local t = i / 20
		local d = (Vector3.new(p.X, 0, p.Z) - Vector3.new(carPos.X, 0, carPos.Z)).Magnitude
		if d / reachSpeed <= t and p.Y < 22 then
			return p, t
		end
	end
	local last = prediction[#prediction]
	return last or BallService.State.Position, 4
end

local function goalCenter(team: string): Vector3
	return Vector3.new(0, 0, ArenaConfig.GoalZ(team))
end

local function enemy(team: string): string
	return if team == "Blue" then "Orange" else "Blue"
end

local function clampToField(p: Vector3): Vector3
	return Vector3.new(math.clamp(p.X, -230, 230), p.Y, math.clamp(p.Z, -300, 300))
end

-- Assign roles each tick: closest-to-ball (time-weighted) attacks, farthest back defends.
local function roles(team: string, ballPos: Vector3): { [number]: string }
	local cars = CarSpawnerService.TeamCars(team)
	local out = {}
	if #cars == 0 then
		return out
	end
	local ownGoal = goalCenter(team)
	local best, bestScore = nil :: any, math.huge
	for _, c in cars do
		if not c.State.Demolished then
			local p = c.State.CFrame.Position
			local toBall = (ballPos - p)
			local facing = c.State.CFrame.LookVector:Dot(if toBall.Magnitude > 0 then toBall.Unit else Vector3.zAxis)
			-- prefer cars that are goal-side of the ball and facing it
			local goalSide = (math.sign(ballPos.Z - p.Z) == math.sign(-ownGoal.Z)) and 0 or 30
			local score = toBall.Magnitude - facing * 25 + goalSide
			if score < bestScore then
				best, bestScore = c, score
			end
		end
	end
	local backmost, backDist = nil :: any, math.huge
	for _, c in cars do
		if c ~= best and not c.State.Demolished then
			local d = (c.State.CFrame.Position - ownGoal).Magnitude
			if d < backDist then
				backmost, backDist = c, d
			end
		end
	end
	for _, c in cars do
		if c == best then
			out[c.Id] = "Attack"
		elseif c == backmost then
			out[c.Id] = "Goalie"
		else
			out[c.Id] = "Support"
		end
	end
	if #cars == 1 and best then
		-- 1v1: defend when the ball is deep in our half and we are not goal-side
		out[best.Id] = "Attack"
	end
	return out
end

local function steerTo(state: CarSim.CarState, target: Vector3, input: CarSim.CarInput, tier: Tier)
	local localT = state.CFrame:PointToObjectSpace(target)
	local angle = math.atan2(localT.X, -localT.Z) -- + = target to the right
	local dist = Vector3.new(localT.X, 0, localT.Z).Magnitude
	input.Steer = math.clamp(angle * 2.6, -1, 1)
	input.Throttle = tier.MaxThrottle
	input.Slide = math.abs(angle) > 1.9 and state.Velocity.Magnitude > 25
	if math.abs(angle) > 2.4 and dist < 25 then
		-- target just behind: reverse toward it
		input.Throttle = -1
		input.Steer = -input.Steer
	end
	return angle, dist
end

function BotAIService.Think(car: CarSpawnerService.Car, role: string, now: number, dt: number): CarSim.CarInput
	local tier = TIERS[car.Difficulty] or TIERS.Medium
	local s = car.State
	local mem = car.BotMemory
	local input = car.Input
	input.Jump = false
	input.Boost = false
	input.Pitch = 0
	input.Roll = 0
	local pos = s.CFrame.Position
	local speed = s.Velocity.Magnitude
	local ballPos, ballVel = staleBall(now, tier.Reaction)
	local ownGoal = goalCenter(car.Team)
	local foeGoal = goalCenter(enemy(car.Team))

	-- aim noise (re-rolled every ~1.5 s)
	if not mem.NoiseAt or now > mem.NoiseAt then
		mem.NoiseAt = now + 1.5
		mem.Noise = Vector3.new(math.random() * 2 - 1, 0, math.random() * 2 - 1) * tier.AimError
	end
	local noise: Vector3 = mem.Noise

	-- Stuck recovery (corners, walls)
	if speed < 4 and not s.Locked and s.Grounded then
		mem.Stuck = (mem.Stuck or 0) + dt
	else
		mem.Stuck = 0
	end
	if mem.ReverseUntil and now < mem.ReverseUntil then
		input.Throttle = -1
		input.Steer = mem.ReverseSteer or 0
		return input
	end
	if (mem.Stuck or 0) > 1.0 then
		mem.Stuck = 0
		mem.ReverseUntil = now + 0.7
		mem.ReverseSteer = if math.random() < 0.5 then -1 else 1
	end

	-- Pick a target
	local target: Vector3
	local wantBoost = false
	local kickoff = BotAIService.KickoffActive and role == "Attack"
	if kickoff then
		target = Vector3.new(0, 0, 0) - (foeGoal - Vector3.zero).Unit * (R + 1)
		wantBoost = true
	elseif role == "Attack" then
		local ip = interceptPoint(pos, speed, s.Boost)
		local shotDir = (foeGoal + noise - ip)
		shotDir = Vector3.new(shotDir.X, 0, shotDir.Z).Unit
		-- if the ball is between us and our own goal, go around (shadow) instead of own-goaling
		local ballToOwn = (ownGoal - ip)
		local carToOwn = (ownGoal - pos)
		if ballToOwn.Magnitude < carToOwn.Magnitude - 10 and math.abs(ip.X - pos.X) < 30 then
			target = ip + Vector3.new(if ip.X > pos.X then -22 else 22, 0, 0) + (ownGoal - ip).Unit * 10
		else
			target = ip - shotDir * (R + 2.5)
		end
		wantBoost = (target - pos).Magnitude > 50
	elseif role == "Goalie" then
		local toBall = (ballPos - ownGoal)
		target = ownGoal + Vector3.new(toBall.X, 0, toBall.Z).Unit * math.clamp(toBall.Magnitude * 0.35, 25, 90)
		-- clear dangerous balls
		if (ballPos - ownGoal).Magnitude < 110 then
			local ip = interceptPoint(pos, speed, s.Boost)
			local away = (ip - ownGoal)
			away = Vector3.new(away.X, 0, away.Z).Unit
			target = ip - away * (R + 2.5)
			wantBoost = true
		end
	else -- Support: hang back on the ball side, collect boost when low
		local mid = ballPos:Lerp(ownGoal, 0.45)
		target = Vector3.new(mid.X * 0.7, 0, mid.Z)
		if s.Boost < 40 then
			local bestPad, bestD = nil :: Vector3?, math.huge
			for _, pad in BoostPadService.ReadyPads() do
				local d = (pad.Pos - pos).Magnitude * (if pad.Big then 0.6 else 1)
				if d < bestD and (pad.Pos - ownGoal).Magnitude < (ballPos - ownGoal).Magnitude + 60 then
					bestPad, bestD = pad.Pos, d
				end
			end
			if bestPad then
				target = bestPad
			end
		end
	end
	target = clampToField(target)

	local angle, dist = steerTo(s, target, input, tier)

	-- Boost discipline
	if wantBoost and math.abs(angle) < 0.35 and s.Grounded and speed < PhysicsConfig.Car.SupersonicSpeed + 2 then
		if kickoff or math.random() < tier.BoostUse then
			input.Boost = true
		end
	end

	-- Jump / dodge into a close ball
	local toBall = ballPos - pos
	local flatDist = Vector3.new(toBall.X, 0, toBall.Z).Magnitude
	local localBall = s.CFrame:PointToObjectSpace(ballPos)
	local ballAhead = -localBall.Z > 0
	if s.Grounded and ballAhead and flatDist < 16 and ballPos.Y > 7 and ballPos.Y < 20 and ballVel.Magnitude < 160 then
		if not mem.JumpRolled or now - mem.JumpRolled > 1 then
			mem.JumpRolled = now
			mem.TryJump = math.random() < tier.JumpSkill
		end
		if mem.TryJump then
			input.Jump = true
			mem.JumpHoldUntil = now + 0.18
			mem.DodgeAt = now + 0.28
		end
	elseif mem.JumpHoldUntil and now < mem.JumpHoldUntil then
		input.Jump = true
	end
	if not s.Grounded and mem.DodgeAt and now >= mem.DodgeAt and tier.Dodge then
		mem.DodgeAt = nil
		if flatDist < 14 and s.HasFlip then
			input.Jump = true
			input.Pitch = 1
			input.Steer = math.clamp(localBall.X / 6, -1, 1)
		end
	end
	-- Kickoff flip when close to the ball
	if kickoff and dist < 30 and s.Grounded and tier.Dodge then
		input.Jump = true
		mem.DodgeAt = now + 0.12
	end

	-- Recover orientation in the air: level out
	if not s.Grounded and not input.Jump then
		local up = s.CFrame.UpVector
		local look = s.CFrame.LookVector
		input.Pitch = math.clamp(look.Y * 2, -1, 1)
		input.Roll = math.clamp(-s.CFrame.RightVector.Y * 2, -1, 1)
		if up.Y < 0 then
			input.Roll = if s.CFrame.RightVector.Y > 0 then -1 else 1
		end
	end
	return input
end

function BotAIService.Step(now: number, dt: number)
	BotAIService.Observe(now)
	local ball = BallService.State.Position
	local blueRoles = roles("Blue", ball)
	local orangeRoles = roles("Orange", ball)
	for _, car in CarSpawnerService.Cars do
		if car.IsBot and not car.State.Demolished then
			local role = (if car.Team == "Blue" then blueRoles[car.Id] else orangeRoles[car.Id]) or "Support"
			local input = if car.State.Locked then CarSim.EmptyInput() else BotAIService.Think(car, role, now, dt)
			CarSim.Step(car.State, input, dt, { Position = ball, Radius = R })
		end
	end
end

return BotAIService
