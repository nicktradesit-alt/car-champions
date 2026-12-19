--!strict
-- AntiCheatService: validates client-reported car states. Soft-corrects anomalies and logs
-- flags; never kicks (laggy legit players must not be punished).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local PhysicsConfig = require(Shared.PhysicsConfig)
local ArenaField = require(Shared.ArenaField)

local AntiCheatService = {}

local SPEED_TOLERANCE = 1.12
local flags: { [number]: { Count: number, Last: string } } = {}

local function flag(userId: number, reason: string)
	local f = flags[userId] or { Count = 0, Last = "" }
	f.Count += 1
	f.Last = reason
	flags[userId] = f
	if f.Count % 20 == 1 then
		print(string.format("[AntiCheat] user %d flagged (%d): %s", userId, f.Count, reason))
	end
end

-- Returns ok, reason. When not ok the caller ignores the state and re-places the car.
function AntiCheatService.ValidateCarState(
	userId: number,
	prevPos: Vector3,
	newPos: Vector3,
	newVel: Vector3,
	elapsed: number,
	locked: boolean
): (boolean, string?)
	if newPos.X ~= newPos.X or newPos.Y ~= newPos.Y or newPos.Z ~= newPos.Z then
		flag(userId, "NaN position")
		return false, "nan"
	end
	local maxSpeed = PhysicsConfig.Car.MaxSpeed * SPEED_TOLERANCE
	if newVel.Magnitude > maxSpeed then
		flag(userId, string.format("speed %.1f", newVel.Magnitude))
		return false, "speed"
	end
	if locked and (newPos - prevPos).Magnitude > 2 then
		return false, "locked"
	end
	local allowed = maxSpeed * math.clamp(elapsed, 1 / 30, 0.5) + 6
	if (newPos - prevPos).Magnitude > allowed then
		flag(userId, string.format("teleport %.1f > %.1f", (newPos - prevPos).Magnitude, allowed))
		return false, "teleport"
	end
	if ArenaField.Distance(newPos) < -3 then
		flag(userId, "inside wall")
		return false, "wall"
	end
	return true, nil
end

function AntiCheatService.Flags(userId: number): number
	local f = flags[userId]
	return if f then f.Count else 0
end

return AntiCheatService
