--!strict
-- CarSpawnerService: registry of every car in the match (players and bots), placement,
-- demolition and respawn. Car roster is replicated through ReplicatedStorage.Match.Cars.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local CarSim = require(Shared.CarSim)
local ArenaConfig = require(Shared.ArenaConfig)
local PhysicsConfig = require(Shared.PhysicsConfig)
local Constants = require(Shared.Constants)
local NetRemotes = require(Shared.NetRemotes)

export type Stats = { Score: number, Goals: number, Assists: number, Saves: number, Shots: number, Demos: number }

export type Car = {
	Id: number,
	Player: Player?,
	UserId: number,
	IsBot: boolean,
	Team: string,
	Name: string,
	Body: string,
	Difficulty: string,
	State: CarSim.CarState,
	Input: CarSim.CarInput,
	Config: Configuration,
	LastNetTime: number,
	RespawnAt: number?,
	Stats: Stats,
	BotMemory: { [string]: any },
}

local CarSpawnerService = {}
CarSpawnerService.Cars = {} :: { [number]: Car }

local matchFolder: Folder
local carsFolder: Folder
local placeRemote: RemoteEvent
local gameEvent: RemoteEvent

function CarSpawnerService.Init()
	matchFolder = ReplicatedStorage:FindFirstChild("Match") :: Folder
	if not matchFolder then
		matchFolder = Instance.new("Folder")
		matchFolder.Name = "Match"
		matchFolder.Parent = ReplicatedStorage
	end
	carsFolder = matchFolder:FindFirstChild("Cars") :: Folder
	if not carsFolder then
		carsFolder = Instance.new("Folder")
		carsFolder.Name = "Cars"
		carsFolder.Parent = matchFolder
	end
	placeRemote = NetRemotes.Get("PlaceCar")
	gameEvent = NetRemotes.Get("GameEvent")
end

local function allocId(): number
	for i = 1, 250 do
		if not CarSpawnerService.Cars[i] then
			return i
		end
	end
	error("Out of car ids")
end

function CarSpawnerService.Create(opts: {
	Player: Player?,
	Team: string,
	Name: string?,
	Hitbox: string?,
	Body: string?,
	Difficulty: string?,
}): Car
	local id = allocId()
	local isBot = opts.Player == nil
	local name = opts.Name or (if opts.Player then opts.Player.DisplayName else "Bot")
	local cfg = Instance.new("Configuration")
	cfg.Name = tostring(id)
	cfg:SetAttribute("Id", id)
	cfg:SetAttribute("Name", name)
	cfg:SetAttribute("Team", opts.Team)
	cfg:SetAttribute("IsBot", isBot)
	cfg:SetAttribute("UserId", if opts.Player then opts.Player.UserId else 0)
	cfg:SetAttribute("Hitbox", opts.Hitbox or "Vanguard")
	cfg:SetAttribute("Body", opts.Body or "Strider")
	if opts.Player then
		local paint = opts.Player:GetAttribute("PaintColor")
		if typeof(paint) == "Color3" then
			cfg:SetAttribute("Paint", paint)
		end
	end
	for _, k in { "Score", "Goals", "Assists", "Saves", "Shots", "Demos" } do
		cfg:SetAttribute(k, 0)
	end
	cfg.Parent = carsFolder

	local car: Car = {
		Id = id,
		Player = opts.Player,
		UserId = if opts.Player then opts.Player.UserId else 0,
		IsBot = isBot,
		Team = opts.Team,
		Name = name,
		Body = opts.Body or "Strider",
		Difficulty = opts.Difficulty or "Medium",
		State = CarSim.New(CFrame.new(0, 2, if opts.Team == "Blue" then -280 else 280), opts.Hitbox),
		Input = CarSim.EmptyInput(),
		Config = cfg,
		LastNetTime = 0,
		RespawnAt = nil,
		Stats = { Score = 0, Goals = 0, Assists = 0, Saves = 0, Shots = 0, Demos = 0 },
		BotMemory = {},
	}
	CarSpawnerService.Cars[id] = car
	if opts.Player then
		opts.Player:SetAttribute("CarId", id)
	end
	return car
end

function CarSpawnerService.Remove(id: number)
	local car = CarSpawnerService.Cars[id]
	if not car then
		return
	end
	CarSpawnerService.Cars[id] = nil
	car.Config:Destroy()
end

function CarSpawnerService.ByPlayer(player: Player): Car?
	for _, car in CarSpawnerService.Cars do
		if car.Player == player then
			return car
		end
	end
	return nil
end

function CarSpawnerService.TeamCars(team: string): { Car }
	local out = {}
	for _, car in CarSpawnerService.Cars do
		if car.Team == team then
			table.insert(out, car)
		end
	end
	table.sort(out, function(a, b)
		return a.Id < b.Id
	end)
	return out
end

function CarSpawnerService.AddStat(car: Car, stat: string, amount: number)
	local s = car.Stats :: any
	s[stat] = (s[stat] or 0) + amount
	car.Config:SetAttribute(stat, s[stat])
end

function CarSpawnerService.ResetStats()
	for _, car in CarSpawnerService.Cars do
		for _, k in { "Score", "Goals", "Assists", "Saves", "Shots", "Demos" } do
			(car.Stats :: any)[k] = 0
			car.Config:SetAttribute(k, 0)
		end
	end
end

-- Hard placement (kickoff/respawn). Owners are told so their prediction snaps too.
function CarSpawnerService.Place(car: Car, cf: CFrame, locked: boolean, boost: number?)
	local s = car.State
	CarSim.Place(s, cf)
	s.Locked = locked
	s.Boost = boost or PhysicsConfig.Car.BoostStart
	car.RespawnAt = nil
	car.LastNetTime = os.clock()
	if car.Player and car.Player.Parent == Players then
		placeRemote:FireClient(car.Player, cf, locked, s.Boost)
	end
end

function CarSpawnerService.SetLocked(locked: boolean)
	for _, car in CarSpawnerService.Cars do
		car.State.Locked = locked
	end
end

local function respawnCFrame(car: Car): CFrame
	local spots = ArenaConfig.RespawnSpots
	local p = spots[math.random(1, #spots)]
	local z = if car.Team == "Blue" then p.Y else -p.Y
	return CarSim.SpawnCFrame(p.X, z, Vector3.new(0, 0, 0), car.State.HitboxName)
end

function CarSpawnerService.Demolish(victim: Car, attacker: Car?)
	if victim.State.Demolished then
		return
	end
	victim.State.Demolished = true
	victim.State.Velocity = Vector3.zero
	victim.RespawnAt = os.clock() + PhysicsConfig.Car.RespawnTime
	if attacker then
		CarSpawnerService.AddStat(attacker, "Demos", 1)
	end
	gameEvent:FireAllClients("Demo", {
		Victim = victim.Id,
		Attacker = if attacker then attacker.Id else 0,
		Position = victim.State.CFrame.Position,
		Team = victim.Team,
	})
end

function CarSpawnerService.Update(now: number, canRespawn: boolean)
	for _, car in CarSpawnerService.Cars do
		if car.RespawnAt and now >= car.RespawnAt and canRespawn then
			CarSpawnerService.Place(car, respawnCFrame(car), false, PhysicsConfig.Car.BoostStart)
			gameEvent:FireAllClients("Respawn", { Car = car.Id })
		end
	end
end

function CarSpawnerService.BotName(): string
	local used = {}
	for _, car in CarSpawnerService.Cars do
		used[car.Name] = true
	end
	for _ = 1, 20 do
		local n = Constants.BotPrefix .. Constants.BotNames[math.random(1, #Constants.BotNames)]
		if not used[n] then
			return n
		end
	end
	return Constants.BotPrefix .. "Unit" .. math.random(100, 999)
end

return CarSpawnerService
