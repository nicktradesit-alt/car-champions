--!strict
-- SpeedLinesController: radial screen-edge speed streaks that fade in near supersonic.
-- Medium and High tiers only.

local Players = game:GetService("Players")
local Ctx = require(script.Parent.ClientContext)

local SpeedLinesController = {}

local COUNT = 26
local lines: { Frame } = {}
local angles: { number } = {}
local holder: Frame
local timer = 0

function SpeedLinesController.Init()
	local gui = Instance.new("ScreenGui")
	gui.Name = "SpeedLines"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -1
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	holder = Instance.new("Frame")
	holder.Size = UDim2.fromScale(1, 1)
	holder.BackgroundTransparency = 1
	holder.Parent = gui
	for i = 1, COUNT do
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.BorderSizePixel = 0
		f.BackgroundColor3 = Color3.fromRGB(225, 235, 255)
		f.BackgroundTransparency = 1
		local grad = Instance.new("UIGradient")
		grad.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.6, 0.3), NumberSequenceKeypoint.new(1, 0) })
		grad.Parent = f
		f.Parent = holder
		lines[i] = f
		angles[i] = (i / COUNT) * math.pi * 2
	end
end

local function place(i: number)
	local f = lines[i]
	local a = angles[i] + (math.random() - 0.5) * 0.2
	local r = 0.42 + math.random() * 0.08 -- distance from centre as a fraction of the screen
	local len = 90 + math.random() * 140
	f.Size = UDim2.fromOffset(len, 2)
	f.Position = UDim2.fromScale(0.5 + math.cos(a) * r * 1.15, 0.5 + math.sin(a) * r)
	f.Rotation = math.deg(a)
end

function SpeedLinesController.Render(dt: number)
	local s = Ctx.LocalCar
	local k = 0
	if s and Ctx.Graphics ~= "Low" then
		k = math.clamp((s.Velocity.Magnitude - 115) / 25, 0, 1)
	end
	holder.Visible = k > 0
	if k <= 0 then
		return
	end
	timer += dt
	local reshuffle = timer > 0.06
	if reshuffle then
		timer = 0
	end
	for i, f in lines do
		if reshuffle and math.random() < 0.5 then
			place(i)
		end
		f.BackgroundTransparency = 1 - 0.45 * k * (0.5 + math.random() * 0.5)
	end
end

return SpeedLinesController
