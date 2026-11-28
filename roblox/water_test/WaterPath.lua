-- WaterPath (ModuleScript) -> put in ReplicatedStorage, name it "WaterPath"
--
-- The river is a list of waypoints. Each waypoint has a position (its Y is the
-- water surface height there), a width and a flow speed. Everything else --
-- floating, current, foam, buildings -- asks this module one question:
-- "at this spot, how high is the water, which way does it flow, how fast?"

local WaterPath = {}

WaterPath.waypoints = {} -- array of { position = Vector3, width = number, speed = number }

-- Water counts as present this far beyond the nominal width. Must be generous:
-- the visible water strips and buildings don't follow the width exactly
-- (corners, narrowing alleys), and anything over visible water must float.
-- The buildings are what actually bound the river.
local EDGE_MARGIN = 12

function WaterPath.setWaypoints(list)
	WaterPath.waypoints = list
end

-- Waypoints travel from server to clients as one string attribute, so a client
-- never sees a half-built path.
function WaterPath.encode(list)
	local parts = {}
	for _, wp in ipairs(list) do
		local p = wp.position
		table.insert(parts, string.format("%.3f,%.3f,%.3f,%.3f,%.3f", p.X, p.Y, p.Z, wp.width, wp.speed))
	end
	return table.concat(parts, ";")
end

function WaterPath.decode(str)
	local list = {}
	for chunk in string.gmatch(str or "", "[^;]+") do
		local x, y, z, w, s = string.match(chunk, "([^,]+),([^,]+),([^,]+),([^,]+),([^,]+)")
		if x then
			table.insert(list, {
				position = Vector3.new(tonumber(x), tonumber(y), tonumber(z)),
				width = tonumber(w),
				speed = tonumber(s),
			})
		end
	end
	return list
end

local function flatRight(ab)
	local flat = Vector3.new(ab.X, 0, ab.Z)
	if flat.Magnitude < 1e-3 then
		return Vector3.xAxis
	end
	return flat.Unit:Cross(Vector3.yAxis)
end

-- Point on segment `seg` (1 .. n-1) at fraction t, shifted sideways by `lateral`.
-- Returns position, flow direction (unit, includes slope), width, speed, segment length.
function WaterPath.pointAt(seg, t, lateral)
	local wps = WaterPath.waypoints
	local a, b = wps[seg], wps[seg + 1]
	local ab = b.position - a.position
	local pos = a.position + ab * t + flatRight(ab) * (lateral or 0)
	local width = a.width + (b.width - a.width) * t
	local speed = a.speed + (b.speed - a.speed) * t
	return pos, ab.Unit, width, speed, ab.Magnitude
end

-- Water info at world position p, or nil if p is not over the river.
-- Fields: height, direction, speed, width, segment, t, lateral
function WaterPath.sample(p)
	local wps = WaterPath.waypoints
	local n = #wps
	if n < 2 then
		return nil
	end

	local best = nil
	local bestDist = math.huge
	for i = 1, n - 1 do
		local a, b = wps[i], wps[i + 1]
		local ab = b.position - a.position
		local abFlat = Vector3.new(ab.X, 0, ab.Z)
		local lenSq = abFlat:Dot(abFlat)
		local ap = p - a.position
		local rawT = 0
		if lenSq > 1e-6 then
			rawT = Vector3.new(ap.X, 0, ap.Z):Dot(abFlat) / lenSq
		end
		local pastEnd = (i == n - 1 and rawT > 1.02)
		local t = math.clamp(rawT, 0, 1)
		local closest = a.position + ab * t
		local off = Vector3.new(p.X - closest.X, 0, p.Z - closest.Z)
		local dist = off.Magnitude
		if dist < bestDist and not pastEnd then
			bestDist = dist
			best = {
				height = closest.Y,
				direction = ab.Unit,
				speed = a.speed + (b.speed - a.speed) * t,
				width = a.width + (b.width - a.width) * t,
				segment = i,
				t = t,
				lateral = off:Dot(flatRight(ab)),
			}
		end
	end

	if best and bestDist <= best.width / 2 + EDGE_MARGIN then
		return best
	end
	return nil
end

return WaterPath
