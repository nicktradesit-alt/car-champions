--!strict
-- GraphicsController: Low / Medium / High visual tiers. Auto-detected from the player's Roblox
-- graphics quality (and touch devices start on Medium), switchable with the GFX button.
--   Low:    no light shafts or flame trails, fewer particles, no shadows on secondary lights,
--           no crowd bounce, no FOV kick, softer bloom.
--   Medium: core trails, goal shockwaves, ball glow, single-layer shafts, balanced lighting.
--   High:   full floodlight beams, sparks, crowd bounce, dynamic bloom and FOV.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local Ctx = require(script.Parent.ClientContext)
local VolumetricShafts = require(script.Parent.VolumetricShafts)

local GraphicsController = {}

local ORDER = { "Low", "Medium", "High" }
local button: TextButton? = nil
local baseBloom = 0.4

local function detect(): string
	local ok, level = pcall(function()
		return UserSettings().GameSettings.SavedQualityLevel
	end)
	if ok and level and level ~= Enum.SavedQualitySetting.Automatic then
		local n = level.Value
		if n <= 3 then
			return "Low"
		elseif n <= 7 then
			return "Medium"
		end
		return "High"
	end
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "Medium"
	end
	return "High"
end

local function setSecondaryShadows(on: boolean)
	for _, d in workspace:GetDescendants() do
		if (d:IsA("SpotLight") or d:IsA("PointLight") or d:IsA("SurfaceLight")) and d:GetAttribute("Secondary") then
			d.Shadows = false -- secondary lights never cast shadows
			d.Enabled = on
		end
	end
end

function GraphicsController.Apply(tier: string)
	if not table.find(ORDER, tier) then
		tier = "High"
	end
	Ctx.Graphics = tier
	workspace:SetAttribute("GraphicsTier", tier)
	Players.LocalPlayer:SetAttribute("GraphicsTier", tier)
	VolumetricShafts.SetEnabled(tier ~= "Low")
	VolumetricShafts.SetLayers(if tier == "High" then 3 else 1)
	setSecondaryShadows(tier ~= "Low")
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
	if bloom then
		baseBloom = if tier == "Low" then 0.25 elseif tier == "Medium" then 0.35 else 0.4
		bloom.Intensity = baseBloom
		bloom.Size = if tier == "Low" then 16 else 24
	end
	if button then
		button.Text = "GFX: " .. string.upper(tier)
	end
end

function GraphicsController.Init()
	VolumetricShafts.Build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "GraphicsUI"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	local b = Instance.new("TextButton")
	b.Name = "GfxButton"
	b.AnchorPoint = Vector2.new(1, 0)
	b.Position = UDim2.new(1, -12, 0, 12)
	b.Size = UDim2.fromOffset(116, 30)
	b.BackgroundColor3 = Color3.fromRGB(18, 22, 36)
	b.BackgroundTransparency = 0.2
	b.TextColor3 = Color3.fromRGB(220, 230, 245)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 14
	b.AutoButtonColor = true
	b.Parent = gui
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = b
	local st = Instance.new("UIStroke")
	st.Color = Color3.fromRGB(90, 110, 150)
	st.Thickness = 1.5
	st.Parent = b
	button = b
	b.Activated:Connect(function()
		local i = table.find(ORDER, Ctx.Graphics) or 3
		GraphicsController.Apply(ORDER[(i % #ORDER) + 1])
	end)
	GraphicsController.Apply(detect())
end

-- High tier: bloom breathes up a little with speed.
function GraphicsController.Render(dt: number)
	VolumetricShafts.Update(dt)
	if Ctx.Graphics ~= "High" then
		return
	end
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
	local s = Ctx.LocalCar
	if bloom and s then
		local k = math.clamp((s.Velocity.Magnitude - 90) / 54, 0, 1)
		local target = baseBloom + 0.05 * k
		bloom.Intensity += (target - bloom.Intensity) * math.min(1, dt * 3)
	end
end

return GraphicsController
