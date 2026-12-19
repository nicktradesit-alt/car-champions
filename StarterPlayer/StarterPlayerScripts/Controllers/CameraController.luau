--!strict
-- CameraController: Ball Cam (default) / Car Cam with smooth transitions, pitch clamp so the
-- camera never flips when the ball is overhead, rear view, supersonic FOV kick, impact punches
-- (camera-only: physics never freezes) and arena-aware collision so the lens never clips walls.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local ArenaField = require(Shared.ArenaField)
local MathUtil = require(Shared.MathUtil)
local Ctx = require(script.Parent.ClientContext)
local InputController = require(script.Parent.InputController)

local CameraController = {}
CameraController.Settings = {
	FOV = 80,
	Distance = 15,
	Height = 5.5,
	Angle = -4, -- degrees of downward tilt
	Stiffness = 0.55, -- 0..1 (higher = tighter follow)
	SwivelSpeed = 4,
	TransitionSpeed = 1.2,
	SupersonicFOVKick = 10,
}

local camera = workspace.CurrentCamera
local camPos = Vector3.new(0, 60, -200)
local lookDir = Vector3.new(0, -0.2, 1).Unit
local ballCamBlend = 1
local fovKick = 0
local punch = 0
local shakeOffset = Vector3.zero
local flatFwd = Vector3.new(0, 0, 1)

function CameraController.Punch(strength: number)
	punch = math.min(punch + strength, 1.5)
end

function CameraController.ToggleBallCam()
	Ctx.BallCam = not Ctx.BallCam
end

local function clampPitch(dir: Vector3, minE: number, maxE: number): Vector3
	local flat = Vector3.new(dir.X, 0, dir.Z)
	if flat.Magnitude < 1e-3 then
		flat = flatFwd
	end
	flat = flat.Unit
	local e = math.asin(math.clamp(dir.Y, -1, 1))
	e = math.clamp(e, minE, maxE)
	return flat * math.cos(e) + Vector3.yAxis * math.sin(e)
end

function CameraController.Render(dt: number)
	camera.CameraType = Enum.CameraType.Scriptable
	local st = CameraController.Settings
	local s = Ctx.LocalCar
	if not s then
		-- spectate orbit
		local t = os.clock() * 0.1
		camera.CFrame = CFrame.lookAt(Vector3.new(math.cos(t) * 300, 140, math.sin(t) * 380), Vector3.zero)
		camera.FieldOfView = 70
		return
	end
	local carCF = Ctx.LocalRenderCF
	local carPos = carCF.Position
	local ballPos = Ctx.BallRenderPos

	local look = carCF.LookVector
	local f = Vector3.new(look.X, 0, look.Z)
	if not s.Grounded or s.CFrame.UpVector.Y < 0.5 then
		-- on walls / in the air use velocity for car cam heading
		local v = Vector3.new(s.Velocity.X, 0, s.Velocity.Z)
		if v.Magnitude > 8 then
			f = v
		end
	end
	if f.Magnitude > 1e-3 then
		flatFwd = flatFwd:Lerp(f.Unit, MathUtil.Damp(st.SwivelSpeed, dt))
		if flatFwd.Magnitude > 1e-3 then
			flatFwd = flatFwd.Unit
		end
	end

	ballCamBlend = MathUtil.Approach(ballCamBlend, if Ctx.BallCam then 1 else 0, dt * 4 * st.TransitionSpeed)
	local toBall = ballPos - carPos
	local ballDir = if toBall.Magnitude > 1e-3 then clampPitch(toBall.Unit, -0.35, 0.62) else flatFwd
	local carDir = clampPitch(flatFwd - Vector3.new(0, math.rad(-st.Angle), 0), -0.3, 0.3)
	local dir = carDir:Lerp(ballDir, ballCamBlend)
	if dir.Magnitude < 1e-3 then
		dir = flatFwd
	end
	dir = dir.Unit
	if InputController.RearViewHeld() then
		dir = Vector3.new(-dir.X, dir.Y, -dir.Z)
	end
	lookDir = lookDir:Lerp(dir, MathUtil.Damp(10 + st.Stiffness * 20, dt))
	if lookDir.Magnitude < 1e-3 then
		lookDir = dir
	end
	lookDir = lookDir.Unit

	local desired = carPos - lookDir * st.Distance + Vector3.new(0, st.Height, 0)
	-- keep the lens inside the arena
	local d = ArenaField.Distance(desired)
	if d < 1.5 then
		desired += ArenaField.Normal(desired) * (1.5 - d)
	end
	camPos = camPos:Lerp(desired, MathUtil.Damp(14 + st.Stiffness * 30, dt))
	if (camPos - desired).Magnitude > 60 then
		camPos = desired
	end

	-- FOV: supersonic kick + punch
	-- speed-scaled FOV kick: +8 at supersonic rising to +12 at top speed (High full, Medium 60%)
	local spd = s.Velocity.Magnitude
	local kickK = if Ctx.Graphics == "High" then 1 elseif Ctx.Graphics == "Medium" then 0.6 else 0
	local ss = 0
	if s.Supersonic or spd > 131 then
		ss = (8 + 4 * math.clamp((spd - 131) / 12.8, 0, 1)) * kickK
	elseif spd > 100 then
		ss = 8 * ((spd - 100) / 31) ^ 2 * kickK
	end
	fovKick += (ss - fovKick) * MathUtil.Damp(3, dt)
	punch *= math.exp(-10 * dt)
	if punch > 0.02 then
		shakeOffset = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * punch * 0.8
	else
		shakeOffset = Vector3.zero
	end
	camera.FieldOfView = st.FOV + fovKick + punch * 6
	local target = carPos + lookDir * 12 + Vector3.new(0, 1.6, 0)
	camera.CFrame = CFrame.lookAt(camPos + shakeOffset, target)
end

return CameraController
