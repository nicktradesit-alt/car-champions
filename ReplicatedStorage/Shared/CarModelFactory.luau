--!strict
-- CarModelFactory: builds the original low-poly car bodies (chamfered silhouettes + LED accents)
-- around a hitbox class. Visual only: the anchored Root is moved by script, every other part is
-- welded to it. Used in matches, the garage turntable and the menu showcase.

local HitboxConfig = require(script.Parent.HitboxConfig)
local CarVisualBinder = require(script.Parent.CarVisualBinder)

export type BodyStyle = {
	CabinLength: number, -- fraction of length
	CabinHeight: number, -- studs above chassis
	CabinOffset: number, -- fraction toward the rear
	NoseDrop: number, -- wedge height at the nose
	Spoiler: boolean,
	Fins: boolean,
	WheelScale: number,
	Primary: Color3,
}

local STYLES: { [string]: BodyStyle } = {
	["Strider"] = { CabinLength = 0.42, CabinHeight = 1.0, CabinOffset = 0.08, NoseDrop = 0.55, Spoiler = true, Fins = false, WheelScale = 1.0, Primary = Color3.fromRGB(235, 235, 240) },
	["Vortex GT"] = { CabinLength = 0.36, CabinHeight = 0.75, CabinOffset = 0.12, NoseDrop = 0.7, Spoiler = true, Fins = true, WheelScale = 0.95, Primary = Color3.fromRGB(30, 30, 36) },
	["Bulldozer X"] = { CabinLength = 0.6, CabinHeight = 1.2, CabinOffset = 0.15, NoseDrop = 0.25, Spoiler = false, Fins = false, WheelScale = 1.15, Primary = Color3.fromRGB(90, 96, 80) },
	["Flatline"] = { CabinLength = 0.3, CabinHeight = 0.55, CabinOffset = 0.05, NoseDrop = 0.8, Spoiler = false, Fins = true, WheelScale = 0.9, Primary = Color3.fromRGB(200, 30, 60) },
	["Aetherion"] = { CabinLength = 0.34, CabinHeight = 0.7, CabinOffset = 0.0, NoseDrop = 0.75, Spoiler = true, Fins = true, WheelScale = 0.92, Primary = Color3.fromRGB(240, 240, 255) },
	["Pulse R"] = { CabinLength = 0.4, CabinHeight = 0.9, CabinOffset = 0.1, NoseDrop = 0.5, Spoiler = true, Fins = false, WheelScale = 1.0, Primary = Color3.fromRGB(250, 200, 40) },
	["Apex Drift"] = { CabinLength = 0.44, CabinHeight = 0.95, CabinOffset = 0.1, NoseDrop = 0.45, Spoiler = true, Fins = true, WheelScale = 1.05, Primary = Color3.fromRGB(40, 120, 220) },
	["Nebula One"] = { CabinLength = 0.32, CabinHeight = 0.65, CabinOffset = 0.0, NoseDrop = 0.8, Spoiler = false, Fins = true, WheelScale = 0.9, Primary = Color3.fromRGB(120, 60, 220) },
}

local CarModelFactory = {}
CarModelFactory.Styles = STYLES

local function weldPart(root: BasePart, p: BasePart)
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	local w = Instance.new("WeldConstraint")
	w.Part0 = root
	w.Part1 = p
	w.Parent = p
end

local function mk(model: Model, root: BasePart, name: string, class: string, size: Vector3, localCF: CFrame, color: Color3, material: Enum.Material): BasePart
	local p = Instance.new(class) :: BasePart
	p.Name = name
	p.Size = size
	p.CFrame = root.CFrame * localCF
	p.Color = color
	p.Material = material
	p.CastShadow = false
	if p:IsA("Part") then
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
	end
	p.Parent = model
	weldPart(root, p)
	return p
end

-- Generated 3D bodies live in ReplicatedStorage.CarMeshes.<BodyName> (normalized: pivot at the
-- bottom centre, nose toward -Z, wheels named Wheel_FL/FR/RL/RR). Falls back to the part build.
local RIDE_HEIGHT = 0.55
local SPIN_NAMES = { "Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR" }

local function meshTemplate(bodyName: string): Model?
	local folder = game:GetService("ReplicatedStorage"):FindFirstChild("CarMeshes")
	local t = folder and folder:FindFirstChild(bodyName)
	if t and t:IsA("Model") then
		return t
	end
	return nil
end

local function addFx(root: BasePart, hb: HitboxConfig.Hitbox)
	local off = hb.Offset
	local W, Hh, L = hb.Size.X, hb.Size.Y, hb.Size.Z
	local chassisY = off.Y - Hh / 2 + Hh * 0.55 / 2 + 0.25
	local function att(name: string, p: Vector3)
		local a = Instance.new("Attachment")
		a.Name = name
		a.Position = p
		a.Parent = root
	end
	att("Exhaust", Vector3.new(off.X, chassisY, off.Z + L / 2 + 0.2))
	att("ExhaustTop", Vector3.new(off.X, chassisY + 0.5, off.Z + L / 2 + 0.2))
	att("ExhaustBottom", Vector3.new(off.X, chassisY - 0.5, off.Z + L / 2 + 0.2))
	att("WingL0", Vector3.new(-W / 2, chassisY + 0.2, off.Z + L * 0.3))
	att("WingL1", Vector3.new(-W / 2, chassisY - 0.2, off.Z + L * 0.3))
	att("WingR0", Vector3.new(W / 2, chassisY + 0.2, off.Z + L * 0.3))
	att("WingR1", Vector3.new(W / 2, chassisY - 0.2, off.Z + L * 0.3))
	att("Above", Vector3.new(0, Hh + 3, 0))
	for _, side in { { "L", -1 }, { "R", 1 } } do
		att("Exhaust" .. side[1], Vector3.new(off.X + side[2] * W * 0.2, chassisY, off.Z + L / 2 + 0.3))
		att("ConeEnd" .. side[1], Vector3.new(off.X + side[2] * W * 0.2, chassisY, off.Z + L / 2 + 3.6))
	end
end

-- opts.Team colours the LED accents; opts.Primary/Accent override paint.
function CarModelFactory.Build(bodyName: string, hitboxName: string, teamColor: Color3, opts: { Primary: Color3?, Accent: Color3?, Finish: Enum.Material?, Team: string? }?): Model
	local style = STYLES[bodyName] or STYLES.Strider
	local hb = HitboxConfig.Get(hitboxName)
	local size = hb.Size
	local W, Hh, L = size.X, size.Y, size.Z
	local primary = (opts and opts.Primary) or style.Primary
	local accent = (opts and opts.Accent) or teamColor
	local finish = (opts and opts.Finish) or Enum.Material.SmoothPlastic

	local model = Instance.new("Model")
	model.Name = bodyName
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(0.2, 0.2, 0.2)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root
	local template = meshTemplate(bodyName)
	if template then
		addFx(root, hb)
		CarVisualBinder.Bind(model, root, template, hb, (opts and opts.Team) or "Blue", (opts and opts.Accent) or teamColor)
		if opts and opts.Primary then
			CarVisualBinder.SetGaragePaint(model, opts.Primary)
		end
		model:SetAttribute("Hitbox", hb.Name)
		model:SetAttribute("Mesh", true)
		return model
	end

	local off = hb.Offset
	local chassisH = Hh * 0.55
	local chassisY = off.Y - Hh / 2 + chassisH / 2 + 0.25
	-- main chassis (rear 70%)
	local bodyL = L * 0.7
	mk(model, root, "Chassis", "Part", Vector3.new(W * 0.92, chassisH, bodyL), CFrame.new(off.X, chassisY, off.Z + L * 0.15), primary, finish)
	-- nose wedge (front 30%) slopes down toward the front (-Z)
	local noseL = L * 0.3
	local nose = mk(model, root, "Nose", "WedgePart", Vector3.new(W * 0.92, chassisH, noseL), CFrame.new(off.X, chassisY, off.Z - L / 2 + noseL / 2) * CFrame.Angles(0, math.pi, 0), primary, finish)
	nose.Size = Vector3.new(W * 0.92, chassisH * (1 - style.NoseDrop * 0.5), noseL)
	-- side skirts (chamfer look)
	for _, sx in { -1, 1 } do
		mk(model, root, "Skirt", "Part", Vector3.new(0.25, chassisH * 0.5, L * 0.78), CFrame.new(off.X + sx * W * 0.47, chassisY - chassisH * 0.2, off.Z + L * 0.06), accent, Enum.Material.Neon)
	end
	-- cabin
	local cabL = L * style.CabinLength
	local cabZ = off.Z + L * style.CabinOffset
	local cabY = chassisY + chassisH / 2 + style.CabinHeight / 2
	mk(model, root, "Cabin", "Part", Vector3.new(W * 0.66, style.CabinHeight, cabL * 0.6), CFrame.new(off.X, cabY, cabZ + cabL * 0.2), primary, finish)
	mk(model, root, "Windshield", "WedgePart", Vector3.new(W * 0.66, style.CabinHeight, cabL * 0.4), CFrame.new(off.X, cabY, cabZ - cabL * 0.3) * CFrame.Angles(0, math.pi, 0), Color3.fromRGB(20, 30, 45), Enum.Material.Glass)
	mk(model, root, "RoofLED", "Part", Vector3.new(W * 0.5, 0.12, 0.2), CFrame.new(off.X, cabY + style.CabinHeight / 2 + 0.05, cabZ + cabL * 0.1), accent, Enum.Material.Neon)
	-- spoiler
	if style.Spoiler then
		local sz = off.Z + L / 2 - 0.4
		mk(model, root, "Spoiler", "Part", Vector3.new(W * 0.9, 0.15, 0.7), CFrame.new(off.X, chassisY + chassisH / 2 + 0.55, sz), primary, finish)
		for _, sx in { -1, 1 } do
			mk(model, root, "SpoilerPost", "Part", Vector3.new(0.15, 0.5, 0.3), CFrame.new(off.X + sx * W * 0.3, chassisY + chassisH / 2 + 0.28, sz), accent, Enum.Material.Neon)
		end
	end
	if style.Fins then
		for _, sx in { -1, 1 } do
			mk(model, root, "Fin", "WedgePart", Vector3.new(0.18, 0.6, L * 0.25), CFrame.new(off.X + sx * W * 0.4, chassisY + chassisH / 2 + 0.3, off.Z + L * 0.32), accent, Enum.Material.Neon)
		end
	end
	-- head & tail lights
	for _, sx in { -1, 1 } do
		mk(model, root, "HeadLight", "Part", Vector3.new(W * 0.22, 0.18, 0.12), CFrame.new(off.X + sx * W * 0.3, chassisY - chassisH * 0.1, off.Z - L / 2 + 0.06), Color3.fromRGB(230, 245, 255), Enum.Material.Neon)
		mk(model, root, "TailLight", "Part", Vector3.new(W * 0.25, 0.2, 0.12), CFrame.new(off.X + sx * W * 0.3, chassisY + chassisH * 0.15, off.Z + L / 2 - 0.02), Color3.fromRGB(255, 40, 60), Enum.Material.Neon)
	end
	-- wheels (Cylinder axis = X)
	local wr = 0.95 * style.WheelScale
	local wheelY = off.Y - Hh / 2 + wr * 0.55
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local pos = CFrame.new(off.X + sx * (W / 2 - 0.25), wheelY, off.Z + sz * L * 0.33)
			local tire = mk(model, root, "Wheel", "Part", Vector3.new(0.7, wr * 2, wr * 2), pos, Color3.fromRGB(22, 22, 26), Enum.Material.SmoothPlastic)
			;(tire :: Part).Shape = Enum.PartType.Cylinder
			local rim = mk(model, root, "Rim", "Part", Vector3.new(0.72, wr * 1.1, wr * 1.1), pos, accent, Enum.Material.Neon)
			;(rim :: Part).Shape = Enum.PartType.Cylinder
		end
	end
	-- attachments for effects
	local function att(name: string, p: Vector3)
		local a = Instance.new("Attachment")
		a.Name = name
		a.Position = p
		a.Parent = root
	end
	att("Exhaust", Vector3.new(off.X, chassisY, off.Z + L / 2 + 0.2))
	att("ExhaustTop", Vector3.new(off.X, chassisY + 0.5, off.Z + L / 2 + 0.2))
	att("ExhaustBottom", Vector3.new(off.X, chassisY - 0.5, off.Z + L / 2 + 0.2))
	att("WingL0", Vector3.new(-W / 2, chassisY + 0.2, off.Z + L * 0.3))
	att("WingL1", Vector3.new(-W / 2, chassisY - 0.2, off.Z + L * 0.3))
	att("WingR0", Vector3.new(W / 2, chassisY + 0.2, off.Z + L * 0.3))
	att("WingR1", Vector3.new(W / 2, chassisY - 0.2, off.Z + L * 0.3))
	att("Above", Vector3.new(0, Hh + 3, 0))
	model:SetAttribute("Hitbox", hb.Name)
	return model
end
-- Kept for older callers; the binder owns per-frame visuals now.
function CarModelFactory.Animate(model: Model, dt: number, forwardSpeed: number, steer: number)
	CarVisualBinder.Update(model, dt, { Forward = forwardSpeed, Steer = steer, Grounded = true, Boosting = false })
end

return CarModelFactory
