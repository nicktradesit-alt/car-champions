--!strict
-- HUDController: esports-style HUD. Score bug + clock, boost gauge, kickoff countdown, goal
-- banner, accolade ticker, Tab scoreboard (with BOT badges), off-screen ball arrow, controls
-- hint, end-of-match panel, Studio debug readout, and touch controls for phones.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.Shared
local ArenaConfig = require(Shared.ArenaConfig)
local MathUtil = require(Shared.MathUtil)
local NetRemotes = require(Shared.NetRemotes)
local Ctx = require(script.Parent.ClientContext)
local InputController = require(script.Parent.InputController)

local HUDController = {}

local player = Players.LocalPlayer
local BLUE = ArenaConfig.TeamColors.Blue
local ORANGE = ArenaConfig.TeamColors.Orange
local PANEL = Color3.fromRGB(10, 14, 26)

local gui: ScreenGui
local ui: { [string]: any } = {}
local match: Folder

local function corner(p: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = p
end

local function stroke(p: Instance, color: Color3, t: number?)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = t or 1.5
	s.Transparency = 0.3
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = p
end

local function frame(parent: Instance, name: string, size: UDim2, pos: UDim2, anchor: Vector2?, color: Color3?, transparency: number?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = size
	f.Position = pos
	f.AnchorPoint = anchor or Vector2.zero
	f.BackgroundColor3 = color or PANEL
	f.BackgroundTransparency = transparency or 0.2
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

local function text(parent: Instance, name: string, str: string, size: UDim2, pos: UDim2, textSize: number, color: Color3?, font: Enum.Font?): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.Text = str
	t.Size = size
	t.Position = pos
	t.BackgroundTransparency = 1
	t.TextColor3 = color or Color3.new(1, 1, 1)
	t.Font = font or Enum.Font.GothamBold
	t.TextSize = textSize
	t.TextScaled = false
	t.Parent = parent
	return t
end

---------------------------------------------------------------- build
local function buildScoreBug()
	local bug = frame(gui, "ScoreBug", UDim2.fromOffset(330, 58), UDim2.new(0.5, 0, 0, 10), Vector2.new(0.5, 0), PANEL, 0.15)
	corner(bug, 12)
	stroke(bug, Color3.fromRGB(90, 110, 160))
	local b = frame(bug, "Blue", UDim2.fromOffset(80, 50), UDim2.fromOffset(4, 4), nil, BLUE, 0)
	corner(b, 9)
	local o = frame(bug, "Orange", UDim2.fromOffset(80, 50), UDim2.new(1, -84, 0, 4), nil, ORANGE, 0)
	corner(o, 9)
	-- glossy team plates (matches the title menu)
	for _, plate in { b, o } do
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(190, 190, 200))
		g.Rotation = 90
		g.Parent = plate
	end
	local accent = frame(bug, "Accent", UDim2.new(1, -24, 0, 3), UDim2.new(0, 12, 1, 3), nil, Color3.new(1, 1, 1), 0)
	corner(accent, 2)
	local ag = Instance.new("UIGradient")
	ag.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, BLUE),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(176, 96, 220)),
		ColorSequenceKeypoint.new(1, ORANGE),
	})
	ag.Parent = accent
	local bl = text(bug, "BlueTag", "BLUE", UDim2.fromOffset(80, 14), UDim2.fromOffset(4, 67), 11, BLUE:Lerp(Color3.new(1, 1, 1), 0.35), Enum.Font.GothamBlack)
	bl.TextTransparency = 0.1
	local ol = text(bug, "OrangeTag", "ORANGE", UDim2.fromOffset(80, 14), UDim2.new(1, -84, 0, 67), 11, ORANGE:Lerp(Color3.new(1, 1, 1), 0.3), Enum.Font.GothamBlack)
	ol.TextTransparency = 0.1
	ui.BlueScore = text(b, "Score", "0", UDim2.fromScale(1, 1), UDim2.new(), 36, Color3.fromRGB(5, 20, 40), Enum.Font.GothamBlack)
	ui.OrangeScore = text(o, "Score", "0", UDim2.fromScale(1, 1), UDim2.new(), 36, Color3.fromRGB(40, 15, 0), Enum.Font.GothamBlack)
	ui.Clock = text(bug, "Clock", "5:00", UDim2.new(1, -176, 1, -14), UDim2.fromOffset(88, 2), 30, Color3.new(1, 1, 1), Enum.Font.GothamBlack)
	ui.Clock.FontFace = Font.new("rbxasset://fonts/families/Michroma.json", Enum.FontWeight.Regular)
	ui.ClockSub = text(bug, "Sub", "", UDim2.new(1, -176, 0, 14), UDim2.new(0, 88, 1, -16), 12, Color3.fromRGB(255, 220, 120), Enum.Font.GothamBold)
end

-- Big round boost meter: navy dial, gold rim, a 270-degree arc of segments that light up gold.
local BOOST_SEGS = 32
local SEG_OFF = Color3.fromRGB(38, 48, 82)
local function segColor(i: number): Color3
	return Color3.fromRGB(255, 226, 92):Lerp(Color3.fromRGB(255, 132, 24), (i - 1) / (BOOST_SEGS - 1))
end

local function buildBoost()
	local D = 168
	local holder = Instance.new("Frame")
	holder.Name = "Boost"
	holder.Size = UDim2.fromOffset(D, D)
	holder.AnchorPoint = Vector2.new(1, 1)
	holder.Position = UDim2.new(1, -20, 1, -20)
	holder.BackgroundColor3 = Color3.fromRGB(16, 26, 60)
	holder.BackgroundTransparency = 0.05
	holder.BorderSizePixel = 0
	holder.Parent = gui
	corner(holder, D // 2)
	local bg = Instance.new("UIGradient")
	bg.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(150, 160, 190))
	bg.Rotation = 90
	bg.Parent = holder
	local rim = Instance.new("UIStroke")
	rim.Color = Color3.fromRGB(255, 200, 60)
	rim.Thickness = 5
	rim.Parent = holder
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		local sc = Instance.new("UIScale")
		sc.Scale = 0.72
		sc.Parent = holder
	end
	local segs = {}
	local r = D / 2 - 17
	for i = 1, BOOST_SEGS do
		local a = math.rad(135 + 270 * (i - 1) / (BOOST_SEGS - 1))
		local seg = Instance.new("Frame")
		seg.Name = "Seg" .. i
		seg.AnchorPoint = Vector2.new(0.5, 0.5)
		seg.Size = UDim2.fromOffset(7, 17)
		seg.Position = UDim2.new(0.5, math.cos(a) * r, 0.5, math.sin(a) * r)
		seg.Rotation = math.deg(a) + 90
		seg.BackgroundColor3 = SEG_OFF
		seg.BorderSizePixel = 0
		seg.Parent = holder
		corner(seg, 3)
		segs[i] = seg
	end
	ui.BoostSegs = segs
	ui.BoostText = text(holder, "Amount", "33", UDim2.new(1, 0, 0, 52), UDim2.new(0, 0, 0.5, -34), 50, Color3.new(1, 1, 1), Enum.Font.GothamBlack)
	ui.BoostText.TextStrokeTransparency = 0.4
	local lbl = text(holder, "Label", "BOOST", UDim2.new(1, 0, 0, 18), UDim2.new(0, 0, 0.5, 18), 16, Color3.fromRGB(255, 206, 70), Enum.Font.GothamBlack)
	lbl.TextStrokeTransparency = 0.6
	ui.Boost = holder
	local speed = text(gui, "Speed", "", UDim2.fromOffset(168, 20), UDim2.new(1, -188, 1, -214), 14, Color3.fromRGB(200, 210, 230))
	ui.Speed = speed
end

-- Push Pulse button (game pass): sits left of the boost gauge, shows a lock + R$ tag until owned
local function buildPulse()
	local b = Instance.new("TextButton")
	b.Name = "Pulse"
	b.Text = ""
	b.AutoButtonColor = false
	b.Size = UDim2.fromOffset(78, 78)
	b.AnchorPoint = Vector2.new(1, 1)
	b.Position = UDim2.new(1, -204, 1, -24)
	b.BackgroundColor3 = PANEL
	b.BackgroundTransparency = 0.15
	b.Parent = gui
	corner(b, 39)
	local ring = Instance.new("UIStroke")
	ring.Color = Color3.fromRGB(160, 120, 255)
	ring.Thickness = 3
	ring.Parent = b
	local fill = frame(b, "Charge", UDim2.fromScale(1, 1), UDim2.fromScale(0, 1), Vector2.new(0, 1), Color3.fromRGB(150, 110, 255), 0.55)
	corner(fill, 39)
	local title = text(b, "Title", "PULSE", UDim2.new(1, 0, 0, 20), UDim2.fromOffset(0, 22), 15, Color3.new(1, 1, 1), Enum.Font.GothamBlack)
	title.TextStrokeTransparency = 0.6
	local key = text(b, "Key", "G", UDim2.new(1, 0, 0, 16), UDim2.fromOffset(0, 44), 12, Color3.fromRGB(200, 205, 230), Enum.Font.GothamBold)
	local tag = frame(b, "Locked", UDim2.fromOffset(46, 20), UDim2.new(0.5, 0, 0, -6), Vector2.new(0.5, 0), Color3.fromRGB(255, 196, 72), 0)
	corner(tag, 10)
	text(tag, "T", "R$", UDim2.fromScale(1, 1), UDim2.new(), 13, Color3.fromRGB(10, 12, 22), Enum.Font.GothamBlack)
	b.Activated:Connect(function()
		InputController.Fire("Pulse")
	end)
	ui.Pulse = b
	ui.PulseFill = fill
	ui.PulseRing = ring
	ui.PulseTag = tag
	ui.PulseKey = key
end

local function buildCenter()
	ui.Countdown = text(gui, "Countdown", "", UDim2.fromOffset(400, 140), UDim2.new(0.5, -200, 0.32, -70), 110, Color3.new(1, 1, 1), Enum.Font.GothamBlack)
	ui.Countdown.TextStrokeTransparency = 0.3
	local banner = frame(gui, "GoalBanner", UDim2.fromOffset(560, 120), UDim2.new(0.5, 0, 0.26, 0), Vector2.new(0.5, 0.5), PANEL, 0.15)
	corner(banner, 16)
	banner.Visible = false
	ui.Banner = banner
	ui.BannerTitle = text(banner, "Title", "GOAL!", UDim2.new(1, 0, 0, 70), UDim2.fromOffset(0, 4), 64, Color3.new(1, 1, 1), Enum.Font.GothamBlack)
	ui.BannerSub = text(banner, "Sub", "", UDim2.new(1, 0, 0, 30), UDim2.fromOffset(0, 78), 22, Color3.fromRGB(220, 230, 255))
	ui.BannerStroke = Instance.new("UIStroke")
	ui.BannerStroke.Thickness = 3
	ui.BannerStroke.Parent = banner
end

local function buildTicker()
	local t = frame(gui, "Ticker", UDim2.fromOffset(260, 300), UDim2.new(1, -20, 0, 90), Vector2.new(1, 0), PANEL, 1)
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.Padding = UDim.new(0, 6)
	layout.Parent = t
	ui.Ticker = t
end

local function buildScoreboard()
	local sb = frame(gui, "Scoreboard", UDim2.fromOffset(640, 380), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), PANEL, 0.1)
	corner(sb, 14)
	stroke(sb, Color3.fromRGB(90, 110, 160))
	sb.Visible = false
	ui.Scoreboard = sb
	local list = Instance.new("Frame")
	list.Name = "Rows"
	list.BackgroundTransparency = 1
	list.Size = UDim2.new(1, -24, 1, -24)
	list.Position = UDim2.fromOffset(12, 12)
	list.Parent = sb
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 4)
	layout.Parent = list
	ui.ScoreRows = list
end

local function buildArrow()
	local a = text(gui, "BallArrow", "▲", UDim2.fromOffset(40, 40), UDim2.new(), 34, Color3.fromRGB(255, 255, 255), Enum.Font.GothamBlack)
	a.AnchorPoint = Vector2.new(0.5, 0.5)
	a.TextStrokeTransparency = 0.3
	a.Visible = false
	ui.Arrow = a
end

local function buildHint()
	local h = frame(gui, "Controls", UDim2.fromOffset(300, 152), UDim2.new(0, 16, 1, -62), Vector2.new(0, 1), PANEL, 0.25)
	corner(h, 10)
	stroke(h, Color3.fromRGB(90, 110, 160))
	-- close button on the card
	local x = Instance.new("TextButton")
	x.Name = "Close"
	x.Text = "X"
	x.Font = Enum.Font.GothamBlack
	x.TextSize = 13
	x.TextColor3 = Color3.fromRGB(220, 228, 245)
	x.BackgroundColor3 = Color3.fromRGB(34, 42, 66)
	x.Size = UDim2.fromOffset(24, 24)
	x.AnchorPoint = Vector2.new(1, 0)
	x.Position = UDim2.new(1, -6, 0, 6)
	x.ZIndex = 2
	x.Parent = h
	corner(x, 12)
	x.Activated:Connect(function()
		h.Visible = false
	end)
	-- small always-there controls icon (bottom left) that opens / closes the card
	local icon = Instance.new("TextButton")
	icon.Name = "ControlsIcon"
	icon.Text = "?  CONTROLS"
	icon.Font = Enum.Font.GothamBold
	icon.TextSize = 13
	icon.TextColor3 = Color3.fromRGB(220, 228, 245)
	icon.BackgroundColor3 = PANEL
	icon.BackgroundTransparency = 0.2
	icon.Size = UDim2.fromOffset(120, 34)
	icon.AnchorPoint = Vector2.new(0, 1)
	icon.Position = UDim2.new(0, 16, 1, -16)
	icon.Parent = gui
	corner(icon, 17)
	stroke(icon, Color3.fromRGB(90, 110, 160))
	icon.Activated:Connect(function()
		h.Visible = not h.Visible
	end)
	ui.ControlsIcon = icon
	local t = text(h, "Text", "", UDim2.new(1, -20, 1, -16), UDim2.fromOffset(10, 8), 14, Color3.fromRGB(220, 228, 245), Enum.Font.Gotham)
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextYAlignment = Enum.TextYAlignment.Top
	t.TextWrapped = true
	t.RichText = true
	ui.Hint = h
	ui.HintText = t
end

local function buildEnd()
	local e = frame(gui, "MatchEnd", UDim2.fromOffset(520, 200), UDim2.new(0.5, 0, 0.3, 0), Vector2.new(0.5, 0.5), PANEL, 0.1)
	corner(e, 16)
	e.Visible = false
	ui.End = e
	ui.EndTitle = text(e, "Title", "", UDim2.new(1, 0, 0, 70), UDim2.fromOffset(0, 16), 54, Color3.new(1, 1, 1), Enum.Font.GothamBlack)
	ui.EndSub = text(e, "Sub", "", UDim2.new(1, 0, 0, 60), UDim2.fromOffset(0, 96), 20, Color3.fromRGB(220, 230, 255))
	ui.EndSub.TextWrapped = true
end

local function buildDebug()
	local d = text(gui, "Debug", "", UDim2.fromOffset(320, 200), UDim2.fromOffset(16, 80), 13, Color3.fromRGB(120, 255, 170), Enum.Font.Code)
	d.TextXAlignment = Enum.TextXAlignment.Left
	d.TextYAlignment = Enum.TextYAlignment.Top
	d.Visible = false
	ui.Debug = d
end

---------------------------------------------------------------- touch controls
local function buildTouch()
	local t = frame(gui, "Touch", UDim2.fromScale(1, 1), UDim2.new(), nil, PANEL, 1)
	t.Visible = false
	ui.Touch = t
	-- left thumb joystick
	local base = frame(t, "Stick", UDim2.fromOffset(170, 170), UDim2.new(0, 40, 1, -40), Vector2.new(0, 1), Color3.fromRGB(255, 255, 255), 0.85)
	corner(base, 85)
	local knob = frame(base, "Knob", UDim2.fromOffset(70, 70), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.fromRGB(255, 255, 255), 0.5)
	corner(knob, 35)
	local activeInput: InputObject? = nil
	local function update(pos: Vector3)
		local center = base.AbsolutePosition + base.AbsoluteSize / 2
		local d = Vector2.new(pos.X, pos.Y) - center
		local r = base.AbsoluteSize.X / 2
		if d.Magnitude > r then
			d = d.Unit * r
		end
		knob.Position = UDim2.new(0.5, d.X, 0.5, d.Y)
		InputController.Touch.Stick = Vector2.new(d.X / r, -d.Y / r)
	end
	base.InputBegan:Connect(function(io: InputObject)
		if io.UserInputType == Enum.UserInputType.Touch then
			activeInput = io
			update(io.Position)
		end
	end)
	UserInputService.TouchMoved:Connect(function(io: InputObject)
		if io == activeInput then
			update(io.Position)
		end
	end)
	UserInputService.TouchEnded:Connect(function(io: InputObject)
		if io == activeInput then
			activeInput = nil
			knob.Position = UDim2.fromScale(0.5, 0.5)
			InputController.Touch.Stick = Vector2.zero
		end
	end)
	-- right thumb buttons
	local function button(name: string, label: string, size: number, pos: UDim2, color: Color3, key: string?, toggle: (() -> ())?)
		local b = Instance.new("TextButton")
		b.Name = name
		b.Text = label
		b.Size = UDim2.fromOffset(size, size)
		b.Position = pos
		b.AnchorPoint = Vector2.new(1, 1)
		b.BackgroundColor3 = color
		b.BackgroundTransparency = 0.35
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Font = Enum.Font.GothamBlack
		b.TextSize = math.floor(size / 5)
		b.AutoButtonColor = false
		b.Parent = t
		corner(b, size // 2)
		b.InputBegan:Connect(function(io: InputObject)
			if io.UserInputType == Enum.UserInputType.Touch then
				if key then
					(InputController.Touch :: any)[key] = true
				elseif toggle then
					toggle()
				end
				b.BackgroundTransparency = 0.1
			end
		end)
		b.InputEnded:Connect(function(io: InputObject)
			if io.UserInputType == Enum.UserInputType.Touch then
				if key then
					(InputController.Touch :: any)[key] = false
				end
				b.BackgroundTransparency = 0.35
			end
		end)
		return b
	end
	button("Jump", "JUMP", 120, UDim2.new(1, -36, 1, -40), Color3.fromRGB(40, 170, 255), "Jump")
	button("Boost", "BOOST", 100, UDim2.new(1, -170, 1, -30), Color3.fromRGB(255, 150, 30), "Boost")
	button("Slide", "SLIDE", 76, UDim2.new(1, -50, 1, -176), Color3.fromRGB(120, 120, 140), "Slide")
	button("BallCam", "CAM", 60, UDim2.new(1, -150, 1, -150), Color3.fromRGB(70, 80, 110), nil, function()
		InputController.Fire("BallCam")
	end)
	button("AirRoll", "ROLL", 60, UDim2.new(1, -220, 1, -150), Color3.fromRGB(70, 80, 110), "AirRoll")
end

---------------------------------------------------------------- behaviour
local function teamColor(team: string): Color3
	return if team == "Blue" then BLUE else ORANGE
end

function HUDController.Accolade(name: string, points: number, mine: boolean)
	if not mine then
		return
	end
	local pill = frame(ui.Ticker, "Pill", UDim2.fromOffset(220, 36), UDim2.new(), nil, PANEL, 0.1)
	corner(pill, 18)
	stroke(pill, Color3.fromRGB(255, 200, 80), 2)
	pill.LayoutOrder = -math.floor(os.clock() * 100)
	local label = text(pill, "Text", (if points > 0 then "+" .. points .. "  " else "") .. string.upper(name), UDim2.fromScale(1, 1), UDim2.new(), 17, Color3.fromRGB(255, 225, 140), Enum.Font.GothamBlack)
	pill.Size = UDim2.fromOffset(40, 36)
	TweenService:Create(pill, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Size = UDim2.fromOffset(220, 36) }):Play()
	task.delay(2.6, function()
		TweenService:Create(pill, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(label, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
		task.wait(0.45)
		pill:Destroy()
	end)
	-- never spam: at most 4 visible
	local pills = {}
	for _, c in ui.Ticker:GetChildren() do
		if c:IsA("Frame") then
			table.insert(pills, c)
		end
	end
	table.sort(pills, function(a, b)
		return a.LayoutOrder > b.LayoutOrder
	end)
	for i = 5, #pills do
		pills[i]:Destroy()
	end
end

function HUDController.ShowBanner(title: string, sub: string, color: Color3, duration: number)
	local b = ui.Banner :: Frame
	ui.BannerTitle.Text = title
	ui.BannerTitle.TextColor3 = color
	ui.BannerSub.Text = sub
	ui.BannerStroke.Color = color
	b.Visible = true
	b.Size = UDim2.fromOffset(200, 60)
	TweenService:Create(b, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Size = UDim2.fromOffset(560, 120) }):Play()
	task.delay(duration, function()
		b.Visible = false
	end)
end

local function refreshScoreboard()
	local rows = ui.ScoreRows :: Frame
	for _, c in rows:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	local header = frame(rows, "Header", UDim2.new(1, 0, 0, 24), UDim2.new(), nil, PANEL, 1)
	header.LayoutOrder = 0
	local cols = { "NAME", "SCORE", "GOALS", "ASSISTS", "SAVES", "SHOTS", "DEMOS" }
	for i, c in cols do
		local t = text(header, c, c, UDim2.new(if i == 1 then 0.34 else 0.11, 0, 1, 0), UDim2.new(if i == 1 then 0 else 0.34 + (i - 2) * 0.11, 0, 0, 0), 12, Color3.fromRGB(150, 165, 200))
		if i == 1 then
			t.TextXAlignment = Enum.TextXAlignment.Left
		end
	end
	local order = 1
	for _, team in { "Blue", "Orange" } do
		local entries = {}
		for _, e in Ctx.Roster do
			if e.Team == team then
				table.insert(entries, e)
			end
		end
		table.sort(entries, function(a, b)
			return (a.Config:GetAttribute("Score") or 0) > (b.Config:GetAttribute("Score") or 0)
		end)
		for _, e in entries do
			local row = frame(rows, "Row", UDim2.new(1, 0, 0, 34), UDim2.new(), nil, teamColor(team), 0.75)
			corner(row, 6)
			row.LayoutOrder = order
			order += 1
			local name = (if e.IsBot then "[BOT] " else "") .. string.gsub(e.Name, "^%[BOT%] ", "")
			local n = text(row, "Name", "  " .. name, UDim2.new(0.34, 0, 1, 0), UDim2.new(), 16, Color3.new(1, 1, 1))
			n.TextXAlignment = Enum.TextXAlignment.Left
			for i, k in { "Score", "Goals", "Assists", "Saves", "Shots", "Demos" } do
				text(row, k, tostring(e.Config:GetAttribute(k) or 0), UDim2.new(0.11, 0, 1, 0), UDim2.new(0.34 + (i - 1) * 0.11, 0, 0, 0), 16, Color3.new(1, 1, 1))
			end
		end
		local gap = frame(rows, "Gap", UDim2.new(1, 0, 0, 8), UDim2.new(), nil, PANEL, 1)
		gap.LayoutOrder = order
		order += 1
	end
end

local function hintText(): string
	if InputController.IsTouch() then
		return "<b>CONTROLS</b>\nLeft stick: drive & steer (pull back to reverse)\nJUMP twice to flip, BOOST to go fast\nROLL + stick: air roll   CAM: ball cam\nPULSE: push nearby cars away (game pass)"
	elseif InputController.IsGamepad() then
		return "<b>CONTROLS</b>\nRT / LT: drive / reverse   Left stick: steer\nA: jump (again + stick = flip)   B: boost\nLB: powerslide / air roll   RB: air roll right\nY: ball cam   X: push pulse   Select: scoreboard"
	end
	return "<b>CONTROLS</b>  (H or X to hide)\nW / S: drive / reverse   A / D: steer\nRight Click: jump (again + direction = flip)\nHold Left Click: boost   Shift: powerslide\nSpace: ball cam   G: push pulse (game pass)\nQ / E: air roll\nC: look back   Tab: scoreboard   R: reset ball (Studio)"
end

function HUDController.Init()
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	end)
	gui = Instance.new("ScreenGui")
	gui.Name = "HUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.Parent = player:WaitForChild("PlayerGui")
	buildScoreBug()
	buildBoost()
	buildPulse()
	buildCenter()
	buildTicker()
	buildScoreboard()
	buildArrow()
	buildHint()
	buildEnd()
	buildDebug()
	buildTouch()

	match = ReplicatedStorage:WaitForChild("Match") :: Folder
	local function syncScore()
		ui.BlueScore.Text = tostring(match:GetAttribute("BlueScore") or 0)
		ui.OrangeScore.Text = tostring(match:GetAttribute("OrangeScore") or 0)
	end
	match:GetAttributeChangedSignal("BlueScore"):Connect(syncScore)
	match:GetAttributeChangedSignal("OrangeScore"):Connect(syncScore)
	syncScore()

	ui.HintText.Text = hintText()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		ui.HintText.Text = hintText()
		ui.Touch.Visible = InputController.IsTouch()
		InputController.Touch.Active = InputController.IsTouch()
	end)
	ui.Touch.Visible = InputController.IsTouch()
	InputController.Touch.Active = InputController.IsTouch()
	-- on phones the thumbstick owns the bottom left, so the controls icon and card sit top left
	local function placeControls()
		local touch = InputController.IsTouch()
		ui.ControlsIcon.AnchorPoint = if touch then Vector2.new(0, 0) else Vector2.new(0, 1)
		ui.ControlsIcon.Position = if touch then UDim2.fromOffset(16, 16) else UDim2.new(0, 16, 1, -16)
		ui.Hint.AnchorPoint = if touch then Vector2.new(0, 0) else Vector2.new(0, 1)
		ui.Hint.Position = if touch then UDim2.fromOffset(16, 58) else UDim2.new(0, 16, 1, -62)
	end
	placeControls()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(placeControls)
	UserInputService.InputBegan:Connect(function(io, processed)
		if not processed and io.KeyCode == Enum.KeyCode.H then
			ui.Hint.Visible = not ui.Hint.Visible
		end
	end)
	-- the controls card tucks itself away after the first 20 seconds of driving (H brings it back)
	task.spawn(function()
		local driven = 0
		while driven < 20 do
			task.wait(1)
			if not Ctx.MenuOpen and Ctx.Phase == "Playing" then
				driven += 1
			end
		end
		ui.Hint.Visible = false
	end)

	local ge = NetRemotes.Get("GameEvent") :: RemoteEvent
	ge.OnClientEvent:Connect(function(kind: string, data: any)
		if kind == "Goal" then
			local scorer = Ctx.Roster[data.Scorer]
			local assist = Ctx.Roster[data.Assist]
			local kph = math.floor(data.Speed * 0.16 * 3.6 + 0.5)
			local sub = (if scorer then string.gsub(scorer.Name, "^%[BOT%] ", "") else "Own goal")
			if assist then
				sub ..= "  (assist " .. string.gsub(assist.Name, "^%[BOT%] ", "") .. ")"
			end
			sub ..= "   " .. kph .. " KPH"
			HUDController.ShowBanner(if data.Team == Ctx.MyTeam then "GOAL!" else "THEY SCORED", sub, teamColor(data.Team), 3)
		elseif kind == "Accolade" then
			HUDController.Accolade(data.Name, data.Points, data.Car == Ctx.MyCarId)
		elseif kind == "PulseLocked" then
			if (data.PassId or 0) > 0 then
				pcall(function()
					game:GetService("MarketplaceService"):PromptGamePassPurchase(player, data.PassId)
				end)
			else
				HUDController.ShowBanner("PUSH PULSE", "Robux game pass - coming to the shop soon", Color3.fromRGB(170, 130, 255), 2.5)
			end
		elseif kind == "Overtime" then
			HUDController.ShowBanner("OVERTIME", "Next goal wins!", Color3.fromRGB(255, 220, 90), 2.5)
		elseif kind == "Demo" then
			if data.Attacker == Ctx.MyCarId then
				HUDController.Accolade("Demolition", 0, true)
			elseif data.Victim == Ctx.MyCarId then
				HUDController.ShowBanner("DEMOLISHED", "Respawning in 3...", Color3.fromRGB(255, 80, 80), 2.5)
			end
		elseif kind == "MatchEnd" then
			local mvp = Ctx.Roster[data.MVP]
			ui.EndTitle.Text = (if data.Winner == Ctx.MyTeam then "VICTORY!" else "DEFEAT")
			ui.EndTitle.TextColor3 = teamColor(data.Winner)
			ui.EndSub.Text = string.format("%s wins %d - %d\nMVP: %s\nNext match starting soon", data.Winner, data.Blue, data.Orange, if mvp then mvp.Name else "-")
			ui.End.Visible = true
			task.delay(11, function()
				ui.End.Visible = false
			end)
		end
	end)
end

local lastBoardRefresh = 0
function HUDController.Render(_dt: number)
	Ctx.Phase = (match:GetAttribute("Phase") :: string?) or "Waiting"
	-- clock
	local clock = (match:GetAttribute("Clock") :: number?) or 300
	local ot = match:GetAttribute("Overtime") == true
	ui.Clock.Text = (if ot then "+" else "") .. MathUtil.FormatClock(clock)
	ui.ClockSub.Text = if ot then "OVERTIME" elseif match:GetAttribute("ZeroSecond") then "BALL IN PLAY" else ""
	-- countdown
	local goAt = (match:GetAttribute("KickoffAt") :: number?) or 0
	local remain = goAt - workspace:GetServerTimeNow()
	if Ctx.Phase == "Countdown" and remain > 0 then
		ui.Countdown.Text = tostring(math.ceil(remain))
	elseif remain > -0.8 and remain <= 0 then
		ui.Countdown.Text = "GO!"
	else
		ui.Countdown.Text = ""
	end
	-- boost
	local s = Ctx.LocalCar
	if s then
		local b = math.floor(s.Boost + 0.5)
		ui.BoostText.Text = tostring(b)
		local lit = math.ceil(math.clamp(s.Boost, 0, 100) / 100 * BOOST_SEGS - 0.001)
		for i, seg in ui.BoostSegs do
			seg.BackgroundColor3 = if i <= lit then segColor(i) else SEG_OFF
		end
		local kph = math.floor(s.Velocity.Magnitude * 0.16 * 3.6 + 0.5)
		ui.Speed.Text = kph .. " KPH" .. (if s.Supersonic then "  SUPERSONIC" else "")
	end
	-- push pulse button state
	local owned = player:GetAttribute("HasPulse") == true
	local readyAt = (player:GetAttribute("PulseReadyAt") :: number?) or 0
	local left = readyAt - workspace:GetServerTimeNow()
	ui.PulseTag.Visible = not owned
	ui.PulseKey.Text = if not owned then "G" elseif left > 0 then tostring(math.ceil(left)) else "G"
	local charge = if not owned then 0 elseif left > 0 then 1 - left / require(Shared.Monetization).PushPulse.Cooldown else 1
	ui.PulseFill.Size = UDim2.fromScale(1, math.clamp(charge, 0, 1))
	ui.PulseFill.Visible = charge > 0.15
	ui.PulseRing.Transparency = if owned and left <= 0 then 0 else 0.6
	if InputController.IsTouch() then
		ui.Pulse.Position = UDim2.new(1, -36, 1, -300)
	else
		ui.Pulse.Position = UDim2.new(1, -204, 1, -24)
	end
	-- scoreboard
	local showBoard = InputController.ScoreboardHeld() or Ctx.Phase == "Ended"
	ui.Scoreboard.Visible = showBoard
	if showBoard and os.clock() - lastBoardRefresh > 0.5 then
		lastBoardRefresh = os.clock()
		refreshScoreboard()
	end
	-- off-screen ball arrow
	local cam = workspace.CurrentCamera
	local bp = Ctx.BallRenderPos
	local sp, onScreen = cam:WorldToViewportPoint(bp)
	local vs = cam.ViewportSize
	if not onScreen and Ctx.Phase == "Playing" then
		local center = vs / 2
		local dir = Vector2.new(sp.X, sp.Y) - center
		if sp.Z < 0 then
			dir = -dir
		end
		if dir.Magnitude < 1 then
			dir = Vector2.new(0, -1)
		end
		dir = dir.Unit
		local edge = center + dir * (math.min(vs.X, vs.Y) * 0.42)
		ui.Arrow.Position = UDim2.fromOffset(edge.X, edge.Y)
		ui.Arrow.Rotation = math.deg(math.atan2(dir.X, -dir.Y))
		ui.Arrow.TextColor3 = if Ctx.LastTouchTeam ~= "" then teamColor(Ctx.LastTouchTeam) else Color3.new(1, 1, 1)
		ui.Arrow.Visible = true
	else
		ui.Arrow.Visible = false
	end
	-- debug readout (Studio only)
	ui.Debug.Visible = Ctx.Debug
	if Ctx.Debug and s then
		ui.Debug.Text = string.format(
			"DEBUG (F2)\nphase %s\nspeed %.1f studs/s  boost %.0f\ngrounded %s  contacts %d  hasFlip %s\nsupersonic %s  jumping %s\npos %.1f %.1f %.1f\nball %.1f %.1f %.1f  v %.1f\nfps %d",
			Ctx.Phase, s.Velocity.Magnitude, s.Boost, tostring(s.Grounded), s.Contacts, tostring(s.HasFlip),
			tostring(s.Supersonic), tostring(s.Jumping), s.CFrame.Position.X, s.CFrame.Position.Y, s.CFrame.Position.Z,
			Ctx.Ball.Position.X, Ctx.Ball.Position.Y, Ctx.Ball.Position.Z, Ctx.Ball.Velocity.Magnitude,
			math.floor(workspace:GetRealPhysicsFPS())
		)
	end
	local _ = RunService
end

return HUDController
