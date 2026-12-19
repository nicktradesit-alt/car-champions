--!strict
-- BallService: server-authoritative ball. Steps the shared BallSim, resolves every car touch
-- (server-verified), keeps the touch history used for goals/assists/saves, and reports hits.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local BallSim = require(Shared.BallSim)
local PhysicsConfig = require(Shared.PhysicsConfig)
local ArenaConfig = require(Shared.ArenaConfig)
local NetRemotes = require(Shared.NetRemotes)

local CarSpawnerService = require(script.Parent.CarSpawnerService)

export type Touch = { CarId: number, Team: string, Time: number, Position: Vector3, Strength: number }

local BallService = {}
BallService.State = BallSim.New(Vector3.new(0, PhysicsConfig.Ball.Radius + 0.05, 0))
BallService.Touches = {} :: { Touch }
BallService.Frozen = true

local lastFun: { [number]: number } = {}
local gameEvent: RemoteEvent
local hitListeners: { (car: CarSpawnerService.Car, info: BallSim.HitInfo, before: Vector3) -> () } = {}

function BallService.Init()
	gameEvent = NetRemotes.Get("GameEvent")
end

function BallService.OnHit(fn: (car: CarSpawnerService.Car, info: BallSim.HitInfo, before: Vector3) -> ())
	table.insert(hitListeners, fn)
end

function BallService.Reset(pos: Vector3?, vel: Vector3?)
	local b = BallService.State
	b.Position = pos or Vector3.new(0, PhysicsConfig.Ball.Radius + 0.05, 0)
	b.Velocity = vel or Vector3.zero
	b.AngVel = Vector3.zero
	b.TouchedFloor = false
	table.clear(BallService.Touches)
	table.clear(lastFun)
end

function BallService.LastTouch(): Touch?
	return BallService.Touches[#BallService.Touches]
end

function BallService.Step(dt: number, now: number)
	local b = BallService.State
	if BallService.Frozen then
		return
	end
	b.TouchedFloor = false
	b.LastWallHitSpeed = 0
	BallSim.Step(b, dt)

	for _, car in CarSpawnerService.Cars do
		local s = car.State
		if not s.Demolished then
			local before = b.Velocity
			local canFun = now - (lastFun[car.Id] or -1) > PhysicsConfig.Hit.TouchCooldown
			local info = BallSim.CollideCar(b, {
				CFrame = s.CFrame,
				Velocity = s.Velocity,
				AngVel = s.AngVel,
				Hitbox = s.Hitbox,
			}, canFun)
			if info then
				lastFun[car.Id] = now
				if car.IsBot then
					s.Velocity += info.CarDeltaV
				end
				local last = BallService.LastTouch()
				if not last or last.CarId ~= car.Id or now - last.Time > 0.25 then
					table.insert(BallService.Touches, {
						CarId = car.Id,
						Team = car.Team,
						Time = now,
						Position = b.Position,
						Strength = info.Strength,
					})
					if #BallService.Touches > 32 then
						table.remove(BallService.Touches, 1)
					end
				else
					last.Time = now
				end
				if info.Strength > 6 then
					gameEvent:FireAllClients("BallHit", {
						Car = car.Id,
						Point = info.Point,
						Strength = info.Strength,
						Team = car.Team,
					})
				end
				for _, fn in hitListeners do
					fn(car, info, before)
				end
			end
		end
	end

	if b.LastWallHitSpeed > 25 then
		-- posts/crossbar clang: near a goal mouth edge
		local p = b.Position
		local G = ArenaConfig.Goal
		local nearPost = math.abs(math.abs(p.Z) - ArenaConfig.HalfLength) < 10
			and (math.abs(math.abs(p.X) - G.HalfWidth) < 9 or math.abs(p.Y - G.Height) < 9)
		gameEvent:FireAllClients("BallBounce", { Point = p, Speed = b.LastWallHitSpeed, Post = nearPost })
	end
end

return BallService
