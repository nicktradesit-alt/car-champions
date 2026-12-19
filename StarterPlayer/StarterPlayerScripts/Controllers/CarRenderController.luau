--!strict
-- CarRenderController: keeps the roster in sync, builds car models, receives snapshots and
-- renders remote cars with a 100 ms interpolation buffer. Name tags show a clear [BOT] badge.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local NetRemotes = require(Shared.NetRemotes)
local PhysicsConfig = require(Shared.PhysicsConfig)
local ArenaConfig = require(Shared.ArenaConfig)
local HitboxConfig = require(Shared.HitboxConfig)
local CarModelFactory = require(Shared.CarModelFactory)
local CarVisualBinder = require(Shared.CarVisualBinder)

local Ctx = require(script.Parent.ClientContext)
local BallPredictionController = require(script.Parent.BallPredictionController)
local CarPhysicsController = require(script.Parent.CarPhysicsController)

local CarRenderController = {}
local models: { [number]: Model } = {}
local hitboxViz: { [number]: BasePart } = {}
local carsFolder: Folder
local player = Players.LocalPlayer
local snapshotListeners: { () -> () } = {}
local prevLook: { [number]: Vector3 } = {}

function CarRenderController.OnSnapshot(fn: () -> ())
	table.insert(snapshotListeners, fn)
end

function CarRenderController.Model(id: number): Model?
	return models[id]
end

local function nameTag(model: Model, entry: ClientContext_Entry)
	local root = model.PrimaryPart :: BasePart
	local gui = Instance.new("BillboardGui")
	gui.Name = "NameTag"
	gui.Size = UDim2.fromOffset(200, 34)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 4.5, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 400
	gui.LightInfluence = 0
	gui.Adornee = root
	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(1, 1)
	holder.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 4)
	layout.Parent = holder
	local teamCol = ArenaConfig.TeamColors[entry.Team] or Color3.new(1, 1, 1)
	if entry.IsBot then
		local badge = Instance.new("TextLabel")
		badge.Name = "BotBadge"
		badge.Size = UDim2.fromOffset(34, 18)
		badge.BackgroundColor3 = Color3.fromRGB(70, 80, 100)
		badge.Text = "BOT"
		badge.TextColor3 = Color3.new(1, 1, 1)
		badge.Font = Enum.Font.GothamBlack
		badge.TextSize = 11
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 5)
		c.Parent = badge
		badge.Parent = holder
	end
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromOffset(150, 22)
	label.AutomaticSize = Enum.AutomaticSize.X
	label.BackgroundTransparency = 1
	label.Text = (string.gsub(entry.Name, "^%[BOT%] ", ""))
	label.TextColor3 = teamCol
	label.TextStrokeTransparency = 0.4
	label.Font = Enum.Font.GothamBold
	label.TextSize = 16
	label.Parent = holder
	gui.Parent = model
end

type ClientContext_Entry = typeof(Ctx.Roster[1])

local function addEntry(cfg: Instance)
	if not cfg:IsA("Configuration") then
		return
	end
	local id = cfg:GetAttribute("Id") :: number
	local entry = {
		Id = id,
		Name = cfg:GetAttribute("Name") :: string,
		Team = cfg:GetAttribute("Team") :: string,
		IsBot = cfg:GetAttribute("IsBot") :: boolean,
		Hitbox = cfg:GetAttribute("Hitbox") :: string,
		Body = cfg:GetAttribute("Body") :: string,
		UserId = cfg:GetAttribute("UserId") :: number,
		Config = cfg,
	}
	Ctx.Roster[id] = entry
	if entry.UserId == player.UserId and not entry.IsBot then
		Ctx.MyCarId = id
		Ctx.MyTeam = entry.Team
	end
	local teamCol = ArenaConfig.TeamColors[entry.Team] or Color3.new(1, 1, 1)
	local function build()
		local paint = cfg:GetAttribute("Paint")
		local body = (cfg:GetAttribute("Body") :: string?) or entry.Body
		entry.Body = body
		local model = CarModelFactory.Build(body, entry.Hitbox, teamCol, {
			Team = entry.Team,
			Primary = if typeof(paint) == "Color3" then paint else nil,
		})
		model.Name = "Car_" .. id
		nameTag(model, entry)
		if id == Ctx.MyCarId then
			local tag = model:FindFirstChild("NameTag") :: BillboardGui?
			if tag then
				tag.Enabled = false
			end
		end
		local old = models[id]
		if old then
			-- keep the current pose so a garage swap doesn't pop the car to the origin
			model:PivotTo(old:GetPivot())
			local viz = old:FindFirstChild("HitboxViz")
			if viz then
				viz.Parent = model
			end
			old:Destroy()
		end
		model.Parent = workspace:FindFirstChild("Cars") or workspace
		models[id] = model
	end
	build()
	-- garage changes (body or paint) rebuild the model live
	local pending = false
	local function rebuildSoon()
		if pending then
			return
		end
		pending = true
		task.defer(function()
			pending = false
			if Ctx.Roster[id] == entry and cfg.Parent then
				build()
			end
		end)
	end
	cfg:GetAttributeChangedSignal("Body"):Connect(rebuildSoon)
	cfg:GetAttributeChangedSignal("Paint"):Connect(rebuildSoon)
	local model = models[id]
	-- hitbox debug overlay (hidden until F2 / training toggle)
	local hb = HitboxConfig.Get(entry.Hitbox)
	local box = Instance.new("Part")
	box.Name = "HitboxViz"
	box.Size = hb.Size
	box.Transparency = 1
	box.Anchored = true
	box.CanCollide = false
	box.CanQuery = false
	box.CanTouch = false
	local sel = Instance.new("SelectionBox")
	sel.Adornee = box
	sel.LineThickness = 0.05
	sel.Color3 = Color3.fromRGB(0, 255, 120)
	sel.Visible = false
	sel.Parent = box
	box.Parent = model
	hitboxViz[id] = box
end

local function removeEntry(cfg: Instance)
	local id = cfg:GetAttribute("Id") :: number?
	if not id then
		return
	end
	Ctx.Roster[id] = nil
	Ctx.RemoteRender[id] = nil
	if models[id] then
		models[id]:Destroy()
		models[id] = nil
	end
	hitboxViz[id] = nil
	if id == Ctx.MyCarId then
		Ctx.MyCarId = 0
		Ctx.LocalCar = nil
	end
end

local function onSnapshot(buf: any)
	if typeof(buf) ~= "buffer" then
		return
	end
	local ok, t, ball, cars = pcall(NetRemotes.DecodeSnapshot, buf)
	if not ok then
		return
	end
	table.insert(Ctx.Snapshots, { T = t, Cars = cars })
	while #Ctx.Snapshots > 20 do
		table.remove(Ctx.Snapshots, 1)
	end
	BallPredictionController.OnSnapshot(t, ball)
	local mine = cars[Ctx.MyCarId]
	if mine then
		CarPhysicsController.OnOwnSnapshot(mine)
	end
	for _, fn in snapshotListeners do
		fn()
	end
end

function CarRenderController.Init()
	local f = Instance.new("Folder")
	f.Name = "Cars"
	f.Parent = workspace
	local match = ReplicatedStorage:WaitForChild("Match")
	carsFolder = match:WaitForChild("Cars") :: Folder
	for _, c in carsFolder:GetChildren() do
		addEntry(c)
	end
	carsFolder.ChildAdded:Connect(function(c)
		-- attributes replicate with the instance; small wait guards older clients
		if c:GetAttribute("Id") == nil then
			c:GetAttributeChangedSignal("Id"):Wait()
		end
		addEntry(c)
	end)
	carsFolder.ChildRemoved:Connect(removeEntry)
	;(NetRemotes.Get("Snapshot") :: UnreliableRemoteEvent).OnClientEvent:Connect(onSnapshot)
end

-- Interpolated remote car state at render time.
local function sample(id: number, renderT: number)
	local snaps = Ctx.Snapshots
	local a, b = nil :: any, nil :: any
	for i = #snaps, 1, -1 do
		if snaps[i].T <= renderT then
			a = snaps[i]
			b = snaps[i + 1]
			break
		end
	end
	if not a then
		a = snaps[1]
	end
	if not a then
		return nil
	end
	local ca = a.Cars[id]
	if not ca then
		return nil
	end
	if b and b.Cars[id] then
		local cb = b.Cars[id]
		local alpha = math.clamp((renderT - a.T) / math.max(b.T - a.T, 1e-3), 0, 1)
		return {
			CFrame = ca.CFrame:Lerp(cb.CFrame, alpha),
			Velocity = ca.Velocity:Lerp(cb.Velocity, alpha),
			Boosting = cb.Boosting,
			Supersonic = cb.Supersonic,
			Demolished = cb.Demolished,
			Grounded = cb.Grounded,
		}
	end
	-- extrapolate briefly past the newest snapshot
	local ex = math.clamp(renderT - a.T, 0, 0.15)
	return {
		CFrame = ca.CFrame + ca.Velocity * ex,
		Velocity = ca.Velocity,
		Boosting = ca.Boosting,
		Supersonic = ca.Supersonic,
		Demolished = ca.Demolished,
		Grounded = ca.Grounded,
	}
end

local function setHidden(model: Model, hidden: boolean)
	if model:GetAttribute("Hidden") == hidden then
		return
	end
	model:SetAttribute("Hidden", hidden)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "HitboxViz" and d.Name ~= "Root" then
			d.LocalTransparencyModifier = if hidden then 1 else 0
		elseif d:IsA("BillboardGui") then
			d.Enabled = not hidden and model.Name ~= "Car_" .. Ctx.MyCarId
		end
	end
end

function CarRenderController.Render(_dt: number)
	local renderT = workspace:GetServerTimeNow() - PhysicsConfig.InterpDelay
	for id, model in models do
		local root = model.PrimaryPart
		if not root then
			continue
		end
		if id == Ctx.MyCarId and Ctx.LocalCar then
			local s = Ctx.LocalCar
			root.CFrame = Ctx.LocalRenderCF
			setHidden(model, s.Demolished)
			Ctx.RemoteRender[id] = {
				CFrame = Ctx.LocalRenderCF,
				Velocity = s.Velocity,
				Boosting = s.Boosting,
				Supersonic = s.Supersonic,
				Demolished = s.Demolished,
				Grounded = s.Grounded,
			}
		else
			local st = sample(id, renderT)
			if st then
				root.CFrame = st.CFrame
				setHidden(model, st.Demolished)
				Ctx.RemoteRender[id] = st
			end
		end
		local rs = Ctx.RemoteRender[id]
		if rs and model:GetAttribute("Mesh") then
			local cf = root.CFrame
			local fwd = rs.Velocity:Dot(cf.LookVector)
			local prev = prevLook[id]
			local yawRate = 0
			if prev and _dt > 0 then
				yawRate = prev:Cross(cf.LookVector):Dot(cf.UpVector) / _dt
			end
			prevLook[id] = cf.LookVector
			-- own car steers from real input; others estimate it from yaw rate
			local steer = if id == Ctx.MyCarId then Ctx.LocalInput.Steer else math.clamp(-yawRate * 0.35, -1, 1)
			CarVisualBinder.Update(model, _dt, { Forward = fwd, Steer = steer, Grounded = rs.Grounded, Boosting = rs.Boosting and not rs.Demolished })
		end
		local viz = hitboxViz[id]
		if viz then
			local entry = Ctx.Roster[id]
			local hb = HitboxConfig.Get(if entry then entry.Hitbox else nil)
			viz.CFrame = root.CFrame * CFrame.new(hb.Offset)
			local sel = viz:FindFirstChildOfClass("SelectionBox")
			if sel then
				sel.Visible = Ctx.Debug
			end
		end
	end
end

return CarRenderController
