--!strict
-- PulseService: the Push Pulse game pass. The owner presses one button and every car near
-- them is nudged away (no damage, no demolition), then the pulse recharges. Ownership is
-- checked on the server with UserOwnsGamePassAsync; nothing is ever free, Studio included
-- (Studio testers can be granted it only through the ServerStorage.Dev hook).
-- Replicates: player attributes HasPulse (bool) and PulseReadyAt (server time).

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Constants = require(Shared.Constants)
local Monetization = require(Shared.Monetization)
local NetRemotes = require(Shared.NetRemotes)
local CarSpawnerService = require(script.Parent.CarSpawnerService)

local PulseService = {}

local cfg = Monetization.PushPulse
local PASS_ID = Monetization.GamePasses.PushPulse
local gameEvent: RemoteEvent
local match: Folder

local function refreshOwnership(player: Player)
	if player:GetAttribute("HasPulse") == true then
		return
	end
	if PASS_ID == 0 then
		player:SetAttribute("HasPulse", false)
		return
	end
	local ok, owns = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, PASS_ID)
	end)
	player:SetAttribute("HasPulse", ok and owns == true)
end

function PulseService.Grant(player: Player)
	player:SetAttribute("HasPulse", true)
end

function PulseService.Try(player: Player)
	if player:GetAttribute("HasPulse") ~= true then
		gameEvent:FireClient(player, "PulseLocked", { PassId = PASS_ID })
		return
	end
	if match:GetAttribute("Phase") ~= Constants.Phases.Playing then
		return
	end
	local now = workspace:GetServerTimeNow()
	local readyAt = (player:GetAttribute("PulseReadyAt") :: number?) or 0
	if now < readyAt then
		return
	end
	local car = CarSpawnerService.ByPlayer(player)
	if not car or car.State.Demolished then
		return
	end
	player:SetAttribute("PulseReadyAt", now + cfg.Cooldown)
	local origin = car.State.CFrame.Position
	for _, other in CarSpawnerService.Cars do
		if other ~= car and not other.State.Demolished then
			local d = other.State.CFrame.Position - origin
			local flat = Vector3.new(d.X, 0, d.Z)
			local dist = d.Magnitude
			if dist < cfg.Radius then
				local dir = if flat.Magnitude > 0.1 then flat.Unit else Vector3.new(1, 0, 0)
				local falloff = 1 - 0.5 * (dist / cfg.Radius)
				local dv = dir * cfg.Push * falloff + Vector3.new(0, cfg.Lift, 0)
				if other.IsBot then
					other.State.GroundIgnore = 0.15
				elseif other.Player then
					gameEvent:FireClient(other.Player, "Bumped", { Impulse = dv })
				end
				other.State.Velocity += dv
			end
		end
	end
	gameEvent:FireAllClients("Pulse", { Car = car.Id, Position = origin, Team = car.Team, Radius = cfg.Radius })
end

function PulseService.Init()
	gameEvent = NetRemotes.Get("GameEvent")
	match = ReplicatedStorage:WaitForChild("Match") :: Folder
	Players.PlayerAdded:Connect(refreshOwnership)
	for _, p in Players:GetPlayers() do
		task.spawn(refreshOwnership, p)
	end
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, purchased: boolean)
		if purchased and PASS_ID ~= 0 and passId == PASS_ID then
			PulseService.Grant(player)
		end
	end)
end

return PulseService
