--!strict
-- VFXController: boost flames, supersonic wind ribbons, powerslide smoke, hit sparks,
-- team-coloured goal shockwave, demolition bursts, boost pad orbs + recharge rings,
-- camera punches. Scales down on the Low graphics preset.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage.Shared
local ArenaConfig = require(Shared.ArenaConfig)
local NetRemotes = require(Shared.NetRemotes)
local Ctx = require(script.Parent.ClientContext)
local CameraController = require(script.Parent.CameraController)
local CarRenderController = require(script.Parent.CarRenderController)
local BallPredictionController = require(script.Parent.BallPredictionController)
local CarVisualBinder = require(Shared.CarVisualBinder)
local ArenaField = require(Shared.ArenaField)
local lastScrape: { [number]: number } = {}

-- particle budget per graphics tier
local function rateScale(): number
	return if Ctx.Graphics == "Low" then 0.4 elseif Ctx.Graphics == "Medium" then 0.75 else 1
end

local VFXController = {}

type CarFX = { Flame: ParticleEmitter, Extra: { ParticleEmitter | Beam }, FlameTrail: Trail, WingL: Trail, WingR: Trail, Smoke: ParticleEmitter, WasSupersonic: boolean }
local carFX: { [number]: CarFX } = {}
local fxFolder: Folder

local function teamColor(team: string?): Color3
	return if team == "Orange" then ArenaConfig.TeamColors.Orange else ArenaConfig.TeamColors.Blue
end

local function ensureFX(id: number, model: Model): CarFX?
	local existing = carFX[id]
	if existing and existing.Flame.Parent then
		return existing
	end
	local root = model.PrimaryPart
	if not root then
		return nil
	end
	local entry = Ctx.Roster[id]
	local col = teamColor(if entry then entry.Team else nil)
	local ex = root:FindFirstChild("Exhaust") :: Attachment
	local flame = Instance.new("ParticleEmitter")
	flame.Name = "BoostFlame"
	flame.Texture = "rbxasset://textures/particles/fire_main.dds"
	flame.Color = ColorSequence.new(Color3.fromRGB(235, 205, 160), col)
	flame.LightEmission = 0.6
	flame.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.3), NumberSequenceKeypoint.new(1, 0.1) })
	flame.Transparency = NumberSequence.new(0.1, 1)
	flame.Lifetime = NumberRange.new(0.12, 0.2)
	flame.Rate = 120
	flame.Speed = NumberRange.new(18, 24)
	flame.EmissionDirection = Enum.NormalId.Back
	flame.SpreadAngle = Vector2.new(8, 8)
	flame.Enabled = false
	flame.Parent = ex
	-- dual nozzles: twin flames plus glowing boost cones (beams that taper behind the car)
	local extra: { ParticleEmitter | Beam } = {}
	for _, side in { "L", "R" } do
		local nz = root:FindFirstChild("Exhaust" .. side) :: Attachment?
		local ce = root:FindFirstChild("ConeEnd" .. side) :: Attachment?
		if nz and ce then
			local f2 = flame:Clone()
			f2.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0.05) })
			f2.Rate = 90
			f2.Parent = nz
			table.insert(extra, f2)
			local cone = Instance.new("Beam")
			cone.Name = "BoostCone"
			cone.Attachment0 = nz
			cone.Attachment1 = ce
			cone.Width0 = 1.3
			cone.Width1 = 0.05
			cone.FaceCamera = true
			cone.LightEmission = 1
			cone.LightInfluence = 0
			cone.Color = ColorSequence.new(Color3.fromRGB(255, 235, 200), col)
			cone.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0.95) })
			cone.LightEmission = 0.7
			cone.Enabled = false
			cone.Parent = root
			table.insert(extra, cone)
		end
	end
	if #extra > 0 then
		flame.Rate = 40
	end
	local t0 = root:FindFirstChild("ExhaustTop") :: Attachment
	local t1 = root:FindFirstChild("ExhaustBottom") :: Attachment
	local ft = Instance.new("Trail")
	ft.Attachment0 = t0
	ft.Attachment1 = t1
	ft.Lifetime = 0.18
	ft.LightEmission = 1
	ft.Color = ColorSequence.new(col)
	ft.Transparency = NumberSequence.new(0.8, 1)
	ft.LightEmission = 0.5
	ft.WidthScale = NumberSequence.new(1, 0.2)
	ft.Enabled = false
	ft.Parent = root
	local function wing(a: string, b: string): Trail
		local tr = Instance.new("Trail")
		tr.Attachment0 = root:FindFirstChild(a) :: Attachment
		tr.Attachment1 = root:FindFirstChild(b) :: Attachment
		tr.Lifetime = 0.3
		tr.LightEmission = 1
		tr.Color = ColorSequence.new(Color3.fromRGB(230, 245, 255))
		tr.Transparency = NumberSequence.new(0.45, 1)
		tr.Enabled = false
		tr.Parent = root
		return tr
	end
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "Smoke"
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.Color = ColorSequence.new(Color3.fromRGB(200, 200, 210))
	smoke.Size = NumberSequence.new(1.5, 4)
	smoke.Transparency = NumberSequence.new(0.6, 1)
	smoke.Lifetime = NumberRange.new(0.5, 0.9)
	smoke.Rate = 40
	smoke.Speed = NumberRange.new(2, 4)
	smoke.Enabled = false
	smoke.Parent = ex
	local fx = { Flame = flame, Extra = extra, FlameTrail = ft, WingL = wing("WingL0", "WingL1"), WingR = wing("WingR0", "WingR1"), Smoke = smoke, WasSupersonic = false }
	carFX[id] = fx
	return fx
end

local function burst(pos: Vector3, color: Color3, size: number, duration: number)
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.one * 2
	p.Position = pos
	p.Transparency = 0.1
	p.Parent = fxFolder
	TweenService:Create(p, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.one * size, Transparency = 1 }):Play()
	Debris:AddItem(p, duration + 0.1)
end

local function sparks(pos: Vector3, color: Color3, count: number, speed: number)
	local a = Instance.new("Part")
	a.Anchored = true
	a.Transparency = 1
	a.CanCollide = false
	a.CanQuery = false
	a.CanTouch = false
	a.Size = Vector3.one
	a.Position = pos
	a.Parent = fxFolder
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(color)
	e.LightEmission = 1
	e.Size = NumberSequence.new(0.6, 0)
	e.Lifetime = NumberRange.new(0.25, 0.6)
	e.Speed = NumberRange.new(speed * 0.5, speed)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rate = 0
	e.Parent = a
	e:Emit(if Ctx.Graphics == "Low" then math.floor(count / 3) else count)
	Debris:AddItem(a, 1)
end

local function goalExplosion(pos: Vector3, team: string)
	local col = teamColor(team)
	burst(pos, col, 90, 1.1)
	burst(pos, Color3.fromRGB(225, 230, 240), 40, 0.5)
	sparks(pos, col, if Ctx.Graphics == "High" then 120 else 60, 80)
	-- layered ground shockwave rings
	for i, delay in { 0, 0.12, 0.26 } do
		task.delay(delay, function()
			local ring = Instance.new("Part")
			ring.Shape = Enum.PartType.Cylinder
			ring.Anchored = true
			ring.CanCollide = false
			ring.CanQuery = false
			ring.CanTouch = false
			ring.CastShadow = false
			ring.Material = Enum.Material.Neon
			ring.Color = col
			ring.Transparency = 0.2 + i * 0.15
			ring.Size = Vector3.new(0.3, 6, 6)
			ring.CFrame = CFrame.new(pos.X, 0.4, pos.Z) * CFrame.Angles(0, 0, math.pi / 2)
			ring.Parent = fxFolder
			local target = 160 - i * 30
			TweenService:Create(ring, TweenInfo.new(1.1, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = Vector3.new(0.05, target, target), Transparency = 1 }):Play()
			Debris:AddItem(ring, 1.2)
		end)
	end
	-- fireworks over the goal (Medium/High)
	if Ctx.Graphics ~= "Low" then
		local count = if Ctx.Graphics == "High" then 6 else 3
		for k = 1, count do
			task.delay(0.15 * k, function()
				local fp = pos + Vector3.new(math.random(-60, 60), math.random(45, 95), (if pos.Z > 0 then 1 else -1) * math.random(0, 30))
				local fc = col:Lerp(Color3.fromRGB(240, 235, 220), math.random() * 0.5)
				burst(fp, fc, 16, 0.5)
				sparks(fp, fc, 40, 45)
			end)
		end
	end
	-- light flash
	local a = Instance.new("Part")
	a.Anchored = true
	a.Transparency = 1
	a.CanCollide = false
	a.CanQuery = false
	a.Size = Vector3.one
	a.Position = pos
	a.Parent = fxFolder
	local light = Instance.new("PointLight")
	light.Color = col
	light.Range = 60
	light.Brightness = 8
	light.Parent = a
	TweenService:Create(light, TweenInfo.new(1.2), { Brightness = 0 }):Play()
	Debris:AddItem(a, 1.3)
	-- screen shake scaled by distance to the goal
	local s = Ctx.LocalCar
	local dist = if s then (s.CFrame.Position - pos).Magnitude else 200
	CameraController.Punch(math.clamp(1.2 - dist / 400, 0.2, 1.2))
end

local padRings: { [Model]: Part } = {}
local function animatePads(t: number)
	local arena = workspace:FindFirstChild("Arena")
	local pads = arena and arena:FindFirstChild("BoostPads")
	if not pads then
		return
	end
	for _, pad in pads:GetChildren() do
		if pad:IsA("Model") then
			local orb = pad:FindFirstChild("Orb") :: BasePart?
			local base = pad:FindFirstChild("Base") :: BasePart?
			if orb and base then
				local ready = pad:GetAttribute("Ready") == true
				local big = pad:GetAttribute("Big") == true
				local y = (if big then 4.4 else 2.1) + math.sin(t * 3 + base.Position.X) * 0.35
				orb.CFrame = CFrame.new(base.Position.X, y, base.Position.Z) * CFrame.Angles(0, t * 2, 0)
				orb.LocalTransparencyModifier = if ready then 0 else 1
				base.Color = if ready then Color3.fromRGB(255, 200, 50) else Color3.fromRGB(90, 120, 60)
				for _, g in orb:GetChildren() do
					if g:IsA("SurfaceGui") then
						g.Enabled = ready
					end
				end
				-- radial recharge ring
				local ring = padRings[pad]
				if not ring then
					ring = Instance.new("Part")
					ring.Shape = Enum.PartType.Cylinder
					ring.Material = Enum.Material.Neon
					ring.Color = Color3.fromRGB(255, 200, 80)
					ring.Anchored = true
					ring.CanCollide = false
					ring.CanQuery = false
					ring.CanTouch = false
					ring.CastShadow = false
					ring.Transparency = 0.5
					ring.Parent = fxFolder
					padRings[pad] = ring
				end
				if ready then
					ring.Transparency = 1
				else
					local readyAt = (pad:GetAttribute("ReadyAt") :: number?) or 0
					local total = if big then ArenaConfig.BigPad.Respawn else ArenaConfig.SmallPad.Respawn
					local frac = 1 - math.clamp((readyAt - workspace:GetServerTimeNow()) / total, 0, 1)
					local d = base.Size.Y * frac
					ring.Size = Vector3.new(0.35, math.max(d, 0.2), math.max(d, 0.2))
					ring.CFrame = base.CFrame + Vector3.new(0, 0.05, 0)
					ring.Transparency = 0.45
				end
			end
		end
	end
end

function VFXController.Init()
	fxFolder = Instance.new("Folder")
	fxFolder.Name = "VFX"
	fxFolder.Parent = workspace
	local ge = NetRemotes.Get("GameEvent") :: RemoteEvent
	ge.OnClientEvent:Connect(function(kind: string, data: any)
		if kind == "Goal" then
			goalExplosion(data.Position, data.Team)
		elseif kind == "Demo" then
			local col = teamColor(data.Team)
			burst(data.Position, col, 22, 0.6)
			sparks(data.Position, Color3.fromRGB(255, 200, 120), 60, 50)
			if data.Victim == Ctx.MyCarId or data.Attacker == Ctx.MyCarId then
				CameraController.Punch(0.8)
			end
		elseif kind == "BallHit" then
			local entry = Ctx.Roster[data.Car]
			BallPredictionController.SetTouchTeam(if entry then entry.Team else "")
			if data.Strength > 40 then
				sparks(data.Point, Color3.fromRGB(255, 255, 255), math.floor(data.Strength / 4), data.Strength * 0.3)
			end
			if data.Car == Ctx.MyCarId then
				CameraController.Punch(math.clamp(data.Strength / 250, 0, 0.5))
			end
		elseif kind == "BallBounce" then
			if data.Post then
				sparks(data.Point, Color3.fromRGB(255, 240, 200), 30, 30)
			end
		elseif kind == "Bump" then
			sparks(data.Point, Color3.fromRGB(255, 210, 140), 25, 25)
		elseif kind == "Pulse" then
			-- soft bubble + floor ring that sweeps out to the push radius
			local col = teamColor(data.Team):Lerp(Color3.fromRGB(190, 150, 255), 0.5)
			local r = (data.Radius or 30) * 2
			local bubble = Instance.new("Part")
			bubble.Shape = Enum.PartType.Ball
			bubble.Anchored = true
			bubble.CanCollide = false
			bubble.CanQuery = false
			bubble.CanTouch = false
			bubble.CastShadow = false
			bubble.Material = Enum.Material.ForceField
			bubble.Color = col
			bubble.Size = Vector3.one * 4
			bubble.Position = data.Position
			bubble.Transparency = 0
			bubble.Parent = fxFolder
			TweenService:Create(bubble, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.one * r, Transparency = 1 }):Play()
			Debris:AddItem(bubble, 0.5)
			local ring = Instance.new("Part")
			ring.Shape = Enum.PartType.Cylinder
			ring.Anchored = true
			ring.CanCollide = false
			ring.CanQuery = false
			ring.CanTouch = false
			ring.CastShadow = false
			ring.Material = Enum.Material.Neon
			ring.Color = col
			ring.Transparency = 0.35
			ring.Size = Vector3.new(0.2, 4, 4)
			ring.CFrame = CFrame.new(data.Position.X, 0.3, data.Position.Z) * CFrame.Angles(0, 0, math.pi / 2)
			ring.Parent = fxFolder
			TweenService:Create(ring, TweenInfo.new(0.5, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = Vector3.new(0.05, r, r), Transparency = 1 }):Play()
			Debris:AddItem(ring, 0.6)
			sparks(data.Position, col, 30, 40)
			if data.Car == Ctx.MyCarId then
				CameraController.Punch(0.4)
			end
		elseif kind == "Pad" then
			local m = CarRenderController.Model(data.Car)
			if m and m.PrimaryPart and data.Big then
				burst(m.PrimaryPart.Position, Color3.fromRGB(255, 200, 80), 10, 0.3)
			end
		end
	end)
	BallPredictionController.OnLocalHit(function(info)
		BallPredictionController.SetTouchTeam(Ctx.MyTeam)
		if info.Strength > 40 then
			sparks(info.Point, Color3.fromRGB(255, 255, 255), math.floor(info.Strength / 4), info.Strength * 0.3)
		end
		CameraController.Punch(math.clamp(info.Strength / 250, 0, 0.5))
	end)
end

function VFXController.Render(_dt: number)
	for id, st in Ctx.RemoteRender do
		local model = CarRenderController.Model(id)
		if model then
			local fx = ensureFX(id, model)
			if fx then
				local alive = not st.Demolished
				-- boost flames scale smoothly with the binder's boost level
				local bind = CarVisualBinder.Get(model)
				local level = if not alive then 0 elseif bind then bind.BoostLevel elseif st.Boosting then 1 else 0
				local on = level > 0.03
				local rs = rateScale()
				fx.Flame.Enabled = on
				fx.Flame.Rate = 40 * level * rs
				for _, e in fx.Extra do
					e.Enabled = on
					if e:IsA("ParticleEmitter") then
						e.Rate = 90 * level * rs
					else
						local beam = e :: Beam
						beam.Width0 = 0.3 + 1.0 * level
						beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1 - 0.7 * level), NumberSequenceKeypoint.new(1, 1) })
					end
				end
				-- wall / post scrapes: body skimming the arena surface at speed throws sparks
				local root = model.PrimaryPart
				if root and alive and Ctx.Graphics ~= "Low" then
					local entry = Ctx.Roster[id]
					local hb = if entry then require(Shared.HitboxConfig).Get(entry.Hitbox) else nil
					if hb then
						local cf = st.CFrame
						local best, bestP = math.huge, cf.Position
						for _, c in { Vector3.new(1, 0, -1), Vector3.new(-1, 0, -1), Vector3.new(1, 0, 1), Vector3.new(-1, 0, 1), Vector3.new(0, 1, 0) } do
							local p = cf * (hb.Offset + hb.Size / 2 * c)
							local d = ArenaField.Distance(p)
							if d < best then
								best, bestP = d, p
							end
						end
						local n = ArenaField.Normal(bestP)
						local tangential = st.Velocity - n * st.Velocity:Dot(n)
						local now = os.clock()
						if best < 0.35 and n.Y < 0.7 and tangential.Magnitude > 45 and now - (lastScrape[id] or 0) > 0.07 then
							lastScrape[id] = now
							sparks(bestP - n * best, Color3.fromRGB(255, 200, 120), 6, 22)
						end
					end
				end
				fx.FlameTrail.Enabled = st.Boosting and alive and Ctx.Graphics ~= "Low"
				fx.WingL.Enabled = st.Supersonic and alive
				fx.WingR.Enabled = st.Supersonic and alive
				local sliding = false
				if id == Ctx.MyCarId and Ctx.LocalCar then
					sliding = Ctx.LocalCar.Sliding and Ctx.LocalCar.Grounded and Ctx.LocalCar.Velocity.Magnitude > 20
				end
				fx.Smoke.Enabled = sliding and Ctx.Graphics ~= "Low"
				if st.Supersonic and not fx.WasSupersonic and alive then
					local root = model.PrimaryPart
					if root then
						burst(root.Position - root.CFrame.LookVector * 4, Color3.fromRGB(220, 240, 255), 9, 0.3)
					end
				end
				fx.WasSupersonic = st.Supersonic
			end
		end
	end
	animatePads(os.clock())
end

return VFXController
