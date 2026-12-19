--!strict
-- GarageController: the Garage (cars + paints with owned / locked / equipped states and a
-- spinning 3D preview), the Crates shop (free gift every 4 hours, coin crate, Robux crate
-- with odds shown before opening) and the crate reveal animation. Coins come from matches.
-- Everything is an intent to the server's Shop remote; the server decides.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.Shared
local CarCatalog = require(Shared.CarCatalog)
local CarModelFactory = require(Shared.CarModelFactory)
local NetRemotes = require(Shared.NetRemotes)
local AudioController = require(script.Parent.AudioController)

local GarageController = {}

local player = Players.LocalPlayer
local INK = Color3.fromRGB(10, 16, 40)
local PANEL = Color3.fromRGB(22, 34, 78)
local CARD = Color3.fromRGB(32, 48, 104)
local TEXT = Color3.fromRGB(240, 244, 255)
local MUTED = Color3.fromRGB(150, 165, 210)
local GOLD = Color3.fromRGB(255, 200, 50)
local GREEN = Color3.fromRGB(70, 205, 95)

local HEAVY = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy)
local BOLD = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
local BODY = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)
local DISPLAY = Font.new("rbxasset://fonts/families/Michroma.json", Enum.FontWeight.Regular)

local shop: RemoteFunction
local gui: ScreenGui
local profile: any = nil
local profileAt = 0 -- os.clock() when profile.Now was read
local tab = "Cars"
local selectedCar = CarCatalog.StarterCar
local selectedPaint = CarCatalog.StarterPaint
local ui: { [string]: any } = {}
local previewCam: Camera? = nil
local previewModel: Model? = nil
local spin = 0
local busy = false
local onClosed: (() -> ())? = nil

---------------------------------------------------------------- helpers
local function corner(p: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = p
end

local function stroke(p: Instance, color: Color3, t: number, tr: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = t
	s.Transparency = tr or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = p
	return s
end

local function box(parent: Instance, name: string, size: UDim2, pos: UDim2, color: Color3, tr: number?, anchor: Vector2?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = size
	f.Position = pos
	f.AnchorPoint = anchor or Vector2.zero
	f.BackgroundColor3 = color
	f.BackgroundTransparency = tr or 0
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

local function label(parent: Instance, name: string, str: string, size: UDim2, pos: UDim2, ts: number, color: Color3, font: Font, align: Enum.TextXAlignment?): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.Text = str
	t.Size = size
	t.Position = pos
	t.BackgroundTransparency = 1
	t.TextColor3 = color
	t.FontFace = font
	t.TextSize = ts
	t.TextXAlignment = align or Enum.TextXAlignment.Center
	t.TextTruncate = Enum.TextTruncate.AtEnd
	t.Parent = parent
	return t
end

local function button(parent: Instance, name: string, str: string, size: UDim2, pos: UDim2, color: Color3, textColor: Color3?, anchor: Vector2?): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.Text = str
	b.FontFace = HEAVY
	b.TextSize = 20
	b.TextColor3 = textColor or Color3.new(1, 1, 1)
	b.Size = size
	b.Position = pos
	b.AnchorPoint = anchor or Vector2.zero
	b.BackgroundColor3 = color
	b.AutoButtonColor = true
	b.BorderSizePixel = 0
	b.Parent = parent
	corner(b, 14)
	-- chunky 3D bottom edge like a toy button
	local shade = Instance.new("UIGradient")
	shade.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 210))
	shade.Rotation = 90
	shade.Parent = b
	local s = stroke(b, Color3.new(0, 0, 0), 2.5, 0.65)
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	b.MouseButton1Down:Connect(function()
		local sc = b:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
		sc.Parent = b
		sc.Scale = 0.94
		TweenService:Create(sc, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end)
	return b
end

local function coinIcon(parent: Instance, size: number, pos: UDim2, anchor: Vector2?): Frame
	local c = box(parent, "Coin", UDim2.fromOffset(size, size), pos, GOLD, 0, anchor)
	corner(c, size // 2)
	stroke(c, Color3.fromRGB(200, 130, 10), math.max(2, size // 9))
	local t = label(c, "C", "C", UDim2.fromScale(1, 1), UDim2.new(), math.floor(size * 0.62), Color3.fromRGB(150, 90, 0), HEAVY)
	t.TextTruncate = Enum.TextTruncate.None
	return c
end

local function rarityColor(r: string): Color3
	return (CarCatalog.RarityColor :: any)[r] or MUTED
end

local function fmt(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function toast(msg: string, color: Color3?)
	local t = ui.Toast :: TextLabel
	if not t then
		return
	end
	t.Text = msg
	t.TextColor3 = color or TEXT
	t.Visible = true
	t.TextTransparency = 0
	local id = (t:GetAttribute("N") or 0) + 1
	t:SetAttribute("N", id)
	task.delay(2.2, function()
		if t:GetAttribute("N") == id then
			t.Visible = false
		end
	end)
end

---------------------------------------------------------------- car previews
local function paintColor(id: string?): Color3?
	local p = id and CarCatalog.Paint(id)
	return if p then p.Color else nil
end

local function buildCar(carId: string, paintId: string?): Model
	local car = CarCatalog.Car(carId) or (CarCatalog.Car(CarCatalog.StarterCar) :: CarCatalog.Car)
	local m = CarModelFactory.Build(car.Body, "Vanguard", Color3.fromRGB(80, 170, 255), { Team = "Blue", Primary = paintColor(paintId) })
	for _, d in m:GetDescendants() do
		if d:IsA("BillboardGui") or d:IsA("Light") or d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") then
			d:Destroy()
		end
	end
	return m
end

local function frameCamera(vp: ViewportFrame, m: Model, yaw: number, dist: number?): Camera
	local cam = vp.CurrentCamera or Instance.new("Camera")
	cam.FieldOfView = 30
	cam.Parent = vp
	vp.CurrentCamera = cam
	local cf, size = m:GetBoundingBox()
	local r = size.Magnitude * 0.5
	local d = (dist or 2.6) * r
	local center = cf.Position
	local off = Vector3.new(math.sin(yaw) * d, d * 0.42, math.cos(yaw) * d)
	cam.CFrame = CFrame.lookAt(center + off, center)
	return cam
end

local function viewport(parent: Instance, name: string, size: UDim2, pos: UDim2): ViewportFrame
	local vp = Instance.new("ViewportFrame")
	vp.Name = name
	vp.Size = size
	vp.Position = pos
	vp.BackgroundTransparency = 1
	vp.Ambient = Color3.fromRGB(170, 175, 190)
	vp.LightColor = Color3.fromRGB(255, 250, 240)
	vp.LightDirection = Vector3.new(-0.4, -1, -0.6)
	vp.Parent = parent
	return vp
end

local function setPreview()
	local vp = ui.Preview :: ViewportFrame
	if previewModel then
		previewModel:Destroy()
		previewModel = nil
	end
	local paint = if tab == "Paint" then selectedPaint else (if profile then profile.Paint else nil)
	local carId = if tab == "Paint" and profile then profile.Car else selectedCar
	local m = buildCar(carId, paint)
	m.Parent = vp
	previewModel = m
	previewCam = frameCamera(vp, m, spin, 2.2)
end

---------------------------------------------------------------- server calls
local function call(action: string, arg: string?): any
	if busy then
		return nil
	end
	busy = true
	local ok, res = pcall(function()
		return shop:InvokeServer(action, arg)
	end)
	busy = false
	if not ok or typeof(res) ~= "table" then
		toast("Could not reach the shop. Try again.", Color3.fromRGB(255, 120, 120))
		return nil
	end
	if res.Profile then
		profile = res.Profile
		profileAt = os.clock()
	end
	if res.Ok == false and res.Error then
		toast(res.Error, Color3.fromRGB(255, 140, 120))
	end
	return res
end

local refresh: () -> ()

---------------------------------------------------------------- crate reveal
local function reveal(crate: CarCatalog.Crate, result: any)
	local ov = ui.Reveal :: Frame
	ov.Visible = true
	for _, c in ov:GetChildren() do
		if c.Name ~= "Dim" then
			c:Destroy()
		end
	end
	local col = rarityColor(result.Rarity or "Common")
	-- crate
	local crateF = box(ov, "Crate", UDim2.fromOffset(180, 150), UDim2.fromScale(0.5, 0.5), crate.Color, 0, Vector2.new(0.5, 0.5))
	corner(crateF, 18)
	stroke(crateF, Color3.new(1, 1, 1), 4, 0.2)
	local lid = box(crateF, "Lid", UDim2.new(1, 16, 0, 40), UDim2.new(0.5, 0, 0, -10), crate.Color:Lerp(Color3.new(1, 1, 1), 0.25), 0, Vector2.new(0.5, 0))
	corner(lid, 12)
	stroke(lid, Color3.new(1, 1, 1), 3, 0.2)
	box(crateF, "RibbonV", UDim2.new(0, 26, 1, 0), UDim2.fromScale(0.5, 0), GOLD, 0, Vector2.new(0.5, 0))
	local q = label(crateF, "Q", "?", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 10), 70, Color3.new(1, 1, 1), HEAVY)
	q.TextStrokeTransparency = 0.4
	local tapHint = label(ov, "Hint", "OPENING...", UDim2.fromOffset(400, 30), UDim2.new(0.5, 0, 0.5, 120), 24, TEXT, HEAVY)
	tapHint.AnchorPoint = Vector2.new(0.5, 0)
	AudioController.Click()
	for i = 1, 4 do
		local a = if i % 2 == 0 then -8 - i * 2 else 8 + i * 2
		TweenService:Create(crateF, TweenInfo.new(0.12, Enum.EasingStyle.Sine), { Rotation = a, Size = UDim2.fromOffset(180 + i * 12, 150 + i * 10) }):Play()
		task.wait(0.14)
		TweenService:Create(crateF, TweenInfo.new(0.12, Enum.EasingStyle.Sine), { Rotation = 0 }):Play()
		task.wait(0.16 - i * 0.02)
	end
	TweenService:Create(lid, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Position = UDim2.new(0.5, 0, 0, -120), Rotation = -25 }):Play()
	task.wait(0.18)
	crateF:Destroy()
	tapHint:Destroy()
	-- flash + sunburst in the rarity colour
	local flash = box(ov, "Flash", UDim2.fromScale(1, 1), UDim2.new(), Color3.new(1, 1, 1), 0)
	TweenService:Create(flash, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
	local burst = box(ov, "Burst", UDim2.fromOffset(900, 900), UDim2.fromScale(0.5, 0.5), col, 1, Vector2.new(0.5, 0.5))
	for i = 1, 12 do
		local ray = box(burst, "Ray" .. i, UDim2.fromOffset(70, 900), UDim2.fromScale(0.5, 0.5), col, 0.55, Vector2.new(0.5, 0.5))
		ray.Rotation = i * 15
		local g = Instance.new("UIGradient")
		g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.2), NumberSequenceKeypoint.new(1, 1) })
		g.Rotation = 90
		g.Parent = ray
	end
	local spinT = TweenService:Create(burst, TweenInfo.new(14, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), { Rotation = 360 })
	spinT:Play()
	-- the prize card
	local card = box(ov, "Prize", UDim2.fromOffset(380, 440), UDim2.fromScale(0.5, 0.5), PANEL, 0, Vector2.new(0.5, 0.5))
	corner(card, 24)
	stroke(card, col, 5)
	local sc = Instance.new("UIScale")
	sc.Scale = 0.2
	sc.Parent = card
	TweenService:Create(sc, TweenInfo.new(0.45, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	local top = box(card, "Top", UDim2.new(1, 0, 0, 56), UDim2.new(), col, 0)
	corner(top, 24)
	box(top, "Square", UDim2.new(1, 0, 0, 24), UDim2.new(0, 0, 1, -24), col, 0)
	label(top, "Rarity", string.upper(result.Rarity or ""), UDim2.fromScale(1, 1), UDim2.new(), 28, Color3.new(1, 1, 1), HEAVY).TextStrokeTransparency = 0.5
	local art = box(card, "Art", UDim2.new(1, -40, 0, 210), UDim2.fromOffset(20, 72), INK, 0.3)
	corner(art, 16)
	if result.Kind == "Car" then
		local vp = viewport(art, "VP", UDim2.fromScale(1, 1), UDim2.new())
		local m = buildCar(result.Id, profile and profile.Paint)
		m.Parent = vp
		local yaw = 0.6
		frameCamera(vp, m, yaw, 2.1)
		task.spawn(function()
			while vp.Parent and ov.Visible do
				yaw += RunService.RenderStepped:Wait() * 0.8
				frameCamera(vp, m, yaw, 2.1)
			end
		end)
	elseif result.Kind == "Paint" then
		local sw = box(art, "Swatch", UDim2.fromOffset(150, 150), UDim2.fromScale(0.5, 0.5), paintColor(result.Id) or Color3.new(1, 1, 1), 0, Vector2.new(0.5, 0.5))
		corner(sw, 75)
		stroke(sw, Color3.new(1, 1, 1), 5)
	else
		coinIcon(art, 140, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	end
	label(card, "Name", string.upper(result.Name or ""), UDim2.new(1, -30, 0, 34), UDim2.fromOffset(15, 290), 28, Color3.new(1, 1, 1), HEAVY)
	local subText = if result.Kind == "Coins" then "Added to your coins!" elseif result.Duplicate then ("Already owned: +" .. fmt(result.Amount or 0) .. " coins") else ("NEW " .. string.upper(result.Kind) .. "!")
	label(card, "Sub", subText, UDim2.new(1, -30, 0, 22), UDim2.fromOffset(15, 326), 18, if result.Duplicate then GOLD else GREEN, BOLD)
	local canEquip = (result.Kind == "Car" or result.Kind == "Paint") and not result.Duplicate
	local okBtn = button(card, "Ok", "AWESOME!", UDim2.new(if canEquip then 0.5 else 1, if canEquip then -25 else -40, 0, 52), UDim2.new(0, 20, 1, -72), GREEN)
	okBtn.Activated:Connect(function()
		spinT:Cancel()
		ov.Visible = false
		refresh()
	end)
	if canEquip then
		local eq = button(card, "Equip", "EQUIP", UDim2.new(0.5, -25, 0, 52), UDim2.new(0.5, 5, 1, -72), Color3.fromRGB(40, 140, 255))
		eq.Activated:Connect(function()
			spinT:Cancel()
			ov.Visible = false
			if result.Kind == "Car" then
				selectedCar = result.Id
				call("EquipCar", result.Id)
			else
				selectedPaint = result.Id
				call("EquipPaint", result.Id)
			end
			refresh()
		end)
	end
	AudioController.Success()
end

---------------------------------------------------------------- tabs
local function clearGrid()
	for _, c in (ui.Grid :: ScrollingFrame):GetChildren() do
		if not c:IsA("UIGridLayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
end

local function statusPill(parent: Instance, text: string, color: Color3, textColor: Color3?)
	local p = box(parent, "Status", UDim2.new(1, -16, 0, 26), UDim2.new(0, 8, 1, -34), color, 0)
	corner(p, 13)
	label(p, "T", text, UDim2.fromScale(1, 1), UDim2.new(), 14, textColor or Color3.new(1, 1, 1), HEAVY)
	return p
end

local function carCard(car: CarCatalog.Car)
	local owned = profile and profile.Cars[car.Id] == true
	local equipped = profile and profile.Car == car.Id
	local col = rarityColor(car.Rarity)
	local b = Instance.new("TextButton")
	b.Name = car.Id
	b.Text = ""
	b.LayoutOrder = car.Order
	b.BackgroundColor3 = if selectedCar == car.Id then CARD:Lerp(col, 0.25) else CARD
	b.AutoButtonColor = true
	b.Parent = ui.Grid
	corner(b, 16)
	stroke(b, if selectedCar == car.Id then Color3.new(1, 1, 1) else col, if selectedCar == car.Id then 4 else 2.5)
	local strip = box(b, "Rarity", UDim2.new(1, 0, 0, 22), UDim2.new(), col, 0)
	corner(strip, 16)
	box(strip, "Sq", UDim2.new(1, 0, 0, 10), UDim2.new(0, 0, 1, -10), col, 0)
	label(strip, "T", string.upper(car.Rarity), UDim2.fromScale(1, 1), UDim2.new(), 12, Color3.new(1, 1, 1), HEAVY)
	local vp = viewport(b, "Thumb", UDim2.new(1, -8, 0, 92), UDim2.fromOffset(4, 24))
	local m = buildCar(car.Id, if equipped and profile then profile.Paint else nil)
	m.Parent = vp
	frameCamera(vp, m, 0.75, 2.0)
	if not owned then
		vp.ImageTransparency = 0.15
		vp.ImageColor3 = Color3.fromRGB(120, 130, 160)
	end
	label(b, "Name", string.upper(car.Name), UDim2.new(1, -12, 0, 20), UDim2.fromOffset(6, 118), 15, Color3.new(1, 1, 1), HEAVY)
	label(b, "Kind", car.Kind, UDim2.new(1, -12, 0, 14), UDim2.fromOffset(6, 137), 12, MUTED, BODY)
	if equipped then
		statusPill(b, "EQUIPPED", GREEN)
	elseif owned then
		statusPill(b, "OWNED", Color3.fromRGB(60, 80, 140))
	elseif car.Price then
		local p = statusPill(b, "     " .. fmt(car.Price), GOLD, INK)
		coinIcon(p, 18, UDim2.new(0.5, -38, 0.5, 0), Vector2.new(0.5, 0.5))
	else
		statusPill(b, "LOCKED - CRATES", Color3.fromRGB(70, 60, 110))
	end
	b.Activated:Connect(function()
		selectedCar = car.Id
		refresh()
	end)
end

local function paintCard(p: CarCatalog.Paint)
	local owned = profile and profile.Paints[p.Id] == true
	local equipped = profile and profile.Paint == p.Id
	local col = rarityColor(p.Rarity)
	local b = Instance.new("TextButton")
	b.Name = p.Id
	b.Text = ""
	b.LayoutOrder = p.Order
	b.BackgroundColor3 = if selectedPaint == p.Id then CARD:Lerp(col, 0.25) else CARD
	b.Parent = ui.Grid
	corner(b, 16)
	stroke(b, if selectedPaint == p.Id then Color3.new(1, 1, 1) else col, if selectedPaint == p.Id then 4 else 2.5)
	local sw = box(b, "Swatch", UDim2.fromOffset(78, 78), UDim2.new(0.5, 0, 0, 16), p.Color or Color3.fromRGB(80, 170, 255), 0, Vector2.new(0.5, 0))
	corner(sw, 39)
	stroke(sw, Color3.new(1, 1, 1), 3)
	if not p.Color then
		label(sw, "T", "TEAM", UDim2.fromScale(1, 1), UDim2.new(), 14, Color3.new(1, 1, 1), HEAVY)
	end
	if not owned then
		local lock = label(sw, "Lock", "LOCK", UDim2.fromScale(1, 1), UDim2.new(), 13, Color3.new(1, 1, 1), HEAVY)
		lock.BackgroundTransparency = 0.45
		lock.BackgroundColor3 = INK
		corner(lock, 39)
	end
	label(b, "Name", string.upper(p.Name), UDim2.new(1, -12, 0, 20), UDim2.fromOffset(6, 100), 15, Color3.new(1, 1, 1), HEAVY)
	label(b, "Rarity", p.Rarity, UDim2.new(1, -12, 0, 14), UDim2.fromOffset(6, 120), 12, col, BOLD)
	if equipped then
		statusPill(b, "EQUIPPED", GREEN)
	elseif owned then
		statusPill(b, "OWNED", Color3.fromRGB(60, 80, 140))
	elseif p.Price then
		local pill = statusPill(b, "     " .. fmt(p.Price), GOLD, INK)
		coinIcon(pill, 18, UDim2.new(0.5, -30, 0.5, 0), Vector2.new(0.5, 0.5))
	else
		statusPill(b, "CRATES ONLY", Color3.fromRGB(70, 60, 110))
	end
	b.Activated:Connect(function()
		selectedPaint = p.Id
		refresh()
	end)
end

local function timeLeft(): number
	if not profile then
		return 0
	end
	local now = profile.Now + (os.clock() - profileAt)
	return math.max(0, profile.GiftAt - now)
end

local function hms(s: number): string
	s = math.ceil(s)
	local h = s // 3600
	local m = (s % 3600) // 60
	if h > 0 then
		return string.format("%dh %02dm", h, m)
	end
	return string.format("%dm %02ds", m, s % 60)
end

local function crateCard(crate: CarCatalog.Crate, order: number)
	local paidOk = profile and profile.PaidCrates == true
	local f = box(ui.Crates, crate.Id, UDim2.new(1 / 3, -14, 1, -10), UDim2.new(), CARD, 0)
	f.LayoutOrder = order
	corner(f, 20)
	stroke(f, crate.Color, 3)
	-- crate art
	local art = box(f, "Art", UDim2.fromOffset(150, 120), UDim2.new(0.5, 0, 0, 22), crate.Color, 0, Vector2.new(0.5, 0))
	corner(art, 16)
	stroke(art, Color3.new(1, 1, 1), 3, 0.2)
	local lid = box(art, "Lid", UDim2.new(1, 14, 0, 34), UDim2.new(0.5, 0, 0, -8), crate.Color:Lerp(Color3.new(1, 1, 1), 0.25), 0, Vector2.new(0.5, 0))
	corner(lid, 10)
	box(art, "Ribbon", UDim2.new(0, 22, 1, 0), UDim2.fromScale(0.5, 0), GOLD, 0, Vector2.new(0.5, 0))
	label(f, "Name", crate.Name, UDim2.new(1, -20, 0, 28), UDim2.fromOffset(10, 152), 24, Color3.new(1, 1, 1), HEAVY)
	label(f, "Sub", crate.Sub, UDim2.new(1, -20, 0, 18), UDim2.fromOffset(10, 180), 14, MUTED, BODY)
	-- odds, always visible before opening
	local odds = box(f, "Odds", UDim2.new(1, -28, 1, -290), UDim2.fromOffset(14, 206), INK, 0.35)
	corner(odds, 12)
	label(odds, "Head", "DROP CHANCES", UDim2.new(1, -16, 0, 18), UDim2.fromOffset(8, 6), 12, MUTED, HEAVY, Enum.TextXAlignment.Left)
	for i, o in CarCatalog.Odds(crate) do
		local y = 8 + i * 19
		local dot = box(odds, "Dot" .. i, UDim2.fromOffset(10, 10), UDim2.fromOffset(10, y + 5), rarityColor(o.Rarity), 0)
		corner(dot, 5)
		label(odds, "L" .. i, o.Label, UDim2.new(1, -90, 0, 18), UDim2.fromOffset(26, y), 13, TEXT, BOLD, Enum.TextXAlignment.Left)
		label(odds, "P" .. i, string.format("%.0f%%", o.Percent), UDim2.fromOffset(56, 18), UDim2.new(1, -64, 0, y), 13, GOLD, HEAVY, Enum.TextXAlignment.Right)
	end
	-- action
	local b: TextButton
	if crate.Cooldown then
		local left = timeLeft()
		b = button(f, "Open", if left > 0 then ("READY IN " .. hms(left)) else "OPEN FREE!", UDim2.new(1, -28, 0, 56), UDim2.new(0, 14, 1, -70), if left > 0 then Color3.fromRGB(70, 80, 120) else GREEN)
		ui.GiftButton = b
	elseif crate.CoinPrice then
		b = button(f, "Open", "      " .. fmt(crate.CoinPrice), UDim2.new(1, -28, 0, 56), UDim2.new(0, 14, 1, -70), GOLD, INK)
		coinIcon(b, 26, UDim2.new(0.5, -44, 0.5, 0), Vector2.new(0.5, 0.5))
	else
		local onSale = (crate.ProductId or 0) > 0
		local txt = if not paidOk then "NOT AVAILABLE HERE" elseif onSale then "R$  BUY" else "R$  COMING SOON"
		b = button(f, "Open", txt, UDim2.new(1, -28, 0, 56), UDim2.new(0, 14, 1, -70), if paidOk and onSale then Color3.fromRGB(0, 176, 111) else Color3.fromRGB(70, 80, 120))
		b.TextSize = 17
	end
	b.Activated:Connect(function()
		local res = call("OpenCrate", crate.Id)
		if res and res.Ok and res.Result then
			task.spawn(reveal, crate, res.Result)
		end
		refresh()
	end)
end

---------------------------------------------------------------- refresh
refresh = function()
	if not gui or not gui.Enabled then
		return
	end
	ui.Coins.Text = if profile then fmt(profile.Coins) else "..."
	for name, t in ui.Tabs do
		local on = name == tab
		t.BackgroundColor3 = if on then GOLD else PANEL
		t.TextColor3 = if on then INK else TEXT
	end
	local shopTab = tab == "Crates"
	ui.Body.Visible = not shopTab
	ui.Crates.Visible = shopTab
	if shopTab then
		for _, c in ui.Crates:GetChildren() do
			if c:IsA("Frame") then
				c:Destroy()
			end
		end
		for i, crate in CarCatalog.Crates do
			crateCard(crate, i)
		end
		return
	end
	clearGrid()
	local grid = ui.Grid :: ScrollingFrame
	local layout = grid:FindFirstChildOfClass("UIGridLayout") :: UIGridLayout
	if tab == "Cars" then
		layout.CellSize = UDim2.fromOffset(176, 192)
		for _, car in CarCatalog.Cars do
			carCard(car)
		end
	else
		layout.CellSize = UDim2.fromOffset(176, 182)
		for _, p in CarCatalog.Paints do
			paintCard(p)
		end
	end
	-- details panel
	local d = ui.Details
	local action = ui.Action :: TextButton
	action.Visible = true
	local coin = action:FindFirstChild("Coin")
	if coin then
		coin:Destroy()
	end
	if tab == "Cars" then
		local car = CarCatalog.Car(selectedCar) :: CarCatalog.Car
		d.Name.Text = string.upper(car.Name)
		d.Kind.Text = car.Kind
		d.Rarity.Text = string.upper(car.Rarity)
		d.Rarity.TextColor3 = rarityColor(car.Rarity)
		local owned = profile and profile.Cars[car.Id] == true
		if profile and profile.Car == car.Id then
			action.Text = "EQUIPPED"
			action.BackgroundColor3 = Color3.fromRGB(60, 80, 140)
		elseif owned then
			action.Text = "EQUIP"
			action.BackgroundColor3 = GREEN
		elseif car.Price then
			action.Text = "      BUY  " .. fmt(car.Price)
			action.BackgroundColor3 = GOLD
			action.TextColor3 = INK
			coinIcon(action, 26, UDim2.new(0, 34, 0.5, 0), Vector2.new(0.5, 0.5))
		else
			action.Text = "FIND IT IN CRATES"
			action.BackgroundColor3 = Color3.fromRGB(120, 70, 220)
		end
	else
		local p = CarCatalog.Paint(selectedPaint) :: CarCatalog.Paint
		d.Name.Text = string.upper(p.Name)
		d.Kind.Text = "Paint"
		d.Rarity.Text = string.upper(p.Rarity)
		d.Rarity.TextColor3 = rarityColor(p.Rarity)
		local owned = profile and profile.Paints[p.Id] == true
		if profile and profile.Paint == p.Id then
			action.Text = "EQUIPPED"
			action.BackgroundColor3 = Color3.fromRGB(60, 80, 140)
		elseif owned then
			action.Text = "EQUIP"
			action.BackgroundColor3 = GREEN
		elseif p.Price then
			action.Text = "      BUY  " .. fmt(p.Price)
			action.BackgroundColor3 = GOLD
			action.TextColor3 = INK
			coinIcon(action, 26, UDim2.new(0, 34, 0.5, 0), Vector2.new(0.5, 0.5))
		else
			action.Text = "FIND IT IN CRATES"
			action.BackgroundColor3 = Color3.fromRGB(120, 70, 220)
		end
	end
	if action.BackgroundColor3 ~= GOLD then
		action.TextColor3 = Color3.new(1, 1, 1)
	end
	setPreview()
end

local function onAction()
	if not profile then
		return
	end
	if tab == "Cars" then
		local car = CarCatalog.Car(selectedCar) :: CarCatalog.Car
		if profile.Cars[car.Id] then
			if profile.Car ~= car.Id then
				call("EquipCar", car.Id)
			end
		elseif car.Price then
			local res = call("BuyCar", car.Id)
			if res and res.Ok then
				AudioController.Success()
				toast("You got the " .. car.Name .. "!", GREEN)
			end
		else
			tab = "Crates"
		end
	else
		local p = CarCatalog.Paint(selectedPaint) :: CarCatalog.Paint
		if profile.Paints[p.Id] then
			if profile.Paint ~= p.Id then
				call("EquipPaint", p.Id)
			end
		elseif p.Price then
			local res = call("BuyPaint", p.Id)
			if res and res.Ok then
				AudioController.Success()
				toast(p.Name .. " paint unlocked!", GREEN)
			end
		else
			tab = "Crates"
		end
	end
	refresh()
end

---------------------------------------------------------------- build
local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "Garage"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 30
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")
	local bg = box(gui, "Backdrop", UDim2.fromScale(1, 1), UDim2.new(), Color3.new(1, 1, 1), 0)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(Color3.fromRGB(40, 110, 220), Color3.fromRGB(16, 30, 90))
	g.Rotation = 90
	g.Parent = bg
	local page = box(bg, "Page", UDim2.fromOffset(1200, 680), UDim2.fromScale(0.5, 0.5), INK, 1, Vector2.new(0.5, 0.5))
	local scale = Instance.new("UIScale")
	scale.Parent = page
	local function fit()
		local cam = workspace.CurrentCamera
		local v = cam and cam.ViewportSize or Vector2.new(1280, 720)
		scale.Scale = math.clamp(math.min(v.X / 1240, v.Y / 740), 0.5, 1.2)
	end
	fit()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end
	-- top bar
	label(page, "Title", "GARAGE", UDim2.fromOffset(300, 50), UDim2.fromOffset(0, 0), 38, Color3.new(1, 1, 1), DISPLAY, Enum.TextXAlignment.Left).TextStrokeTransparency = 0.6
	ui.Tabs = {}
	for i, name in { "Cars", "Paint", "Crates" } do
		local t = button(page, "Tab" .. name, string.upper(name), UDim2.fromOffset(150, 50), UDim2.fromOffset(300 + (i - 1) * 162, 0), PANEL)
		ui.Tabs[name] = t
		t.Activated:Connect(function()
			tab = name
			refresh()
		end)
	end
	local coins = box(page, "Coins", UDim2.fromOffset(190, 50), UDim2.new(1, -66, 0, 0), INK, 0.25, Vector2.new(1, 0))
	corner(coins, 25)
	stroke(coins, GOLD, 3)
	coinIcon(coins, 38, UDim2.fromOffset(6, 6))
	ui.Coins = label(coins, "Amount", "...", UDim2.new(1, -60, 1, 0), UDim2.fromOffset(50, 0), 26, Color3.new(1, 1, 1), HEAVY, Enum.TextXAlignment.Left)
	local close = button(page, "Close", "X", UDim2.fromOffset(54, 50), UDim2.new(1, 0, 0, 0), Color3.fromRGB(230, 70, 70), nil, Vector2.new(1, 0))
	close.Activated:Connect(function()
		GarageController.Close()
	end)
	-- garage body: grid on the left, preview + details on the right
	local body = box(page, "Body", UDim2.new(1, 0, 1, -66), UDim2.fromOffset(0, 66), INK, 1)
	ui.Body = body
	local left = box(body, "Left", UDim2.new(0, 610, 1, 0), UDim2.new(), INK, 0.45)
	corner(left, 20)
	local grid = Instance.new("ScrollingFrame")
	grid.Name = "Grid"
	grid.Size = UDim2.new(1, -16, 1, -16)
	grid.Position = UDim2.fromOffset(8, 8)
	grid.BackgroundTransparency = 1
	grid.BorderSizePixel = 0
	grid.ScrollBarThickness = 8
	grid.ScrollBarImageColor3 = GOLD
	grid.AutomaticCanvasSize = Enum.AutomaticSize.Y
	grid.CanvasSize = UDim2.new()
	grid.Parent = left
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingLeft = UDim.new(0, 6)
	pad.Parent = grid
	local layout = Instance.new("UIGridLayout")
	layout.CellPadding = UDim2.fromOffset(12, 12)
	layout.CellSize = UDim2.fromOffset(176, 180)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	ui.Grid = grid
	local right = box(body, "Right", UDim2.new(1, -626, 1, 0), UDim2.fromOffset(626, 0), INK, 0.45)
	corner(right, 20)
	-- showroom floor
	local floor = box(right, "Floor", UDim2.new(0.8, 0, 0, 60), UDim2.new(0.5, 0, 0, 300), Color3.new(1, 1, 1), 0.82, Vector2.new(0.5, 0.5))
	corner(floor, 60)
	ui.Preview = viewport(right, "Preview", UDim2.new(1, 0, 0, 380), UDim2.new())
	local details = {}
	details.Rarity = label(right, "Rarity", "", UDim2.new(1, -40, 0, 20), UDim2.fromOffset(20, 384), 16, GOLD, HEAVY)
	details.Name = label(right, "CarName", "", UDim2.new(1, -40, 0, 40), UDim2.fromOffset(20, 404), 34, Color3.new(1, 1, 1), HEAVY)
	details.Kind = label(right, "Kind", "", UDim2.new(1, -40, 0, 20), UDim2.fromOffset(20, 446), 16, MUTED, BODY)
	ui.Details = details
	local note = label(right, "Note", "Every car drives the same - pick the one you love!", UDim2.new(1, -40, 0, 18), UDim2.fromOffset(20, 472), 13, MUTED, BODY)
	note.TextTransparency = 0.1
	local action = button(right, "Action", "EQUIP", UDim2.new(1, -60, 0, 64), UDim2.new(0.5, 0, 1, -24), GREEN, nil, Vector2.new(0.5, 1))
	action.TextSize = 24
	ui.Action = action
	action.Activated:Connect(onAction)
	-- crates page
	local crates = box(page, "Crates", UDim2.new(1, 0, 1, -66), UDim2.fromOffset(0, 66), INK, 1)
	crates.Visible = false
	local cl = Instance.new("UIListLayout")
	cl.FillDirection = Enum.FillDirection.Horizontal
	cl.Padding = UDim.new(0, 20)
	cl.SortOrder = Enum.SortOrder.LayoutOrder
	cl.Parent = crates
	ui.Crates = crates
	-- toast
	local t = label(bg, "Toast", "", UDim2.fromOffset(560, 40), UDim2.new(0.5, 0, 1, -40), 22, TEXT, HEAVY)
	t.AnchorPoint = Vector2.new(0.5, 1)
	t.BackgroundColor3 = INK
	t.BackgroundTransparency = 0.2
	t.Visible = false
	t.ZIndex = 20
	corner(t, 20)
	ui.Toast = t
	-- reveal overlay
	local ov = box(gui, "Reveal", UDim2.fromScale(1, 1), UDim2.new(), INK, 1)
	ov.Visible = false
	ov.ZIndex = 50
	local dim = box(ov, "Dim", UDim2.fromScale(1, 1), UDim2.new(), INK, 0.15)
	dim.Active = true
	ui.Reveal = ov
end

---------------------------------------------------------------- coin popups during play
local function coinPopup(amount: number, reason: string)
	local pg = player:FindFirstChild("PlayerGui")
	if not pg then
		return
	end
	local sg = Instance.new("ScreenGui")
	sg.Name = "CoinPopup"
	sg.DisplayOrder = 40
	sg.ResetOnSpawn = false
	sg.Parent = pg
	local f = box(sg, "Pop", UDim2.fromOffset(300, 64), UDim2.new(0.5, 0, 0.2, 0), INK, 0.15, Vector2.new(0.5, 0.5))
	corner(f, 32)
	stroke(f, GOLD, 3)
	coinIcon(f, 44, UDim2.fromOffset(12, 10))
	label(f, "Amt", "+" .. fmt(amount), UDim2.new(1, -70, 0, 34), UDim2.fromOffset(64, 6), 30, GOLD, HEAVY, Enum.TextXAlignment.Left)
	label(f, "Why", reason, UDim2.new(1, -70, 0, 18), UDim2.fromOffset(64, 38), 14, TEXT, BOLD, Enum.TextXAlignment.Left)
	local sc = Instance.new("UIScale")
	sc.Scale = 0.3
	sc.Parent = f
	TweenService:Create(sc, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	AudioController.Success()
	task.delay(3, function()
		sg:Destroy()
	end)
end

---------------------------------------------------------------- api
function GarageController.Open(which: string?, closed: (() -> ())?)
	tab = which or "Cars"
	onClosed = closed
	gui.Enabled = true
	if profile then
		selectedCar = profile.Car
		selectedPaint = profile.Paint
	end
	refresh()
	task.spawn(function()
		local res = call("Profile")
		if res and res.Ok then
			selectedCar = profile.Car
			selectedPaint = profile.Paint
			refresh()
		end
	end)
end

function GarageController.Close()
	if not gui.Enabled then
		return
	end
	gui.Enabled = false
	ui.Reveal.Visible = false
	if previewModel then
		previewModel:Destroy()
		previewModel = nil
	end
	clearGrid()
	local cb = onClosed
	onClosed = nil
	if cb then
		cb()
	end
end

function GarageController.IsOpen(): boolean
	return gui ~= nil and gui.Enabled
end

-- seconds until the free gift is ready (0 = ready), for the menu badge
function GarageController.GiftLeft(): number
	local at = (player:GetAttribute("GiftAt") :: number?) or 0
	return math.max(0, at - workspace:GetServerTimeNow())
end

function GarageController.Init()
	shop = NetRemotes.Get("Shop")
	build()
	local ge = NetRemotes.Get("GameEvent") :: RemoteEvent
	ge.OnClientEvent:Connect(function(kind: string, data: any)
		if kind == "Coins" and typeof(data) == "table" then
			if profile then
				profile.Coins = (player:GetAttribute("Coins") :: number?) or profile.Coins
			end
			coinPopup(data.Amount or 0, data.Reason or "")
			refresh()
		elseif kind == "CrateResult" and typeof(data) == "table" then
			if data.Profile then
				profile = data.Profile
				profileAt = os.clock()
			end
			local crate = CarCatalog.Crate(data.Crate)
			if crate and gui.Enabled then
				task.spawn(reveal, crate, data.Result)
			end
		end
	end)
	UserInputService.InputBegan:Connect(function(io: InputObject, processed: boolean)
		if not processed and io.KeyCode == Enum.KeyCode.Escape and gui.Enabled and not ui.Reveal.Visible then
			GarageController.Close()
		end
	end)
	-- gift countdown ticks + spinning preview
	local acc = 0
	RunService.RenderStepped:Connect(function(dt: number)
		if not gui.Enabled then
			return
		end
		spin += dt * 0.6
		if previewModel and ui.Preview then
			frameCamera(ui.Preview, previewModel, spin, 2.2)
		end
		acc += dt
		if acc > 1 and tab == "Crates" and ui.GiftButton and ui.GiftButton.Parent then
			acc = 0
			local left = timeLeft()
			if left > 0 then
				ui.GiftButton.Text = "READY IN " .. hms(left)
			elseif ui.GiftButton.Text ~= "OPEN FREE!" then
				refresh()
			end
		end
	end)
end

return GarageController
