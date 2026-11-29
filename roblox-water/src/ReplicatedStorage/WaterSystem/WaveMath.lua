-- WaveMath (ModuleScript)
-- Deterministic wave height function shared by server physics and client visuals.
-- Both sides use workspace:GetServerTimeNow(), so floating objects line up with the waves players see.

local WaveMath = {}

-- Every value can be overridden per water part with an Attribute of the same name.
WaveMath.Defaults = {
	WaveHeight = 1.5, -- amplitude of the main swell (studs)
	WaveLength = 80, -- wavelength of the main swell (studs)
	WaveSpeed = 1, -- time multiplier (1 = physically plausible speed)
	WaveDirection = 30, -- main travel direction, degrees around Y
	Choppiness = 1.6, -- 1 = smooth sine waves, higher = sharper crests / flatter troughs
	WaterDensity = 1, -- Roblox density units; water = 1, default Plastic = 0.7
	Drag = 1.5, -- how fast water slows things down (per second)
}

-- Gravity used only for wave dispersion (speed vs wavelength). ~35 studs/s^2 is real
-- gravity if 1 stud ~= 0.28 m, which gives realistic-looking swell speeds.
local WAVE_GRAVITY = 35

-- Wave components relative to the main swell:
-- { amplitude scale, wavelength scale, direction offset (deg), phase offset }
-- Several waves with different lengths/directions break up the obvious repetition.
local COMPONENTS = {
	{ 1.00, 1.00, 0, 0.0 },
	{ 0.45, 0.61, 37, 1.7 },
	{ 0.28, 0.37, -52, 4.1 },
	{ 0.14, 0.21, 81, 2.6 },
	{ 0.07, 0.12, -23, 5.3 },
}

function WaveMath.getParams(waterPart: BasePart)
	local p = {}
	for name, default in WaveMath.Defaults do
		local value = waterPart:GetAttribute(name)
		p[name] = if typeof(value) == typeof(default) then value else default
	end
	p.Choppiness = math.max(p.Choppiness, 1)

	local waves = {}
	local maxAmplitude = 0
	for i, c in COMPONENTS do
		local length = math.max(p.WaveLength * c[2], 1)
		local k = 2 * math.pi / length -- wave number
		local omega = math.sqrt(WAVE_GRAVITY * k) * p.WaveSpeed -- deep-water dispersion
		local angle = math.rad(p.WaveDirection + c[3])
		local amp = p.WaveHeight * c[1]
		maxAmplitude += amp
		waves[i] = {
			kx = math.cos(angle) * k,
			kz = math.sin(angle) * k,
			omega = omega,
			amp = amp,
			phase = c[4],
		}
	end
	p.Waves = waves
	p.MaxAmplitude = maxAmplitude
	return p
end

-- Height offset (studs) of the water surface at world X/Z at time t.
function WaveMath.getHeight(params, x: number, z: number, t: number): number
	local h = 0
	local chop = params.Choppiness
	for _, w in params.Waves do
		local s = math.sin(w.kx * x + w.kz * z - w.omega * t + w.phase)
		-- Remap sine to 0..1, raise to a power to sharpen crests, remap back to -1..1
		h += w.amp * (2 * ((s + 1) * 0.5) ^ chop - 1)
	end
	return h
end

return WaveMath
