-- Floating (ModuleScript) -> put in ReplicatedStorage, name it "Floating"
--
-- Shared physics for anything floating on the river. Runs wherever the part is
-- simulated: on the server for debris/cars, on the rider's own client for the
-- mattress (so the rider doesn't slide off a laggy platform).

local WaterPath = require(script.Parent:WaitForChild("WaterPath"))

local Floating = {}

Floating.Config = {
	FloatDepthRatio = 0.35, -- how deep things sit, as a fraction of their height
	VerticalDamping = 2.5,  -- higher = less bobbing
	FlowGrip = 1.6,         -- how quickly the current drags things to its speed
	SpinDamping = 0.8,      -- higher = less spinning

	-- chaos (all scale up in fast water)
	NormalSpeed = 40,       -- speed treated as "normal" for scaling the chaos
	TurbulenceAccel = 30,   -- sideways shoves, studs/s^2
	SpinAccel = 1.6,        -- random spin, rad/s^2
	WaveHeight = 0.9,       -- studs; rocks things as waves pass under them

	-- steering around things
	BankAccel = 45,         -- pushes away from the building walls
	ObstacleRadius = 10,    -- studs of "pillow" water around fixed obstacles
	ObstacleAccel = 90,     -- pushes around fixed obstacles instead of pinning

	-- un-sticking: catches anything the steering above misses
	UnstickAfter = 0.4,     -- seconds moving much slower than the current = stuck
	UnstickAccel = 140,     -- sideways shove while stuck (flips side every 1.2 s)
	UnstickLift = 35,       -- small hop to get over low edges
	UnstickTeleportAfter = 3, -- still stuck after this long: nudge it into open water
	UnstickTeleportDistance = 6,
}

local stuckState = setmetatable({}, { __mode = "k" })

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

local function speedFactor(s)
	return math.clamp(s.speed / Floating.Config.NormalSpeed, 0.4, 2)
end

-- Water surface including moving waves.
function Floating.surfaceHeight(s, p, now)
	return s.height + Floating.Config.WaveHeight * speedFactor(s) * math.noise(p.X / 18, p.Z / 18, now * 0.8) * 2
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

-- part: floating BasePart, dt: frame time, now: shared clock
-- (workspace:GetServerTimeNow()), obstacles: folder of anchored obstacle parts
function Floating.step(part, dt, now, obstacles)
	local C = Floating.Config
	if part.Anchored or not part:IsDescendantOf(workspace) then
		return
	end
	local mass = part.AssemblyMass
	local g = workspace.Gravity
	local floatDepth = part:GetAttribute("FloatDepth") or part.Size.Y * C.FloatDepthRatio
	local gripMul = part:GetAttribute("FlowGrip") or 1
	local points = floatPoints(part)
	local share = 1 / #points
	local wet = false

	-- buoyancy + current, per point (uneven water tilts and rocks the part)
	for _, p in ipairs(points) do
		local s = WaterPath.sample(p)
		if s then
			local surface = Floating.surfaceHeight(s, p, now)
			if p.Y < surface then
				wet = true
				local submerged = math.min((surface - p.Y) / floatDepth, 2.5)
				local v = part:GetVelocityAtPosition(p)
				local up = mass * g * share * submerged - v.Y * mass * C.VerticalDamping * share
				local flowVel = s.direction * s.speed
				local grip = mass * C.FlowGrip * gripMul * share * math.min(submerged, 1)
				part:ApplyImpulseAtPosition(Vector3.new((flowVel.X - v.X) * grip, up, (flowVel.Z - v.Z) * grip) * dt, p)
			end
		end
	end
	if not wet then
		return
	end

	local pos = part.Position
	local s = WaterPath.sample(pos)
	if not s then
		return
	end
	local fwd = flat(s.direction)
	if fwd.Magnitude < 1e-3 then
		return
	end
	fwd = fwd.Unit
	local right = fwd:Cross(Vector3.yAxis)
	local sf = speedFactor(s)
	local accel = Vector3.zero

	-- turbulence: swirling sideways shoves, stronger in fast water
	accel += right * (C.TurbulenceAccel * sf * math.noise(pos.X / 35, pos.Z / 35, now * 0.5) * 2)

	-- banks: water bounces off the walls, so push back toward the middle
	local halfExtent = math.max(part.Size.X, part.Size.Z) / 2
	local overlap = math.abs(s.lateral) + halfExtent - (s.width / 2 - 2)
	if overlap > 0 then
		local towardMiddle = if s.lateral > 0 then -1 else 1
		accel += right * (towardMiddle * C.BankAccel * math.min(overlap / 4, 2))
	end

	-- fixed obstacles: water flows around them, and so do you
	if obstacles then
		for _, obs in ipairs(obstacles:GetChildren()) do
			if obs:IsA("BasePart") and obs.Anchored then
				local d = flat(pos - obs.Position)
				local reach = C.ObstacleRadius + math.max(obs.Size.X, obs.Size.Z) / 2 + halfExtent
				local dist = d.Magnitude
				local ahead = -d:Dot(fwd) -- > 0 when the obstacle is downstream of us
				if dist < reach and ahead > -halfExtent then
					local side = d:Dot(right)
					local dirSign = if side >= 0 then 1 else -1
					accel += right * (dirSign * C.ObstacleAccel * (1 - dist / reach))
				end
			end
		end
	end

	-- stuck detection: moving much slower than the water for a while
	local st = stuckState[part]
	if not st then
		st = { time = 0, age = 0 }
		stuckState[part] = st
	end
	st.age += dt -- grace period: newly spawned things are still speeding up
	local forwardSpeed = part.AssemblyLinearVelocity:Dot(fwd)
	if st.age > 1.5 and s.speed > 8 and forwardSpeed < s.speed * 0.25 then
		st.time += dt
	else
		st.time = math.max(0, st.time - dt * 2)
	end

	local teleportOffset = nil
	if st.time > C.UnstickAfter then
		-- head for the middle of the river first; if that side is blocked,
		-- alternate sides every 1.2 s
		local towardMiddle = if s.lateral > 0 then -1 else 1
		local flip = math.floor((st.time - C.UnstickAfter) / 1.2) % 2 == 1
		local dirSign = if flip then -towardMiddle else towardMiddle
		accel += right * (dirSign * C.UnstickAccel) + Vector3.yAxis * C.UnstickLift

		if st.time > C.UnstickTeleportAfter then
			teleportOffset = right * (towardMiddle * C.UnstickTeleportDistance) + Vector3.new(0, 2, 0)
			part.CFrame = part.CFrame + teleportOffset
			part.AssemblyLinearVelocity = fwd * (s.speed * 0.5)
			part.AssemblyAngularVelocity = Vector3.zero
			st.time = 0
		end
	end

	part:ApplyImpulse(accel * mass * dt)

	-- random spin + spin damping
	local size = part.Size
	local inertia = mass * (size.X ^ 2 + size.Y ^ 2 + size.Z ^ 2) / 12
	local spin = C.SpinAccel * sf * math.noise(pos.X / 30, pos.Z / 30, now * 0.7 + 50) * 2
	part:ApplyAngularImpulse((Vector3.yAxis * spin - part.AssemblyAngularVelocity * C.SpinDamping) * inertia * dt)

	-- if it was nudged, the caller can move riders by the same amount
	return teleportOffset
end

return Floating
