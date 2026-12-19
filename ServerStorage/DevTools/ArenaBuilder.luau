--!strict
-- ArenaBuilder (edit-time dev tool): builds the visual arena that matches ArenaField.
-- Run from the command bar: require(game.ServerStorage.DevTools.ArenaBuilder).Build("NeonCity")
-- Every part is visual only (no Roblox collision); gameplay collision is the analytic field.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ArenaConfig = require(ReplicatedStorage.Shared.ArenaConfig)

local HW, HL, H, R = ArenaConfig.HalfWidth, ArenaConfig.HalfLength, ArenaConfig.Height, ArenaConfig.FilletRadius
local CUT = ArenaConfig.CornerCut
local G = ArenaConfig.Goal

local Builder = {}

type Theme = {
	FloorA: Color3,
	FloorB: Color3,
	Wall: Color3,
	WallTransparency: number,
	TrimA: Color3,
	TrimB: Color3,
	Line: Color3,
	Ceiling: Color3,
}

local THEMES: { [string]: Theme } = {
	NeonCity = {
		FloorA = Color3.fromRGB(18, 30, 48),
		FloorB = Color3.fromRGB(40, 26, 30),
		Wall = Color3.fromRGB(120, 200, 255),
		WallTransparency = 0.72,
		TrimA = Color3.fromRGB(0, 255, 230),
		TrimB = Color3.fromRGB(255, 40, 200),
		Line = Color3.fromRGB(220, 240, 255),
		Ceiling = Color3.fromRGB(10, 14, 30),
	},
}

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, transparency: number?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Transparency = transparency or 0
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- Quarter-circle fillet strip. c = arc centre at the edge start, e = edge direction,
-- o = direction toward the wall, u = direction away from the floor (or ceiling).
local function fillet(parent: Instance, c: Vector3, e: Vector3, o: Vector3, u: Vector3, length: number, color: Color3, transparency: number, segs: number)
	local t = 0.8
	for i = 0, segs - 1 do
		local a0 = (i / segs) * math.pi / 2
		local a1 = ((i + 1) / segs) * math.pi / 2
		local p0 = c + o * R * math.sin(a0) - u * R * math.cos(a0)
		local p1 = c + o * R * math.sin(a1) - u * R * math.cos(a1)
		local mid = (p0 + p1) / 2 + e * (length / 2)
		local chord = (p1 - p0).Magnitude
		local n = ((c + e * (length / 2)) - mid).Unit -- toward arc centre (inward)
		local cf = CFrame.fromMatrix(mid - n * (t / 2), e, n)
		part(parent, "Fillet", Vector3.new(length, t, chord + 0.15), cf, color, Enum.Material.Glass, transparency)
	end
end

local function trim(parent: Instance, a: Vector3, b: Vector3, color: Color3, thick: number?)
	local th = thick or 0.6
	local len = (b - a).Magnitude
	local cf = CFrame.lookAt((a + b) / 2, b)
	part(parent, "Trim", Vector3.new(th, th, len), cf, color, Enum.Material.Neon)
end

function Builder.Build(themeName: string?)
	local theme = THEMES[themeName or "NeonCity"] or THEMES.NeonCity
	local old = workspace:FindFirstChild("Arena")
	if old then
		old:Destroy()
	end
	local arena = Instance.new("Model")
	arena.Name = "Arena"
	arena:SetAttribute("Theme", themeName or "NeonCity")

	local shell = Instance.new("Folder")
	shell.Name = "Shell"
	shell.Parent = arena
	local lines = Instance.new("Folder")
	lines.Name = "FieldLines"
	lines.Parent = arena

	-- Floor halves (team tinted) + goal floors
	part(shell, "FloorBlue", Vector3.new(HW * 2, 1, HL), CFrame.new(0, -0.5, -HL / 2), theme.FloorA, Enum.Material.SmoothPlastic)
	part(shell, "FloorOrange", Vector3.new(HW * 2, 1, HL), CFrame.new(0, -0.5, HL / 2), theme.FloorB, Enum.Material.SmoothPlastic)
	for _, s in { -1, 1 } do
		part(shell, "GoalFloor", Vector3.new(G.HalfWidth * 2 + 4, 1, G.Depth), CFrame.new(0, -0.5, s * (HL + G.Depth / 2)), theme.Ceiling, Enum.Material.SmoothPlastic)
	end
	-- Ceiling
	part(shell, "Ceiling", Vector3.new(HW * 2, 1, HL * 2), CFrame.new(0, H + 0.5, 0), theme.Ceiling, Enum.Material.Glass, 0.55)

	local wallT = theme.WallTransparency
	local segs = 8

	-- Side walls (x = +-HW), straight span z in [-(HL-CUT), HL-CUT]
	local sideLen = (HL - CUT) * 2
	for _, sx in { -1, 1 } do
		local o = Vector3.new(sx, 0, 0)
		part(shell, "SideWall", Vector3.new(1, H - 2 * R, sideLen), CFrame.new(sx * (HW + 0.5), H / 2, 0), theme.Wall, Enum.Material.Glass, wallT)
		fillet(shell, Vector3.new(sx * (HW - R), R, -(HL - CUT)), Vector3.zAxis, o, Vector3.yAxis, sideLen, theme.Wall, wallT * 0.6, segs)
		fillet(shell, Vector3.new(sx * (HW - R), H - R, -(HL - CUT)), Vector3.zAxis, o, -Vector3.yAxis, sideLen, theme.Wall, wallT, segs)
		trim(shell, Vector3.new(sx * HW, R, -(HL - CUT)), Vector3.new(sx * HW, R, HL - CUT), if sx < 0 then theme.TrimA else theme.TrimB)
		trim(shell, Vector3.new(sx * HW, H - R, -(HL - CUT)), Vector3.new(sx * HW, H - R, HL - CUT), if sx < 0 then theme.TrimA else theme.TrimB)
	end

	-- Back walls (z = +-HL), straight span x in [-(HW-CUT), HW-CUT] with a goal opening
	local backHalf = HW - CUT
	local mouth = G.HalfWidth + G.PostRadius * 2
	for _, sz in { -1, 1 } do
		local teamCol = if sz < 0 then ArenaConfig.TeamColors.Blue else ArenaConfig.TeamColors.Orange
		local o = Vector3.new(0, 0, sz)
		local zWall = sz * (HL + 0.5)
		-- upper wall across full width above the goal
		local topY0 = G.Height + G.PostRadius * 2
		local topY1 = H - R
		part(shell, "BackWallTop", Vector3.new(backHalf * 2, topY1 - topY0, 1), CFrame.new(0, (topY0 + topY1) / 2, zWall), theme.Wall, Enum.Material.Glass, wallT)
		for _, sx in { -1, 1 } do
			local w = backHalf - mouth
			local cx = sx * (mouth + w / 2)
			part(shell, "BackWallSide", Vector3.new(w, topY0 - R, 1), CFrame.new(cx, R + (topY0 - R) / 2, zWall), theme.Wall, Enum.Material.Glass, wallT)
			-- floor fillet on each side of the goal mouth
			local x0 = if sx < 0 then -backHalf else mouth
			fillet(shell, Vector3.new(x0, R, sz * (HL - R)), Vector3.xAxis, o, Vector3.yAxis, w, theme.Wall, wallT * 0.6, segs)
		end
		fillet(shell, Vector3.new(-backHalf, H - R, sz * (HL - R)), Vector3.xAxis, o, -Vector3.yAxis, backHalf * 2, theme.Wall, wallT, segs)
		trim(shell, Vector3.new(-backHalf, H - R, sz * HL), Vector3.new(backHalf, H - R, sz * HL), teamCol)

		-- Goal
		local goal = Instance.new("Model")
		goal.Name = if sz < 0 then "GoalBlue" else "GoalOrange"
		goal:SetAttribute("Team", if sz < 0 then "Blue" else "Orange")
		goal.Parent = arena
		local gz0, gz1 = HL, HL + G.Depth
		local gzc = sz * (gz0 + gz1) / 2
		for _, sx in { -1, 1 } do
			part(goal, "NetSide", Vector3.new(0.4, G.Height, G.Depth), CFrame.new(sx * (G.HalfWidth + 0.2), G.Height / 2, gzc), teamCol, Enum.Material.ForceField, 0.1)
		end
		part(goal, "NetBack", Vector3.new(G.HalfWidth * 2, G.Height, 0.4), CFrame.new(0, G.Height / 2, sz * (gz1 + 0.2)), teamCol, Enum.Material.ForceField, 0.1)
		part(goal, "NetRoof", Vector3.new(G.HalfWidth * 2, 0.4, G.Depth), CFrame.new(0, G.Height + 0.2, gzc), teamCol, Enum.Material.ForceField, 0.1)
		-- posts & crossbar (rounded, match the field capsules)
		local px = G.HalfWidth + G.PostRadius
		local top = G.Height + G.PostRadius
		for _, sx in { -1, 1 } do
			local post = part(goal, "Post", Vector3.new(top, G.PostRadius * 2, G.PostRadius * 2), CFrame.new(sx * px, top / 2, sz * HL) * CFrame.Angles(0, 0, math.pi / 2), teamCol, Enum.Material.Neon)
			post.Shape = Enum.PartType.Cylinder
		end
		local bar = part(goal, "Crossbar", Vector3.new(px * 2, G.PostRadius * 2, G.PostRadius * 2), CFrame.new(0, top, sz * HL), teamCol, Enum.Material.Neon)
		bar.Shape = Enum.PartType.Cylinder
		-- goal line
		part(lines, "GoalLine", Vector3.new(G.HalfWidth * 2, 0.06, 0.8), CFrame.new(0, 0.03, sz * HL), teamCol, Enum.Material.Neon)
		-- glow light inside the goal
		local lp = part(goal, "GlowAnchor", Vector3.new(1, 1, 1), CFrame.new(0, G.Height * 0.6, sz * (HL + G.Depth * 0.6)), teamCol, Enum.Material.SmoothPlastic, 1)
		local light = Instance.new("PointLight")
		light.Color = teamCol
		light.Range = 40
		light.Brightness = 2
		light.Shadows = false
		light.Parent = lp
	end

	-- 45 degree corner bevels
	local bevelLen = CUT * math.sqrt(2)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local a = Vector3.new(sx * (HW - CUT), 0, sz * HL)
			local b = Vector3.new(sx * HW, 0, sz * (HL - CUT))
			local e = (b - a).Unit
			local o = Vector3.new(sx, 0, sz).Unit
			local mid = (a + b) / 2
			local cf = CFrame.fromMatrix(mid + o * 0.5 + Vector3.new(0, H / 2, 0), e, Vector3.yAxis)
			part(shell, "Bevel", Vector3.new(bevelLen, H - 2 * R, 1), cf, theme.Wall, Enum.Material.Glass, wallT)
			local start = a - o * R
			fillet(shell, start + Vector3.new(0, R, 0), e, o, Vector3.yAxis, bevelLen, theme.Wall, wallT * 0.6, segs)
			fillet(shell, start + Vector3.new(0, H - R, 0), e, o, -Vector3.yAxis, bevelLen, theme.Wall, wallT, segs)
			trim(shell, a + Vector3.new(0, R, 0), b + Vector3.new(0, R, 0), theme.TrimB)
		end
	end

	-- Field markings: midline, centre circle, goal boxes
	part(lines, "Midline", Vector3.new(HW * 2 - 2 * R, 0.06, 0.8), CFrame.new(0, 0.03, 0), theme.Line, Enum.Material.Neon)
	local ringSegs = 48
	local ringR = 44
	for i = 0, ringSegs - 1 do
		local a0 = i / ringSegs * math.pi * 2
		local a1 = (i + 1) / ringSegs * math.pi * 2
		local p0 = Vector3.new(math.cos(a0) * ringR, 0.03, math.sin(a0) * ringR)
		local p1 = Vector3.new(math.cos(a1) * ringR, 0.03, math.sin(a1) * ringR)
		part(lines, "Ring", Vector3.new(0.8, 0.06, (p1 - p0).Magnitude + 0.1), CFrame.lookAt((p0 + p1) / 2, p1), theme.Line, Enum.Material.Neon)
	end
	for _, sz in { -1, 1 } do
		local boxD, boxW = 70, 90
		local teamCol = if sz < 0 then ArenaConfig.TeamColors.Blue else ArenaConfig.TeamColors.Orange
		part(lines, "BoxFront", Vector3.new(boxW * 2, 0.06, 0.8), CFrame.new(0, 0.03, sz * (HL - boxD)), teamCol, Enum.Material.Neon)
		for _, sx in { -1, 1 } do
			part(lines, "BoxSide", Vector3.new(0.8, 0.06, boxD - R), CFrame.new(sx * boxW, 0.03, sz * (HL - boxD / 2 - R / 2)), teamCol, Enum.Material.Neon)
		end
	end

	arena.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	arena.Parent = workspace
	return arena
end

return Builder
