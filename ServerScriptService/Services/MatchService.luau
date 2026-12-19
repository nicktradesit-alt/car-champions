--!strict
-- MatchService: match flow. Teams + bot fill, 3-2-1 kickoffs, clock, Zero-Second Rule,
-- golden-goal overtime, server-verified goals/assists/shots/saves, and post-match loop.
-- Replicates state through attributes on ReplicatedStorage.Match.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Constants = require(Shared.Constants)
local ArenaConfig = require(Shared.ArenaConfig)
local ArenaField = require(Shared.ArenaField)
local PhysicsConfig = require(Shared.PhysicsConfig)
local BallSim = require(Shared.BallSim)
local CarSim = require(Shared.CarSim)
local NetRemotes = require(Shared.NetRemotes)

local CarSpawnerService = require(script.Parent.CarSpawnerService)
local BallService = require(script.Parent.BallService)
local BoostPadService = require(script.Parent.BoostPadService)
local BotAIService = require(script.Parent.BotAIService)
local PhysicsAuthorityService = require(script.Parent.PhysicsAuthorityService)

local P = Constants.Phases
local R = PhysicsConfig.Ball.Radius

local MatchService = {}
MatchService.TeamSize = Constants.DefaultTeamSize
MatchService.BotDifficulty = "Medium"
MatchService.Mode = "Casual"
-- fired with the winning team when a match ends (ProfileService pays out coins)
MatchService.MatchEnded = Instance.new("BindableEvent")

local match: Folder
local gameEvent: RemoteEvent
local phase = P.Waiting
local clock = Constants.MatchLength
local overtime = false
local score = { Blue = 0, Orange = 0 }
local kickoffStartedAt = 0
local pendingGoal = false

local function setPhase(p: string)
	phase = p
	match:SetAttribute("Phase", p)
end

local function other(team: string): string
	return if team == "Blue" then "Orange" else "Blue"
end

local function accolade(car: CarSpawnerService.Car, name: string, points: number)
	if points ~= 0 then
		CarSpawnerService.AddStat(car, "Score", points)
	end
	gameEvent:FireAllClients("Accolade", { Car = car.Id, Name = name, Points = points })
end

---------------------------------------------------------------- teams & bots
local function humans(team: string): number
	local n = 0
	for _, c in CarSpawnerService.TeamCars(team) do
		if not c.IsBot then
			n += 1
		end
	end
	return n
end

local function fillBots()
	for _, team in Constants.Teams do
		local cars = CarSpawnerService.TeamCars(team)
		-- remove extra bots
		for i = #cars, 1, -1 do
			if #cars <= MatchService.TeamSize then
				break
			end
			if cars[i].IsBot then
				CarSpawnerService.Remove(cars[i].Id)
				table.remove(cars, i)
			end
		end
		for _ = #cars + 1, MatchService.TeamSize do
			local hbs = { "Vanguard", "Razor", "Titan", "Pulse", "Phantom", "Vector" }
			local bodies = { "Strider", "Vortex GT", "Bulldozer X", "Pulse R", "Flatline", "Aetherion" }
			local k = math.random(1, #hbs)
			local bot = CarSpawnerService.Create({
				Team = team,
				Name = CarSpawnerService.BotName(),
				Hitbox = hbs[k],
				Body = bodies[k],
				Difficulty = MatchService.BotDifficulty,
			})
			if phase == P.Playing then
				local spot = ArenaConfig.RespawnSpots[math.random(1, #ArenaConfig.RespawnSpots)]
				local z = if team == "Blue" then spot.Y else -spot.Y
				CarSpawnerService.Place(bot, CarSim.SpawnCFrame(spot.X, z, Vector3.zero, bot.State.HitboxName), false)
			end
		end
	end
end

local function onPlayerAdded(player: Player)
	if CarSpawnerService.ByPlayer(player) then
		return
	end
	local team = if humans("Blue") <= humans("Orange") then "Blue" else "Orange"
	-- a human joining replaces a bot on that team (seamless join-in-progress)
	local cars = CarSpawnerService.TeamCars(team)
	local replaced: CarSpawnerService.Car? = nil
	if #cars >= MatchService.TeamSize then
		for _, c in cars do
			if c.IsBot then
				replaced = c
				break
			end
		end
	end
	local startCF: CFrame? = nil
	local startStats: CarSpawnerService.Stats? = nil
	if replaced then
		startCF = replaced.State.CFrame
		startStats = replaced.Stats
		CarSpawnerService.Remove(replaced.Id)
	end
	local car = CarSpawnerService.Create({
		Player = player,
		Team = team,
		Hitbox = player:GetAttribute("Hitbox") :: string? or "Vanguard",
		Body = player:GetAttribute("Body") :: string? or "Strider",
	})
	local _ = startStats
	fillBots()
	-- place the new car
	if phase == P.Countdown then
		local spot = ArenaConfig.RespawnSpots[1]
		local z = if team == "Blue" then spot.Y else -spot.Y
		CarSpawnerService.Place(car, CarSim.SpawnCFrame(spot.X, z, Vector3.zero, car.State.HitboxName), true)
	else
		local cf = startCF
		if not cf then
			local spot = ArenaConfig.RespawnSpots[math.random(1, #ArenaConfig.RespawnSpots)]
			local z = if team == "Blue" then spot.Y else -spot.Y
			cf = CarSim.SpawnCFrame(spot.X, z, Vector3.zero, car.State.HitboxName)
		end
		CarSpawnerService.Place(car, cf :: CFrame, phase ~= P.Playing and phase ~= P.Goal)
	end
end

local function onPlayerRemoving(player: Player)
	local car = CarSpawnerService.ByPlayer(player)
	if car then
		local team = car.Team
		local cf = car.State.CFrame
		CarSpawnerService.Remove(car.Id)
		fillBots()
		-- the backfill bot takes over in place
		for _, c in CarSpawnerService.TeamCars(team) do
			if c.IsBot and c.State.CFrame.Position.Y < 0 + 3 and c.LastNetTime == 0 then
				CarSpawnerService.Place(c, cf, false)
				break
			end
		end
	end
end

---------------------------------------------------------------- kickoff
local function kickoff()
	setPhase(P.Countdown)
	pendingGoal = false
	BallService.Frozen = true
	BallService.Reset()
	BoostPadService.ResetAll()
	PhysicsAuthorityService.CanRespawn = true
	for _, team in Constants.Teams do
		local cars = CarSpawnerService.TeamCars(team)
		local sets = ArenaConfig.KickoffSets[math.clamp(#cars, 1, 3)]
		local set = sets[math.random(1, #sets)]
		for i, car in cars do
			local spot = ArenaConfig.KickoffSpots[set[i] or 5]
			local p = spot.Pos
			local x, z = p.X, p.Y
			if team == "Orange" then
				x, z = -x, -z
			end
			if i > #set then
				-- extra cars (bigger teams) wait at the back corners
				local rs = ArenaConfig.RespawnSpots[(i % #ArenaConfig.RespawnSpots) + 1]
				x, z = rs.X, if team == "Blue" then rs.Y else -rs.Y
			end
			CarSpawnerService.Place(car, CarSim.SpawnCFrame(x, z, Vector3.zero, car.State.HitboxName), true, PhysicsConfig.Car.BoostStart)
		end
	end
	local goAt = workspace:GetServerTimeNow() + Constants.KickoffCountdown
	match:SetAttribute("KickoffAt", goAt)
	gameEvent:FireAllClients("Countdown", { GoAt = goAt })
	task.wait(Constants.KickoffCountdown)
	CarSpawnerService.SetLocked(false)
	BallService.Frozen = false
	BotAIService.KickoffActive = true
	kickoffStartedAt = os.clock()
	setPhase(P.Playing)
	gameEvent:FireAllClients("Go", {})
end

---------------------------------------------------------------- goals
local function willScoreOn(team: string, ball: BallSim.BallState, horizon: number): number?
	-- seconds until the ball crosses `team`'s goal line, or nil
	local step = 1 / 30
	local path = BallSim.Predict(ball, horizon, step)
	for i, p in path do
		local conceded = ArenaField.GoalCheck(p, R)
		if conceded == team then
			return i * step
		end
	end
	return nil
end

local function onHit(car: CarSpawnerService.Car, _info: any, before: Vector3)
	if phase ~= P.Playing then
		return
	end
	if BotAIService.KickoffActive then
		BotAIService.KickoffActive = false
	end
	local b = BallService.State
	local touches = BallService.Touches
	if #touches == 1 then
		accolade(car, "First Touch", 0)
	end
	-- Save: the ball was going into our net and now it is not
	local pre = BallSim.New(b.Position)
	pre.Velocity = before
	local tBefore = willScoreOn(car.Team, pre, 2.5)
	if tBefore then
		local tAfter = willScoreOn(car.Team, b, 2.5)
		if not tAfter then
			CarSpawnerService.AddStat(car, "Saves", 1)
			if tBefore < 0.6 then
				accolade(car, "Epic Save", 75)
			else
				accolade(car, "Save", 50)
			end
			return
		end
	end
	-- Shot on goal
	if willScoreOn(other(car.Team), b, 3) then
		CarSpawnerService.AddStat(car, "Shots", 1)
		accolade(car, "Shot on Goal", 10)
	elseif math.sign(before.Z) ~= math.sign(b.Velocity.Z) and math.abs(b.Position.Z - ArenaConfig.GoalZ(car.Team)) < 160 then
		accolade(car, "Clear Ball", 20)
	end
end

local function endMatch()
	setPhase(P.Ended)
	local winner = if score.Blue > score.Orange then "Blue" else "Orange"
	match:SetAttribute("Winner", winner)
	local mvp: CarSpawnerService.Car? = nil
	for _, c in CarSpawnerService.TeamCars(winner) do
		if not mvp or c.Stats.Score > (mvp :: CarSpawnerService.Car).Stats.Score then
			mvp = c
		end
	end
	gameEvent:FireAllClients("MatchEnd", { Winner = winner, MVP = if mvp then mvp.Id else 0, Blue = score.Blue, Orange = score.Orange })
	MatchService.MatchEnded:Fire(winner)
	BallService.Frozen = true
end

local function onGoal(conceded: string)
	if pendingGoal then
		return
	end
	pendingGoal = true
	local scoringTeam = other(conceded)
	score[scoringTeam] += 1
	match:SetAttribute(scoringTeam .. "Score", score[scoringTeam])

	local b = BallService.State
	local touches = BallService.Touches
	local scorer: CarSpawnerService.Car? = nil
	local assist: CarSpawnerService.Car? = nil
	for i = #touches, 1, -1 do
		local t = touches[i]
		if t.Team == scoringTeam then
			scorer = CarSpawnerService.Cars[t.CarId]
			-- assist: previous touch by a teammate within 5 s
			for j = i - 1, 1, -1 do
				local u = touches[j]
				if u.Team ~= scoringTeam then
					break
				end
				if u.CarId ~= t.CarId and t.Time - u.Time < 5 then
					assist = CarSpawnerService.Cars[u.CarId]
					break
				end
			end
			break
		end
	end
	if scorer then
		CarSpawnerService.AddStat(scorer, "Goals", 1)
		accolade(scorer, "Goal", 100)
		local last = touches[#touches]
		if last and last.CarId == scorer.Id then
			if last.Position.Y > ArenaConfig.Goal.Height then
				accolade(scorer, "Aerial Goal", 20)
			end
			if math.sign(last.Position.Z) ~= math.sign(ArenaConfig.GoalZ(conceded)) then
				accolade(scorer, "Long Goal", 20)
			end
		end
		if overtime then
			accolade(scorer, "Overtime Goal", 25)
		end
		if scorer.Stats.Goals == 3 then
			accolade(scorer, "Hat Trick", 25)
		end
	end
	if assist then
		CarSpawnerService.AddStat(assist, "Assists", 1)
		accolade(assist, "Assist", 50)
	end
	setPhase(P.Goal)
	gameEvent:FireAllClients("Goal", {
		Team = scoringTeam,
		Scorer = if scorer then scorer.Id else 0,
		Assist = if assist then assist.Id else 0,
		Position = b.Position,
		Speed = b.Velocity.Magnitude,
	})
	BallService.Frozen = true
	PhysicsAuthorityService.CanRespawn = false
	task.delay(Constants.GoalCelebration, function()
		if overtime then
			endMatch()
		else
			setPhase(P.Replay)
			task.wait(0.5)
			kickoff()
		end
	end)
end

---------------------------------------------------------------- loop
local function startMatch()
	score.Blue, score.Orange = 0, 0
	match:SetAttribute("BlueScore", 0)
	match:SetAttribute("OrangeScore", 0)
	match:SetAttribute("Winner", "")
	overtime = false
	match:SetAttribute("Overtime", false)
	clock = Constants.MatchLength
	match:SetAttribute("Clock", clock)
	CarSpawnerService.ResetStats()
	fillBots()
	kickoff()
end

local function onTick(_now: number, dt: number)
	if phase == P.Playing then
		if BotAIService.KickoffActive and os.clock() - kickoffStartedAt > 5 then
			BotAIService.KickoffActive = false
		end
		-- goal line (whole ball across the plane)
		local conceded = ArenaField.GoalCheck(BallService.State.Position, R)
		if conceded then
			onGoal(conceded)
			return
		end
		if overtime then
			clock += dt
		else
			clock = math.max(0, clock - dt)
			if clock <= 0 then
				-- Zero-Second Rule: hold at 0:00 until the ball touches the floor
				local b = BallService.State
				local grounded = b.TouchedFloor or b.Position.Y <= R + 0.6
				match:SetAttribute("ZeroSecond", not grounded)
				if grounded then
					match:SetAttribute("ZeroSecond", false)
					if score.Blue == score.Orange then
						overtime = true
						match:SetAttribute("Overtime", true)
						gameEvent:FireAllClients("Overtime", {})
						setPhase(P.Goal) -- brief pause before the overtime kickoff
						BallService.Frozen = true
						task.delay(2, kickoff)
					else
						endMatch()
					end
				end
			end
		end
		match:SetAttribute("Clock", clock)
	end
end

function MatchService.Init()
	match = ReplicatedStorage:WaitForChild("Match") :: Folder
	gameEvent = NetRemotes.Get("GameEvent")
	match:SetAttribute("Mode", MatchService.Mode)
	match:SetAttribute("TeamSize", MatchService.TeamSize)
	match:SetAttribute("Phase", P.Waiting)
	BallService.OnHit(onHit)
	PhysicsAuthorityService.OnTick(onTick)
end

function MatchService.Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, p in Players:GetPlayers() do
		onPlayerAdded(p)
	end
	task.spawn(function()
		while true do
			startMatch()
			repeat
				task.wait(0.5)
			until phase == P.Ended
			task.wait(Constants.PostMatchTime)
		end
	end)
end

function MatchService.Phase(): string
	return phase
end

-- Studio test harness hooks
function MatchService.DebugGoal(team: string)
	onGoal(team)
end
function MatchService.DebugSetClock(seconds: number)
	clock = seconds
end

return MatchService
