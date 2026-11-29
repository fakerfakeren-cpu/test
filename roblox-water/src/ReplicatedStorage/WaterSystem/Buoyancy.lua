-- Buoyancy (ModuleScript)
-- Archimedes buoyancy + water drag for a single BasePart.
--
-- Each part is split into 8 octants. For each octant we measure how deep it sits under the
-- (wavy) surface and push up at that point with  WaterDensity * octantVolume * gravity * submergedFraction.
-- Applying force per point (not at the center) is what makes boats tilt with waves and self-right.
--
-- Whether something floats depends on its DENSITY (mass / volume) vs WaterDensity:
--   density < WaterDensity  -> floats (lighter = sits higher)
--   density > WaterDensity  -> sinks (slowed by drag)
-- Welded models work automatically: every part contributes its own buoyancy to the assembly.

local WaveMath = require(script.Parent.WaveMath)

local Buoyancy = {}

local OCTANTS = {}
for _, x in { -0.25, 0.25 } do
	for _, y in { -0.25, 0.25 } do
		for _, z in { -0.25, 0.25 } do
			table.insert(OCTANTS, Vector3.new(x, y, z))
		end
	end
end

-- Applies one step of buoyancy/drag. Must run on the machine that owns the part's physics
-- (server for server-owned parts, the player's client for their own character).
-- Returns the submerged fraction (0..1).
function Buoyancy.step(part: BasePart, water: BasePart, params, t: number, dt: number): number
	if part.Massless then
		return 0
	end
	local mass = part.Mass
	local density = part.CurrentPhysicalProperties.Density
	if mass <= 0 or density <= 0 then
		return 0
	end

	-- Roblox computes mass = density * volume, so this is the part's real volume (works for meshes, balls, wedges).
	local volume = mass / density
	local cf = part.CFrame
	local size = part.Size

	-- Vertical extent of the rotated part; each octant layer covers half of it.
	local worldHeight = math.abs(cf.RightVector.Y) * size.X
		+ math.abs(cf.UpVector.Y) * size.Y
		+ math.abs(cf.LookVector.Y) * size.Z
	local slab = math.max(worldHeight * 0.5, 0.05)

	local liftImpulse = params.WaterDensity * (volume / 8) * workspace.Gravity * dt
	local dragFactor = math.min(params.Drag * dt, 1)
	local sampleMass = mass / 8

	local wcf = water.CFrame
	local half = water.Size * 0.5
	local topY = wcf.Position.Y + half.Y

	local total = 0
	for _, offset in OCTANTS do
		local p = cf:PointToWorldSpace(offset * size)
		local lp = wcf:PointToObjectSpace(p)
		if math.abs(lp.X) <= half.X and math.abs(lp.Z) <= half.Z and lp.Y >= -half.Y then
			local surfaceY = topY + WaveMath.getHeight(params, p.X, p.Z, t)
			local frac = math.clamp((surfaceY - p.Y) / slab + 0.5, 0, 1)
			if frac > 0 then
				total += frac
				-- Drag uses the velocity of this exact point, so it damps spinning as well as sliding.
				local v = part:GetVelocityAtPosition(p)
				local impulse = Vector3.new(0, liftImpulse * frac, 0) - v * (sampleMass * dragFactor * frac)
				part:ApplyImpulseAtPosition(impulse, p)
			end
		end
	end
	return total / 8
end

return Buoyancy
