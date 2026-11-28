-- WaterTestClient (LocalScript) -> put in StarterPlayer > StarterPlayerScripts
--
-- Makes the flow visible: foam streaks ride the current near the camera.
-- Streaks get longer where the water is faster (rapids, alleys, waterfalls).
-- Keys: R = reset onto the mattress, G = generate a new random path.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local WaterPath = require(ReplicatedStorage:WaitForChild("WaterPath"))
local command = ReplicatedStorage:WaitForChild("WaterTestCommand")
local root = workspace:WaitForChild("WaterTest")

local FOAM_COUNT = 240
local SEGMENTS_AHEAD, SEGMENTS_BEHIND = 4, 1 -- foam only near the camera
local FOAM_LIFT = 0.06                        -- studs above the surface

-------------------------------------------------------------------- foam pool
local foamFolder = Instance.new("Folder")
foamFolder.Name = "LocalFoam"
foamFolder.Parent = workspace

local rng = Random.new()
local particles = {}
local partList = {}
local cframes = {}
local ready = false
local focusSeg = 1

for i = 1, FOAM_COUNT do
	local p = Instance.new("Part")
	p.Name = "Foam"
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = Color3.fromRGB(226, 233, 229)
	p.Transparency = rng:NextNumber(0.15, 0.55)
	p.Size = Vector3.new(0.35, 0.05, 3)
	p.Parent = foamFolder
	particles[i] = { part = p, seg = 1, t = 0, side = 0, len = 3 }
	partList[i] = p
	cframes[i] = CFrame.new()
end

local function respawn(f)
	local n = #WaterPath.waypoints
	f.seg = rng:NextInteger(math.max(1, focusSeg - SEGMENTS_BEHIND), math.max(1, math.min(n - 1, focusSeg + SEGMENTS_AHEAD)))
	f.t = rng:NextNumber()
	f.side = rng:NextNumber(-0.47, 0.47) -- fraction of the river width
end

local function reload()
	WaterPath.setWaypoints(WaterPath.decode(root:GetAttribute("Path")))
	ready = #WaterPath.waypoints >= 2
	focusSeg = 1
	if ready then
		for _, f in ipairs(particles) do
			respawn(f)
		end
	end
end

root:GetAttributeChangedSignal("Path"):Connect(reload)
reload()

RunService.RenderStepped:Connect(function(dt)
	if not ready then
		return
	end
	local n = #WaterPath.waypoints
	local here = WaterPath.sample(workspace.CurrentCamera.Focus.Position)
	if here then
		focusSeg = here.segment
	end
	local lastSeg = math.min(n - 1, focusSeg + SEGMENTS_AHEAD)

	for i, f in ipairs(particles) do
		if f.seg > n - 1 or f.seg < focusSeg - SEGMENTS_BEHIND then
			respawn(f)
		end
		local _, _, _, speed, segLen = WaterPath.pointAt(f.seg, f.t, 0)
		f.t += speed * dt / math.max(segLen, 0.1)
		if f.t >= 1 then
			f.t -= 1
			f.seg += 1
			if f.seg > lastSeg then
				respawn(f)
			end
		end

		local _, _, width = WaterPath.pointAt(f.seg, f.t, 0)
		local pos, dir, _, localSpeed = WaterPath.pointAt(f.seg, f.t, f.side * width)
		local len = 1 + localSpeed * 0.12
		if math.abs(len - f.len) > 0.5 then
			f.len = len
			f.part.Size = Vector3.new(0.35, 0.05, len)
		end
		local p = pos + Vector3.new(0, FOAM_LIFT, 0)
		cframes[i] = CFrame.lookAt(p, p + dir)
	end
	workspace:BulkMoveTo(partList, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end)

-------------------------------------------------------------------- controls + hint
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.R then
		command:FireServer("reset")
	elseif input.KeyCode == Enum.KeyCode.G then
		command:FireServer("regen")
	end
end)

local gui = Instance.new("ScreenGui")
gui.Name = "WaterTestHint"
gui.ResetOnSpawn = false
local label = Instance.new("TextLabel")
label.Size = UDim2.new(0, 360, 0, 28)
label.Position = UDim2.new(0, 12, 1, -40)
label.BackgroundTransparency = 0.4
label.BackgroundColor3 = Color3.new(0, 0, 0)
label.TextColor3 = Color3.new(1, 1, 1)
label.Font = Enum.Font.GothamMedium
label.TextSize = 14
label.Text = "R = reset onto mattress   |   G = new random path"
label.Parent = gui
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
