--!strict
-- InputController: Input Action System (keyboard/mouse, gamepad) + custom touch controls.
-- Produces a CarSim.CarInput each physics tick and fires toggle callbacks.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local CarSim = require(ReplicatedStorage.Shared.CarSim)

local InputController = {}
InputController.Settings = {
	SteerDeadzone = 0.12,
	DodgeDeadzone = 0.5,
	AirSensitivity = 1.0,
	GroundSensitivity = 1.0,
	AutoFlipAssist = false,
}

local ctx = ReplicatedStorage:WaitForChild("Inputs"):WaitForChild("DriveContext") :: InputContext
local A = {
	Throttle = ctx:WaitForChild("Throttle") :: InputAction,
	Steer = ctx:WaitForChild("Steer") :: InputAction,
	Jump = ctx:WaitForChild("Jump") :: InputAction,
	Boost = ctx:WaitForChild("Boost") :: InputAction,
	Slide = ctx:WaitForChild("Slide") :: InputAction,
	AirRollLeft = ctx:WaitForChild("AirRollLeft") :: InputAction,
	AirRollRight = ctx:WaitForChild("AirRollRight") :: InputAction,
	BallCam = ctx:WaitForChild("BallCam") :: InputAction,
	RearView = ctx:WaitForChild("RearView") :: InputAction,
	ResetBall = ctx:WaitForChild("ResetBall") :: InputAction,
	Scoreboard = ctx:WaitForChild("Scoreboard") :: InputAction,
	DebugToggle = ctx:WaitForChild("DebugToggle") :: InputAction,
	Pulse = ctx:WaitForChild("Pulse") :: InputAction,
}

-- touch state (written by the on-screen controls)
local touch = {
	Stick = Vector2.zero,
	Jump = false,
	Boost = false,
	Slide = false,
	AirRoll = false,
	Active = false,
}
InputController.Touch = touch

local callbacks: { [string]: { () -> () } } = {}
function InputController.On(name: string, fn: () -> ())
	callbacks[name] = callbacks[name] or {}
	table.insert(callbacks[name], fn)
end
local function fire(name: string)
	for _, fn in callbacks[name] or {} do
		task.spawn(fn)
	end
end
function InputController.Fire(name: string)
	fire(name)
end

local function deadzone(v: number, dz: number): number
	local a = math.abs(v)
	if a < dz then
		return 0
	end
	return math.sign(v) * (a - dz) / (1 - dz)
end

function InputController.IsGamepad(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
end

function InputController.IsTouch(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

local enabled = true
function InputController.SetEnabled(on: boolean)
	enabled = on
	ctx.Enabled = on
end

function InputController.Get(): CarSim.CarInput
	local input = CarSim.EmptyInput()
	if not enabled then
		return input
	end
	local st = InputController.Settings
	local throttle = A.Throttle:GetState() :: number
	local steer = A.Steer:GetState() :: Vector2
	local sx = deadzone(steer.X, st.SteerDeadzone)
	local sy = deadzone(steer.Y, st.SteerDeadzone)
	local pitch: number
	if InputController.IsGamepad() then
		pitch = sy -- stick forward (+Y) = nose down / forward flip
	else
		pitch = throttle -- W/S pitch in the air on keyboard
	end
	local jump = A.Jump:GetState() :: boolean
	local boost = A.Boost:GetState() :: boolean
	local slide = A.Slide:GetState() :: boolean
	local roll = 0
	if A.AirRollRight:GetState() :: boolean then
		roll += 1
	end
	if A.AirRollLeft:GetState() :: boolean then
		roll -= 1
	end

	if touch.Active then
		if touch.Stick.Magnitude > 0.05 then
			sx = touch.Stick.X
			sy = touch.Stick.Y
			pitch = sy
			throttle = 1 -- touch: auto-throttle forward unless pulling hard back
			if sy < -0.75 and math.abs(sx) < 0.5 then
				throttle = -1
			end
		end
		jump = jump or touch.Jump
		boost = boost or touch.Boost
		slide = slide or touch.Slide or touch.AirRoll
	end

	input.Throttle = math.clamp(throttle, -1, 1)
	input.Steer = math.clamp(sx * st.GroundSensitivity, -1, 1)
	input.Pitch = math.clamp(pitch * st.AirSensitivity, -1, 1)
	input.Jump = jump
	input.Boost = boost
	input.Slide = slide
	input.Roll = roll
	-- Free air roll: hold powerslide in the air and steer to roll
	if slide and roll == 0 then
		input.Roll = sx
	end
	return input
end

function InputController.ScoreboardHeld(): boolean
	return A.Scoreboard:GetState() :: boolean
end

function InputController.RearViewHeld(): boolean
	return A.RearView:GetState() :: boolean
end

function InputController.Init()
	A.BallCam.Pressed:Connect(function()
		fire("BallCam")
	end)
	A.ResetBall.Pressed:Connect(function()
		fire("ResetBall")
	end)
	A.DebugToggle.Pressed:Connect(function()
		fire("Debug")
	end)
	A.Pulse.Pressed:Connect(function()
		fire("Pulse")
	end)
	local _ = Players
end

return InputController
