--!strict
-- BallPredictionController: renders the ball with client-side prediction.
-- Server snapshots are advanced by the measured latency with the shared BallSim and blended in
-- (visual error decays smoothly). Local car touches are predicted instantly for zero-lag hits.
-- Also draws the ground indicator under the ball.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local BallSim = require(Shared.BallSim)
local PhysicsConfig = require(Shared.PhysicsConfig)
local ArenaConfig = require(Shared.ArenaConfig)
local CarSim = require(Shared.CarSim)
local NetRemotes = require(Shared.NetRemotes)
local Ctx = require(script.Parent.ClientContext)

local BallPredictionController = {}

local R = PhysicsConfig.Ball.Radius
local DT = PhysicsConfig.Dt
local ballModel: Model
local core: Part
local seams: { BasePart } = {}
local indicator: Part
local indicatorRing: Part
local renderOffset = Vector3.zero
local visualRot = CFrame.new()
local lastLocalHit = -10
local lastFun = -10
local hitListeners: { (info: BallSim.HitInfo) -> () } = {}
local seamColor = Color3.fromRGB(150, 170, 200)
local seamTarget = seamColor
local ballSA: SurfaceAppearance? = nil
local projRing: Part
local projStroke: UIStroke
local SHOT_SPEED = 150 -- studs/s, roughly a supersonic shot

function BallPredictionController.OnLocalHit(fn: (info: BallSim.HitInfo) -> ())
	table.insert(hitListeners, fn)
end

local function makeBall(): Model
	local m = Instance.new("Model")
	m.Name = "Ball"
	core = Instance.new("Part")
	core.Name = "Core"
	core.Shape = Enum.PartType.Ball
	core.Size = Vector3.one * R * 2
	core.Color = Color3.fromRGB(205, 210, 222)
	core.Material = Enum.Material.Metal
	core.Anchored = true
	core.CanCollide = false
	core.CanQuery = false
	core.CanTouch = false
	core.CastShadow = true
	core.Parent = m
	-- glowing seam rings (three great circles)
	-- geometric panelling: 6 seams around the icosahedron's vertex axes + 12 dark hex caps
	local phi = (1 + math.sqrt(5)) / 2
	local axes = {
		Vector3.new(0, 1, phi), Vector3.new(0, 1, -phi), Vector3.new(1, phi, 0),
		Vector3.new(1, -phi, 0), Vector3.new(phi, 0, 1), Vector3.new(-phi, 0, 1),
	}
	local rots = {}
	for _, ax in axes do
		local n = ax.Unit
		local perp = if math.abs(n.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis
		local up = perp - n * perp:Dot(n)
		table.insert(rots, CFrame.fromMatrix(Vector3.zero, n, up.Unit))
		for _, sgn in { 1, -1 } do
			local cap = Instance.new("Part")
			cap.Name = "Cap"
			cap.Shape = Enum.PartType.Cylinder
			cap.Size = Vector3.new(0.3, R * 0.62, R * 0.62)
			cap.Material = Enum.Material.Metal
			cap.Color = Color3.fromRGB(42, 46, 58)
			cap.Anchored = false
			cap.Massless = true
			cap.CanCollide = false
			cap.CanQuery = false
			cap.CanTouch = false
			cap.CastShadow = false
			cap.CFrame = core.CFrame * CFrame.fromMatrix(n * sgn * (R - 0.1), n * sgn, up.Unit)
			local cw = Instance.new("WeldConstraint")
			cw.Part0 = core
			cw.Part1 = cap
			cw.Parent = cap
			cap.Parent = m
		end
	end
	for i, rot in rots do
		local ring = Instance.new("Part")
		ring.Name = "Seam" .. i
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.18, R * 2 + 0.06, R * 2 + 0.06)
		ring.Material = Enum.Material.Neon
		ring.Color = Color3.fromRGB(150, 170, 200)
		ring.Anchored = false
		ring.Massless = true
		ring.CanCollide = false
		ring.CanQuery = false
		ring.CanTouch = false
		ring.CastShadow = false
		ring.CFrame = core.CFrame * rot
		local w = Instance.new("WeldConstraint")
		w.Part0 = core
		w.Part1 = ring
		w.Parent = ring
		ring.Parent = m
		table.insert(seams, ring)
	end
	-- inner core shell hides the inner halves of the rings
	local shell = core:Clone()
	shell.Name = "Shell"
	shell.Size = Vector3.one * (R * 2 - 0.02)
	shell.Anchored = false
	shell.Massless = true
	local w = Instance.new("WeldConstraint")
	w.Part0 = core
	w.Part1 = shell
	w.Parent = shell
	shell.Parent = m
	-- trail
	local a0 = Instance.new("Attachment")
	a0.Name = "TrailA"
	a0.Position = Vector3.new(0, R * 0.5, 0)
	a0.Parent = core
	local a1 = Instance.new("Attachment")
	a1.Name = "TrailB"
	a1.Position = Vector3.new(0, -R * 0.5, 0)
	a1.Parent = core
	local trail = Instance.new("Trail")
	trail.Name = "Trail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.35
	trail.LightEmission = 1
	trail.FaceCamera = true
	trail.Transparency = NumberSequence.new(0.4, 1)
	trail.WidthScale = NumberSequence.new(1, 0)
	trail.Enabled = false
	trail.Parent = core
	-- imported ball (ReplicatedStorage.BallMesh, a MeshPart with SurfaceAppearance) replaces the
	-- built panels; its EmissiveTint/Strength are driven in Render
	local imported = ReplicatedStorage:FindFirstChild("BallMesh")
	if imported and imported:IsA("MeshPart") then
		for _, d in m:GetChildren() do
			if d:IsA("BasePart") and d ~= core then
				d:Destroy()
			end
		end
		table.clear(seams)
		local mesh = imported:Clone()
		mesh.Name = "Mesh"
		mesh.Size = Vector3.one * R * 2
		mesh.CFrame = core.CFrame
		mesh.Anchored = false
		mesh.Massless = true
		mesh.CanCollide = false
		mesh.CanQuery = false
		mesh.CanTouch = false
		local w2 = Instance.new("WeldConstraint")
		w2.Part0 = core
		w2.Part1 = mesh
		w2.Parent = mesh
		mesh.Parent = m
		core.Transparency = 1
		ballSA = mesh:FindFirstChildOfClass("SurfaceAppearance")
	end
	m.PrimaryPart = core
	m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	m.Parent = workspace
	return m
end

local function makeIndicator()
	indicator = Instance.new("Part")
	indicator.Name = "BallIndicator"
	indicator.Shape = Enum.PartType.Cylinder
	indicator.Material = Enum.Material.Neon
	indicator.Color = Color3.fromRGB(255, 255, 255)
	indicator.Transparency = 0.55
	indicator.Anchored = true
	indicator.CanCollide = false
	indicator.CanQuery = false
	indicator.CanTouch = false
	indicator.CastShadow = false
	indicator.Parent = workspace
	indicatorRing = indicator:Clone()
	indicatorRing.Name = "BallIndicatorRing"
	indicatorRing.Transparency = 0.8
	indicatorRing.Parent = workspace
	projRing = Instance.new("Part")
	projRing.Name = "BallProjection"
	projRing.Anchored = true
	projRing.CanCollide = false
	projRing.CanQuery = false
	projRing.CanTouch = false
	projRing.CastShadow = false
	projRing.Transparency = 1
	projRing.Size = Vector3.new(12, 0.05, 12)
	projRing.Parent = workspace
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Top
	sg.LightInfluence = 0
	sg.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	sg.CanvasSize = Vector2.new(256, 256)
	sg.Parent = projRing
	local circle = Instance.new("Frame")
	circle.AnchorPoint = Vector2.new(0.5, 0.5)
	circle.Position = UDim2.fromScale(0.5, 0.5)
	circle.Size = UDim2.fromScale(0.94, 0.94)
	circle.BackgroundTransparency = 1
	circle.Parent = sg
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = circle
	projStroke = Instance.new("UIStroke")
	projStroke.Thickness = 6
	projStroke.Color = Color3.fromRGB(225, 235, 250)
	projStroke.Parent = circle
end

function BallPredictionController.Init()
	ballModel = makeBall()
	makeIndicator()
end

local function playing(): boolean
	return Ctx.Phase == "Playing"
end

-- Called on every server snapshot.
function BallPredictionController.OnSnapshot(t: number, ball: NetRemotes.BallNet)
	local b = Ctx.Ball
	if not playing() then
		renderOffset = Vector3.zero
		b.Position, b.Velocity, b.AngVel = ball.Position, ball.Velocity, ball.AngVel
		return
	end
	local predicted = BallSim.New(ball.Position)
	predicted.Velocity = ball.Velocity
	predicted.AngVel = ball.AngVel
	local latency = math.clamp(workspace:GetServerTimeNow() - t, 0, 0.3)
	local steps = math.floor(latency / DT + 0.5)
	for _ = 1, steps do
		BallSim.Step(predicted, DT)
	end
	local err = predicted.Position - b.Position
	local recentLocalHit = os.clock() - lastLocalHit < 0.25
	if recentLocalHit and err.Magnitude < 25 then
		return -- trust the local prediction right after our own touch
	end
	if err.Magnitude > 60 then
		renderOffset = Vector3.zero -- teleport (reset / kickoff)
	else
		renderOffset -= err
	end
	b.Position, b.Velocity, b.AngVel = predicted.Position, predicted.Velocity, predicted.AngVel
end

-- Fixed-step local prediction (called by CarPhysicsController each 60 Hz tick).
function BallPredictionController.LocalStep(dt: number, car: CarSim.CarState?)
	if not playing() then
		return
	end
	local b = Ctx.Ball
	BallSim.Step(b, dt)
	if car and not car.Demolished then
		local now = os.clock()
		local info = BallSim.CollideCar(b, {
			CFrame = car.CFrame,
			Velocity = car.Velocity,
			AngVel = car.AngVel,
			Hitbox = car.Hitbox,
		}, now - lastFun > PhysicsConfig.Hit.TouchCooldown)
		if info then
			lastFun = now
			lastLocalHit = now
			car.Velocity += info.CarDeltaV
			for _, fn in hitListeners do
				fn(info)
			end
		end
	end
end

function BallPredictionController.SetTouchTeam(team: string)
	Ctx.LastTouchTeam = team
	local raw = ArenaConfig.TeamColors[team]
	local col = Color3.fromRGB(150, 170, 200)
	if raw then
		local h = raw:ToHSV()
		col = Color3.fromHSV(h, 0.8, 0.78) -- tamed so seams glow without blowing out
	end
	seamTarget = col
	local tr = core:FindFirstChild("Trail") :: Trail?
	if tr then
		tr.Color = ColorSequence.new(col)
	end
end

function BallPredictionController.Render(dt: number)
	local b = Ctx.Ball
	renderOffset *= math.exp(-12 * dt)
	local pos = b.Position + renderOffset
	Ctx.BallRenderPos = pos
	local w = b.AngVel
	if w.Magnitude > 1e-3 then
		visualRot = CFrame.fromAxisAngle(w.Unit, w.Magnitude * dt) * visualRot
	end
	local hidden = Ctx.Phase == "Goal" or Ctx.Phase == "Replay"
	ballModel:PivotTo(CFrame.new(pos) * visualRot)
	for _, d in ballModel:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = if hidden then 1 else 0
		end
	end
	local trail = core:FindFirstChild("Trail") :: Trail?
	if trail then
		local speed = b.Velocity.Magnitude
		trail.Enabled = speed > 60 and not hidden
		trail.WidthScale = NumberSequence.new(math.clamp(speed / 180, 0.4, 1.6), 0)
		trail.Lifetime = math.clamp(speed / 600, 0.15, 0.55)
	end
	-- seams / emissive drift toward the last toucher's colour and glow harder on big shots
	local speedNow = b.Velocity.Magnitude
	seamColor = seamColor:Lerp(seamTarget, 1 - math.exp(-5 * dt))
	local hot = math.clamp((speedNow - SHOT_SPEED) / 150, 0, 1)
	local h, sat, v = seamColor:ToHSV()
	local seamLit = Color3.fromHSV(h, sat, math.clamp(v * (0.85 + 0.25 * hot), 0, 0.92))
	for _, sp in seams do
		sp.Color = seamLit
	end
	if ballSA then
		ballSA.EmissiveTint = seamColor
		ballSA.EmissiveStrength = 0.6 + hot * 4
	end
	-- crisp projection ring under the ball: grows and fades with height
	do
		local hh = math.max(0, pos.Y - R)
		local fade = math.clamp(hh / 90, 0, 1)
		local d = R * 2 + 1 + hh * 0.06
		projRing.Size = Vector3.new(d, 0.05, d)
		projRing.CFrame = CFrame.new(pos.X, 0.09, pos.Z)
		projStroke.Transparency = if hidden then 1 else 0.15 + fade * 0.6
		projStroke.Color = seamColor:Lerp(Color3.fromRGB(230, 238, 250), 0.6)
	end
	-- ground indicator: size grows with height, outer ring when high
	local h = math.max(0, pos.Y - R)
	local size = math.clamp(R * 2 * (1 - h / 160), 3, R * 2)
	indicator.Size = Vector3.new(0.08, size, size)
	indicator.CFrame = CFrame.new(pos.X, 0.06, pos.Z) * CFrame.Angles(0, 0, math.pi / 2)
	indicator.Transparency = if hidden then 1 else 0.82 + math.clamp(h / 200, 0, 0.15)
	local ringSize = R * 2 + 2 + h * 0.08
	indicatorRing.Size = Vector3.new(0.05, ringSize, ringSize)
	indicatorRing.CFrame = CFrame.new(pos.X, 0.04, pos.Z) * CFrame.Angles(0, 0, math.pi / 2)
	indicatorRing.Transparency = if hidden or h < 12 then 1 else 0.82
end

function BallPredictionController.Model(): Model
	return ballModel
end

return BallPredictionController
