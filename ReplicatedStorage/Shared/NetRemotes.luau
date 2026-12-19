--!strict
-- NetRemotes: one place that defines every remote, plus compact buffer codecs for the
-- high-frequency car/ball state traffic (UnreliableRemoteEvents have a ~900 byte budget).
-- All client->server remotes are INTENT ONLY. The server never trusts client claims
-- for currency, scoring, hits, XP or prices.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NetRemotes = {}

local DEFS: { [string]: string } = {
	CarState = "UnreliableRemoteEvent", -- client -> server: own car state (buffer)
	Snapshot = "UnreliableRemoteEvent", -- server -> clients: ball + cars (buffer)
	PlaceCar = "RemoteEvent", -- server -> owner: hard placement (kickoff, respawn, correction)
	GameEvent = "RemoteEvent", -- server -> clients: goals, demos, bumps, pads, accolades, hits
	Request = "RemoteEvent", -- client -> server: intents (rate-limited)
	Shop = "RemoteFunction", -- client -> server: garage + crate intents (server validates everything)
}

local folder: Folder
if RunService:IsServer() then
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = "Remotes"
	for name, class in DEFS do
		local r = Instance.new(class)
		r.Name = name
		r.Parent = folder
	end
	folder.Parent = ReplicatedStorage
else
	folder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
end

function NetRemotes.Get(name: string): any
	local r = folder:WaitForChild(name, 10)
	assert(r, "Missing remote " .. name)
	return r
end

---------------------------------------------------------------------
-- Codec
---------------------------------------------------------------------
export type CarNet = {
	CFrame: CFrame,
	Velocity: Vector3,
	AngVel: Vector3,
	Boosting: boolean,
	Grounded: boolean,
	Supersonic: boolean,
	Demolished: boolean,
	Boost: number,
}
export type BallNet = { Position: Vector3, Velocity: Vector3, AngVel: Vector3 }

local CAR_BYTES = 34
local VEL_SCALE = 80
local ANG_SCALE = 4000

local function i16(v: number, scale: number): number
	return math.clamp(math.round(v * scale), -32767, 32767)
end

local function writeQuat(b: buffer, o: number, cf: CFrame)
	local axis, angle = cf:ToAxisAngle()
	local s = math.sin(angle / 2)
	local qx, qy, qz, qw = axis.X * s, axis.Y * s, axis.Z * s, math.cos(angle / 2)
	if qw < 0 then
		qx, qy, qz, qw = -qx, -qy, -qz, -qw
	end
	buffer.writei16(b, o, i16(qx, 32767))
	buffer.writei16(b, o + 2, i16(qy, 32767))
	buffer.writei16(b, o + 4, i16(qz, 32767))
	buffer.writei16(b, o + 6, i16(qw, 32767))
end

local function readQuat(b: buffer, o: number, pos: Vector3): CFrame
	local qx = buffer.readi16(b, o) / 32767
	local qy = buffer.readi16(b, o + 2) / 32767
	local qz = buffer.readi16(b, o + 4) / 32767
	local qw = buffer.readi16(b, o + 6) / 32767
	local m = math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
	if m < 1e-6 then
		return CFrame.new(pos)
	end
	return CFrame.new(pos.X, pos.Y, pos.Z, qx / m, qy / m, qz / m, qw / m)
end

local function writeVec(b: buffer, o: number, v: Vector3, scale: number)
	buffer.writei16(b, o, i16(v.X, scale))
	buffer.writei16(b, o + 2, i16(v.Y, scale))
	buffer.writei16(b, o + 4, i16(v.Z, scale))
end

local function readVec(b: buffer, o: number, scale: number): Vector3
	return Vector3.new(buffer.readi16(b, o) / scale, buffer.readi16(b, o + 2) / scale, buffer.readi16(b, o + 4) / scale)
end

local function writeCar(b: buffer, o: number, c: CarNet)
	local p = c.CFrame.Position
	buffer.writef32(b, o, p.X)
	buffer.writef32(b, o + 4, p.Y)
	buffer.writef32(b, o + 8, p.Z)
	writeQuat(b, o + 12, c.CFrame)
	writeVec(b, o + 20, c.Velocity, VEL_SCALE)
	writeVec(b, o + 26, c.AngVel, ANG_SCALE)
	local flags = (if c.Boosting then 1 else 0)
		+ (if c.Grounded then 2 else 0)
		+ (if c.Supersonic then 4 else 0)
		+ (if c.Demolished then 8 else 0)
	buffer.writeu8(b, o + 32, flags)
	buffer.writeu8(b, o + 33, math.clamp(math.round(c.Boost), 0, 255))
end

local function readCar(b: buffer, o: number): CarNet
	local pos = Vector3.new(buffer.readf32(b, o), buffer.readf32(b, o + 4), buffer.readf32(b, o + 8))
	local flags = buffer.readu8(b, o + 32)
	return {
		CFrame = readQuat(b, o + 12, pos),
		Velocity = readVec(b, o + 20, VEL_SCALE),
		AngVel = readVec(b, o + 26, ANG_SCALE),
		Boosting = bit32.btest(flags, 1),
		Grounded = bit32.btest(flags, 2),
		Supersonic = bit32.btest(flags, 4),
		Demolished = bit32.btest(flags, 8),
		Boost = buffer.readu8(b, o + 33),
	}
end

function NetRemotes.EncodeCar(c: CarNet): buffer
	local b = buffer.create(CAR_BYTES)
	writeCar(b, 0, c)
	return b
end

function NetRemotes.DecodeCar(b: any): CarNet?
	if typeof(b) ~= "buffer" or buffer.len(b) ~= CAR_BYTES then
		return nil
	end
	local ok, res = pcall(readCar, b, 0)
	return if ok then res else nil
end

-- Snapshot: f64 time | ball 24 | u8 count | (u8 id + car 34) * count
function NetRemotes.EncodeSnapshot(t: number, ball: BallNet, cars: { [number]: CarNet }): buffer
	local n = 0
	for _ in cars do
		n += 1
	end
	local b = buffer.create(8 + 24 + 1 + n * (CAR_BYTES + 1))
	buffer.writef64(b, 0, t)
	buffer.writef32(b, 8, ball.Position.X)
	buffer.writef32(b, 12, ball.Position.Y)
	buffer.writef32(b, 16, ball.Position.Z)
	writeVec(b, 20, ball.Velocity, VEL_SCALE)
	writeVec(b, 26, ball.AngVel, ANG_SCALE)
	buffer.writeu8(b, 32, n)
	local o = 33
	for id, c in cars do
		buffer.writeu8(b, o, id)
		writeCar(b, o + 1, c)
		o += CAR_BYTES + 1
	end
	return b
end

function NetRemotes.DecodeSnapshot(b: buffer): (number, BallNet, { [number]: CarNet })
	local t = buffer.readf64(b, 0)
	local ball = {
		Position = Vector3.new(buffer.readf32(b, 8), buffer.readf32(b, 12), buffer.readf32(b, 16)),
		Velocity = readVec(b, 20, VEL_SCALE),
		AngVel = readVec(b, 26, ANG_SCALE),
	}
	local n = buffer.readu8(b, 32)
	local cars = {}
	local o = 33
	for _ = 1, n do
		local id = buffer.readu8(b, o)
		cars[id] = readCar(b, o + 1)
		o += CAR_BYTES + 1
	end
	return t, ball, cars
end

return NetRemotes
