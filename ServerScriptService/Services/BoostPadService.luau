--!strict
-- BoostPadService: 6 big + 28 small pads. Server-verified cylinder pickups with respawn timers.
-- Pad readiness replicates through the pad Model's "Ready" attribute; clients animate it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local ArenaConfig = require(Shared.ArenaConfig)
local PhysicsConfig = require(Shared.PhysicsConfig)
local NetRemotes = require(Shared.NetRemotes)
local CarSpawnerService = require(script.Parent.CarSpawnerService)

type Pad = { Model: Model, Pos: Vector3, Big: boolean, Radius: number, Height: number, Amount: number, Respawn: number, ReadyAt: number }

local BoostPadService = {}
local pads: { Pad } = {}
local gameEvent: RemoteEvent

local function makePad(parent: Instance, index: number, pos2: Vector2, big: boolean): Pad
	local cfg = if big then ArenaConfig.BigPad else ArenaConfig.SmallPad
	local m = Instance.new("Model")
	m.Name = (if big then "Big" else "Small") .. index
	m:SetAttribute("Big", big)
	m:SetAttribute("Ready", true)
	m:SetAttribute("ReadyAt", 0)
	local base = Instance.new("Part")
	base.Name = "Base"
	base.Shape = Enum.PartType.Cylinder
	local baseR = if big then 6 else 3.6
	base.Size = Vector3.new(0.3, baseR * 2, baseR * 2)
	base.CFrame = CFrame.new(pos2.X, 0.15, pos2.Y) * CFrame.Angles(0, 0, math.pi / 2)
	base.Color = Color3.fromRGB(255, 190, 60)
	base.Material = Enum.Material.Neon
	base.Anchored = true
	base.CanCollide = false
	base.CanQuery = false
	base.CanTouch = false
	base.CastShadow = false
	base.Parent = m
	-- gold coin: an upright disc that spins (VFXController animates it)
	local orb = Instance.new("Part")
	orb.Name = "Orb"
	orb.Shape = Enum.PartType.Cylinder
	local coinD = if big then 5.6 else 2.8
	orb.Size = Vector3.new(if big then 0.9 else 0.55, coinD, coinD)
	orb.CFrame = CFrame.new(pos2.X, if big then 4.2 else 2, pos2.Y)
	orb.Color = Color3.fromRGB(255, 196, 40)
	orb.Material = Enum.Material.SmoothPlastic
	orb.Reflectance = 0.2
	for _, face in { Enum.NormalId.Right, Enum.NormalId.Left } do
		local sg = Instance.new("SurfaceGui")
		sg.Face = face
		sg.LightInfluence = 0.4
		sg.CanvasSize = Vector2.new(128, 128)
		sg.Parent = orb
		local ring = Instance.new("Frame")
		ring.AnchorPoint = Vector2.new(0.5, 0.5)
		ring.Position = UDim2.fromScale(0.5, 0.5)
		ring.Size = UDim2.fromScale(0.78, 0.78)
		ring.BackgroundTransparency = 1
		ring.Parent = sg
		local rc = Instance.new("UICorner")
		rc.CornerRadius = UDim.new(0.5, 0)
		rc.Parent = ring
		local rs = Instance.new("UIStroke")
		rs.Color = Color3.fromRGB(200, 130, 10)
		rs.Thickness = 7
		rs.Parent = ring
		local bolt = Instance.new("TextLabel")
		bolt.BackgroundTransparency = 1
		bolt.Size = UDim2.fromScale(1, 1)
		bolt.Text = "B"
		bolt.Font = Enum.Font.GothamBlack
		bolt.TextScaled = true
		bolt.TextColor3 = Color3.fromRGB(255, 244, 200)
		bolt.Parent = ring
		local st = Instance.new("UIStroke")
		st.Color = Color3.fromRGB(190, 120, 0)
		st.Thickness = 3
		st.Parent = bolt
	end
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.CanTouch = false
	orb.CastShadow = false
	orb.Parent = m
	m.PrimaryPart = base
	m.Parent = parent
	return {
		Model = m,
		Pos = Vector3.new(pos2.X, 0, pos2.Y),
		Big = big,
		Radius = cfg.Radius,
		Height = cfg.Height,
		Amount = cfg.Amount,
		Respawn = cfg.Respawn,
		ReadyAt = 0,
	}
end

function BoostPadService.Init()
	gameEvent = NetRemotes.Get("GameEvent")
	local arena = workspace:WaitForChild("Arena")
	local folder = arena:FindFirstChild("BoostPads")
	if folder then
		folder:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = "BoostPads"
	for i, p in ArenaConfig.BigPads do
		table.insert(pads, makePad(f, i, p, true))
	end
	for i, p in ArenaConfig.SmallPads do
		table.insert(pads, makePad(f, i, p, false))
	end
	f.Parent = arena
end

function BoostPadService.ResetAll()
	for _, pad in pads do
		pad.ReadyAt = 0
		pad.Model:SetAttribute("Ready", true)
	end
end

-- Bots use this to find boost.
function BoostPadService.ReadyPads(): { { Pos: Vector3, Big: boolean } }
	local out = {}
	local now = os.clock()
	for _, pad in pads do
		if now >= pad.ReadyAt then
			table.insert(out, { Pos = pad.Pos, Big = pad.Big })
		end
	end
	return out
end

function BoostPadService.Step(now: number)
	for _, pad in pads do
		if now >= pad.ReadyAt then
			if pad.Model:GetAttribute("Ready") ~= true then
				pad.Model:SetAttribute("Ready", true)
			end
			for _, car in CarSpawnerService.Cars do
				local s = car.State
				if not s.Demolished and s.Boost < PhysicsConfig.Car.BoostMax then
					local p = s.CFrame.Position
					local dx, dz = p.X - pad.Pos.X, p.Z - pad.Pos.Z
					if p.Y <= pad.Height and dx * dx + dz * dz <= pad.Radius * pad.Radius then
						s.Boost = math.min(PhysicsConfig.Car.BoostMax, s.Boost + pad.Amount)
						pad.ReadyAt = now + pad.Respawn
						pad.Model:SetAttribute("Ready", false)
						pad.Model:SetAttribute("ReadyAt", workspace:GetServerTimeNow() + pad.Respawn)
						gameEvent:FireAllClients("Pad", { Car = car.Id, Big = pad.Big, Boost = s.Boost, Pad = pad.Model.Name })
						break
					end
				end
			end
		end
	end
end

return BoostPadService
