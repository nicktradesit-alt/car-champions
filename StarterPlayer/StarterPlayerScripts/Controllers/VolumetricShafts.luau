--!strict
-- VolumetricShafts: performance-safe fake light shafts. For every part tagged "FloodlightMount"
-- it lays 2-3 diagonal Beam cones (soft noise texture, additive) from just below the lens to the
-- pitch, and sways their far ends slowly. Client only; disabled entirely on the Low tier.

local CollectionService = game:GetService("CollectionService")

local VolumetricShafts = {}

local NOISE = "rbxasset://textures/particles/smoke_main.dds"
local LAYERS = {
	{ W0 = 6, W1 = 70, T0 = 0.86, Speed = 0.05, Off = Vector3.zero },
	{ W0 = 3, W1 = 38, T0 = 0.8, Speed = -0.08, Off = Vector3.new(3, 0, 2) },
	{ W0 = 10, W1 = 110, T0 = 0.93, Speed = 0.03, Off = Vector3.new(-4, 0, -3) },
}

type Shaft = { Far: Attachment, Base: Vector3, Phase: number, Beams: { Beam } }
local shafts: { Shaft } = {}
local folder: Folder? = nil
local enabled = true

local function farPoint(mount: BasePart): Vector3
	local o = mount.Position
	local d = mount.CFrame.LookVector
	if d.Y < -0.05 then
		local t = (0.5 - o.Y) / d.Y
		return o + d * math.min(t, 500)
	end
	return o + d * 250
end

function VolumetricShafts.Build()
	VolumetricShafts.Clear()
	local f = Instance.new("Folder")
	f.Name = "LightShafts"
	f.Parent = workspace
	folder = f
	for _, mount in CollectionService:GetTagged("FloodlightMount") do
		if not mount:IsA("BasePart") then
			continue
		end
		local main = mount:GetAttribute("Main") == true
		local nearA = Instance.new("Attachment")
		nearA.Name = "ShaftNear"
		nearA.Position = Vector3.new(0, -1, -1.6)
		nearA.Parent = mount
		local anchor = Instance.new("Part")
		anchor.Name = "ShaftEnd"
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CanTouch = false
		anchor.Transparency = 1
		anchor.Size = Vector3.one
		local base = farPoint(mount)
		anchor.Position = base
		anchor.Parent = f
		local farA = Instance.new("Attachment")
		farA.Parent = anchor
		local beams = {}
		for i, layer in LAYERS do
			if i == 3 and not main then
				break
			end
			local b = Instance.new("Beam")
			b.Name = "Shaft"
			b.Attachment0 = nearA
			b.Attachment1 = farA
			b.Texture = NOISE
			b.TextureMode = Enum.TextureMode.Stretch
			b.TextureLength = 1
			b.TextureSpeed = layer.Speed
			b.Width0 = layer.W0
			b.Width1 = layer.W1
			b.FaceCamera = true
			b.LightEmission = 1
			b.LightInfluence = 0
			b.Brightness = 1
			b.Segments = 6
			b.Color = ColorSequence.new(Color3.fromRGB(210, 222, 255), Color3.fromRGB(150, 170, 235))
			b.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, layer.T0),
				NumberSequenceKeypoint.new(0.55, math.min(1, layer.T0 + 0.07)),
				NumberSequenceKeypoint.new(1, 1),
			})
			b.Enabled = enabled
			b.Parent = anchor
			table.insert(beams, b)
		end
		table.insert(shafts, { Far = farA, Base = base, Phase = math.random() * math.pi * 2, Beams = beams })
	end
end

function VolumetricShafts.Clear()
	for _, s in shafts do
		for _, b in s.Beams do
			local a0 = b.Attachment0
			if a0 and a0.Name == "ShaftNear" then
				a0:Destroy()
			end
		end
	end
	table.clear(shafts)
	if folder then
		folder:Destroy()
		folder = nil
	end
end

-- Medium tier keeps only the core layer of each shaft.
function VolumetricShafts.SetLayers(n: number)
	for _, s in shafts do
		for i, b in s.Beams do
			b.Enabled = enabled and i <= n
		end
	end
end

function VolumetricShafts.SetEnabled(on: boolean)
	enabled = on
	for _, s in shafts do
		for _, b in s.Beams do
			b.Enabled = on
		end
	end
end

-- Slow sway of the far ends (a few studs) so the shafts breathe.
function VolumetricShafts.Update(_dt: number)
	if not enabled then
		return
	end
	local t = os.clock()
	for _, s in shafts do
		s.Far.WorldPosition = s.Base + Vector3.new(math.sin(t * 0.35 + s.Phase) * 6, 0, math.cos(t * 0.27 + s.Phase) * 4)
	end
end

return VolumetricShafts
