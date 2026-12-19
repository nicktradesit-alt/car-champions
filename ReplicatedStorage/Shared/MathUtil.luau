--!strict
-- MathUtil: small math helpers shared by server and client.

local MathUtil = {}

-- Piecewise-linear lookup in a sorted {{x, y}, ...} table.
function MathUtil.Curve(curve: { { number } }, x: number): number
	if x <= curve[1][1] then
		return curve[1][2]
	end
	for i = 2, #curve do
		local a, b = curve[i - 1], curve[i]
		if x <= b[1] then
			local t = (x - a[1]) / (b[1] - a[1])
			return a[2] + (b[2] - a[2]) * t
		end
	end
	return curve[#curve][2]
end

function MathUtil.ClampMagnitude(v: Vector3, max: number): Vector3
	local m = v.Magnitude
	if m > max then
		return v * (max / m)
	end
	return v
end

function MathUtil.Approach(current: number, target: number, step: number): number
	if current < target then
		return math.min(current + step, target)
	end
	return math.max(current - step, target)
end

-- Frame-rate independent exponential smoothing factor.
function MathUtil.Damp(rate: number, dt: number): number
	return 1 - math.exp(-rate * dt)
end

function MathUtil.ProjectOnPlane(v: Vector3, n: Vector3): Vector3
	return v - n * v:Dot(n)
end

-- Integrate a rotation by a world-space angular velocity.
function MathUtil.IntegrateRotation(cf: CFrame, w: Vector3, dt: number): CFrame
	local angle = w.Magnitude * dt
	if angle < 1e-7 then
		return cf
	end
	local rot = CFrame.fromAxisAngle(w.Unit, angle)
	local pos = cf.Position
	return (rot * cf.Rotation) + pos
end

-- Build a CFrame at pos facing a flat yaw direction.
function MathUtil.FlatLook(pos: Vector3, target: Vector3): CFrame
	local d = Vector3.new(target.X - pos.X, 0, target.Z - pos.Z)
	if d.Magnitude < 1e-4 then
		d = Vector3.new(0, 0, 1)
	end
	return CFrame.lookAt(pos, pos + d.Unit)
end

function MathUtil.FormatClock(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

return MathUtil
