--!strict
-- PhysicsAuthorityService: the fixed 60 Hz server simulation loop.
-- * Receives intent-validated car states from owning clients (client prediction).
-- * Steps bots, the authoritative ball, pads, car-vs-car bumps and demolitions.
-- * Broadcasts compact snapshots at 30 Hz.
-- The step function is self-contained so it can move to RunService:BindToSimulation()
-- with Workspace.AuthorityMode = Server later.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local PhysicsConfig = require(Shared.PhysicsConfig)
local NetRemotes = require(Shared.NetRemotes)
local CarSim = require(Shared.CarSim)

local CarSpawnerService = require(script.Parent.CarSpawnerService)
local BallService = require(script.Parent.BallService)
local BoostPadService = require(script.Parent.BoostPadService)
local BotAIService = require(script.Parent.BotAIService)
local AntiCheatService = require(script.Parent.AntiCheatService)

local PhysicsAuthorityService = {}
PhysicsAuthorityService.Paused = false
PhysicsAuthorityService.CanRespawn = true

local DT = PhysicsConfig.Dt
local snapshotRemote: UnreliableRemoteEvent
local gameEvent: RemoteEvent
local tickListeners: { (now: number, dt: number) -> () } = {}
local bumpCooldown: { [string]: number } = {}

function PhysicsAuthorityService.OnTick(fn: (now: number, dt: number) -> ())
	table.insert(tickListeners, fn)
end

local function onCarState(player: Player, payload: any)
	local car = CarSpawnerService.ByPlayer(player)
	if not car then
		return
	end
	local net = NetRemotes.DecodeCar(payload)
	if not net then
		return
	end
	local s = car.State
	if s.Demolished then
		return
	end
	local now = os.clock()
	local elapsed = now - car.LastNetTime
	local ok, reason = AntiCheatService.ValidateCarState(player.UserId, s.CFrame.Position, net.CFrame.Position, net.Velocity, elapsed, s.Locked)
	if not ok then
		if reason ~= "locked" then
			-- soft correction: snap the owner back to the last trusted state
			CarSpawnerService.Place(car, s.CFrame, s.Locked, s.Boost)
		else
			car.LastNetTime = now
		end
		return
	end
	car.LastNetTime = now
	-- server-side boost accounting (never trust the client's boost number)
	if net.Boosting and not s.UnlimitedBoost then
		s.Boost = math.max(0, s.Boost - PhysicsConfig.Car.BoostUseRate * math.min(elapsed, 0.2))
	end
	s.CFrame = net.CFrame
	s.Velocity = net.Velocity
	s.AngVel = net.AngVel
	s.Boosting = net.Boosting and (s.Boost > 0 or s.UnlimitedBoost)
	s.Grounded = net.Grounded
	s.Supersonic = s.Velocity.Magnitude >= PhysicsConfig.Car.SupersonicExitSpeed
end

local function carCarStep(now: number)
	local list = {}
	for _, c in CarSpawnerService.Cars do
		if not c.State.Demolished then
			table.insert(list, c)
		end
	end
	for i = 1, #list do
		for j = i + 1, #list do
			local a, b = list[i], list[j]
			local pa, pb = a.State.CFrame.Position, b.State.CFrame.Position
			local d = pb - pa
			local reach = (a.State.Hitbox.Size.Z + b.State.Hitbox.Size.Z) * 0.42
			if d.Magnitude < reach and d.Magnitude > 1e-3 then
				local key = math.min(a.Id, b.Id) .. ":" .. math.max(a.Id, b.Id)
				if not bumpCooldown[key] or now > bumpCooldown[key] then
					bumpCooldown[key] = now + 0.35
					-- attacker = the one moving faster toward the other
					local dir = d.Unit
					local va = a.State.Velocity:Dot(dir)
					local vb = -b.State.Velocity:Dot(dir)
					local attacker, victim, toward = a, b, dir
					if vb > va then
						attacker, victim, toward = b, a, -dir
					end
					local av = attacker.State.Velocity
					local facing = if av.Magnitude > 1 then av.Unit:Dot(toward) else 0
					if attacker.Team ~= victim.Team
						and av.Magnitude >= PhysicsConfig.Car.SupersonicSpeed - 2
						and facing > PhysicsConfig.Car.DemoConeDot
					then
						CarSpawnerService.Demolish(victim, attacker)
					elseif math.max(va, vb) > 8 then
						local dv = toward * math.max(va, vb) * 0.55 + Vector3.new(0, PhysicsConfig.Car.BumpImpulse * 0.4, 0)
						if victim.IsBot then
							victim.State.Velocity += dv
							victim.State.GroundIgnore = 0.15
						elseif victim.Player then
							gameEvent:FireClient(victim.Player, "Bumped", { Impulse = dv })
						end
						gameEvent:FireAllClients("Bump", { A = attacker.Id, B = victim.Id, Point = (pa + pb) / 2, Strength = math.max(va, vb) })
						victim.State.Velocity += dv -- server copy (bots + validation headroom)
					end
				end
			end
		end
	end
end

local snapAccum = 0
local function broadcast()
	local cars = {}
	for id, c in CarSpawnerService.Cars do
		local s = c.State
		cars[id] = {
			CFrame = s.CFrame,
			Velocity = s.Velocity,
			AngVel = s.AngVel,
			Boosting = s.Boosting,
			Grounded = s.Grounded,
			Supersonic = s.Supersonic,
			Demolished = s.Demolished,
			Boost = s.Boost,
		}
	end
	local b = BallService.State
	local buf = NetRemotes.EncodeSnapshot(workspace:GetServerTimeNow(), {
		Position = b.Position,
		Velocity = b.Velocity,
		AngVel = b.AngVel,
	}, cars)
	snapshotRemote:FireAllClients(buf)
end

function PhysicsAuthorityService.Step(now: number, dt: number)
	if PhysicsAuthorityService.Paused then
		return
	end
	BotAIService.Step(now, dt)
	BallService.Step(dt, now)
	BoostPadService.Step(now)
	carCarStep(now)
	CarSpawnerService.Update(now, PhysicsAuthorityService.CanRespawn)
	for _, fn in tickListeners do
		fn(now, dt)
	end
end

function PhysicsAuthorityService.Init()
	snapshotRemote = NetRemotes.Get("Snapshot")
	gameEvent = NetRemotes.Get("GameEvent")
	;(NetRemotes.Get("CarState") :: UnreliableRemoteEvent).OnServerEvent:Connect(onCarState)
end

function PhysicsAuthorityService.Start()
	local accum = 0
	RunService.Heartbeat:Connect(function(frameDt: number)
		accum = math.min(accum + frameDt, DT * 8) -- avoid spiral of death on hitches
		local steps = 0
		while accum >= DT do
			accum -= DT
			steps += 1
			PhysicsAuthorityService.Step(os.clock(), DT)
		end
		snapAccum += frameDt
		if snapAccum >= 1 / PhysicsConfig.SnapshotRate then
			snapAccum = 0
			if #Players:GetPlayers() > 0 then
				broadcast()
			end
		end
	end)
end

-- keep the type checker aware CarSim is used for state typing
local _ = CarSim

return PhysicsAuthorityService
