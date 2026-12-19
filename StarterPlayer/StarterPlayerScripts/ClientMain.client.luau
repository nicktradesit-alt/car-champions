--!strict
-- Client entry point: boots controllers and runs the per-frame render pipeline.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Controllers = script.Parent:WaitForChild("Controllers")
local NetRemotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NetRemotes"))

local Ctx = require(Controllers:WaitForChild("ClientContext"))
local InputController = require(Controllers:WaitForChild("InputController"))
local BallPredictionController = require(Controllers:WaitForChild("BallPredictionController"))
local CarPhysicsController = require(Controllers:WaitForChild("CarPhysicsController"))
local CarRenderController = require(Controllers:WaitForChild("CarRenderController"))
local CameraController = require(Controllers:WaitForChild("CameraController"))
local HUDController = require(Controllers:WaitForChild("HUDController"))
local VFXController = require(Controllers:WaitForChild("VFXController"))
local GraphicsController = require(Controllers:WaitForChild("GraphicsController"))
local SpeedLinesController = require(Controllers:WaitForChild("SpeedLinesController"))
local AudioController = require(Controllers:WaitForChild("AudioController"))
local TutorialController = require(Controllers:WaitForChild("TutorialController"))
local GarageController = require(Controllers:WaitForChild("GarageController"))
local MenuController = require(Controllers:WaitForChild("MenuController"))

InputController.Init()
BallPredictionController.Init()
CarPhysicsController.Init()
CarRenderController.Init()
HUDController.Init()
VFXController.Init()
GraphicsController.Init()
SpeedLinesController.Init()
AudioController.Init()
TutorialController.Init()
GarageController.Init()
MenuController.Init()

local request = NetRemotes.Get("Request") :: RemoteEvent
InputController.On("BallCam", CameraController.ToggleBallCam)
InputController.On("ResetBall", function()
	request:FireServer("ResetBall")
end)
InputController.On("Pulse", function()
	if not Ctx.MenuOpen then
		request:FireServer("Pulse")
	end
end)
InputController.On("Debug", function()
	if RunService:IsStudio() then
		Ctx.Debug = not Ctx.Debug
	end
end)

CarPhysicsController.Start()
RunService:BindToRenderStep("CarChampionsRender", Enum.RenderPriority.Camera.Value - 1, function(dt: number)
	HUDController.Render(dt) -- also refreshes Ctx.Phase
	CarRenderController.Render(dt)
	BallPredictionController.Render(dt)
	if not MenuController.Render(dt) then
		CameraController.Render(dt)
	end
	VFXController.Render(dt)
	GraphicsController.Render(dt)
	SpeedLinesController.Render(dt)
	AudioController.Render(dt)
	TutorialController.Render(dt)
end)
