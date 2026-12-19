--!strict
-- CarVisualBinder: maps an imported car MeshPart rig onto the invisible physics hitbox and drives
-- its look every frame. Visual only; it never touches physics.
--
-- Expected rig (ReplicatedStorage.CarMeshes.<BodyName>, a Model, nose toward -Z):
--   Body            MeshPart, SurfaceAppearance with a TintMask (paint) and optional EmissiveMask
--   Wheel_FL/FR/RL/RR  MeshParts (spin on their local X axis)
--   Exhaust_L/R     Parts or Attachments marking the nozzles (optional)
--   Glass           MeshPart (optional)
-- Anything else is welded as static trim. Older generated rigs ("Shell" + wheels) still work.

local HitboxConfig = require(script.Parent.HitboxConfig)

local CarVisualBinder = {}

local RIDE_HEIGHT = 0.55
local WHEELS = { "Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR" }

CarVisualBinder.TeamPaint = {
	Blue = Color3.fromRGB(46, 112, 205),
	Orange = Color3.fromRGB(222, 112, 42),
}

export type Binding = {
	Model: Model,
	Root: BasePart,
	Body: Model,
	Motors: { { Motor: Motor6D, Front: boolean, Rest: CFrame } },
	Paint: { SurfaceAppearance },
	Emissive: { SurfaceAppearance },
	BrakeParts: { BasePart },
	Spin: number,
	Steer: number,
	PrevFwd: number,
	Rear: number, -- smoothed rear-light level 0..1
	BoostLevel: number, -- smoothed 0..1, read by VFX for flame scale
}

local bindings: { [Model]: Binding } = {}

local function prep(p: BasePart)
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
end

local function weld(root: BasePart, p: BasePart)
	prep(p)
	local w = Instance.new("WeldConstraint")
	w.Part0 = root
	w.Part1 = p
	w.Parent = p
end

local function fit(body: Model, root: BasePart, hb: HitboxConfig.Hitbox)
	local _, sz = body:GetBoundingBox()
	local scale = math.min(hb.Size.Z * 1.2 / sz.Z, hb.Size.X * 1.22 / sz.X)
	body:ScaleTo(body:GetScale() * scale)
	local maxH = hb.Size.Y * 1.75 + RIDE_HEIGHT
	local h = sz.Y * scale
	if h > maxH then
		-- squash very tall bodies so touches look honest
		local k = maxH / h
		local pivotY = body:GetPivot().Position.Y
		for _, d in body:GetDescendants() do
			if d:IsA("BasePart") then
				local p = d.Position
				d.Size = Vector3.new(d.Size.X, d.Size.Y * k, d.Size.Z)
				d.CFrame = d.CFrame.Rotation + Vector3.new(p.X, pivotY + (p.Y - pivotY) * k, p.Z)
			end
		end
	end
	local groundY = -(hb.Size.Y / 2 + RIDE_HEIGHT)
	body:PivotTo(root.CFrame * CFrame.new(hb.Offset.X, groundY + 0.04, hb.Offset.Z))
	return groundY
end

-- Moves/creates the root attachments the VFX use so flames sit on the rig's real nozzles.
local function bindExhausts(body: Model, root: BasePart)
	for _, side in { "L", "R" } do
		local marker = body:FindFirstChild("Exhaust_" .. side, true)
		local world: Vector3? = nil
		if marker and marker:IsA("BasePart") then
			world = marker.Position
			marker.Transparency = 1
		elseif marker and marker:IsA("Attachment") then
			world = marker.WorldPosition
		end
		if world then
			local nz = root:FindFirstChild("Exhaust" .. side) :: Attachment?
			local ce = root:FindFirstChild("ConeEnd" .. side) :: Attachment?
			local lp = root.CFrame:PointToObjectSpace(world)
			if nz then
				nz.Position = lp
			end
			if ce then
				ce.Position = lp + Vector3.new(0, 0, 3.3)
			end
		end
	end
end

function CarVisualBinder.Bind(model: Model, root: BasePart, template: Model, hb: HitboxConfig.Hitbox, team: string, teamAccent: Color3): Binding
	local body = template:Clone()
	body.Name = "Body"
	local groundY = fit(body, root, hb)
	local b: Binding = {
		Model = model,
		Root = root,
		Body = body,
		Motors = {},
		Paint = {},
		Emissive = {},
		BrakeParts = {},
		Spin = 0,
		Steer = 0,
		PrevFwd = 0,
		Rear = 0,
		BoostLevel = 0,
	}
	for _, d in body:GetDescendants() do
		if d:IsA("BasePart") then
			d.CastShadow = true
			if table.find(WHEELS, d.Name) then
				prep(d)
				local m = Instance.new("Motor6D")
				m.Name = "Spin"
				m.Part0 = root
				m.Part1 = d
				-- pivot at the wheel centre with car-aligned axes, so the wheel always spins around the
				-- car's left-right axis whatever way the mesh part itself is oriented
				local rest = root.CFrame:ToObjectSpace(d.CFrame)
				m.C0 = CFrame.new(rest.Position)
				m.C1 = rest.Rotation:Inverse()
				m.Parent = d
				table.insert(b.Motors, { Motor = m, Front = string.sub(d.Name, 7, 7) == "F", Rest = rest.Rotation })
			else
				weld(root, d)
			end
		elseif d:IsA("SurfaceAppearance") then
			table.insert(b.Paint, d)
			table.insert(b.Emissive, d)
		end
	end
	body.Parent = model
	-- fallback brake lights only when the rig has no emissive SurfaceAppearance
	if #b.Emissive == 0 then
		local bcf, bs = body:GetBoundingBox()
		local lp = root.CFrame:ToObjectSpace(bcf).Position
		for _, sx in { -1, 1 } do
			local bl = Instance.new("Part")
			bl.Name = "BrakeLight"
			bl.Size = Vector3.new(bs.X * 0.18, 0.22, 0.12)
			bl.CFrame = root.CFrame * CFrame.new(lp.X + sx * bs.X * 0.3, groundY + bs.Y * 0.42, lp.Z + bs.Z / 2 - 0.2)
			bl.Color = Color3.fromRGB(190, 30, 45)
			bl.Material = Enum.Material.Neon
			bl.Transparency = 0.6
			bl.CastShadow = false
			bl.Parent = model
			weld(root, bl)
			table.insert(b.BrakeParts, bl)
		end
	end
	-- headlights: shadowless spots at the nose
	do
		local bcf, bs = body:GetBoundingBox()
		local lp = root.CFrame:ToObjectSpace(bcf).Position
		for _, sx in { -1, 1 } do
			local hl = Instance.new("Part")
			hl.Name = "HeadLight"
			hl.Size = Vector3.new(0.4, 0.2, 0.1)
			hl.CFrame = root.CFrame * CFrame.new(lp.X + sx * bs.X * 0.3, groundY + bs.Y * 0.38, lp.Z - bs.Z / 2 + 0.25)
			hl.Transparency = 1
			hl.CastShadow = false
			hl.Parent = model
			weld(root, hl)
			local sp = Instance.new("SpotLight")
			sp.Face = Enum.NormalId.Front
			sp.Range = 34
			sp.Angle = 55
			sp.Brightness = 1.4
			sp.Color = Color3.fromRGB(225, 235, 255)
			sp.Shadows = false
			sp:SetAttribute("Secondary", true)
			sp.Parent = hl
		end
		-- team underglow
		local glow = Instance.new("Part")
		glow.Name = "Underglow"
		glow.Size = Vector3.new(bs.X * 0.7, 0.08, bs.Z * 0.75)
		glow.CFrame = root.CFrame * CFrame.new(lp.X, groundY + 0.25, lp.Z)
		glow.Color = teamAccent
		glow.Material = Enum.Material.Neon
		glow.Transparency = 0.3
		glow.CastShadow = false
		glow.Parent = model
		weld(root, glow)
		local light = Instance.new("PointLight")
		light.Color = teamAccent
		light.Brightness = 1.4
		light.Range = 9
		light.Shadows = false
		light.Parent = glow
	end
	bindExhausts(body, root)
	bindings[model] = b
	CarVisualBinder.SetPaint(model, CarVisualBinder.TeamPaint[team] or CarVisualBinder.TeamPaint.Blue)
	model.Destroying:Connect(function()
		bindings[model] = nil
	end)
	return b
end

function CarVisualBinder.Get(model: Model): Binding?
	return bindings[model]
end

-- Primary paint through the TintMask (team colour by default, garage colour when chosen).
function CarVisualBinder.SetPaint(model: Model, color: Color3)
	local b = bindings[model]
	if not b then
		return
	end
	for _, sa in b.Paint do
		sa.Color = color
	end
end

-- Garage paint. Rigs with a TintMask SurfaceAppearance tint through it; generated rigs without one
-- ("Shell" / "Body" MeshParts with a baked texture) get a clean solid gloss paint on the body
-- piece instead, leaving wheels and glass textured.
function CarVisualBinder.SetGaragePaint(model: Model, color: Color3)
	local b = bindings[model]
	if not b then
		return
	end
	if #b.Paint > 0 then
		CarVisualBinder.SetPaint(model, color)
		return
	end
	for _, d in b.Body:GetDescendants() do
		if d:IsA("MeshPart") and (d.Name == "Shell" or d.Name == "Body") then
			d.TextureID = ""
			d.Color = color
			d.Material = Enum.Material.SmoothPlastic
			d.Reflectance = 0.08
		end
	end
end

export type FrameState = {
	Forward: number, -- ground speed along the nose (studs/s)
	Steer: number, -- -1..1, +1 = right
	Grounded: boolean,
	Boosting: boolean,
}

local REAR_IDLE = Color3.fromRGB(150, 20, 30)
local REAR_BRAKE = Color3.fromRGB(255, 50, 60)
local REAR_BOOST = Color3.fromRGB(255, 150, 80)

function CarVisualBinder.Update(model: Model, dt: number, s: FrameState)
	local b = bindings[model]
	if not b or dt <= 0 then
		return
	end
	-- wheels: spin from ground speed (slow coast in the air), smooth steer
	local fwd = if s.Grounded then s.Forward else s.Forward * 0.3
	b.Spin = (b.Spin + fwd * dt / 1.1) % (math.pi * 2)
	local targetSteer = if s.Grounded then math.clamp(s.Steer, -1, 1) else 0
	b.Steer += (targetSteer - b.Steer) * (1 - math.exp(-12 * dt))
	for _, w in b.Motors do
		local st = if w.Front then -b.Steer * 0.45 else 0
		w.Motor.C1 = (CFrame.Angles(0, st, 0) * CFrame.Angles(-b.Spin, 0, 0) * w.Rest):Inverse()
	end
	-- rear lights: braking = hard deceleration or reversing; boost = warm pulse
	local decel = (math.abs(b.PrevFwd) - math.abs(s.Forward)) / dt
	b.PrevFwd = s.Forward
	local braking = s.Grounded and (decel > 45 or (math.abs(s.Forward) < 2))
	local target = if braking then 1 elseif s.Boosting then 0.75 else 0.15
	b.Rear += (target - b.Rear) * (1 - math.exp(-14 * dt))
	b.BoostLevel += ((if s.Boosting then 1 else 0) - b.BoostLevel) * (1 - math.exp(-(if s.Boosting then 18 else 8) * dt))
	if #b.Emissive > 0 then
		local tint = if braking then REAR_BRAKE elseif s.Boosting then REAR_BOOST else REAR_IDLE
		local pulse = if s.Boosting then 0.15 * math.sin(os.clock() * 18) else 0
		for _, sa in b.Emissive do
			sa.EmissiveStrength = 0.4 + (b.Rear + pulse) * 6
			sa.EmissiveTint = tint
		end
	else
		for _, p in b.BrakeParts do
			p.Transparency = 0.65 - b.Rear * 0.65
			p.Color = if s.Boosting and not braking then REAR_BOOST else REAR_BRAKE
		end
	end
end

return CarVisualBinder
