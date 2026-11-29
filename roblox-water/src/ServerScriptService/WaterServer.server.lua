-- WaterServer (Script in ServerScriptService)
-- Finds unanchored parts inside water and applies buoyancy to them.
-- Player characters are skipped here: each player's client handles its own character (WaterSwim).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WaterSystem = ReplicatedStorage:WaitForChild("WaterSystem")
local Registry = require(WaterSystem:WaitForChild("WaterRegistry"))
local Buoyancy = require(WaterSystem:WaitForChild("Buoyancy"))

local SCAN_INTERVAL = 0.2 -- seconds between searches for parts entering/leaving water
local MAX_PARTS_PER_WATER = 300

local tracked: { [BasePart]: BasePart } = {} -- [part] = waterPart
local serverOwnedRoots: { [BasePart]: boolean } = {}

local function setupWaterPart(water: BasePart)
	water.Anchored = true
	water.CanCollide = false
	water.CanTouch = false
	water.CanQuery = false
end
for water in Registry.Waters do
	setupWaterPart(water)
end
Registry.Added:Connect(setupWaterPart)

local function belongsToPlayer(part: BasePart): boolean
	local root = part.AssemblyRootPart or part
	local model = root:FindFirstAncestorOfClass("Model")
	while model do
		if Players:GetPlayerFromCharacter(model) then
			return true
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return false
end

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude
overlap.RespectCanCollide = false
overlap.MaxParts = MAX_PARTS_PER_WATER

local function scan()
	local waterList = {}
	for water in Registry.Waters do
		table.insert(waterList, water)
	end
	overlap.FilterDescendantsInstances = waterList

	local found: { [BasePart]: BasePart } = {}
	for water, params in Registry.Waters do
		-- Box = water volume extended upward to cover the highest wave crest.
		local extra = params.MaxAmplitude
		local boxCFrame = water.CFrame * CFrame.new(0, extra * 0.5, 0)
		local boxSize = water.Size + Vector3.new(0, extra, 0)
		for _, part in workspace:GetPartBoundsInBox(boxCFrame, boxSize, overlap) do
			if not found[part] and not part.Anchored and not part.Massless then
				local root = part.AssemblyRootPart
				if root and not root.Anchored and not belongsToPlayer(part) then
					found[part] = water
				end
			end
		end
	end
	tracked = found

	-- Forces only work on the machine that simulates the part, so the server takes
	-- ownership of assemblies while they are in water and hands it back afterwards.
	local roots = {}
	for part in tracked do
		roots[part.AssemblyRootPart] = true
	end
	for root in roots do
		if not serverOwnedRoots[root] then
			local ok, canSet = pcall(root.CanSetNetworkOwnership, root)
			if ok and canSet then
				pcall(root.SetNetworkOwner, root, nil)
			end
			serverOwnedRoots[root] = true
		end
	end
	for root in serverOwnedRoots do
		if not roots[root] then
			serverOwnedRoots[root] = nil
			if root.Parent then
				pcall(root.SetNetworkOwnershipAuto, root)
			end
		end
	end
end

task.spawn(function()
	while true do
		scan()
		task.wait(SCAN_INTERVAL)
	end
end)

RunService.PreSimulation:Connect(function(dt)
	if next(tracked) == nil then
		return
	end
	local t = Registry.now()
	for part, water in tracked do
		local params = Registry.Waters[water]
		if params and part.Parent and not part.Anchored then
			Buoyancy.step(part, water, params, t, dt)
		else
			tracked[part] = nil
		end
	end
end)
