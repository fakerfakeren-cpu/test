-- WaterVisuals (LocalScript in StarterPlayer > StarterPlayerScripts)
-- Builds an animated wave mesh on top of every "Water" part (EditableMesh) and adds an
-- underwater color/blur effect when the camera dips below the surface.

local AssetService = game:GetService("AssetService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WaterSystem = ReplicatedStorage:WaitForChild("WaterSystem")
local Registry = require(WaterSystem:WaitForChild("WaterRegistry"))
local WaveMath = require(WaterSystem:WaitForChild("WaveMath"))

local CONFIG = {
	TargetCellSize = 4, -- studs between vertices (smaller = smoother, slower)
	MaxCellsPerSide = 64, -- cap per water part; use several water parts for big oceans
	UpdateRate = 30, -- mesh updates per second
	UpdateDistance = 800, -- stop animating water further than this from the camera
	FlipWinding = false, -- set true if the surface is invisible from above

	Color = Color3.fromRGB(26, 102, 150),
	Material = Enum.Material.Glass,
	Transparency = 0.3,
	Reflectance = 0.2,

	-- The see-through volume under the surface, so the water has depth
	BodyColor = Color3.fromRGB(14, 62, 98),
	BodyTransparency = 0.35,

	UnderwaterTint = Color3.fromRGB(110, 175, 215),
	UnderwaterBlur = 6,
	UnderwaterFogColor = Color3.fromRGB(18, 70, 105),
	UnderwaterVisibility = 70, -- studs you can see underwater
}

local folder = Instance.new("Folder")
folder.Name = "WaterSurfaces"
folder.Parent = workspace

local surfaces = {} -- [water] = surface data

local function destroySurface(water)
	local s = surfaces[water]
	if s then
		surfaces[water] = nil
		if s.meshPart then
			s.meshPart:Destroy()
		end
		if s.body then
			s.body:Destroy()
		end
		if s.mesh then
			s.mesh:Destroy()
		end
	end
end

local function buildSurface(water: BasePart)
	destroySurface(water)
	local params = Registry.Waters[water]
	if not params then
		return
	end
	water.Transparency = 1 -- the tagged part is just the volume; the mesh is what you see

	local sx, sz = water.Size.X, water.Size.Z
	local nx = math.clamp(math.ceil(sx / CONFIG.TargetCellSize), 1, CONFIG.MaxCellsPerSide)
	local nz = math.clamp(math.ceil(sz / CONFIG.TargetCellSize), 1, CONFIG.MaxCellsPerSide)

	local ok, mesh = pcall(function()
		return AssetService:CreateEditableMesh()
	end)
	if not ok or not mesh then
		warn("[Water] Could not create EditableMesh (check Game Settings > Security):", mesh)
		return
	end

	local top = water.CFrame * CFrame.new(0, water.Size.Y * 0.5, 0)
	local t = Registry.now()
	local verts, normals, lx, lz, wx, wz = {}, {}, {}, {}, {}, {}

	for j = 0, nz do
		for i = 0, nx do
			local x = -sx * 0.5 + sx * i / nx
			local z = -sz * 0.5 + sz * j / nz
			local world = top:PointToWorldSpace(Vector3.new(x, 0, z))
			local h = WaveMath.getHeight(params, world.X, world.Z, t)
			local k = #verts + 1
			verts[k] = mesh:AddVertex(Vector3.new(x, h, z))
			normals[k] = mesh:AddNormal() -- no argument = normal recomputed automatically
			lx[k], lz[k], wx[k], wz[k] = x, z, world.X, world.Z
		end
	end

	local function tri(a, b, c)
		if CONFIG.FlipWinding then
			b, c = c, b
		end
		local face = mesh:AddTriangle(verts[a], verts[b], verts[c])
		mesh:SetFaceNormals(face, { normals[a], normals[b], normals[c] })
	end
	local function idx(i, j)
		return j * (nx + 1) + i + 1
	end
	for j = 0, nz - 1 do
		for i = 0, nx - 1 do
			local a, b, c, d = idx(i, j), idx(i + 1, j), idx(i, j + 1), idx(i + 1, j + 1)
			tri(a, c, b)
			tri(b, c, d)
		end
	end

	-- Invisible zero-area "pin" triangle at a corner fixes the mesh's vertical bounds,
	-- so the part doesn't rescale as waves move up and down.
	local pinH = math.max(params.MaxAmplitude * 2, 1)
	local p0 = mesh:AddVertex(Vector3.new(-sx * 0.5, -pinH, -sz * 0.5))
	local p1 = mesh:AddVertex(Vector3.new(-sx * 0.5, 0, -sz * 0.5))
	local p2 = mesh:AddVertex(Vector3.new(-sx * 0.5, pinH, -sz * 0.5))
	mesh:AddTriangle(p0, p1, p2)

	local okPart, meshPart = pcall(function()
		return AssetService:CreateMeshPartAsync(Content.fromObject(mesh))
	end)
	if not okPart or not meshPart then
		warn("[Water] Could not create surface MeshPart:", meshPart)
		mesh:Destroy()
		return
	end
	meshPart.Name = water.Name .. "_Surface"
	meshPart.Anchored = true
	meshPart.CanCollide = false
	meshPart.CanTouch = false
	meshPart.CanQuery = false
	meshPart.CastShadow = false
	meshPart.Material = CONFIG.Material
	meshPart.Color = CONFIG.Color
	meshPart.Transparency = CONFIG.Transparency
	meshPart.Reflectance = CONFIG.Reflectance
	meshPart.Size = meshPart.MeshSize
	meshPart.CFrame = top
	meshPart.Parent = folder

	-- Water body: same footprint, from the bottom up to just below the lowest wave trough,
	-- so it never pokes through the moving surface.
	local bodyTop = water.Size.Y * 0.5 - params.MaxAmplitude
	local bodyHeight = bodyTop + water.Size.Y * 0.5
	local body
	if bodyHeight > 0.05 then
		body = Instance.new("Part")
		body.Name = water.Name .. "_Body"
		body.Anchored = true
		body.CanCollide = false
		body.CanTouch = false
		body.CanQuery = false
		body.CastShadow = false
		body.Material = Enum.Material.SmoothPlastic -- Glass is expensive on big translucent volumes
		body.Color = CONFIG.BodyColor
		body.Transparency = CONFIG.BodyTransparency
		body.Size = Vector3.new(sx, bodyHeight, sz)
		body.CFrame = water.CFrame * CFrame.new(0, bodyTop - bodyHeight * 0.5, 0)
		body.Parent = folder
	end

	surfaces[water] = {
		mesh = mesh,
		meshPart = meshPart,
		body = body,
		verts = verts,
		lx = lx,
		lz = lz,
		wx = wx,
		wz = wz,
		count = #verts,
		radius = math.sqrt(sx * sx + sz * sz) * 0.5,
	}
end

local function updateSurface(water, s, t)
	local params = Registry.Waters[water]
	if not params then
		return
	end
	local mesh, verts, lx, lz, wx, wz = s.mesh, s.verts, s.lx, s.lz, s.wx, s.wz
	local getHeight = WaveMath.getHeight
	for k = 1, s.count do
		mesh:SetPosition(verts[k], Vector3.new(lx[k], getHeight(params, wx[k], wz[k], t), lz[k]))
	end
end

-- Build for existing + future water; rebuild (debounced) when a water part changes.
local pendingRebuild = {}
local function scheduleRebuild(water)
	if pendingRebuild[water] then
		return
	end
	pendingRebuild[water] = true
	task.delay(0.25, function()
		pendingRebuild[water] = nil
		if Registry.Waters[water] then
			buildSurface(water)
		end
	end)
end
for water in Registry.Waters do
	task.spawn(buildSurface, water)
end
Registry.Added:Connect(scheduleRebuild)
Registry.Changed:Connect(scheduleRebuild)
Registry.Removed:Connect(destroySurface)

-- Underwater effect
local tint = Instance.new("ColorCorrectionEffect")
tint.Name = "UnderwaterTint"
tint.TintColor = CONFIG.UnderwaterTint
tint.Brightness = -0.05
tint.Contrast = 0.1
tint.Saturation = -0.15
tint.Enabled = false
tint.Parent = Lighting

local blur = Instance.new("BlurEffect")
blur.Name = "UnderwaterBlur"
blur.Size = CONFIG.UnderwaterBlur
blur.Enabled = false
blur.Parent = Lighting

-- Underwater fog. If the place has an Atmosphere, Roblox ignores Lighting fog, so we
-- thicken the Atmosphere instead. Original values are restored when you surface.
local wasUnderwater = false
local saved = {}
local function setUnderwater(on: boolean)
	if on == wasUnderwater then
		return
	end
	wasUnderwater = on
	tint.Enabled = on
	blur.Enabled = on
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if on then
		if atmosphere then
			saved.atmosphere = atmosphere
			saved.density, saved.offset = atmosphere.Density, atmosphere.Offset
			saved.color, saved.decay, saved.haze = atmosphere.Color, atmosphere.Decay, atmosphere.Haze
			atmosphere.Density = 0.6
			atmosphere.Offset = 0
			atmosphere.Color = CONFIG.UnderwaterFogColor
			atmosphere.Decay = CONFIG.UnderwaterFogColor
			atmosphere.Haze = 2
		else
			saved.atmosphere = nil
			saved.fogStart, saved.fogEnd, saved.fogColor = Lighting.FogStart, Lighting.FogEnd, Lighting.FogColor
			Lighting.FogStart = 0
			Lighting.FogEnd = CONFIG.UnderwaterVisibility
			Lighting.FogColor = CONFIG.UnderwaterFogColor
		end
	else
		local a = saved.atmosphere
		if a then
			if a.Parent then
				a.Density, a.Offset = saved.density, saved.offset
				a.Color, a.Decay, a.Haze = saved.color, saved.decay, saved.haze
			end
		elseif saved.fogEnd then
			Lighting.FogStart, Lighting.FogEnd, Lighting.FogColor = saved.fogStart, saved.fogEnd, saved.fogColor
		end
	end
end

local accumulator = 0
RunService.RenderStepped:Connect(function(dt)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local camPos = camera.CFrame.Position
	local t = Registry.now()

	-- Underwater check every frame (cheap).
	local water, params = Registry.findWaterAt(camPos)
	local underwater = water ~= nil and camPos.Y < Registry.getSurfaceY(water, params, camPos.X, camPos.Z, t)
	setUnderwater(underwater)

	-- Mesh animation at a fixed rate.
	accumulator += dt
	if accumulator < 1 / CONFIG.UpdateRate then
		return
	end
	accumulator = 0
	for w, s in surfaces do
		local distance = (w.Position - camPos).Magnitude - s.radius
		if distance < CONFIG.UpdateDistance then
			updateSurface(w, s, t)
		end
	end
end)
