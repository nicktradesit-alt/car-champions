--!strict
-- TutorialController: step-by-step beginner tutorial that runs inside a real match.
-- Each step waits for the player to actually do the move (drive, steer, boost, grab a pad,
-- jump, flip, hit the ball, score), shows the right buttons for keyboard / gamepad / touch,
-- and ticks off with a sound. Hard steps get a NEXT button after a while so nobody gets
-- stuck, and SKIP is always there. Starts automatically the first time a player presses
-- PLAY (remembered on the server), and again from HOW TO PLAY in the menu.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local ArenaConfig = require(Shared.ArenaConfig)
local NetRemotes = require(Shared.NetRemotes)
local Ctx = require(script.Parent.ClientContext)
local InputController = require(script.Parent.InputController)
local CarPhysicsController = require(script.Parent.CarPhysicsController)
local BallPredictionController = require(script.Parent.BallPredictionController)
local AudioController = require(script.Parent.AudioController)

local TutorialController = {}

local player = Players.LocalPlayer
local PANEL = Color3.fromRGB(14, 19, 34)
local INK = Color3.fromRGB(8, 11, 22)
local GOLD = Color3.fromRGB(255, 196, 72)
local GREEN = Color3.fromRGB(80, 220, 140)
local MUTED = Color3.fromRGB(150, 162, 192)
local HEAVY = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy)
local BOLD = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
local BODY = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)

type Step = {
	Title: string,
	Keys: { Keyboard: string, Gamepad: string, Touch: string },
	Help: string?,
	NextAfter: number?, -- seconds before a NEXT button appears
}

local function enemyGoal(): string
	return if Ctx.MyTeam == "Blue" then "ORANGE" else "BLUE"
end

local STEPS: { Step } = {
	{ Title = "DRIVE", Keys = { Keyboard = "Hold  W", Gamepad = "Hold  RT", Touch = "Push the stick up" }, Help = "Let's go for a drive!" },
	{ Title = "STEER", Keys = { Keyboard = "A  /  D", Gamepad = "Left stick", Touch = "Stick left / right" }, Help = "Turn left and right while you drive." },
	{ Title = "BOOST", Keys = { Keyboard = "Hold  Left Click", Gamepad = "Hold  B", Touch = "Hold  BOOST" }, Help = "Boost makes you super fast. Watch the gauge go down." },
	{ Title = "GRAB A BOOST PAD", Keys = { Keyboard = "Drive over it", Gamepad = "Drive over it", Touch = "Drive over it" }, Help = "Glowing yellow pads fill your boost. Follow the BOOST marker!", NextAfter = 25 },
	{ Title = "JUMP", Keys = { Keyboard = "Right Click", Gamepad = "A", Touch = "JUMP" }, Help = "Hop into the air." },
	{ Title = "FLIP", Keys = { Keyboard = "Right Click, then Right Click + W", Gamepad = "A, then A + stick", Touch = "JUMP, then JUMP + stick" }, Help = "Jump, then jump again while steering to do a flip.", NextAfter = 20 },
	{ Title = "HIT THE BALL", Keys = { Keyboard = "Drive into it", Gamepad = "Drive into it", Touch = "Drive into it" }, Help = "Follow the BALL arrow. Press Space (Y on a controller) to point your camera at the ball.", NextAfter = 35 },
	{ Title = "SCORE A GOAL", Keys = { Keyboard = "Hit it in!", Gamepad = "Hit it in!", Touch = "Hit it in!" }, Help = "", NextAfter = 45 },
}

local gui: ScreenGui
local card: Frame
local titleLabel: TextLabel
local keyLabel: TextLabel
local helpLabel: TextLabel
local stepLabel: TextLabel
local dots: { Frame } = {}
local check: TextLabel
local nextButton: TextButton
local doneCard: Frame
local padMarker: BillboardGui
local ballMarker: BillboardGui
local ballAnchor: Part
local request: RemoteEvent

local active = false
local index = 0
local stepStart = 0
local accum = 0
local advancing = false

local function corner(p: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = p
end

local function stroke(p: Instance, color: Color3, t: number)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = t
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = p
end

local function label(parent: Instance, name: string, size: UDim2, pos: UDim2, ts: number, color: Color3, font: Font): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.Size = size
	t.Position = pos
	t.BackgroundTransparency = 1
	t.TextColor3 = color
	t.FontFace = font
	t.TextSize = ts
	t.Text = ""
	t.Parent = parent
	return t
end

local function pillButton(parent: Instance, name: string, text: string, color: Color3, textColor: Color3, size: UDim2, pos: UDim2, anchor: Vector2): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.Text = text
	b.FontFace = HEAVY
	b.TextSize = 15
	b.TextColor3 = textColor
	b.BackgroundColor3 = color
	b.Size = size
	b.Position = pos
	b.AnchorPoint = anchor
	b.Parent = parent
	corner(b, 14)
	return b
end

local function inputKind(): string
	if InputController.IsTouch() then
		return "Touch"
	elseif InputController.IsGamepad() then
		return "Gamepad"
	end
	return "Keyboard"
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "Tutorial"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 8
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")

	card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = UDim2.new(0.5, 0, 0, 104)
	card.Size = UDim2.fromOffset(460, 150)
	card.BackgroundColor3 = PANEL
	card.BackgroundTransparency = 0.08
	card.Parent = gui
	corner(card, 16)
	stroke(card, GOLD, 2)
	local tag = Instance.new("Frame")
	tag.Name = "Tag"
	tag.AnchorPoint = Vector2.new(0, 0.5)
	tag.Position = UDim2.fromOffset(18, 0)
	tag.Size = UDim2.fromOffset(112, 24)
	tag.BackgroundColor3 = GOLD
	tag.Parent = card
	corner(tag, 12)
	local tagText = label(tag, "T", UDim2.fromScale(1, 1), UDim2.new(), 12, INK, HEAVY)
	tagText.Text = "HOW TO PLAY"
	stepLabel = label(card, "Step", UDim2.fromOffset(120, 18), UDim2.new(1, -138, 0, 14), 12, MUTED, BOLD)
	stepLabel.TextXAlignment = Enum.TextXAlignment.Right
	titleLabel = label(card, "Title", UDim2.new(1, -36, 0, 34), UDim2.fromOffset(18, 22), 28, Color3.new(1, 1, 1), HEAVY)
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	local keyChip = Instance.new("Frame")
	keyChip.Name = "KeyChip"
	keyChip.AutomaticSize = Enum.AutomaticSize.X
	keyChip.Size = UDim2.fromOffset(0, 32)
	keyChip.Position = UDim2.fromOffset(18, 62)
	keyChip.BackgroundColor3 = Color3.fromRGB(34, 42, 66)
	keyChip.Parent = card
	corner(keyChip, 8)
	stroke(keyChip, Color3.fromRGB(110, 130, 180), 1.5)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.Parent = keyChip
	keyLabel = label(keyChip, "Key", UDim2.fromScale(0, 1), UDim2.new(), 17, GOLD, HEAVY)
	keyLabel.AutomaticSize = Enum.AutomaticSize.X
	helpLabel = label(card, "Help", UDim2.new(1, -36, 0, 36), UDim2.fromOffset(18, 100), 15, Color3.fromRGB(215, 222, 240), BODY)
	helpLabel.TextXAlignment = Enum.TextXAlignment.Left
	helpLabel.TextYAlignment = Enum.TextYAlignment.Top
	helpLabel.TextWrapped = true
	check = label(card, "Check", UDim2.fromOffset(60, 60), UDim2.new(1, -24, 0, 44), 44, GREEN, HEAVY)
	check.AnchorPoint = Vector2.new(1, 0)
	check.Text = "OK!"
	check.TextSize = 30
	check.Visible = false
	-- progress dots
	local dotRow = Instance.new("Frame")
	dotRow.Name = "Dots"
	dotRow.BackgroundTransparency = 1
	dotRow.AnchorPoint = Vector2.new(0.5, 0)
	dotRow.Position = UDim2.new(0.5, 0, 1, 10)
	dotRow.Size = UDim2.fromOffset(#STEPS * 18, 10)
	dotRow.Parent = card
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 8)
	layout.Parent = dotRow
	for i = 1, #STEPS do
		local d = Instance.new("Frame")
		d.Name = tostring(i)
		d.LayoutOrder = i
		d.Size = UDim2.fromOffset(10, 10)
		d.BackgroundColor3 = Color3.fromRGB(60, 70, 100)
		d.Parent = dotRow
		corner(d, 5)
		dots[i] = d
	end
	-- skip + next
	local skip = pillButton(card, "Skip", "SKIP", Color3.fromRGB(34, 42, 66), MUTED, UDim2.fromOffset(70, 28), UDim2.new(1, -16, 1, 8), Vector2.new(1, 0))
	skip.TextSize = 12
	skip.Activated:Connect(function()
		TutorialController.Finish(false)
	end)
	nextButton = pillButton(card, "Next", "NEXT  >", GOLD, INK, UDim2.fromOffset(90, 28), UDim2.new(0, 16, 1, 8), Vector2.new(0, 0))
	nextButton.TextSize = 13
	nextButton.Visible = false
	nextButton.Activated:Connect(function()
		TutorialController.Complete()
	end)

	-- final card
	doneCard = Instance.new("Frame")
	doneCard.Name = "Done"
	doneCard.AnchorPoint = Vector2.new(0.5, 0.5)
	doneCard.Position = UDim2.fromScale(0.5, 0.42)
	doneCard.Size = UDim2.fromOffset(440, 210)
	doneCard.BackgroundColor3 = PANEL
	doneCard.Visible = false
	doneCard.Parent = gui
	corner(doneCard, 18)
	stroke(doneCard, GREEN, 2)
	local dt = label(doneCard, "Title", UDim2.new(1, 0, 0, 44), UDim2.fromOffset(0, 22), 34, GREEN, HEAVY)
	dt.Text = "YOU'RE READY!"
	local ds = label(doneCard, "Sub", UDim2.new(1, -40, 0, 64), UDim2.fromOffset(20, 72), 15, Color3.fromRGB(215, 222, 240), BODY)
	ds.TextWrapped = true
	ds.Name = "Sub"
	local go = pillButton(doneCard, "Go", "LET'S PLAY!", Color3.fromRGB(240, 120, 40), Color3.new(1, 1, 1), UDim2.fromOffset(200, 44), UDim2.new(0.5, 0, 1, -20), Vector2.new(0.5, 1))
	go.TextSize = 18
	go.Activated:Connect(function()
		doneCard.Visible = false
		gui.Enabled = false
	end)

	-- floating marker for the nearest ready boost pad
	padMarker = Instance.new("BillboardGui")
	padMarker.Name = "PadMarker"
	padMarker.Size = UDim2.fromOffset(90, 54)
	padMarker.StudsOffsetWorldSpace = Vector3.new(0, 7, 0)
	padMarker.AlwaysOnTop = true
	padMarker.Enabled = false
	padMarker.Parent = gui
	local mk = label(padMarker, "Text", UDim2.new(1, 0, 0, 26), UDim2.new(), 18, GOLD, HEAVY)
	mk.Text = "BOOST"
	mk.TextStrokeTransparency = 0.3
	local arrow = label(padMarker, "Arrow", UDim2.new(1, 0, 0, 26), UDim2.fromOffset(0, 24), 22, GOLD, HEAVY)
	arrow.Text = "V"
	arrow.TextStrokeTransparency = 0.3

	-- big bouncing arrow over the ball for the ball steps
	ballAnchor = Instance.new("Part")
	ballAnchor.Name = "TutorialBallAnchor"
	ballAnchor.Anchored = true
	ballAnchor.CanCollide = false
	ballAnchor.CanQuery = false
	ballAnchor.CanTouch = false
	ballAnchor.Transparency = 1
	ballAnchor.Size = Vector3.one
	ballAnchor.Parent = workspace
	ballMarker = padMarker:Clone()
	ballMarker.Name = "BallMarker"
	ballMarker.StudsOffsetWorldSpace = Vector3.new(0, 9, 0)
	ballMarker.Size = UDim2.fromOffset(110, 64)
	ballMarker.Adornee = ballAnchor
	ballMarker.Parent = gui
	local bt = ballMarker:FindFirstChild("Text") :: TextLabel
	bt.Text = "BALL"
	bt.TextColor3 = Color3.new(1, 1, 1)
	bt.TextSize = 22
	(ballMarker:FindFirstChild("Arrow") :: TextLabel).TextColor3 = Color3.new(1, 1, 1)
end

local function showStep(i: number)
	index = i
	stepStart = os.clock()
	accum = 0
	advancing = false
	local st = STEPS[i]
	titleLabel.Text = st.Title
	keyLabel.Text = (st.Keys :: any)[inputKind()]
	local help = st.Help or ""
	if st.Title == "SCORE A GOAL" then
		help = "Hit the ball into the " .. enemyGoal() .. " goal. Teammates can help!"
	end
	helpLabel.Text = help
	stepLabel.Text = string.format("STEP %d OF %d", i, #STEPS)
	check.Visible = false
	nextButton.Visible = false
	for k, d in dots do
		d.BackgroundColor3 = if k < i then GREEN elseif k == i then GOLD else Color3.fromRGB(60, 70, 100)
	end
	card.Position = UDim2.new(0.5, 0, 0, 90)
	TweenService:Create(card, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Position = UDim2.new(0.5, 0, 0, 104) }):Play()
end

function TutorialController.Complete()
	if not active or advancing then
		return
	end
	advancing = true
	check.Visible = true
	check.TextSize = 12
	TweenService:Create(check, TweenInfo.new(0.25, Enum.EasingStyle.Back), { TextSize = 30 }):Play()
	AudioController.Success()
	dots[index].BackgroundColor3 = GREEN
	task.delay(0.9, function()
		if not active then
			return
		end
		if index >= #STEPS then
			TutorialController.Finish(true)
		else
			showStep(index + 1)
		end
	end)
end

function TutorialController.Start()
	active = true
	-- the tutorial card replaces the controls card while it runs
	local hud = player.PlayerGui:FindFirstChild("HUD")
	local controls = hud and hud:FindFirstChild("Controls")
	if controls and controls:IsA("GuiObject") then
		controls.Visible = false
	end
	gui.Enabled = true
	card.Visible = true
	doneCard.Visible = false
	showStep(1)
end

function TutorialController.Finish(completed: boolean)
	active = false
	padMarker.Enabled = false
	ballMarker.Enabled = false
	card.Visible = false
	request:FireServer("TutorialDone")
	player:SetAttribute("TutorialDone", true)
	if completed then
		local sub = doneCard:FindFirstChild("Sub") :: TextLabel
		sub.Text = "Great driving! Tip: Space points your camera at the ball, and Tab shows the scoreboard. Open HOW TO PLAY in the menu any time."
		doneCard.Visible = true
		AudioController.Success()
	else
		gui.Enabled = false
	end
end

function TutorialController.IsActive(): boolean
	return active
end

-- called by the menu's PLAY button: first-timers get the tutorial automatically
function TutorialController.MaybeAutoStart()
	if not active and player:GetAttribute("TutorialDone") ~= true then
		TutorialController.Start()
	end
end

local function current(): string
	return if active and not advancing and STEPS[index] then STEPS[index].Title else ""
end

function TutorialController.Init()
	request = NetRemotes.Get("Request")
	build()
	CarPhysicsController.OnCarEvent(function(name: string, _s)
		local c = current()
		if c == "JUMP" and name == "Jump" then
			TutorialController.Complete()
		elseif c == "FLIP" and name == "Dodge" then
			TutorialController.Complete()
		end
	end)
	BallPredictionController.OnLocalHit(function()
		if current() == "HIT THE BALL" then
			TutorialController.Complete()
		end
	end)
	local ge = NetRemotes.Get("GameEvent") :: RemoteEvent
	ge.OnClientEvent:Connect(function(kind: string, data: any)
		local c = current()
		if kind == "Pad" and data.Car == Ctx.MyCarId and c == "GRAB A BOOST PAD" then
			TutorialController.Complete()
		elseif kind == "BallHit" and data.Car == Ctx.MyCarId and c == "HIT THE BALL" then
			TutorialController.Complete()
		elseif kind == "Goal" and c == "SCORE A GOAL" and data.Team == Ctx.MyTeam then
			TutorialController.Complete()
		end
	end)
end

function TutorialController.Render(dt: number)
	if not active then
		return
	end
	local st = STEPS[index]
	if not st then
		return
	end
	-- keys follow the device being used
	keyLabel.Text = (st.Keys :: any)[inputKind()]
	-- hide the card while the menu is open
	card.Visible = not Ctx.MenuOpen
	local s = Ctx.LocalCar
	local playing = Ctx.Phase == "Playing" and not Ctx.MenuOpen
	local c = current()
	if s and playing and c ~= "" then
		local speed = s.Velocity.Magnitude
		if c == "DRIVE" and speed > 25 then
			TutorialController.Complete()
		elseif c == "STEER" then
			if math.abs(Ctx.LocalInput.Steer) > 0.5 and speed > 8 then
				accum += dt
			end
			if accum > 0.8 then
				TutorialController.Complete()
			end
		elseif c == "BOOST" then
			if s.Boosting then
				accum += dt
			end
			if accum > 0.6 then
				TutorialController.Complete()
			end
		end
	end
	-- NEXT button for the tricky steps
	if st.NextAfter and os.clock() - stepStart > st.NextAfter and not advancing then
		nextButton.Visible = true
	end
	-- boost pad marker on the nearest ready pad
	local showPad = c == "GRAB A BOOST PAD" and s ~= nil and not Ctx.MenuOpen
	if showPad and s then
		local arena = workspace:FindFirstChild("Arena")
		local pads = arena and arena:FindFirstChild("BoostPads")
		local best: BasePart? = nil
		local bestD = math.huge
		if pads then
			local p = s.CFrame.Position
			for _, m in pads:GetChildren() do
				local base = m:FindFirstChild("Base") :: BasePart?
				if base and m:GetAttribute("Ready") == true then
					local d = (base.Position - p).Magnitude
					if d < bestD then
						best, bestD = base, d
					end
				end
			end
		end
		padMarker.Adornee = best
		padMarker.Enabled = best ~= nil
		local arrow = padMarker:FindFirstChild("Arrow") :: TextLabel?
		if arrow then
			arrow.Position = UDim2.fromOffset(0, 24 + math.sin(os.clock() * 6) * 4)
		end
	else
		padMarker.Enabled = false
	end
	local showBall = (c == "HIT THE BALL" or c == "SCORE A GOAL") and not Ctx.MenuOpen
	ballMarker.Enabled = showBall
	if showBall then
		ballAnchor.CFrame = CFrame.new(Ctx.BallRenderPos)
		local arrow = ballMarker:FindFirstChild("Arrow") :: TextLabel?
		if arrow then
			arrow.Position = UDim2.fromOffset(0, 24 + math.sin(os.clock() * 6) * 5)
		end
	end
	local _ = ArenaConfig
end

return TutorialController
