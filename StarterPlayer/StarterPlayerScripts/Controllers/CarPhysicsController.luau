--!strict
-- CarPhysicsController: client-side prediction of the local car with the shared CarSim at a
-- fixed 60 Hz, render interpolation, and 30 Hz state uploads. Server placements (kickoff,
-- respawn, anti-cheat corrections), bumps, demolitions and pad pickups are applied here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local CarSim = require(Shared.CarSim)
local PhysicsConfig = require(Shared.PhysicsConfig)
local NetRemotes = require(Shared.NetRemotes)

local Ctx = require(script.Parent.ClientContext)
local InputController = require(script.Parent.InputController)
local BallPredictionController = require(script.Parent.BallPredictionController)

local CarPhysicsController = {}

local DT = PhysicsConfig.Dt
local SEND_INTERVAL = 1 / PhysicsConfig.ClientSendRate
local carStateRemote: UnreliableRemoteEvent
local prevCF = CFrame.new()
local accum = 0
local sendAccum = 0
local eventListeners: { (name: string, s: CarSim.CarState) -> () } = {}

function CarPhysicsController.OnCarEvent(fn: (name: string, s: CarSim.CarState) -> ())
	table.insert(eventListeners, fn)
end

local function ensureState(): CarSim.CarState
	local s = Ctx.LocalCar
	if s then
		return s
	end
	local entry = Ctx.Roster[Ctx.MyCarId]
	local ns = CarSim.New(CFrame.new(0, 2, 0), if entry then entry.Hitbox else nil)
	Ctx.LocalCar = ns
	return ns
end

local function send(s: CarSim.CarState)
	carStateRemote:FireServer(NetRemotes.EncodeCar({
		CFrame = s.CFrame,
		Velocity = s.Velocity,
		AngVel = s.AngVel,
		Boosting = s.Boosting,
		Grounded = s.Grounded,
		Supersonic = s.Supersonic,
		Demolished = s.Demolished,
		Boost = s.Boost,
	}))
end

local function step()
	local s = Ctx.LocalCar
	-- the title menu owns input while it is open
	local input = if Ctx.MenuOpen then CarSim.EmptyInput() else InputController.Get()
	Ctx.LocalInput = input
	if s then
		prevCF = s.CFrame
		local b = Ctx.Ball
		CarSim.Step(s, input, DT, { Position = b.Position, Radius = PhysicsConfig.Ball.Radius })
		for _, ev in s.Events do
			for _, fn in eventListeners do
				fn(ev, s)
			end
		end
	end
	BallPredictionController.LocalStep(DT, s)
end

function CarPhysicsController.Init()
	carStateRemote = NetRemotes.Get("CarState")
	local place = NetRemotes.Get("PlaceCar") :: RemoteEvent
	place.OnClientEvent:Connect(function(cf: CFrame, locked: boolean, boost: number)
		local s = ensureState()
		CarSim.Place(s, cf)
		s.Locked = locked
		s.Boost = boost
		prevCF = cf
		for _, fn in eventListeners do
			fn("Placed", s)
		end
	end)
	local ge = NetRemotes.Get("GameEvent") :: RemoteEvent
	ge.OnClientEvent:Connect(function(kind: string, data: any)
		local s = Ctx.LocalCar
		if not s then
			return
		end
		if kind == "Go" then
			s.Locked = false
		elseif kind == "Bumped" then
			s.Velocity += data.Impulse
			s.GroundIgnore = 0.15
		elseif kind == "Demo" and data.Victim == Ctx.MyCarId then
			s.Demolished = true
			s.Velocity = Vector3.zero
		elseif kind == "Pad" and data.Car == Ctx.MyCarId then
			s.Boost = data.Boost
		end
	end)
end

-- server snapshot of our own car (boost is server-authoritative)
function CarPhysicsController.OnOwnSnapshot(net: NetRemotes.CarNet)
	local s = Ctx.LocalCar
	if s and math.abs(net.Boost - s.Boost) > 6 then
		s.Boost = net.Boost
	end
end

function CarPhysicsController.Start()
	RunService:BindToRenderStep("CarPhysics", Enum.RenderPriority.Input.Value + 1, function(frameDt: number)
		accum = math.min(accum + frameDt, DT * 6)
		while accum >= DT do
			accum -= DT
			step()
		end
		local s = Ctx.LocalCar
		if s then
			Ctx.LocalRenderCF = prevCF:Lerp(s.CFrame, accum / DT)
			sendAccum += frameDt
			if sendAccum >= SEND_INTERVAL then
				sendAccum = 0
				if not s.Demolished then
					send(s)
				end
			end
		end
	end)
end

return CarPhysicsController
