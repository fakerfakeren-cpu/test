-- WaterTestServer (Script) -> put in ServerScriptService
--
-- TEST SCAFFOLD: builds a random flooded street (water, street floor, buildings,
-- sunken cars), floats tagged parts on it, pushes them with the current, and
-- spawns drifting debris. Press R in game to reset onto the mattress, G to
-- generate a new random path.
--
-- Optional: put your mattress MeshPart in ServerStorage named "AirMattress".
-- Without it a blue placeholder block is used.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local WaterPath = require(ReplicatedStorage:WaitForChild("WaterPath"))

-------------------------------------------------------------------- settings
local CONFIG = {
	Seed = 0,               -- 0 = new random path each time; any other number = same path every time
	Sections = 28,          -- how many street sections to generate
	BaseSpeed = 22,         -- normal current speed (studs/second)
	StartHeight = 20,       -- water surface height at the start
	WaterDepth = 8,         -- street floor is this far below the surface

	-- chance of each section type (the rest are normal streets with a turn)
	WaterfallChance = 0.10,
	RapidChance = 0.18,
	AlleyChance = 0.15,

	CarsPerSection = { 0, 2 },  -- min / max sunken cars per section
	DebrisEvery = 2.5,          -- seconds between debris spawns
	MaxDebris = 40,

	-- floating feel
	FloatDepthRatio = 0.35, -- how deep things sit, as a fraction of their height
	VerticalDamping = 3,    -- higher = less bobbing
	FlowGrip = 1.2,         -- how quickly the current drags things to its speed
	SpinDamping = 1.5,      -- higher = less spinning
}

local WATER_COLOR = Color3.fromRGB(62, 96, 84)
local FLOATS_TAG = "Floats"

-------------------------------------------------------------------- setup
local root = workspace:FindFirstChild("WaterTest") or Instance.new("Folder")
root.Name = "WaterTest"
root.Parent = workspace

local command = ReplicatedStorage:FindFirstChild("WaterTestCommand") or Instance.new("RemoteEvent")
command.Name = "WaterTestCommand"
command.Parent = ReplicatedStorage

local function newFolder(name)
	local f = root:FindFirstChild(name)
	if f then
		f:Destroy()
	end
	f = Instance.new("Folder")
	f.Name = name
	f.Parent = root
	return f
end

local function makePart(props)
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		p[k] = v
	end
	return p
end

-------------------------------------------------------------------- path generation
local function heading2dir(h)
	return Vector3.new(math.sin(h), 0, -math.cos(h))
end

local function generatePath(rng)
	local list = {}
	local pos = Vector3.new(0, CONFIG.StartHeight, 0)
	local heading = 0
	local width = 44
	local function add(p, w, s)
		table.insert(list, { position = p, width = w, speed = s })
	end

	-- calm starting pool
	add(pos, width, CONFIG.BaseSpeed * 0.5)
	pos = pos + heading2dir(heading) * 60
	add(pos, width, CONFIG.BaseSpeed * 0.7)

	for i = 1, CONFIG.Sections do
		local roll = rng:NextNumber()
		local fwd = heading2dir(heading)
		if i > 2 and roll < CONFIG.WaterfallChance then
			-- waterfall: steep drop, then a run-out to land in
			pos = pos + fwd * 6 - Vector3.new(0, rng:NextNumber(8, 14), 0)
			add(pos, width, CONFIG.BaseSpeed * 1.6)
			pos = pos + fwd * 35
			add(pos, width, CONFIG.BaseSpeed)
		elseif roll < CONFIG.WaterfallChance + CONFIG.RapidChance then
			-- rapid: a downhill street, the current speeds up
			local len = rng:NextNumber(60, 90)
			pos = pos + fwd * len - Vector3.new(0, len * rng:NextNumber(0.12, 0.2), 0)
			add(pos, width * 0.85, CONFIG.BaseSpeed * 1.8)
		elseif roll < CONFIG.WaterfallChance + CONFIG.RapidChance + CONFIG.AlleyChance then
			-- narrow alley: squeezes the flow, faster
			pos = pos + fwd * rng:NextNumber(40, 60)
			add(pos, 26, CONFIG.BaseSpeed * 1.5)
		else
			-- normal street with a turn (kept within +-70 deg so it never loops back)
			heading = math.clamp(heading + math.rad(rng:NextNumber(-35, 35)), -math.rad(70), math.rad(70))
			width = rng:NextNumber(34, 52)
			pos = pos + heading2dir(heading) * rng:NextNumber(45, 75)
			add(pos, width, CONFIG.BaseSpeed * rng:NextNumber(0.85, 1.15))
		end
	end
	return list
end

-------------------------------------------------------------------- building the street
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

-- How far a surface strip must extend past a waypoint so corners have no gaps.
local function miterExtension(wps, i)
	if i <= 1 or i >= #wps then
		return 0
	end
	local inDir = flat(wps[i].position - wps[i - 1].position)
	local outDir = flat(wps[i + 1].position - wps[i].position)
	if inDir.Magnitude < 1e-3 or outDir.Magnitude < 1e-3 then
		return 0
	end
	local angle = math.acos(math.clamp(inDir.Unit:Dot(outDir.Unit), -1, 1))
	return wps[i].width / 2 * math.tan(angle / 2) + 0.5
end

local function buildStrip(folder, a, b, extA, extB, yOffset, thickness, props)
	local ab = b.position - a.position
	local len = ab.Magnitude
	local dir = ab.Unit
	local center = (a.position + b.position) / 2 + dir * ((extB - extA) / 2)
	local cf = CFrame.lookAt(center, center + dir) * CFrame.new(0, yOffset - thickness / 2, 0)
	local p = makePart(props)
	p.Size = Vector3.new(math.max(a.width, b.width), thickness, len + extA + extB)
	p.CFrame = cf
	p.Parent = folder
	return p
end

local function buildStreet(wps, rng)
	local waterFolder = newFolder("Water")
	local floorFolder = newFolder("Floor")
	local buildingFolder = newFolder("Buildings")
	local carFolder = newFolder("Cars")

	for i = 1, #wps - 1 do
		local a, b = wps[i], wps[i + 1]
		local extA, extB = miterExtension(wps, i), miterExtension(wps, i + 1)

		buildStrip(waterFolder, a, b, extA, extB, 0, 1, {
			Name = "Water" .. i,
			Color = WATER_COLOR,
			Material = Enum.Material.SmoothPlastic,
			Transparency = 0.3,
			Reflectance = 0.08,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			CastShadow = false,
		})
		buildStrip(floorFolder, a, b, extA, extB, -CONFIG.WaterDepth, 2, {
			Name = "Floor" .. i,
			Color = Color3.fromRGB(70, 68, 62),
			Material = Enum.Material.Concrete,
		})

		local ab = b.position - a.position
		local flatAB = flat(ab)
		local L = flatAB.Magnitude
		if L >= 20 then
			local fwd = flatAB.Unit
			local right = fwd:Cross(Vector3.yAxis)
			local floorY = math.min(a.position.Y, b.position.Y) - CONFIG.WaterDepth

			-- buildings along both banks
			for _, side in ipairs({ -1, 1 }) do
				local s = 0
				while s < L do
					local blockLen = math.min(rng:NextNumber(12, 24), L - s)
					if blockLen < 6 then
						break
					end
					local t = (s + blockLen / 2) / L
					local centerLine = a.position + ab * t
					local width = a.width + (b.width - a.width) * t
					local depth = rng:NextNumber(16, 26)
					local height = rng:NextNumber(18, 70)
					local base = flat(centerLine) + right * side * (width / 2 + depth / 2 + 0.5)
					local pos = base + Vector3.new(0, floorY + height / 2, 0)
					local shade = rng:NextInteger(85, 150)
					makePart({
						Name = "Building",
						Size = Vector3.new(depth, height, blockLen - 0.6),
						CFrame = CFrame.lookAt(pos, pos + fwd),
						Color = Color3.fromRGB(shade, shade - rng:NextInteger(0, 15), shade - rng:NextInteger(5, 25)),
						Material = if rng:NextNumber() < 0.5 then Enum.Material.Brick else Enum.Material.Concrete,
						Parent = buildingFolder,
					})
					s = s + blockLen
				end
			end

			-- sunken cars sticking out of the water
			if i >= 2 and L >= 30 then
				for _ = 1, rng:NextInteger(CONFIG.CarsPerSection[1], CONFIG.CarsPerSection[2]) do
					local t = rng:NextNumber(0.2, 0.8)
					local pos, _, width = WaterPath.pointAt(i, t, 0)
					local lateral = rng:NextNumber(-1, 1) * math.max(0, width / 2 - 7)
					pos = WaterPath.pointAt(i, t, lateral)
					makePart({
						Name = "Car",
						Size = Vector3.new(7, 4.5, 14),
						CFrame = CFrame.new(pos - Vector3.new(0, 1.2, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0),
						Color = Color3.fromHSV(rng:NextNumber(), 0.55, 0.6),
						Material = Enum.Material.Metal,
						Parent = carFolder,
					})
				end
			end
		end
	end

	-- dock + spawn point just behind the start
	local dockFolder = newFolder("Dock")
	local start = wps[1].position
	makePart({
		Name = "Dock",
		Size = Vector3.new(30, 1, 14),
		CFrame = CFrame.new(start + Vector3.new(0, 0.5, 9)),
		Color = Color3.fromRGB(110, 84, 60),
		Material = Enum.Material.WoodPlanks,
		Parent = dockFolder,
	})
	local spawn = Instance.new("SpawnLocation")
	spawn.Anchored = true
	spawn.Size = Vector3.new(8, 1, 8)
	spawn.CFrame = CFrame.new(start + Vector3.new(0, 1.5, 12))
	spawn.Transparency = 0.5
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Parent = dockFolder
end

-------------------------------------------------------------------- floating + current
local function makeFloater(part)
	part.Anchored = false
	if part:GetAttribute("FloatDepth") == nil then
		part:SetAttribute("FloatDepth", part.Size.Y * CONFIG.FloatDepthRatio)
	end
	CollectionService:AddTag(part, FLOATS_TAG)
	-- server simulates floaters so the forces below always apply (fine for testing;
	-- real game should give the driver ownership for responsive controls)
	pcall(function()
		part:SetNetworkOwner(nil)
	end)
end

local function floatPoints(part)
	local sx, sy, sz = part.Size.X * 0.42, -part.Size.Y / 2, part.Size.Z * 0.42
	local cf = part.CFrame
	return {
		cf * Vector3.new(sx, sy, sz),
		cf * Vector3.new(-sx, sy, sz),
		cf * Vector3.new(sx, sy, -sz),
		cf * Vector3.new(-sx, sy, -sz),
		cf * Vector3.new(0, sy, 0),
	}
end

local function stepFloater(part, dt)
	if part.Anchored or not part:IsDescendantOf(workspace) then
		return
	end
	local mass = part.AssemblyMass
	local floatDepth = part:GetAttribute("FloatDepth") or 1
	local points = floatPoints(part)
	local share = 1 / #points
	local anyWet = false

	for _, p in ipairs(points) do
		local s = WaterPath.sample(p)
		if s and p.Y < s.height then
			anyWet = true
			local submerged = math.min((s.height - p.Y) / floatDepth, 2.5)
			local v = part:GetVelocityAtPosition(p)
			-- buoyancy (balances gravity when sitting at FloatDepth) + bob damping
			local up = mass * workspace.Gravity * share * submerged - v.Y * mass * CONFIG.VerticalDamping * share
			-- current: drag horizontal velocity toward the flow velocity
			local flowVel = s.direction * s.speed
			local grip = mass * CONFIG.FlowGrip * share * math.min(submerged, 1)
			local push = Vector3.new((flowVel.X - v.X) * grip, up, (flowVel.Z - v.Z) * grip)
			part:ApplyImpulseAtPosition(push * dt, p)
		end
	end

	if anyWet then
		local size = part.Size
		local inertia = mass * (size.X ^ 2 + size.Y ^ 2 + size.Z ^ 2) / 12
		part:ApplyAngularImpulse(-part.AssemblyAngularVelocity * inertia * CONFIG.SpinDamping * dt)
	end
end

RunService.Heartbeat:Connect(function(dt)
	for _, part in ipairs(CollectionService:GetTagged(FLOATS_TAG)) do
		stepFloater(part, dt)
	end
end)

-------------------------------------------------------------------- mattress, debris, players
local mattress
local lowestY = 0
local debris = {}

local function getMattress()
	if mattress and mattress.Parent then
		return mattress
	end
	local template = ServerStorage:FindFirstChild("AirMattress")
	if template and template:IsA("BasePart") then
		mattress = template:Clone()
	else
		mattress = makePart({
			Name = "AirMattress",
			Size = Vector3.new(17, 3.5, 12),
			Color = Color3.fromRGB(38, 102, 192),
			Material = Enum.Material.SmoothPlastic,
		})
	end
	mattress.Parent = root
	makeFloater(mattress)
	return mattress
end

local function placeCharacter(player, index)
	local m = getMattress()
	local character = player.Character
	if character then
		local offset = CFrame.new(((index or 1) - 1) % 3 * 4 - 4, m.Size.Y / 2 + 3, 0)
		character:PivotTo(m.CFrame * offset)
	end
end

local function resetMattress()
	local m = getMattress()
	local pos, dir = WaterPath.pointAt(1, 0.35, 0)
	-- long side along the flow
	m.CFrame = CFrame.lookAt(pos + Vector3.new(0, 1, 0), pos + Vector3.new(0, 1, 0) + flat(dir)) * CFrame.Angles(0, math.pi / 2, 0)
	m.AssemblyLinearVelocity = Vector3.zero
	m.AssemblyAngularVelocity = Vector3.zero
	makeFloater(m)
	for i, player in ipairs(Players:GetPlayers()) do
		placeCharacter(player, i)
	end
end

local function spawnDebris(rng)
	if #debris >= CONFIG.MaxDebris then
		return
	end
	local _, _, width = WaterPath.pointAt(1, 0.1, 0)
	local pos = WaterPath.pointAt(1, 0.1, rng:NextNumber(-0.4, 0.4) * width)
	local plank = rng:NextNumber() < 0.5
	local part = makePart({
		Name = "Debris",
		Size = if plank then Vector3.new(1.2, 1, rng:NextNumber(6, 10)) else Vector3.one * rng:NextNumber(2.5, 4),
		CFrame = CFrame.new(pos + Vector3.new(0, 2, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0),
		Color = if plank then Color3.fromRGB(120, 92, 60) else Color3.fromRGB(150, 120, 80),
		Material = Enum.Material.Wood,
		CustomPhysicalProperties = PhysicalProperties.new(0.45, 0.5, 0.3),
		Parent = root,
	})
	makeFloater(part)
	table.insert(debris, { part = part, born = os.clock() })
end

local function cleanupDebris(all)
	for i = #debris, 1, -1 do
		local d = debris[i]
		local gone = not d.part.Parent
		if all or gone or d.part.Position.Y < lowestY - 40 or os.clock() - d.born > 180 then
			if d.part.Parent then
				d.part:Destroy()
			end
			table.remove(debris, i)
		end
	end
end

-------------------------------------------------------------------- generate / commands
local function generate()
	local seed = CONFIG.Seed
	if seed == 0 then
		seed = math.random(1, 1073741823)
	end
	local rng = Random.new(seed)
	local wps = generatePath(rng)
	WaterPath.setWaypoints(wps)
	lowestY = math.huge
	for _, wp in ipairs(wps) do
		lowestY = math.min(lowestY, wp.position.Y)
	end
	buildStreet(wps, rng)
	cleanupDebris(true)
	root:SetAttribute("Seed", seed)
	root:SetAttribute("Path", WaterPath.encode(wps)) -- clients rebuild foam from this
	resetMattress()
	print(("[WaterTest] generated path, seed %d, %d waypoints"):format(seed, #wps))
end

local lastRegen = 0
command.OnServerEvent:Connect(function(player, action)
	if action == "reset" then
		resetMattress()
	elseif action == "regen" and os.clock() - lastRegen > 3 then
		lastRegen = os.clock()
		generate()
	end
end)

Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function()
		task.wait(0.5)
		placeCharacter(player, #Players:GetPlayers())
	end)
end)

generate()

local debrisRng = Random.new()
task.spawn(function()
	while true do
		task.wait(CONFIG.DebrisEvery)
		cleanupDebris(false)
		spawnDebris(debrisRng)
		local m = getMattress()
		if m.Position.Y < lowestY - 40 then
			resetMattress() -- fell off the end of the path
		end
	end
end)
