-- WaterRegistry (ModuleScript)
-- Tracks every part tagged "Water" and answers "is this point in water, and where is the surface?"
-- Water parts must be upright (rotation around Y only). Waves use world coordinates,
-- so several water parts placed side by side tile seamlessly.

local CollectionService = game:GetService("CollectionService")
local WaveMath = require(script.Parent.WaveMath)

local Registry = {}
Registry.Tag = "Water"
Registry.Waters = {} :: { [BasePart]: any } -- [waterPart] = params

local addedEvent = Instance.new("BindableEvent")
local removedEvent = Instance.new("BindableEvent")
local changedEvent = Instance.new("BindableEvent")
Registry.Added = addedEvent.Event
Registry.Removed = removedEvent.Event
Registry.Changed = changedEvent.Event -- fires when a water part's attributes, size or position change

local connections = {}

local function add(inst: Instance)
	if not inst:IsA("BasePart") or Registry.Waters[inst] then
		return
	end
	Registry.Waters[inst] = WaveMath.getParams(inst)

	local function refresh()
		if Registry.Waters[inst] then
			Registry.Waters[inst] = WaveMath.getParams(inst)
			changedEvent:Fire(inst)
		end
	end
	connections[inst] = {
		inst.AttributeChanged:Connect(refresh),
		inst:GetPropertyChangedSignal("Size"):Connect(refresh),
		inst:GetPropertyChangedSignal("CFrame"):Connect(refresh),
	}
	addedEvent:Fire(inst)
end

local function remove(inst: Instance)
	if not Registry.Waters[inst] then
		return
	end
	Registry.Waters[inst] = nil
	for _, c in connections[inst] or {} do
		c:Disconnect()
	end
	connections[inst] = nil
	removedEvent:Fire(inst)
end

for _, inst in CollectionService:GetTagged(Registry.Tag) do
	add(inst)
end
CollectionService:GetInstanceAddedSignal(Registry.Tag):Connect(add)
CollectionService:GetInstanceRemovedSignal(Registry.Tag):Connect(remove)

function Registry.now(): number
	return workspace:GetServerTimeNow()
end

function Registry.getTopY(water: BasePart): number
	return water.Position.Y + water.Size.Y * 0.5
end

function Registry.getSurfaceY(water: BasePart, params, x: number, z: number, t: number): number
	return Registry.getTopY(water) + WaveMath.getHeight(params, x, z, t)
end

-- True if the point is inside the water's footprint and between its bottom and the highest possible crest.
function Registry.isInVolume(water: BasePart, params, point: Vector3): boolean
	local lp = water.CFrame:PointToObjectSpace(point)
	local half = water.Size * 0.5
	return math.abs(lp.X) <= half.X
		and math.abs(lp.Z) <= half.Z
		and lp.Y >= -half.Y
		and lp.Y <= half.Y + params.MaxAmplitude
end

-- Returns the water part (and its params) containing this point, or nil.
function Registry.findWaterAt(point: Vector3)
	for water, params in Registry.Waters do
		if Registry.isInVolume(water, params, point) then
			return water, params
		end
	end
	return nil, nil
end

return Registry
