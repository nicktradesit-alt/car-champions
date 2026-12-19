--!strict
-- StadiumClient: animates the crowd (gentle bob, cheering after goals) and drives the
-- jumbotron score/clock from ReplicatedStorage.Match attributes. Visual only.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local stadium = workspace:WaitForChild("Stadium", 30)
if not stadium then
	return
end
local match = ReplicatedStorage:WaitForChild("Match")
-- crowd is optional (your imported crowd meshes can live in a "Crowd" folder of BaseParts)
local crowdFolder = stadium:FindFirstChild("Crowd")

local fans: { BasePart } = {}
local baseCF: { CFrame } = {}
local phase: { number } = {}
for _, p in (if crowdFolder then crowdFolder:GetChildren() else {}) do
	if p:IsA("BasePart") then
		table.insert(fans, p)
		table.insert(baseCF, p.CFrame)
		table.insert(phase, (p:GetAttribute("Phase") :: number?) or 0)
	end
end

local cheerUntil = 0
local cheerTeam = ""
local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
local ge = remotes and remotes:WaitForChild("GameEvent", 30) :: RemoteEvent?
if ge then
	ge.OnClientEvent:Connect(function(kind: string, data: any)
		if kind == "Goal" then
			cheerUntil = os.clock() + 5
			cheerTeam = if typeof(data) == "table" and typeof(data.Team) == "string" then data.Team else ""
		end
	end)
end

-- jumbotrons
type Board = { Blue: TextLabel, Orange: TextLabel, Clock: TextLabel, Status: TextLabel }
local boards: { Board } = {}
for _, d in stadium:GetDescendants() do
	if d:IsA("BasePart") and d:GetAttribute("Jumbotron") then
		local bg = d:FindFirstChild("Display") and (d :: any).Display:FindFirstChildOfClass("Frame")
		if bg then
			table.insert(boards, { Blue = bg.Blue, Orange = bg.Orange, Clock = bg.Clock, Status = bg.Status })
		end
	end
end

local function fmtClock(c: number): string
	c = math.max(0, math.ceil(c))
	return string.format("%d:%02d", c // 60, c % 60)
end

local function updateBoards()
	local phaseName = (match:GetAttribute("Phase") :: string?) or ""
	local status = ""
	if os.clock() < cheerUntil then
		status = if cheerTeam ~= "" then string.upper(cheerTeam) .. " SCORES!" else "GOAL!"
	elseif match:GetAttribute("Overtime") then
		status = "OVERTIME"
	elseif phaseName == "Kickoff" then
		status = "KICKOFF"
	elseif phaseName == "Ended" then
		local w = match:GetAttribute("Winner")
		status = if typeof(w) == "string" and w ~= "" then string.upper(w) .. " WINS" else "FULL TIME"
	end
	for _, b in boards do
		b.Blue.Text = tostring(match:GetAttribute("BlueScore") or 0)
		b.Orange.Text = tostring(match:GetAttribute("OrangeScore") or 0)
		local c = match:GetAttribute("Clock")
		b.Clock.Text = if typeof(c) == "number" then (if match:GetAttribute("Overtime") then "+" else "") .. fmtClock(c) else "5:00"
		b.Status.Text = status
	end
end
for _, a in { "BlueScore", "OrangeScore", "Clock", "Phase", "Overtime", "Winner" } do
	match:GetAttributeChangedSignal(a):Connect(updateBoards)
end
updateBoards()

local acc = 0
local cfs: { CFrame } = table.create(#fans)
local wasCheering = false
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 1 / 20 then
		return
	end
	acc = 0
	local t = os.clock()
	local cheering = t < cheerUntil
	if cheering or wasCheering then
		updateBoards() -- shows, then clears, the goal banner on the jumbotrons
	end
	wasCheering = cheering
	-- crowd bounce is a High-tier effect (cheers still play on Medium)
	local tier = workspace:GetAttribute("GraphicsTier")
	if #fans == 0 or tier == "Low" or (tier == "Medium" and not cheering) then
		return
	end
	local amp = if cheering then 1.4 else 0.18
	local speed = if cheering then 11 else 2.2
	for k = 1, #fans do
		local y = math.max(0, math.sin(t * speed + phase[k])) * amp
		cfs[k] = baseCF[k] + Vector3.new(0, y, 0)
	end
	workspace:BulkMoveTo(fans, cfs, Enum.BulkMoveMode.FireCFrameChanged)
end)
