--!strict
-- ArenaField: analytic signed-distance field of the arena's collision shell.
-- Distance(p) > 0 in free space, < 0 inside solid. The visual arena is built to match this.
-- Using an analytic field (instead of part collisions) gives perfectly smooth curved ramps,
-- seamless wall/ceiling transitions, rounded goal posts, and identical results on server and client.

local ArenaConfig = require(script.Parent.ArenaConfig)

local HW = ArenaConfig.HalfWidth
local HL = ArenaConfig.HalfLength
local H = ArenaConfig.Height
local R = ArenaConfig.FilletRadius
local CUT_K = HW + HL - ArenaConfig.CornerCut
local BLEND = ArenaConfig.CornerBlend
local G = ArenaConfig.Goal
local INV_SQRT2 = 1 / math.sqrt(2)

local BOX_C = Vector3.new(0, H / 2, 0)
local BOX_B = Vector3.new(HW, H / 2, HL)

local GOAL_BACK = 20 -- goal interior box starts 20 studs inside the arena for a clean union
local GOAL_HALF = Vector3.new(G.HalfWidth, G.Height / 2, (G.Depth + GOAL_BACK) / 2)
local GOAL_CZ = HL + (G.Depth - GOAL_BACK) / 2

local ArenaField = {}

local function sdRoundBox(px: number, py: number, pz: number, bx: number, by: number, bz: number, r: number): number
	local qx = math.abs(px) - bx + r
	local qy = math.abs(py) - by + r
	local qz = math.abs(pz) - bz + r
	local mx, my, mz = math.max(qx, 0), math.max(qy, 0), math.max(qz, 0)
	return math.sqrt(mx * mx + my * my + mz * mz) + math.min(math.max(qx, qy, qz), 0) - r
end

local function smin(a: number, b: number, k: number): number
	local h = math.clamp(0.5 + 0.5 * (b - a) / k, 0, 1)
	return b + (a - b) * h - k * h * (1 - h)
end

local function segDist(px: number, py: number, pz: number, ax: number, ay: number, az: number, bx: number, by: number, bz: number): number
	local abx, aby, abz = bx - ax, by - ay, bz - az
	local apx, apy, apz = px - ax, py - ay, pz - az
	local t = math.clamp((apx * abx + apy * aby + apz * abz) / (abx * abx + aby * aby + abz * abz), 0, 1)
	local dx, dy, dz = apx - abx * t, apy - aby * t, apz - abz * t
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Free-space distance of the main bowl (rounded box with 45 degree beveled corners)
local function bowl(x: number, y: number, z: number): number
	local fBox = -sdRoundBox(x - BOX_C.X, y - BOX_C.Y, z - BOX_C.Z, BOX_B.X, BOX_B.Y, BOX_B.Z, R)
	local fCut = (CUT_K - (math.abs(x) + math.abs(z))) * INV_SQRT2
	return smin(fBox, fCut, BLEND)
end

function ArenaField.Distance(p: Vector3): number
	local x, y, z = p.X, p.Y, p.Z
	local f = bowl(x, y, z)
	local az = math.abs(z)
	if az > HL - GOAL_BACK - 4 and math.abs(x) < G.HalfWidth + 8 and y < G.Height + 8 then
		-- goal interior (union of free space)
		local fGoal = -sdRoundBox(x, y - G.Height / 2, az - GOAL_CZ, GOAL_HALF.X, GOAL_HALF.Y, GOAL_HALF.Z, G.InteriorRound)
		if fGoal > f then
			f = fGoal
		end
		-- posts and crossbar (solid capsules)
		local pr = G.PostRadius
		local px = G.HalfWidth + pr
		local top = G.Height + pr
		local dPost = math.min(
			segDist(x, y, az, -px, -2, HL, -px, top, HL),
			segDist(x, y, az, px, -2, HL, px, top, HL),
			segDist(x, y, az, -px, top, HL, px, top, HL)
		) - pr
		if dPost < f then
			f = dPost
		end
	end
	return f
end

local EPS = 0.05
function ArenaField.Normal(p: Vector3): Vector3
	local D = ArenaField.Distance
	local nx = D(p + Vector3.new(EPS, 0, 0)) - D(p - Vector3.new(EPS, 0, 0))
	local ny = D(p + Vector3.new(0, EPS, 0)) - D(p - Vector3.new(0, EPS, 0))
	local nz = D(p + Vector3.new(0, 0, EPS)) - D(p - Vector3.new(0, 0, EPS))
	local n = Vector3.new(nx, ny, nz)
	if n.Magnitude < 1e-6 then
		return Vector3.yAxis
	end
	return n.Unit
end

-- Sphere-traced ray against the field. Returns distance and hit normal, or nil.
function ArenaField.Raycast(origin: Vector3, dir: Vector3, maxDist: number): (number?, Vector3?)
	local t = 0
	for _ = 1, 32 do
		local p = origin + dir * t
		local d = ArenaField.Distance(p)
		if d < 0.02 then
			return t, ArenaField.Normal(p)
		end
		t += d
		if t > maxDist then
			return nil, nil
		end
	end
	return nil, nil
end

-- True if the whole ball has crossed a goal line. Returns the team that CONCEDED.
function ArenaField.GoalCheck(ballPos: Vector3, ballRadius: number): string?
	if math.abs(ballPos.X) < G.HalfWidth and ballPos.Y < G.Height then
		if ballPos.Z > HL + ballRadius then
			return "Orange"
		elseif ballPos.Z < -(HL + ballRadius) then
			return "Blue"
		end
	end
	return nil
end

return ArenaField
