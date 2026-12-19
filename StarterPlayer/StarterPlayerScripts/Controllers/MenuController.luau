--!strict
-- MenuController: title screen shown on join and on M / MENU button. Live cinematic orbit of
-- the stadium behind a styled menu (Play, Free Play and Garage marked SOON, Settings), a
-- player card, a live-match ticker, and a Settings panel with Music / Effects / Crowd
-- volume sliders and the graphics tier. While the menu is open the car ignores input
-- and the HUD is hidden.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

local Shared = ReplicatedStorage.Shared
local ArenaConfig = require(Shared.ArenaConfig)
local MathUtil = require(Shared.MathUtil)
local Ctx = require(script.Parent.ClientContext)
local AudioController = require(script.Parent.AudioController)
local GraphicsController = require(script.Parent.GraphicsController)
local TutorialController = require(script.Parent.TutorialController)
local GarageController = require(script.Parent.GarageController)

local MenuController = {}

local player = Players.LocalPlayer
local BLUE = ArenaConfig.TeamColors.Blue
local ORANGE = ArenaConfig.TeamColors.Orange
local INK = Color3.fromRGB(8, 11, 22)
local PANEL = Color3.fromRGB(14, 19, 34)
local TEXT = Color3.fromRGB(232, 238, 250)
local MUTED = Color3.fromRGB(140, 152, 182)
local GOLD = Color3.fromRGB(255, 196, 72)

local DISPLAY = Font.new("rbxasset://fonts/families/Michroma.json", Enum.FontWeight.Regular)
local HEAVY = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy)
local BOLD = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
local BODY = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)

local gui: ScreenGui
local root: Frame
local settingsPanel: Frame
local menuButtonGui: ScreenGui
local liveLabel: TextLabel
local coinsLabel: TextLabel
local giftTag: Frame
local orbitT = 0
local hiddenGuis: { ScreenGui } = {}
local sliderSetters: { [string]: (number) -> () } = {}
local tierButtons: { [string]: TextButton } = {}

local function corner(p: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = p
end

local function stroke(p: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = p
	return s
end

local function gradient(p: Instance, a: Color3, b: Color3, rot: number, ta: number?, tb: number?): UIGradient
	local g = Instance.new("UIGradient")
	if a == BLUE and b == ORANGE then
		-- go through violet, not muddy green (gradients multiply the fill colour, so fill white)
		if p:IsA("GuiObject") then
			p.BackgroundColor3 = Color3.new(1, 1, 1)
		end
		g.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, a),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(176, 96, 220)),
			ColorSequenceKeypoint.new(1, b),
		})
	else
		g.Color = ColorSequence.new(a, b)
	end
	g.Rotation = rot
	if ta or tb then
		g.Transparency = NumberSequence.new(ta or 0, tb or 0)
	end
	g.Parent = p
	return g
end

local function box(parent: Instance, name: string, size: UDim2, pos: UDim2, color: Color3, transparency: number, anchor: Vector2?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = size
	f.Position = pos
	f.AnchorPoint = anchor or Vector2.zero
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transparency
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

local function label(parent: Instance, name: string, str: string, size: UDim2, pos: UDim2, textSize: number, color: Color3, font: Font, xAlign: Enum.TextXAlignment?): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.Text = str
	t.Size = size
	t.Position = pos
	t.BackgroundTransparency = 1
	t.TextColor3 = color
	t.FontFace = font
	t.TextSize = textSize
	t.TextXAlignment = xAlign or Enum.TextXAlignment.Left
	t.Parent = parent
	return t
end

---------------------------------------------------------------- menu buttons
local function menuButton(parent: Instance, order: number, title: string, sub: string, primary: boolean, soon: boolean, onClick: (() -> ())?): TextButton
	local h = if primary then 84 else 62
	local b = Instance.new("TextButton")
	b.Name = title
	b.Text = ""
	b.AutoButtonColor = false
	b.Size = UDim2.new(1, 0, 0, h)
	b.LayoutOrder = order
	b.BackgroundColor3 = if primary then ORANGE else PANEL
	b.BackgroundTransparency = if primary then 0 else 0.15
	b.BorderSizePixel = 0
	b.Parent = parent
	corner(b, 12)
	local st = stroke(b, if primary then Color3.fromRGB(255, 214, 150) else Color3.fromRGB(70, 86, 128), if primary then 2 else 1.5, if primary then 0.2 else 0.35)
	if primary then
		gradient(b, Color3.fromRGB(255, 150, 50), Color3.fromRGB(226, 84, 30), 0)
	end
	-- accent bar on the left edge
	local bar = box(b, "Accent", UDim2.new(0, 5, 1, -22), UDim2.new(0, 10, 0, 11), if primary then Color3.new(1, 1, 1) else BLUE, if primary then 0.15 else 0.1)
	corner(bar, 3)
	local content = box(b, "Content", UDim2.new(1, -36, 1, 0), UDim2.fromOffset(28, 0), INK, 1)
	label(content, "Title", title, UDim2.new(1, 0, 0, if primary then 40 else 30), UDim2.fromOffset(0, if primary then 10 else 6), if primary then 34 else 24, if soon then MUTED else Color3.new(1, 1, 1), HEAVY)
	label(content, "Sub", sub, UDim2.new(1, 0, 0, 18), UDim2.fromOffset(0, if primary then 52 else 37), 14, if primary then Color3.fromRGB(255, 236, 214) else MUTED, BODY)
	if soon then
		local tag = box(b, "Soon", UDim2.fromOffset(62, 24), UDim2.new(1, -14, 0.5, 0), GOLD, 0, Vector2.new(1, 0.5))
		corner(tag, 12)
		label(tag, "T", "SOON", UDim2.fromScale(1, 1), UDim2.new(), 13, INK, HEAVY, Enum.TextXAlignment.Center)
	else
		local arrow = label(b, "Arrow", ">", UDim2.fromOffset(30, h), UDim2.new(1, -40, 0, 0), if primary then 34 else 24, Color3.new(1, 1, 1), HEAVY, Enum.TextXAlignment.Center)
		arrow.TextTransparency = if primary then 0 else 0.5
	end
	local baseT = b.BackgroundTransparency
	b.MouseEnter:Connect(function()
		TweenService:Create(content, TweenInfo.new(0.15, Enum.EasingStyle.Quad), { Position = UDim2.fromOffset(38, 0) }):Play()
		TweenService:Create(st, TweenInfo.new(0.15), { Transparency = 0 }):Play()
		if not primary then
			TweenService:Create(b, TweenInfo.new(0.15), { BackgroundTransparency = 0.02 }):Play()
		end
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(content, TweenInfo.new(0.2, Enum.EasingStyle.Quad), { Position = UDim2.fromOffset(28, 0) }):Play()
		TweenService:Create(st, TweenInfo.new(0.2), { Transparency = if primary then 0.2 else 0.35 }):Play()
		TweenService:Create(b, TweenInfo.new(0.2), { BackgroundTransparency = baseT }):Play()
	end)
	b.Activated:Connect(function()
		if soon then
			local tag = b:FindFirstChild("Soon") :: Frame?
			if tag then
				tag.Size = UDim2.fromOffset(74, 28)
				TweenService:Create(tag, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Size = UDim2.fromOffset(62, 24) }):Play()
			end
		elseif onClick then
			onClick()
		end
	end)
	return b
end

---------------------------------------------------------------- settings
local function slider(parent: Instance, order: number, title: string, key: string)
	local row = box(parent, title, UDim2.new(1, 0, 0, 58), UDim2.new(), INK, 1)
	row.LayoutOrder = order
	label(row, "Title", title, UDim2.new(0.5, 0, 0, 22), UDim2.new(), 17, TEXT, BOLD)
	local value = label(row, "Value", "", UDim2.new(0.5, 0, 0, 22), UDim2.new(0.5, 0, 0, 0), 17, GOLD, HEAVY, Enum.TextXAlignment.Right)
	local track = Instance.new("TextButton")
	track.Name = "Track"
	track.Text = ""
	track.AutoButtonColor = false
	track:SetAttribute("NoClickSound", true)
	track.Size = UDim2.new(1, 0, 0, 12)
	track.Position = UDim2.fromOffset(0, 34)
	track.BackgroundColor3 = Color3.fromRGB(34, 42, 66)
	track.BorderSizePixel = 0
	track.Parent = row
	corner(track, 6)
	local fill = box(track, "Fill", UDim2.fromScale(0.5, 1), UDim2.new(), BLUE, 0)
	corner(fill, 6)
	gradient(fill, BLUE, ORANGE, 0)
	local knob = box(track, "Knob", UDim2.fromOffset(22, 22), UDim2.fromScale(0.5, 0.5), Color3.new(1, 1, 1), 0, Vector2.new(0.5, 0.5))
	corner(knob, 11)
	stroke(knob, GOLD, 2)
	local function set(v: number)
		v = math.clamp(v, 0, 1)
		fill.Size = UDim2.fromScale(v, 1)
		knob.Position = UDim2.fromScale(v, 0.5)
		value.Text = tostring(math.floor(v * 100 + 0.5)) .. "%"
	end
	sliderSetters[key] = set
	local dragging: InputObject? = nil
	local function fromX(x: number)
		local v = (x - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X)
		v = math.clamp(v, 0, 1)
		set(v)
		AudioController.SetVolume(key, v)
	end
	track.InputBegan:Connect(function(io: InputObject)
		if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then
			dragging = io
			fromX(io.Position.X)
		end
	end)
	UserInputService.InputChanged:Connect(function(io: InputObject)
		if dragging and (io.UserInputType == Enum.UserInputType.MouseMovement or io == dragging) then
			fromX(io.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(io: InputObject)
		if dragging and (io.UserInputType == Enum.UserInputType.MouseButton1 or io == dragging) then
			dragging = nil
			AudioController.Click()
		end
	end)
	set(AudioController.GetVolume(key))
end

local function refreshTiers()
	for tier, b in tierButtons do
		local on = Ctx.Graphics == tier
		b.BackgroundColor3 = if on then BLUE else Color3.fromRGB(34, 42, 66)
		b.TextColor3 = if on then Color3.new(1, 1, 1) else MUTED
	end
end

local function buildSettings()
	local dim = box(gui, "SettingsDim", UDim2.fromScale(1, 1), UDim2.new(), INK, 0.35)
	dim.Visible = false
	dim.ZIndex = 5
	local p = box(dim, "Panel", UDim2.fromOffset(460, 470), UDim2.fromScale(0.5, 0.5), PANEL, 0.02, Vector2.new(0.5, 0.5))
	corner(p, 18)
	stroke(p, Color3.fromRGB(80, 100, 150), 1.5, 0.2)
	local top = box(p, "TopBar", UDim2.new(1, -36, 0, 4), UDim2.fromOffset(18, 0), BLUE, 0)
	corner(top, 2)
	gradient(top, BLUE, ORANGE, 0)
	label(p, "Title", "SETTINGS", UDim2.new(1, -80, 0, 40), UDim2.fromOffset(28, 22), 26, Color3.new(1, 1, 1), DISPLAY)
	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.Text = "X"
	close.FontFace = HEAVY
	close.TextSize = 18
	close.TextColor3 = TEXT
	close.Size = UDim2.fromOffset(40, 40)
	close.Position = UDim2.new(1, -20, 0, 20)
	close.AnchorPoint = Vector2.new(1, 0)
	close.BackgroundColor3 = Color3.fromRGB(34, 42, 66)
	close.Parent = p
	corner(close, 20)
	close.Activated:Connect(function()
		dim.Visible = false
	end)
	local list = box(p, "List", UDim2.new(1, -56, 1, -96), UDim2.fromOffset(28, 80), INK, 1)
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 12)
	layout.Parent = list
	label(list, "AudioHead", "AUDIO", UDim2.new(1, 0, 0, 18), UDim2.new(), 13, MUTED, HEAVY).LayoutOrder = 0
	slider(list, 1, "Music", "Music")
	slider(list, 2, "Effects", "Effects")
	slider(list, 3, "Crowd", "Crowd")
	label(list, "GfxHead", "GRAPHICS", UDim2.new(1, 0, 0, 18), UDim2.new(), 13, MUTED, HEAVY).LayoutOrder = 4
	local seg = box(list, "Tiers", UDim2.new(1, 0, 0, 42), UDim2.new(), INK, 1)
	seg.LayoutOrder = 5
	for i, tier in { "Low", "Medium", "High" } do
		local b = Instance.new("TextButton")
		b.Name = tier
		b.Text = string.upper(tier)
		b.FontFace = HEAVY
		b.TextSize = 15
		b.AutoButtonColor = false
		b.Size = UDim2.new(1 / 3, -6, 1, 0)
		b.Position = UDim2.new((i - 1) / 3, 3, 0, 0)
		b.Parent = seg
		corner(b, 10)
		tierButtons[tier] = b
		b.Activated:Connect(function()
			GraphicsController.Apply(tier)
			refreshTiers()
		end)
	end
	local note = label(list, "Note", "Low runs best on older phones and laptops.", UDim2.new(1, 0, 0, 18), UDim2.new(), 13, MUTED, BODY)
	note.LayoutOrder = 6
	settingsPanel = dim
	refreshTiers()
end

---------------------------------------------------------------- build
local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "MainMenu"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = player:WaitForChild("PlayerGui")

	root = box(gui, "Root", UDim2.fromScale(1, 1), UDim2.new(), INK, 1)
	-- left wash so text reads over the live stadium, plus a soft bottom fade
	local wash = box(root, "Wash", UDim2.fromScale(0.62, 1), UDim2.new(), INK, 0)
	gradient(wash, INK, INK, 0, 0.05, 1)
	local bottom = box(root, "BottomFade", UDim2.new(1, 0, 0.3, 0), UDim2.fromScale(0, 1), INK, 0, Vector2.new(0, 1))
	gradient(bottom, INK, INK, -90, 0.2, 1)
	-- team colour light streaks
	local s1 = box(root, "StreakBlue", UDim2.new(0, 520, 0, 3), UDim2.new(0, -60, 0.24, 0), BLUE, 0)
	s1.Rotation = -8
	gradient(s1, BLUE, BLUE, 0, 1, 0)
	local s2 = box(root, "StreakOrange", UDim2.new(0, 420, 0, 3), UDim2.new(0, -40, 0.255, 0), ORANGE, 0)
	s2.Rotation = -8
	gradient(s2, ORANGE, ORANGE, 0, 1, 0)

	local col = box(root, "Column", UDim2.new(0, 430, 1, -80), UDim2.fromOffset(64, 60), INK, 1)
	local pad = Instance.new("UISizeConstraint")
	pad.MaxSize = Vector2.new(430, 900)
	pad.Parent = col
	-- shrink the column on short screens so every button fits
	local colScale = Instance.new("UIScale")
	colScale.Parent = col
	local function fitCol()
		local cam = workspace.CurrentCamera
		local h = if cam then cam.ViewportSize.Y else 800
		colScale.Scale = math.clamp((h - 40) / 760, 0.55, 1)
	end
	fitCol()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitCol)
	end

	-- logo
	local logo = box(col, "Logo", UDim2.new(1, 0, 0, 150), UDim2.new(), INK, 1)
	local kicker = label(logo, "Kicker", "ROCKET  CAR  SOCCER", UDim2.new(1, 0, 0, 20), UDim2.fromOffset(4, 0), 14, GOLD, HEAVY)
	kicker.TextTransparency = 0.05
	local car = label(logo, "Car", "CAR", UDim2.new(1, 0, 0, 50), UDim2.fromOffset(0, 22), 46, Color3.new(1, 1, 1), DISPLAY)
	car.TextStrokeTransparency = 1
	local champs = label(logo, "Champions", "CHAMPIONS", UDim2.new(1, 0, 0, 60), UDim2.fromOffset(0, 66), 50, Color3.new(1, 1, 1), DISPLAY)
	gradient(champs, Color3.fromRGB(120, 180, 255), Color3.fromRGB(255, 160, 80), 0)
	local underline = box(logo, "Underline", UDim2.new(0, 180, 0, 4), UDim2.fromOffset(4, 136), BLUE, 0)
	corner(underline, 2)
	gradient(underline, BLUE, ORANGE, 0)

	-- buttons
	local buttons = box(col, "Buttons", UDim2.new(1, 0, 0, 520), UDim2.fromOffset(0, 176), INK, 1)
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 12)
	layout.Parent = buttons
	menuButton(buttons, 1, "PLAY", "Jump into the live 3v3 match", true, false, function()
		MenuController.Close()
		TutorialController.MaybeAutoStart()
	end)
	menuButton(buttons, 2, "HOW TO PLAY", "Learn to drive, boost, jump and score", false, false, function()
		MenuController.Close()
		TutorialController.Start()
	end)
	menuButton(buttons, 3, "FREE PLAY", "Practice alone with endless boost", false, true)
	menuButton(buttons, 4, "GARAGE", "Supercars, trucks and paint", false, false, function()
		GarageController.Open("Cars")
	end)
	local crates = menuButton(buttons, 5, "CRATES", "Open crates to win new cars", false, false, function()
		GarageController.Open("Crates")
	end)
	giftTag = box(crates, "Gift", UDim2.fromOffset(118, 26), UDim2.new(1, -54, 0.5, 0), Color3.fromRGB(70, 205, 95), 0, Vector2.new(1, 0.5))
	corner(giftTag, 13)
	label(giftTag, "T", "FREE GIFT!", UDim2.fromScale(1, 1), UDim2.new(), 13, Color3.new(1, 1, 1), HEAVY, Enum.TextXAlignment.Center)
	giftTag.Visible = false
	menuButton(buttons, 6, "SETTINGS", "Sound volume and graphics", false, false, function()
		settingsPanel.Visible = true
		for key, set in sliderSetters do
			set(AudioController.GetVolume(key))
		end
		refreshTiers()
	end)

	-- player card (top right)
	local card = box(root, "PlayerCard", UDim2.fromOffset(330, 74), UDim2.new(1, -40, 0, 40), PANEL, 0.1, Vector2.new(1, 0))
	corner(card, 14)
	stroke(card, Color3.fromRGB(70, 86, 128), 1.5, 0.35)
	local avatar = Instance.new("ImageLabel")
	avatar.Name = "Avatar"
	avatar.Size = UDim2.fromOffset(54, 54)
	avatar.Position = UDim2.fromOffset(10, 10)
	avatar.BackgroundColor3 = Color3.fromRGB(34, 42, 66)
	avatar.Parent = card
	corner(avatar, 27)
	stroke(avatar, BLUE, 2)
	task.spawn(function()
		local ok, img = pcall(function()
			return Players:GetUserThumbnailAsync(math.max(player.UserId, 1), Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size150x150)
		end)
		if ok then
			avatar.Image = img
		end
	end)
	label(card, "Name", player.DisplayName, UDim2.new(1, -210, 0, 24), UDim2.fromOffset(76, 14), 19, Color3.new(1, 1, 1), HEAVY)
	label(card, "Sub", "Rookie  -  Season 1", UDim2.new(1, -210, 0, 18), UDim2.fromOffset(76, 40), 14, MUTED, BODY)
	-- coins
	local coinBox = box(card, "Coins", UDim2.fromOffset(116, 32), UDim2.new(1, -12, 0.5, 0), INK, 0.2, Vector2.new(1, 0.5))
	corner(coinBox, 16)
	stroke(coinBox, GOLD, 2)
	local coin = box(coinBox, "Coin", UDim2.fromOffset(22, 22), UDim2.new(0, 6, 0.5, 0), GOLD, 0, Vector2.new(0, 0.5))
	corner(coin, 11)
	stroke(coin, Color3.fromRGB(200, 130, 10), 2)
	label(coin, "C", "C", UDim2.fromScale(1, 1), UDim2.new(), 13, Color3.fromRGB(150, 90, 0), HEAVY, Enum.TextXAlignment.Center)
	coinsLabel = label(coinBox, "Amount", "...", UDim2.new(1, -36, 1, 0), UDim2.fromOffset(32, 0), 16, Color3.new(1, 1, 1), HEAVY)
	-- invite friends (Roblox's own invite window)
	local invite = Instance.new("TextButton")
	invite.Name = "Invite"
	invite.Text = "+  INVITE FRIENDS"
	invite.FontFace = HEAVY
	invite.TextSize = 16
	invite.TextColor3 = INK
	invite.BackgroundColor3 = GOLD
	invite.AnchorPoint = Vector2.new(1, 0)
	invite.Position = UDim2.new(1, -40, 0, 126)
	invite.Size = UDim2.fromOffset(330, 46)
	invite.Parent = root
	corner(invite, 12)
	invite.Activated:Connect(function()
		local SocialService = game:GetService("SocialService")
		local ok, can = pcall(function()
			return SocialService:CanSendGameInviteAsync(player)
		end)
		if ok and can then
			pcall(function()
				SocialService:PromptGameInvite(player)
			end)
		else
			invite.Text = "INVITES WORK ONCE THE GAME IS LIVE"
			invite.TextSize = 13
			task.delay(2.5, function()
				invite.Text = "+  INVITE FRIENDS"
				invite.TextSize = 16
			end)
		end
	end)

	-- live match ticker (bottom right)
	local live = box(root, "Live", UDim2.fromOffset(360, 74), UDim2.new(1, -40, 1, -36), PANEL, 0.1, Vector2.new(1, 1))
	corner(live, 14)
	stroke(live, Color3.fromRGB(70, 86, 128), 1.5, 0.35)
	local dot = box(live, "Dot", UDim2.fromOffset(10, 10), UDim2.fromOffset(18, 18), Color3.fromRGB(255, 70, 70), 0)
	corner(dot, 5)
	label(live, "Head", "LIVE MATCH", UDim2.new(1, -40, 0, 18), UDim2.fromOffset(36, 13), 13, MUTED, HEAVY)
	liveLabel = label(live, "Score", "", UDim2.new(1, -36, 0, 30), UDim2.fromOffset(18, 34), 20, Color3.new(1, 1, 1), HEAVY)
	liveLabel.RichText = true
	task.spawn(function()
		while dot.Parent do
			TweenService:Create(dot, TweenInfo.new(0.7), { BackgroundTransparency = 0.7 }):Play()
			task.wait(0.7)
			TweenService:Create(dot, TweenInfo.new(0.7), { BackgroundTransparency = 0 }):Play()
			task.wait(0.7)
		end
	end)

	local hint = label(root, "Hint", "Press ENTER to play   -   M opens this menu", UDim2.fromOffset(360, 18), UDim2.new(1, -40, 1, -120), 13, MUTED, BODY, Enum.TextXAlignment.Right)
	hint.AnchorPoint = Vector2.new(1, 1)

	buildSettings()

	-- small MENU button for when the menu is closed
	menuButtonGui = Instance.new("ScreenGui")
	menuButtonGui.Name = "MenuButton"
	menuButtonGui.ResetOnSpawn = false
	menuButtonGui.DisplayOrder = 6
	menuButtonGui.Enabled = false
	menuButtonGui.Parent = player.PlayerGui
	local mb = Instance.new("TextButton")
	mb.Name = "Menu"
	mb.Text = "MENU"
	mb.FontFace = BOLD
	mb.TextSize = 14
	mb.TextColor3 = Color3.fromRGB(220, 230, 245)
	mb.AnchorPoint = Vector2.new(1, 0)
	mb.Position = UDim2.new(1, -136, 0, 12)
	mb.Size = UDim2.fromOffset(76, 30)
	mb.BackgroundColor3 = Color3.fromRGB(18, 22, 36)
	mb.BackgroundTransparency = 0.2
	mb.Parent = menuButtonGui
	corner(mb, 8)
	stroke(mb, Color3.fromRGB(90, 110, 150), 1.5)
	mb.Activated:Connect(function()
		MenuController.Open()
	end)
end

---------------------------------------------------------------- open / close
local function setGameUI(visible: boolean)
	if not visible then
		table.clear(hiddenGuis)
		for _, name in { "HUD", "GraphicsUI" } do
			local g = player.PlayerGui:FindFirstChild(name) :: ScreenGui?
			if g and g.Enabled then
				g.Enabled = false
				table.insert(hiddenGuis, g)
			end
		end
	else
		for _, g in hiddenGuis do
			g.Enabled = true
		end
		table.clear(hiddenGuis)
	end
	menuButtonGui.Enabled = visible
end

function MenuController.Open()
	if Ctx.MenuOpen then
		return
	end
	Ctx.MenuOpen = true
	gui.Enabled = true
	settingsPanel.Visible = false
	setGameUI(false)
	root.Position = UDim2.fromOffset(-40, 0)
	TweenService:Create(root, TweenInfo.new(0.35, Enum.EasingStyle.Quart), { Position = UDim2.new() }):Play()
end

function MenuController.Close()
	if not Ctx.MenuOpen then
		return
	end
	Ctx.MenuOpen = false
	gui.Enabled = false
	setGameUI(true)
end

function MenuController.Init()
	build()
	gui.Enabled = false
	Ctx.MenuOpen = false
	MenuController.Open()
	UserInputService.InputBegan:Connect(function(io: InputObject, processed: boolean)
		if processed or GarageController.IsOpen() then
			return
		end
		if io.KeyCode == Enum.KeyCode.M then
			if Ctx.MenuOpen then
				if not settingsPanel.Visible then
					MenuController.Close()
				end
			else
				MenuController.Open()
			end
		elseif (io.KeyCode == Enum.KeyCode.Return or io.KeyCode == Enum.KeyCode.ButtonStart) and Ctx.MenuOpen and not settingsPanel.Visible then
			AudioController.Click()
			MenuController.Close()
			TutorialController.MaybeAutoStart()
		end
	end)
	local _ = ContextActionService
end

-- cinematic orbit + live ticker; returns true while the menu owns the camera
function MenuController.Render(dt: number): boolean
	if not Ctx.MenuOpen then
		return false
	end
	orbitT += dt * 0.045
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Scriptable
	local pos = Vector3.new(math.cos(orbitT) * 150, 34 + math.sin(orbitT * 0.7) * 8, math.sin(orbitT) * 205)
	local target = Vector3.new(math.cos(orbitT + 1.2) * 30, 10, math.sin(orbitT + 1.2) * 60)
	cam.CFrame = CFrame.lookAt(pos, target)
	cam.FieldOfView = 62
	local c = player:GetAttribute("Coins")
	coinsLabel.Text = if typeof(c) == "number" then tostring(c) else "..."
	giftTag.Visible = player:GetAttribute("ProfileReady") == true and GarageController.GiftLeft() <= 0
	local m = ReplicatedStorage:FindFirstChild("Match")
	if m then
		local blue = m:GetAttribute("BlueScore") or 0
		local orange = m:GetAttribute("OrangeScore") or 0
		local clock = (m:GetAttribute("Clock") :: number?) or 300
		local function hex(c: Color3): string
			return c:ToHex()
		end
		liveLabel.Text = string.format('<font color="#%s">BLUE %d</font>  -  <font color="#%s">%d ORANGE</font>   %s', hex(BLUE:Lerp(Color3.new(1, 1, 1), 0.3)), blue :: number, hex(ORANGE:Lerp(Color3.new(1, 1, 1), 0.2)), orange :: number, MathUtil.FormatClock(clock))
	end
	return true
end

return MenuController
