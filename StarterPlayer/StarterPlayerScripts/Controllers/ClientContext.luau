--!strict
-- ClientContext: shared client-side state that controllers read (no logic here).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CarSim = require(ReplicatedStorage.Shared.CarSim)
local BallSim = require(ReplicatedStorage.Shared.BallSim)
local NetRemotes = require(ReplicatedStorage.Shared.NetRemotes)

export type RosterEntry = {
	Id: number,
	Name: string,
	Team: string,
	IsBot: boolean,
	Hitbox: string,
	Body: string,
	UserId: number,
	Config: Configuration,
}

export type Snapshot = { T: number, Cars: { [number]: NetRemotes.CarNet } }

local ClientContext = {
	MyCarId = 0,
	MyTeam = "Blue",
	Roster = {} :: { [number]: RosterEntry },
	LocalCar = nil :: CarSim.CarState?,
	LocalRenderCF = CFrame.new(),
	LocalInput = CarSim.EmptyInput(),
	Ball = BallSim.New(Vector3.new(0, 5.75, 0)),
	BallRenderPos = Vector3.new(0, 5.75, 0),
	LastTouchTeam = "",
	Snapshots = {} :: { Snapshot },
	RemoteRender = {} :: { [number]: { CFrame: CFrame, Velocity: Vector3, Boosting: boolean, Supersonic: boolean, Demolished: boolean, Grounded: boolean } },
	BallCam = true,
	Debug = false,
	Phase = "Waiting",
	Graphics = "High",
	MenuOpen = false,
}

return ClientContext
