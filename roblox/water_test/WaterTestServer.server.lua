-- WaterTestServer (Script) -> put in ServerScriptService
--
-- TEST SCAFFOLD: builds a random flooded street (water, street floor, buildings,
-- cars), floats debris on it, and hands the mattress's physics to the player
-- riding it. Press R in game to reset onto the mattress, G for a new path.
--
-- Optional: put your mattress MeshPart in ServerStorage named "AirMattress".
-- Without it a blue placeholder block is used.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local WaterPath = require(ReplicatedStorage:WaitForChild("WaterPath"))
local Floating = require(ReplicatedStorage:WaitForChild("Floating"))
local Ragdoll = require(ReplicatedStorage:WaitForChild("Ragdoll"))

-------------------------------------------------------------------- settings
local CONFIG = {
	Seed = 0,               -- 0 = new random path each time; any other number = same path every time
	Sections = 28,          -- how many street sections to generate
	BaseSpeed = 40,         -- normal current speed (studs/second)
	StartHeight = 20,       -- water surface height at the start
	WaterDepth = 10,        -- street floor is this far below the surface

	StreetWidth = { 60, 85 },
	AlleyWidth = 40,

	-- chance of each section type (the rest are normal streets with a turn)
	WaterfallChance = 0.10,
	RapidChance = 0.18,
	AlleyChance = 0.12,

	CarsPerSection = { 0, 3 },  -- min / max cars per section
	FloatingCarChance = 0.5,    -- the rest are stuck to the street (fixed obstacles)
	DebrisEvery = 1.5,          -- seconds between debris spawns
	MaxDebris = 50,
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
	local parent = props.Parent
	for k, v in pairs(props) do
		if k ~= "Parent" then
			p[k] = v
		end
	end
	p.Parent = parent
	return p
end

-- simulatedBy: a Player whose client runs this part's physics, or nil for the server
local function makeFloater(part, simulatedBy)
	part.Anchored = false
	CollectionService:AddTag(part, FLOATS_TAG)
	part:SetAttribute("SimulatedBy", if simulatedBy then simulatedBy.UserId else 0)
	pcall(function()
		part:SetNetworkOwner(simulatedBy)
	end)
end

-------------------------------------------------------------------- path generation
local function heading2dir(h)
	return Vector3.new(math.sin(h), 0, -math.cos(h))
end

local function generatePath(rng)
	local list = {}
	local pos = Vector3.new(0, CONFIG.StartHeight, 0)
	local heading = 0
	local width = CONFIG.StreetWidth[2]
	local function add(p, w, s)
		table.insert(list, { position = p, width = w, speed = s })
	end

	-- short calm start so you can get on
	add(pos, width, CONFIG.BaseSpeed * 0.4)
	pos = pos + heading2dir(heading) * 50
	add(pos, width, CONFIG.BaseSpeed * 0.8)

	for i = 1, CONFIG.Sections do
		local roll = rng:NextNumber()
		local fwd = heading2dir(heading)
		if i > 2 and roll < CONFIG.WaterfallChance then
			-- waterfall: steep drop, then a run-out to land in
			pos = pos + fwd * 8 - Vector3.new(0, rng:NextNumber(8, 14), 0)
			add(pos, width, CONFIG.BaseSpeed * 1.5)
			pos = pos + fwd * 45
			add(pos, width, CONFIG.BaseSpeed)
		elseif roll < CONFIG.WaterfallChance + CONFIG.RapidChance then
			-- rapid: a downhill street, the current speeds up a lot
			local len = rng:NextNumber(80, 120)
			pos = pos + fwd * len - Vector3.new(0, len * rng:NextNumber(0.12, 0.2), 0)
			add(pos, width * 0.85, CONFIG.BaseSpeed * 1.7)
		elseif roll < CONFIG.WaterfallChance + CONFIG.RapidChance + CONFIG.AlleyChance then
			-- narrower street: squeezes the flow, faster
			pos = pos + fwd * rng:NextNumber(50, 70)
			add(pos, CONFIG.AlleyWidth, CONFIG.BaseSpeed * 1.4)
		else
			-- normal street with a turn (kept within +-70 deg so it never loops back)
			heading = math.clamp(heading + math.rad(rng:NextNumber(-35, 35)), -math.rad(70), math.rad(70))
			width = rng:NextNumber(CONFIG.StreetWidth[1], CONFIG.StreetWidth[2])
			pos = pos + heading2dir(heading) * rng:NextNumber(60, 100)
			add(pos, width, CONFIG.BaseSpeed * rng:NextNumber(0.9, 1.2))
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
	local dir = ab.Unit
	local center = (a.position + b.position) / 2 + dir * ((extB - extA) / 2)
	props.Size = Vector3.new(math.max(a.width, b.width), thickness, ab.Magnitude + extA + extB)
	props.CFrame = CFrame.lookAt(center, center + dir) * CFrame.new(0, yOffset - thickness / 2, 0)
	props.Parent = folder
	return makePart(props)
end

local function buildStreet(wps, rng)
	local waterFolder = newFolder("Water")
	local floorFolder = newFolder("Floor")
	local buildingFolder = newFolder("Buildings")
	local carFolder = newFolder("Cars")              -- fixed obstacles (Floating steers around these)
	local floatingCarFolder = newFolder("FloatingCars")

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
					local blockLen = math.min(rng:NextNumber(14, 28), L - s)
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

			-- cars: some stuck on the street (obstacles), some floating and drifting slower
			-- than the current, so you catch up and bump into them
			if i >= 3 and L >= 30 then
				for _ = 1, rng:NextInteger(CONFIG.CarsPerSection[1], CONFIG.CarsPerSection[2]) do
					local t = rng:NextNumber(0.15, 0.85)
					local _, _, width = WaterPath.pointAt(i, t, 0)
					local lateral = rng:NextNumber(-1, 1) * math.max(0, width / 2 - 10)
					local pos = WaterPath.pointAt(i, t, lateral)
					local floating = rng:NextNumber() < CONFIG.FloatingCarChance
					local car = makePart({
						Name = if floating then "FloatingCar" else "Car",
						Size = Vector3.new(7, 4.5, 14),
						CFrame = CFrame.new(pos - Vector3.new(0, if floating then 2 else 1.6, 0))
							* CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0),
						Color = Color3.fromHSV(rng:NextNumber(), 0.55, 0.6),
						Material = Enum.Material.Metal,
						Parent = if floating then floatingCarFolder else carFolder,
					})
					if floating then
						car.CustomPhysicalProperties = PhysicalProperties.new(0.5, 0.4, 0.3)
						car:SetAttribute("FloatDepth", car.Size.Y * 0.7) -- rides low, mostly sunk
						car:SetAttribute("FlowGrip", 0.35)               -- drifts slower than the water
						makeFloater(car, nil)
					end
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

-------------------------------------------------------------------- server-side floating
RunService.Heartbeat:Connect(function(dt)
	local now = workspace:GetServerTimeNow()
	local obstacles = root:FindFirstChild("Cars")
	for _, part in ipairs(CollectionService:GetTagged(FLOATS_TAG)) do
		-- parts handed to a player's client are simulated there instead
		if part:GetAttribute("SimulatedBy") == 0 then
			Floating.step(part, dt, now, obstacles)
		end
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
	mattress.Name = "AirMattress"
	-- light, slippery and bouncy: glances off things instead of sticking
	mattress.CustomPhysicalProperties = PhysicalProperties.new(0.3, 0.25, 0.5, 1, 1)
	mattress.Parent = root
	return mattress
end

local function placeCharacter(player, index)
	local m = getMattress()
	local character = player.Character
	if character then
		Ragdoll.set(character, false)
		local offset = CFrame.new(((index or 1) - 1) % 3 * 4 - 4, m.Size.Y / 2 + 3, 0)
		character:PivotTo(m.CFrame * offset)
		command:FireClient(player, "placed") -- client stops floating / ragdolling
	end
end

-- rider: the player whose computer will simulate the mattress (nil = first player)
local function resetMattress(rider)
	rider = rider or Players:GetPlayers()[1]
	local m = getMattress()
	local pos, dir = WaterPath.pointAt(1, 0.4, 0)
	local p = pos + Vector3.new(0, 1, 0)
	-- long side along the flow
	m.Anchored = true
	m.CFrame = CFrame.lookAt(p, p + flat(dir)) * CFrame.Angles(0, math.pi / 2, 0)
	m.AssemblyLinearVelocity = Vector3.zero
	m.AssemblyAngularVelocity = Vector3.zero
	makeFloater(m, rider)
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
	makeFloater(part, nil)
	table.insert(debris, { part = part, born = os.clock() })
end

local function cleanupDebris(all)
	for i = #debris, 1, -1 do
		local d = debris[i]
		if all or not d.part.Parent or d.part.Position.Y < lowestY - 40 or os.clock() - d.born > 180 then
			if d.part.Parent then
				d.part:Destroy()
			end
			table.remove(debris, i)
		end
	end
end

-------------------------------------------------------------------- generate / commands
local function generate(rider)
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
	root:SetAttribute("Path", WaterPath.encode(wps)) -- clients rebuild foam + physics from this
	resetMattress(rider)
	print(("[WaterTest] generated path, seed %d, %d waypoints"):format(seed, #wps))
end

local lastRegen = 0
command.OnServerEvent:Connect(function(player, action, value)
	if action == "ragdoll" then
		if typeof(value) == "boolean" and player.Character then
			Ragdoll.set(player.Character, value)
		end
	elseif action == "reset" then
		resetMattress(player)
	elseif action == "regen" and os.clock() - lastRegen > 3 then
		lastRegen = os.clock()
		generate(player)
	end
end)

Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(character)
		Ragdoll.setup(character)
		task.wait(0.5)
		local m = getMattress()
		if m:GetAttribute("SimulatedBy") == 0 then
			makeFloater(m, player) -- first player to arrive rides it
		end
		placeCharacter(player, #Players:GetPlayers())
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	local m = getMattress()
	if m:GetAttribute("SimulatedBy") == player.UserId then
		local others = Players:GetPlayers()
		local nextRider = nil
		for _, p in ipairs(others) do
			if p ~= player then
				nextRider = p
				break
			end
		end
		makeFloater(m, nextRider)
	end
end)

generate(nil)

local debrisRng = Random.new()
task.spawn(function()
	while true do
		task.wait(CONFIG.DebrisEvery)
		cleanupDebris(false)
		spawnDebris(debrisRng)
		local m = getMattress()
		if m.Position.Y < lowestY - 40 then
			resetMattress(nil) -- fell off the end of the path
		end
	end
end)
