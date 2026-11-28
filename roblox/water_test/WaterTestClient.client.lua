-- WaterTestClient (LocalScript) -> put in StarterPlayer > StarterPlayerScripts
--
-- 1. Simulates the mattress you ride (your computer runs its physics, so you
--    don't slide off a laggy platform).
-- 2. If you fall in, the current sweeps you along (you can't swim against it).
--    Space near the mattress = climb back on.
-- 3. Foam streaks ride the current so the flow is visible; longer = faster.
-- Keys: R = reset onto the mattress, G = new random path.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local WaterPath = require(ReplicatedStorage:WaitForChild("WaterPath"))
local Floating = require(ReplicatedStorage:WaitForChild("Floating"))
local Ragdoll = require(ReplicatedStorage:WaitForChild("Ragdoll"))
local command = ReplicatedStorage:WaitForChild("WaterTestCommand")
local root = workspace:WaitForChild("WaterTest")
local player = Players.LocalPlayer

local FOAM_COUNT = 360
local SEGMENTS_AHEAD, SEGMENTS_BEHIND = 4, 1 -- foam only near the camera
local FOAM_LIFT = 0.06                        -- studs above the surface
local CLIMB_RANGE = 18                        -- how close to the mattress you must be to climb on

-- floating ragdoll: each body part floats on its own, so the body tumbles naturally
local BODY_BUOYANCY = 1.05   -- limbs: just floats, mostly underwater
local CORE_BUOYANCY = 1.6    -- torso + head: floats higher, keeps the body near the surface
local BODY_FLOW_GRIP = 1.0   -- how strongly the current drags body parts along
local BODY_DAMPING = 2       -- less bouncing at the surface
local CORE_PARTS = { Head = true, Torso = true, UpperTorso = true, LowerTorso = true, HumanoidRootPart = true }

-------------------------------------------------------------------- path
local ready = false
local focusSeg = 1
local particles = {}

local rng = Random.new()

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

-------------------------------------------------------------------- foam pool
local foamFolder = Instance.new("Folder")
foamFolder.Name = "LocalFoam"
foamFolder.Parent = workspace

local partList = {}
local cframes = {}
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

root:GetAttributeChangedSignal("Path"):Connect(reload)
reload()

local function updateFoam(dt, now)
	local n = #WaterPath.waypoints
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
		local len = 1 + localSpeed * 0.1
		if math.abs(len - f.len) > 0.5 then
			f.len = len
			f.part.Size = Vector3.new(0.35, 0.05, len)
		end
		-- ride the waves too
		local s = { height = pos.Y, speed = localSpeed }
		local p = Vector3.new(pos.X, Floating.surfaceHeight(s, pos, now) + FOAM_LIFT, pos.Z)
		cframes[i] = CFrame.lookAt(p, p + dir)
	end
	workspace:BulkMoveTo(partList, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

-------------------------------------------------------------------- falling in / climbing back
local swept = false

local function getRig()
	local character = player.Character
	if not character then
		return nil, nil
	end
	return character:FindFirstChild("HumanoidRootPart"), character:FindFirstChildOfClass("Humanoid")
end

local function setSwept(on)
	local character = player.Character
	local _, humanoid = getRig()
	if on == swept or not humanoid then
		return
	end
	swept = on
	Ragdoll.set(character, on)        -- instantly here...
	command:FireServer("ragdoll", on) -- ...and for everyone else
	if on then
		-- no control: the current is too strong to swim against
		humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	else
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
end

player.CharacterAdded:Connect(function()
	swept = false
end)

-- every body part floats and gets dragged by the current on its own
local function floatBody(dt, now)
	local g = workspace.Gravity
	for _, part in ipairs(player.Character:GetChildren()) do
		if part:IsA("BasePart") then
			local s = WaterPath.sample(part.Position)
			if s then
				local surface = Floating.surfaceHeight(s, part.Position, now)
				local h = math.max(part.Size.Y, 1)
				local underwater = math.clamp((surface - (part.Position.Y - h / 2)) / h, 0, 1)
				if underwater > 0 then
					local buoyancy = if CORE_PARTS[part.Name] then CORE_BUOYANCY else BODY_BUOYANCY
					local v = part:GetVelocityAtPosition(part.Position)
					local flow = s.direction * s.speed
					local force = Vector3.new(
						(flow.X - v.X) * BODY_FLOW_GRIP,
						g * buoyancy - v.Y * BODY_DAMPING,
						(flow.Z - v.Z) * BODY_FLOW_GRIP
					) * (part.Mass * underwater)
					part:ApplyImpulseAtPosition(force * dt, part.Position)
				end
			end
		end
	end
end

local function updateSwept(dt, now)
	local hrp, humanoid = getRig()
	if not hrp or not humanoid or humanoid.Health <= 0 then
		return
	end
	local s = WaterPath.sample(hrp.Position)
	if not s then
		return
	end
	local surface = Floating.surfaceHeight(s, hrp.Position, now)
	if not swept and hrp.Position.Y < surface + 1 then
		setSwept(true)
	end
	if swept then
		floatBody(dt, now)
	end
end

local function tryClimb()
	local hrp = getRig()
	local m = root:FindFirstChild("AirMattress")
	if not swept or not hrp or not m then
		return
	end
	local d = Vector3.new(m.Position.X - hrp.Position.X, 0, m.Position.Z - hrp.Position.Z).Magnitude
	if d <= CLIMB_RANGE then
		setSwept(false)
		player.Character:PivotTo(m.CFrame * CFrame.new(0, m.Size.Y / 2 + 3, 0))
	end
end

-------------------------------------------------------------------- main loop
RunService.Heartbeat:Connect(function(dt)
	if not ready then
		return
	end
	local now = workspace:GetServerTimeNow()

	-- simulate floaters handed to this client (the mattress you ride)
	local obstacles = root:FindFirstChild("Cars")
	for _, part in ipairs(CollectionService:GetTagged("Floats")) do
		if part:GetAttribute("SimulatedBy") == player.UserId then
			local nudge = Floating.step(part, dt, now, obstacles)
			if nudge and not swept and player.Character then
				-- mattress got un-stuck by a nudge: take the rider with it
				player.Character:PivotTo(player.Character:GetPivot() + nudge)
			end
		end
	end

	updateSwept(dt, now)

	local here = WaterPath.sample(workspace.CurrentCamera.Focus.Position)
	if here then
		focusSeg = here.segment
	end
	updateFoam(dt, now)
end)

-- the server put us back on the mattress (someone pressed R / new path)
command.OnClientEvent:Connect(function(action)
	if action == "placed" then
		setSwept(false)
	end
end)

-------------------------------------------------------------------- controls + hint
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.R then
		setSwept(false)
		command:FireServer("reset")
	elseif input.KeyCode == Enum.KeyCode.G then
		setSwept(false)
		command:FireServer("regen")
	elseif input.KeyCode == Enum.KeyCode.Space then
		tryClimb()
	end
end)

local gui = Instance.new("ScreenGui")
gui.Name = "WaterTestHint"
gui.ResetOnSpawn = false
local label = Instance.new("TextLabel")
label.Size = UDim2.new(0, 520, 0, 28)
label.Position = UDim2.new(0, 12, 1, -40)
label.BackgroundTransparency = 0.4
label.BackgroundColor3 = Color3.new(0, 0, 0)
label.TextColor3 = Color3.new(1, 1, 1)
label.Font = Enum.Font.GothamMedium
label.TextSize = 14
label.Text = "R = reset onto mattress   |   G = new random path   |   Space (in water) = climb back on"
label.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")
