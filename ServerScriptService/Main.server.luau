--!strict
-- Server entry point: boots every service in dependency order.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage.Shared
local NetRemotes = require(Shared.NetRemotes)
local Services = script.Parent.Services

local CarSpawnerService = require(Services.CarSpawnerService)
local BallService = require(Services.BallService)
local BoostPadService = require(Services.BoostPadService)
local PhysicsAuthorityService = require(Services.PhysicsAuthorityService)
local MatchService = require(Services.MatchService)
local PulseService = require(Services.PulseService)
local ProfileService = require(Services.ProfileService)

CarSpawnerService.Init()
BallService.Init()
BoostPadService.Init()
PhysicsAuthorityService.Init()
MatchService.Init()
PulseService.Init()
ProfileService.Init()

-- Intent requests from clients (rate limited per player)
local lastRequest: { [Player]: number } = {}
;(NetRemotes.Get("Request") :: RemoteEvent).OnServerEvent:Connect(function(player: Player, kind: any, _data: any)
	if typeof(kind) ~= "string" then
		return
	end
	local now = os.clock()
	if lastRequest[player] and now - lastRequest[player] < 0.25 then
		return
	end
	lastRequest[player] = now
	if kind == "Pulse" then
		PulseService.Try(player)
	elseif kind == "TutorialDone" then
		if player:GetAttribute("TutorialDone") ~= true then
			player:SetAttribute("TutorialDone", true)
			task.spawn(function()
				pcall(function()
					game:GetService("DataStoreService"):GetDataStore("CC_Tutorial"):SetAsync("u" .. player.UserId, true)
				end)
			end)
		end
	elseif kind == "ResetBall" and (MatchService.Mode == "FreePlay" or RunService:IsStudio()) then
		local car = CarSpawnerService.ByPlayer(player)
		if car then
			local p = car.State.CFrame.Position + car.State.CFrame.LookVector * 30
			BallService.Reset(Vector3.new(math.clamp(p.X, -200, 200), 20, math.clamp(p.Z, -260, 260)), Vector3.new(0, 10, 0))
		end
	end
end)
game:GetService("Players").PlayerRemoving:Connect(function(p)
	lastRequest[p] = nil
end)
-- remember who finished the tutorial so it only auto-starts once
local function loadTutorial(p: Player)
	local ok, done = pcall(function()
		return game:GetService("DataStoreService"):GetDataStore("CC_Tutorial"):GetAsync("u" .. p.UserId)
	end)
	if ok and done == true then
		p:SetAttribute("TutorialDone", true)
	end
end
game:GetService("Players").PlayerAdded:Connect(loadTutorial)
for _, p in game:GetService("Players"):GetPlayers() do
	task.spawn(loadTutorial, p)
end

-- Studio-only test harness (ServerStorage.Dev BindableFunction). Never ships to live servers.
if RunService:IsStudio() then
	local dev = Instance.new("BindableFunction")
	dev.Name = "Dev"
	dev.OnInvoke = function(cmd: string, a: any, b: any)
		if cmd == "goal" then
			MatchService.DebugGoal(a or "Orange")
		elseif cmd == "clock" then
			MatchService.DebugSetClock(a or 5)
		elseif cmd == "ball" then
			BallService.Reset(a, b)
		elseif cmd == "pulse" then
			-- Studio only: give every player in the test the Push Pulse to try it
			for _, p in game:GetService("Players"):GetPlayers() do
				PulseService.Grant(p)
			end
		elseif cmd == "coins" then
			for _, p in game:GetService("Players"):GetPlayers() do
				ProfileService.DevCoins(p, a or 5000)
			end
		elseif cmd == "state" then
			local out = { Phase = MatchService.Phase(), Ball = BallService.State.Position, Cars = {} }
			for id, c in CarSpawnerService.Cars do
				(out.Cars :: any)[id] = {
					Name = c.Name,
					Team = c.Team,
					Pos = c.State.CFrame.Position,
					Speed = c.State.Velocity.Magnitude,
					Boost = c.State.Boost,
					Grounded = c.State.Grounded,
					Demo = c.State.Demolished,
				}
			end
			return out
		end
		return true
	end
	dev.Parent = ServerStorage
end

PhysicsAuthorityService.Start()
MatchService.Start()
print("[Car Champions] server ready")
