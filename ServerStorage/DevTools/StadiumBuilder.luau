--!strict
-- StadiumBuilder (dev tool, run once in Edit): visual-only stadium outside the collision shell.
-- Tiered stands with crowd blocks, ribbed canopy arches, corner pylons, floodlight rigs and
-- jumbotrons. Nothing here collides or is queried; gameplay uses the analytic ArenaField.

local StadiumBuilder = {}

local HW, HL, H = 256, 320, 128

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material, transp: number?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat
	p.Transparency = transp or 0
	p.Parent = parent
	return p
end

local CROWD = {
	Color3.fromRGB(70, 130, 200), Color3.fromRGB(215, 120, 50), Color3.fromRGB(220, 220, 225),
	Color3.fromRGB(60, 60, 70), Color3.fromRGB(180, 60, 70), Color3.fromRGB(90, 170, 120),
	Color3.fromRGB(230, 190, 70), Color3.fromRGB(120, 80, 170),
}

-- One stand block: `len` long along its local X, rising away from the field along local -Z... we
-- build with a frame CFrame whose LookVector points toward the field.
local function stand(parent: Instance, frame: CFrame, len: number, tiers: number, teamCol: Color3, crowdFolder: Folder, rng: Random)
	local depth, rise = 11, 12
	for t = 0, tiers - 1 do
		local back = 8 + t * depth
		local top = 6 + t * rise
		local tierCF = frame * CFrame.new(0, top / 2, back + depth / 2)
		part(parent, "Tier", Vector3.new(len, top, depth), tierCF, Color3.fromRGB(34, 38, 50), Enum.Material.Concrete)
		-- seat row trim (team colour band) + front lip
		part(parent, "SeatRow", Vector3.new(len, 1.2, 3), frame * CFrame.new(0, top + 0.6, back + 2), teamCol:Lerp(Color3.fromRGB(40, 44, 60), 0.45), Enum.Material.SmoothPlastic)
		part(parent, "Lip", Vector3.new(len, 0.5, 0.5), frame * CFrame.new(0, top + 0.25, back + 0.25), Color3.fromRGB(150, 160, 180), Enum.Material.Metal)
		-- crowd blocks
		local spacing = 8
		local n = math.floor(len / spacing)
		for i = 0, n - 1 do
			if rng:NextNumber() < 0.9 then
				local x = -len / 2 + spacing / 2 + i * spacing + rng:NextNumber(-2, 2)
				local w = rng:NextNumber(4.5, 7)
				local h = rng:NextNumber(3.5, 5)
				local c = CROWD[rng:NextInteger(1, #CROWD)]
				if rng:NextNumber() < 0.35 then
					c = teamCol:Lerp(Color3.new(1, 1, 1), 0.15)
				end
				local p = part(crowdFolder, "Fan", Vector3.new(w, h, 2), frame * CFrame.new(x, top + h / 2, back + 5), c, Enum.Material.SmoothPlastic)
				p:SetAttribute("BaseY", p.Position.Y)
				p:SetAttribute("Phase", rng:NextNumber(0, math.pi * 2))
			end
		end
	end
	-- back wall + roof trim strip
	local backZ = 8 + tiers * depth
	part(parent, "BackWall", Vector3.new(len, 6 + tiers * rise + 14, 2), frame * CFrame.new(0, (6 + tiers * rise + 14) / 2, backZ + 1), Color3.fromRGB(26, 30, 42), Enum.Material.Metal)
	part(parent, "BackGlow", Vector3.new(len, 0.6, 0.6), frame * CFrame.new(0, 6 + tiers * rise + 14, backZ), teamCol:Lerp(Color3.fromRGB(60, 70, 90), 0.35), Enum.Material.Neon)
	-- front barrier with LED strip
	part(parent, "Barrier", Vector3.new(len, 4, 1), frame * CFrame.new(0, 2, 7), Color3.fromRGB(44, 48, 62), Enum.Material.Metal)
	part(parent, "BarrierLED", Vector3.new(len, 0.4, 0.3), frame * CFrame.new(0, 3.6, 6.4), teamCol:Lerp(Color3.fromRGB(60, 70, 90), 0.35), Enum.Material.Neon)
end

local function arch(parent: Instance, z: number, segs: number, glassFolder: Folder, prevPts: { Vector3 }?): { Vector3 }
	-- elliptical arch spanning x = -R..R, peak at Y
	local R, base, peak = 395, 0, 235
	local pts = {}
	for i = 0, segs do
		local a = math.pi * i / segs
		table.insert(pts, Vector3.new(-math.cos(a) * R, base + math.sin(a) * peak, z))
	end
	for i = 1, segs do
		local p0, p1 = pts[i], pts[i + 1]
		local mid = (p0 + p1) / 2
		local len = (p1 - p0).Magnitude
		local cf = CFrame.lookAt(mid, p1) 
		part(parent, "Rib", Vector3.new(3, 3, len + 1.5), cf, Color3.fromRGB(70, 78, 96), Enum.Material.Metal)
		part(parent, "RibLED", Vector3.new(0.5, 0.5, len), cf * CFrame.new(0, -1.75, 0), Color3.fromRGB(120, 150, 190), Enum.Material.Neon)
	end
	-- glass roof panels between this and the previous arch, only over the stands (open centre)
	if prevPts then
		for i = 1, segs do
			local a0, a1 = pts[i], pts[i + 1]
			local b0, b1 = prevPts[i], prevPts[i + 1]
			local cx = math.abs((a0.X + a1.X) / 2)
			if cx > 250 then
				local mid = (a0 + a1 + b0 + b1) / 4
				local along = (a1 - a0)
				local across = (b0 - a0)
				local up = along.Unit:Cross(across.Unit)
				local cf = CFrame.fromMatrix(mid, across.Unit, up, along.Unit)
				local g = part(glassFolder, "Glass", Vector3.new(across.Magnitude - 3, 0.4, along.Magnitude), cf, Color3.fromRGB(120, 160, 210), Enum.Material.Glass, 0.6)
				g.Reflectance = 0.15
			end
		end
	end
	return pts
end

local function floodRig(parent: Instance, pos: Vector3, target: Vector3, shadows: boolean, lights: number)
	local cf = CFrame.lookAt(pos, target)
	local rig = Instance.new("Model")
	rig.Name = "FloodRig"
	rig.Parent = parent
	local frameP = part(rig, "Frame", Vector3.new(22, 9, 2), cf, Color3.fromRGB(50, 56, 70), Enum.Material.Metal)
	for ix = -1, 1 do
		for iy = 0, 1 do
			local lens = part(rig, "Lens", Vector3.new(5, 3, 0.6), cf * CFrame.new(ix * 7, iy * 4 - 2, -1.2), Color3.fromRGB(205, 215, 230), Enum.Material.Neon)
			lens.Transparency = 0.1
		end
	end
	local spot = Instance.new("SpotLight")
	spot.Face = Enum.NormalId.Front
	spot.Angle = 70
	spot.Range = 60
	spot.Brightness = 6
	spot.Color = Color3.fromRGB(225, 235, 255)
	spot.Shadows = shadows
	spot.Parent = frameP
	-- soft volumetric shaft toward the field
	local a0 = Instance.new("Attachment")
	a0.Parent = frameP
	a0.Position = Vector3.new(0, 0, -1.5)
	local tgtP = part(rig, "BeamTarget", Vector3.one, CFrame.new(target), Color3.new(), Enum.Material.SmoothPlastic, 1)
	local a1 = Instance.new("Attachment")
	a1.Parent = tgtP
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Width0 = 20
	beam.Width1 = 90
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Color = ColorSequence.new(Color3.fromRGB(200, 215, 255))
	beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.82), NumberSequenceKeypoint.new(0.6, 0.95), NumberSequenceKeypoint.new(1, 1) })
	beam.Segments = 4
	beam.Parent = frameP
	-- a few extra shadowless fill lights along the throw (decorative)
	for i = 1, lights do
		local fp = part(rig, "Fill", Vector3.one, CFrame.new(pos:Lerp(target, i / (lights + 1))), Color3.new(), Enum.Material.SmoothPlastic, 1)
		local pl = Instance.new("PointLight")
		pl.Range = 55
		pl.Brightness = 0.8
		pl.Color = Color3.fromRGB(215, 225, 255)
		pl.Shadows = false
		pl.Parent = fp
	end
end

local function pylon(parent: Instance, x: number, z: number, col: Color3)
	local h = 190
	part(parent, "Pylon", Vector3.new(10, h, 10), CFrame.new(x, h / 2, z) * CFrame.Angles(0, math.rad(45), 0), Color3.fromRGB(36, 40, 54), Enum.Material.Metal)
	for i = 0, 3 do
		local a = math.rad(45 + i * 90)
		local off = Vector3.new(math.cos(a), 0, math.sin(a)) * 5.2
		part(parent, "PylonLED", Vector3.new(0.8, h - 10, 0.8), CFrame.new(x + off.X, h / 2, z + off.Z), col, Enum.Material.Neon)
	end
	local cap = part(parent, "PylonCap", Vector3.new(14, 4, 14), CFrame.new(x, h + 2, z) * CFrame.Angles(0, math.rad(45), 0), col, Enum.Material.Neon)
	local pl = Instance.new("PointLight")
	pl.Color = col
	pl.Range = 40
	pl.Brightness = 2
	pl.Parent = cap
end

local function jumbotron(parent: Instance, z: number, facing: number)
	local w, h = 150, 64
	local y = 205
	local cf = CFrame.new(0, y, z) * CFrame.Angles(0, facing, 0)
	local frameP = part(parent, "JumboFrame", Vector3.new(w + 6, h + 6, 4), cf, Color3.fromRGB(30, 34, 46), Enum.Material.Metal)
	part(parent, "JumboTrim", Vector3.new(w + 6.5, 0.8, 4.5), cf * CFrame.new(0, -(h + 6) / 2, 0), Color3.fromRGB(110, 140, 185), Enum.Material.Neon)
	local screen = part(parent, "JumboScreen", Vector3.new(w, h, 0.4), cf * CFrame.new(0, 0, -2.1), Color3.fromRGB(8, 10, 18), Enum.Material.SmoothPlastic)
	screen:SetAttribute("Jumbotron", true)
	part(parent, "JumboStrut", Vector3.new(3, y - h / 2, 3), CFrame.new(-w / 3, (y - h / 2) / 2, z + (if facing == 0 then 4 else -4)), Color3.fromRGB(50, 56, 70), Enum.Material.Metal)
	part(parent, "JumboStrut", Vector3.new(3, y - h / 2, 3), CFrame.new(w / 3, (y - h / 2) / 2, z + (if facing == 0 then 4 else -4)), Color3.fromRGB(50, 56, 70), Enum.Material.Metal)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Display"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 14
	gui.LightInfluence = 0
	gui.Brightness = 1.6
	gui.MaxDistance = 2000
	gui.Parent = screen
	local bg = Instance.new("Frame")
	-- TextScaled caps at 100 px, so lay the board out at 1/4 size and scale it up 4x
	bg.Size = UDim2.fromScale(0.25, 0.25)
	bg.BackgroundColor3 = Color3.fromRGB(16, 24, 46)
	local scaler = Instance.new("UIScale")
	scaler.Scale = 4
	scaler.Parent = bg
	bg.BorderSizePixel = 0
	bg.Parent = gui
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(Color3.fromRGB(30, 90, 150), Color3.fromRGB(150, 70, 30))
	grad.Transparency = NumberSequence.new(0.35)
	grad.Parent = bg
	local function label(name: string, text: string, pos: UDim2, size: UDim2, color: Color3, font: Enum.Font)
		local t = Instance.new("TextLabel")
		t.Name = name
		t.BackgroundTransparency = 1
		t.Position = pos
		t.Size = size
		t.Text = text
		t.TextScaled = true
		t.Font = font
		t.TextColor3 = color
		t.Parent = bg
		local st = Instance.new("UIStroke")
		st.Thickness = 4
		st.Color = Color3.fromRGB(0, 0, 0)
		st.Transparency = 0.4
		st.Parent = t
		return t
	end
	label("Title", "CAR CHAMPIONS", UDim2.fromScale(0.1, 0.04), UDim2.fromScale(0.8, 0.2), Color3.fromRGB(235, 240, 255), Enum.Font.GothamBlack)
	label("Blue", "0", UDim2.fromScale(0.04, 0.28), UDim2.fromScale(0.3, 0.55), Color3.fromRGB(70, 175, 240), Enum.Font.GothamBlack)
	label("Orange", "0", UDim2.fromScale(0.66, 0.28), UDim2.fromScale(0.3, 0.55), Color3.fromRGB(240, 145, 60), Enum.Font.GothamBlack)
	label("Clock", "5:00", UDim2.fromScale(0.34, 0.36), UDim2.fromScale(0.32, 0.3), Color3.fromRGB(235, 240, 255), Enum.Font.GothamBold)
	label("Status", "", UDim2.fromScale(0.2, 0.8), UDim2.fromScale(0.6, 0.15), Color3.fromRGB(255, 220, 120), Enum.Font.GothamBold)
end

function StadiumBuilder.Build()
	local old = workspace:FindFirstChild("Stadium")
	if old then
		old:Destroy()
	end
	local root = Instance.new("Model")
	root.Name = "Stadium"
	local rng = Random.new(7)
	local blue = Color3.fromRGB(40, 140, 210)
	local orange = Color3.fromRGB(215, 115, 40)
	local stands = Instance.new("Folder"); stands.Name = "Stands"; stands.Parent = root
	local crowd = Instance.new("Folder"); crowd.Name = "Crowd"; crowd.Parent = root
	local canopy = Instance.new("Folder"); canopy.Name = "Canopy"; canopy.Parent = root
	local glass = Instance.new("Folder"); glass.Name = "CanopyGlass"; glass.Parent = root
	local lights = Instance.new("Folder"); lights.Name = "Lights"; lights.Parent = root
	local deco = Instance.new("Folder"); deco.Name = "Deco"; deco.Parent = root
	-- side stands (split per half so seat colours match the team end)
	for _, sx in { -1, 1 } do
		for _, half in { -1, 1 } do
			local frame = CFrame.lookAt(Vector3.new(sx * (HW + 6), 0, half * 155), Vector3.new(0, 0, half * 155))
			stand(stands, frame, 300, 6, if half < 0 then blue else orange, crowd, rng)
		end
	end
	-- end stands behind the goals
	for _, sz in { -1, 1 } do
		local frame = CFrame.lookAt(Vector3.new(0, 0, sz * (HL + 66)), Vector3.new(0, 0, 0))
		stand(stands, frame, 470, 6, if sz < 0 then blue else orange, crowd, rng)
	end
	-- outer ground apron
	part(root, "Apron", Vector3.new(1100, 1, 1300), CFrame.new(0, -1.2, 0), Color3.fromRGB(22, 25, 34), Enum.Material.Asphalt)
	-- canopy arches
	local prev: { Vector3 }? = nil
	for i = -5, 5 do
		prev = arch(canopy, i * 80, 18, glass, prev)
	end
	-- corner pylons
	pylon(deco, -(HW + 110), -(HL + 140), blue)
	pylon(deco, HW + 110, -(HL + 140), blue)
	pylon(deco, -(HW + 110), HL + 140, orange)
	pylon(deco, HW + 110, HL + 140, orange)
	-- floodlight rigs: 6 main (shadowed) on the wall tops, angled into the field
	local rigs = {
		{ Vector3.new(-HW + 6, 122, -200), Vector3.new(-120, 0, -170) },
		{ Vector3.new(HW - 6, 122, -200), Vector3.new(120, 0, -170) },
		{ Vector3.new(-HW + 6, 122, 0), Vector3.new(-110, 0, 0) },
		{ Vector3.new(HW - 6, 122, 0), Vector3.new(110, 0, 0) },
		{ Vector3.new(-HW + 6, 122, 200), Vector3.new(-120, 0, 170) },
		{ Vector3.new(HW - 6, 122, 200), Vector3.new(120, 0, 170) },
	}
	for _, r in rigs do
		floodRig(lights, r[1], r[2], true, 2)
	end
	-- decorative rigs on the canopy (no shadows, no fill)
	for _, sx in { -1, 1 } do
		for _, z in { -320, -160, 160, 320 } do
			floodRig(lights, Vector3.new(sx * 330, 200, z), Vector3.new(sx * 60, 0, z * 0.6), false, 0)
		end
	end
	-- jumbotrons over each end stand
	jumbotron(deco, -(HL + 150), math.pi)
	jumbotron(deco, HL + 150, 0)
	root.Parent = workspace
	return root
end

return StadiumBuilder
