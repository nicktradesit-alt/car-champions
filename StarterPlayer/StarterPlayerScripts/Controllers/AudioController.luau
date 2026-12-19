--!strict
-- AudioController: every game sound. Three mix groups (Music / Effects / Crowd) kept at
-- moderate levels, per-car engine + boost loops (3D), ball hits and bounces, bumps, demos,
-- pad pickups, kickoff countdown beeps, goal blast + cheer + sting, crowd bed that swells
-- near the goals, a shuffled music playlist that ducks during play, and UI clicks for
-- every button. Sounds come from the free Roblox Creator Store (Roblox, ProSoundEffects,
-- APM Music) so they are licensed for use in games.

local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local NetRemotes = require(Shared.NetRemotes)
local CarVisualBinder = require(Shared.CarVisualBinder)
local Ctx = require(script.Parent.ClientContext)
local CarRenderController = require(script.Parent.CarRenderController)
local BallPredictionController = require(script.Parent.BallPredictionController)
local CarPhysicsController = require(script.Parent.CarPhysicsController)

local function id(n: number): string
	return "rbxassetid://" .. tostring(n)
end

local SFX = {
	Engine = id(80317022777602), -- Roblox Resources: Car-Engine-Loop
	BoostLoop = id(73745610993816), -- seamless turbine loop (pitched up as rocket hiss)
	BoostStart = id(12222095), -- Roblox: Rocket whoosh
	Jump = id(15675028888), -- Roblox UI Whoosh 02
	Dodge = id(15674975792), -- Roblox UI Whoosh 03
	Kicks = { id(9119327493), id(9119326824), id(9119322076) }, -- ProSoundEffects ball kicks
	Bounce = id(9119322058), -- ProSoundEffects kick bounce
	Post = id(9116673678), -- ProSoundEffects metal impact scrape
	Bump = id(9116547012), -- ProSoundEffects metal crash 9
	Demo = id(9116546326), -- ProSoundEffects metal crash 2
	Pad = id(15675055424), -- Roblox UI Cute Pop
	Beep = id(15675085146), -- Roblox UI Indicator
	GoalBlast = id(9119783907), -- ProSoundEffects synth blast
	GoalSting = id(9038652624), -- APM: Big Hair Rock hit 3
	Cheer = id(9120973900), -- ProSoundEffects crowd cheers
	CrowdBed = id(9119562527), -- ProSoundEffects stadium crowd
	Click = id(15675032796), -- Roblox UI Small Click
	Hover = id(15675059323), -- Roblox UI Bright Click
	Pulse = id(9120769331), -- ProSoundEffects wind whoosh / soft boom
	Success = id(15675043410), -- Roblox UI Tonal Stinger
}
-- long source files trimmed to a short one-shot (seconds), with a quick fade
local MAXLEN: { [string]: number } = {
	[SFX.BoostStart] = 1.1,
	[SFX.Beep] = 0.55,
	[SFX.Pad] = 0.8,
	[SFX.Bump] = 1.2,
	[SFX.GoalBlast] = 5,
	[SFX.Cheer] = 9,
	[SFX.Pulse] = 1.6,
	[SFX.Success] = 1.5,
}
local TweenService = game:GetService("TweenService")

local MUSIC = { id(9045909463), id(1842186007), id(1846743916), id(9043171470), id(9045090425) } -- APM Music

local DEFAULTS = { Music = 0.35, Effects = 0.6, Crowd = 0.45 }

local AudioController = {}

local groups: { [string]: SoundGroup } = {}
local root: Folder
local templates: { [string]: Sound } = {}
local carSounds: { [number]: { Model: Model, Engine: Sound, Boost: Sound } } = {}
local crowdBed: Sound
local music: Sound
local musicIndex = 0
local lastLocalHit = 0
local wasBoosting = false
local musicDuck = 1

local function group(name: string, vol: number): SoundGroup
	local g = SoundService:FindFirstChild("CC_" .. name) :: SoundGroup?
	if not g then
		local ng = Instance.new("SoundGroup")
		ng.Name = "CC_" .. name
		ng.Parent = SoundService
		g = ng
	end
	local sg = g :: SoundGroup
	sg.Volume = vol
	groups[name] = sg
	return sg
end

local function make(soundId: string, grp: string, vol: number, parent: Instance?): Sound
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = vol
	s.SoundGroup = groups[grp]
	s.Parent = parent or root
	return s
end

-- one-shot sound; 2D unless a world position is given
local function play(soundId: string, grp: string, vol: number, pitch: number?, pos: Vector3?, range: number?)
	local s: Sound
	local holder: Instance? = nil
	if pos then
		local a = Instance.new("Attachment")
		a.WorldPosition = pos
		a.Parent = workspace.Terrain
		holder = a
		s = make(soundId, grp, vol, a)
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance = 25
		s.RollOffMaxDistance = range or 300
	else
		s = make(soundId, grp, vol)
	end
	s.PlaybackSpeed = pitch or 1
	s:Play()
	local maxLen = MAXLEN[soundId]
	if maxLen then
		task.delay(maxLen, function()
			if s.Parent then
				TweenService:Create(s, TweenInfo.new(0.25), { Volume = 0 }):Play()
			end
		end)
	end
	s.Ended:Once(function()
		if holder then
			holder:Destroy()
		else
			s:Destroy()
		end
	end)
	task.delay(12, function()
		if holder and holder.Parent then
			holder:Destroy()
		elseif s.Parent then
			s:Destroy()
		end
	end)
end

local function rand(a: number, b: number): number
	return a + math.random() * (b - a)
end

local function ensureCar(carId: number, model: Model)
	local cur = carSounds[carId]
	if cur and cur.Model == model and cur.Engine.Parent then
		return cur
	end
	if cur then
		cur.Engine:Destroy()
		cur.Boost:Destroy()
	end
	local rp = model.PrimaryPart
	if not rp then
		return nil
	end
	local mine = carId == Ctx.MyCarId
	local e = make(SFX.Engine, "Effects", 0, rp)
	e.Name = "EngineSound"
	e.Looped = true
	e.RollOffMode = Enum.RollOffMode.InverseTapered
	e.RollOffMinDistance = if mine then 30 else 12
	e.RollOffMaxDistance = 160
	e:Play()
	local b = make(SFX.BoostLoop, "Effects", 0, rp)
	b.Name = "BoostSound"
	b.Looped = true
	b.PlaybackSpeed = 1.7
	b.RollOffMode = Enum.RollOffMode.InverseTapered
	b.RollOffMinDistance = if mine then 30 else 12
	b.RollOffMaxDistance = 160
	b:Play()
	local entry = { Model = model, Engine = e, Boost = b }
	carSounds[carId] = entry
	return entry
end

local function nextTrack()
	if #MUSIC == 0 then
		return
	end
	local n = musicIndex
	while #MUSIC > 1 and n == musicIndex do
		n = math.random(1, #MUSIC)
	end
	musicIndex = n
	music.SoundId = MUSIC[n]
	music.TimePosition = 0
	music:Play()
end

local function countdownBeeps(goAt: number)
	for k = 3, 1, -1 do
		local wait = goAt - k - workspace:GetServerTimeNow()
		if wait > -0.2 then
			task.delay(math.max(wait, 0), function()
				play(SFX.Beep, "Effects", 0.35, 1)
			end)
		end
	end
end

function AudioController.SetVolume(name: string, v: number)
	local g = groups[name]
	if g then
		local vv = math.clamp(v, 0, 1)
		Players.LocalPlayer:SetAttribute("Vol" .. name, vv)
		if name == "Music" then
			g.Volume = vv * musicDuck
		else
			g.Volume = vv
		end
	end
end

function AudioController.GetVolume(name: string): number
	local v = Players.LocalPlayer:GetAttribute("Vol" .. name)
	return if typeof(v) == "number" then v else (DEFAULTS :: any)[name] or 0.5
end

function AudioController.Success()
	play(SFX.Success, "Effects", 0.35, 1)
end

function AudioController.Click()
	play(SFX.Click, "Effects", 0.4, rand(0.97, 1.05))
end

local function hookButton(b: Instance)
	if b:IsA("GuiButton") and b:GetAttribute("NoClickSound") ~= true then
		b.Activated:Connect(AudioController.Click)
	end
end

function AudioController.Init()
	root = Instance.new("Folder")
	root.Name = "CC_Audio"
	root.Parent = SoundService
	for name, vol in DEFAULTS do
		group(name, vol)
	end
	for name in DEFAULTS do
		AudioController.SetVolume(name, AudioController.GetVolume(name))
	end

	-- preload everything once, quietly
	local pre: { Instance } = {}
	for k, v in SFX do
		if typeof(v) == "string" then
			local s = Instance.new("Sound")
			s.SoundId = v
			templates[k] = s
			table.insert(pre, s)
		end
	end
	for _, k in SFX.Kicks do
		local s = Instance.new("Sound")
		s.SoundId = k
		table.insert(pre, s)
	end
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(pre)
		end)
	end)

	crowdBed = make(SFX.CrowdBed, "Crowd", 0.3)
	crowdBed.Name = "CrowdBed"
	crowdBed.Looped = true
	crowdBed:Play()

	music = make(MUSIC[1], "Music", 0.5)
	music.Name = "Music"
	music.Ended:Connect(nextTrack)
	nextTrack()

	-- every button in the UI gets a click (including menus built later)
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
	for _, d in pg:GetDescendants() do
		hookButton(d)
	end
	pg.DescendantAdded:Connect(hookButton)

	local ge = NetRemotes.Get("GameEvent") :: RemoteEvent
	ge.OnClientEvent:Connect(function(kind: string, data: any)
		if kind == "BallHit" then
			if data.Car == Ctx.MyCarId and os.clock() - lastLocalHit < 0.3 then
				return -- already played from local prediction
			end
			local st = math.clamp((data.Strength or 20) / 160, 0, 1)
			play(SFX.Kicks[math.random(1, #SFX.Kicks)], "Effects", 0.25 + 0.45 * st, rand(0.92, 1.06), data.Point, 350)
		elseif kind == "BallBounce" then
			local sp = data.Speed or 0
			if data.Post then
				play(SFX.Post, "Effects", 0.45, rand(0.95, 1.05), data.Point, 350)
			elseif sp > 18 then
				play(SFX.Bounce, "Effects", math.clamp(sp / 200, 0.12, 0.45), rand(0.9, 1.05), data.Point, 300)
			end
		elseif kind == "Bump" then
			play(SFX.Bump, "Effects", 0.3, rand(1.0, 1.15), data.Point, 220)
		elseif kind == "Demo" then
			local mine = data.Victim == Ctx.MyCarId or data.Attacker == Ctx.MyCarId
			play(SFX.Demo, "Effects", if mine then 0.55 else 0.4, rand(0.95, 1.05), data.Position, 300)
		elseif kind == "Pad" then
			if data.Car == Ctx.MyCarId then
				play(SFX.Pad, "Effects", if data.Big then 0.4 else 0.25, if data.Big then 0.8 else 1.15)
			end
		elseif kind == "Pulse" then
			play(SFX.Pulse, "Effects", if data.Car == Ctx.MyCarId then 0.4 else 0.3, 1.15, data.Position, 260)
		elseif kind == "Countdown" then
			countdownBeeps(data.GoAt)
		elseif kind == "Go" then
			play(SFX.Beep, "Effects", 0.45, 1.5)
		elseif kind == "Goal" then
			play(SFX.GoalBlast, "Effects", 0.5, 1, data.Position, 600)
			play(SFX.GoalSting, "Music", 0.7, 1)
			play(SFX.Cheer, "Crowd", 0.6, 1)
		elseif kind == "MatchEnd" then
			play(SFX.Cheer, "Crowd", 0.5, 0.95)
		end
	end)
	BallPredictionController.OnLocalHit(function(info)
		lastLocalHit = os.clock()
		local st = math.clamp(info.Strength / 160, 0, 1)
		play(SFX.Kicks[math.random(1, #SFX.Kicks)], "Effects", 0.3 + 0.45 * st, rand(0.92, 1.06), info.Point, 350)
	end)
	CarPhysicsController.OnCarEvent(function(name: string, _s)
		if name == "Jump" then
			play(SFX.Jump, "Effects", 0.18, rand(1.1, 1.2))
		elseif name == "DoubleJump" then
			play(SFX.Jump, "Effects", 0.18, rand(1.3, 1.4))
		elseif name == "Dodge" then
			play(SFX.Dodge, "Effects", 0.25, rand(1.0, 1.1))
		end
	end)
end

function AudioController.Render(dt: number)
	-- per-car engine and boost loops
	local seen: { [number]: boolean } = {}
	for carId, st in Ctx.RemoteRender do
		local model = CarRenderController.Model(carId)
		if model then
			local cs = ensureCar(carId, model)
			if cs then
				seen[carId] = true
				local mine = carId == Ctx.MyCarId
				local vel = if mine and Ctx.LocalCar then Ctx.LocalCar.Velocity else st.Velocity
				local speed = vel.Magnitude
				local k = math.clamp(speed / 140, 0, 1)
				local alive = not st.Demolished
				local throttle = if mine then math.abs(Ctx.LocalInput.Throttle) else 0.6
				local targetVol = if alive then (0.12 + 0.18 * k + 0.06 * throttle) * (if mine then 1 else 0.7) else 0
				cs.Engine.Volume += (targetVol - cs.Engine.Volume) * math.min(1, dt * 8)
				local targetPitch = 0.7 + 0.75 * k + 0.08 * throttle
				cs.Engine.PlaybackSpeed += (targetPitch - cs.Engine.PlaybackSpeed) * math.min(1, dt * 6)
				local bind = CarVisualBinder.Get(model)
				local level = if not alive then 0 elseif bind then bind.BoostLevel elseif st.Boosting then 1 else 0
				cs.Boost.Volume = level * (if mine then 0.22 else 0.15)
				cs.Boost.PlaybackSpeed = 1.55 + 0.25 * k
				if mine then
					local boosting = level > 0.5
					if boosting and not wasBoosting then
						play(SFX.BoostStart, "Effects", 0.2, rand(1.05, 1.15))
					end
					wasBoosting = boosting
				end
			end
		end
	end
	for carId, cs in carSounds do
		if not seen[carId] then
			cs.Engine:Destroy()
			cs.Boost:Destroy()
			carSounds[carId] = nil
		end
	end
	-- crowd swells when the ball is deep in either end
	local bz = math.abs(Ctx.BallRenderPos.Z)
	local tension = math.clamp((bz - 120) / 90, 0, 1)
	local target = 0.25 + 0.35 * tension
	crowdBed.Volume += (target - crowdBed.Volume) * math.min(1, dt * 1.5)
	-- music: full in menus / between games, ducked under play
	local duck = if Ctx.Phase == "Playing" or Ctx.Phase == "Countdown" then 0.45 else 1
	musicDuck += (duck - musicDuck) * math.min(1, dt * 1.2)
	groups.Music.Volume = AudioController.GetVolume("Music") * musicDuck
end

return AudioController
