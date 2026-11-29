-- WaterSwim (LocalScript) — works in StarterPlayer > StarterPlayerScripts OR StarterCharacterScripts
-- Character buoyancy and swimming. Runs on the client because each player's client
-- owns their character's physics.
--
-- Floating depends on mass: the body's buoyancy is measured from its mass at spawn.
-- Anything that makes the character heavier later (welded tools, armor, carried parts)
-- makes them sit lower, and enough extra weight sinks them.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WaterSystem = ReplicatedStorage:WaitForChild("WaterSystem")
local Registry = require(WaterSystem:WaitForChild("WaterRegistry"))

local CONFIG = {
	BodyDensity = 0.92, -- relative to water. < 1 floats; 0.92 = head stays above water
	SwimSpeed = 16, -- horizontal swim speed (studs/s)
	SwimUpAcceleration = 60, -- extra upward push while holding jump
	Steering = 4, -- how quickly swimming reaches target velocity (per second)
	VerticalDrag = 2.5, -- damping of bobbing (per second)
	EnterFraction = 0.6, -- start swimming when this much of the body is underwater
	ExitFraction = 0.4, -- stop swimming below this
	JumpOutFraction = 0.85, -- pressing jump with less than this submerged jumps out of the water
}

local SWIM_DISABLED_STATES = {
	Enum.HumanoidStateType.Running,
	Enum.HumanoidStateType.RunningNoPhysics,
	Enum.HumanoidStateType.Climbing,
	Enum.HumanoidStateType.Freefall,
	Enum.HumanoidStateType.FallingDown,
	Enum.HumanoidStateType.GettingUp,
	Enum.HumanoidStateType.Landed,
	Enum.HumanoidStateType.Jumping,
}

local function setupCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local root = character:WaitForChild("HumanoidRootPart") :: BasePart

	task.wait(0.5) -- let the avatar finish assembling before measuring it
	local baseMass = root.AssemblyMass
	local boxCFrame, boxSize = character:GetBoundingBox()
	local bodyHeight = math.max(boxSize.Y, 2)
	local feetOffset = root.Position.Y - (boxCFrame.Position.Y - boxSize.Y * 0.5)

	local swimming = false
	local reenterAt = 0

	local function setSwimming(on: boolean, jumpOut: boolean?)
		if swimming == on then
			return
		end
		swimming = on
		for _, state in SWIM_DISABLED_STATES do
			humanoid:SetStateEnabled(state, not on)
		end
		if on then
			humanoid:ChangeState(Enum.HumanoidStateType.Swimming)
		elseif jumpOut then
			humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
			reenterAt = os.clock() + 0.5
		else
			humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
		end
	end

	local function jumpHeld(): boolean
		return humanoid.Jump
			or UserInputService:IsKeyDown(Enum.KeyCode.Space)
			or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA)
	end

	local connection
	connection = RunService.PreSimulation:Connect(function(dt)
		if humanoid.Health <= 0 or not root.Parent then
			setSwimming(false)
			connection:Disconnect()
			return
		end

		local pos = root.Position
		local water, params = Registry.findWaterAt(pos - Vector3.new(0, feetOffset, 0))
		local frac = 0
		if water then
			local surfaceY = Registry.getSurfaceY(water, params, pos.X, pos.Z, Registry.now())
			frac = math.clamp((surfaceY - (pos.Y - feetOffset)) / bodyHeight, 0, 1)
		end

		local jumping = jumpHeld()
		if not swimming and frac > CONFIG.EnterFraction and os.clock() > reenterAt then
			setSwimming(true)
		elseif swimming and frac < CONFIG.ExitFraction then
			setSwimming(false)
		elseif swimming and jumping and frac < CONFIG.JumpOutFraction then
			setSwimming(false, true)
		end

		if frac <= 0 then
			return
		end

		local mass = root.AssemblyMass
		local vel = root.AssemblyLinearVelocity

		-- Buoyancy: displaced water is based on body size (baseMass), weight is the current mass.
		local lift = (baseMass / CONFIG.BodyDensity) * params.WaterDensity * workspace.Gravity * frac
		local impulse = Vector3.new(0, lift * dt, 0)

		-- Vertical damping so the player bobs instead of bouncing.
		impulse += Vector3.new(0, -vel.Y * mass * math.min(CONFIG.VerticalDrag * frac * dt, 1), 0)

		if swimming then
			local move = humanoid.MoveDirection
			local target = move * CONFIG.SwimSpeed

			-- Dive / surface by looking down or up while swimming forward.
			local camera = workspace.CurrentCamera
			local targetY = vel.Y
			if camera and move.Magnitude > 0.1 then
				local look = camera.CFrame.LookVector
				local flat = Vector3.new(look.X, 0, look.Z)
				if flat.Magnitude > 0.01 then
					local forwardness = move:Dot(flat.Unit)
					if forwardness > 0.1 and (look.Y < -0.3 or frac >= 1) then
						targetY = look.Y * CONFIG.SwimSpeed * forwardness
					end
				end
			end

			local steer = math.min(CONFIG.Steering * dt, 1)
			impulse += Vector3.new(target.X - vel.X, targetY - vel.Y, target.Z - vel.Z) * mass * steer

			if jumping then
				impulse += Vector3.new(0, CONFIG.SwimUpAcceleration * mass * dt, 0)
			end
		end

		root:ApplyImpulse(impulse)
	end)
end

-- Works in either location:
--  StarterCharacterScripts -> script.Parent is the character
--  StarterPlayerScripts    -> follow the local player's character across respawns
if script.Parent:IsA("Model") and script.Parent:FindFirstChildOfClass("Humanoid") then
	task.spawn(setupCharacter, script.Parent)
else
	local player = Players.LocalPlayer
	player.CharacterAdded:Connect(setupCharacter)
	if player.Character then
		task.spawn(setupCharacter, player.Character)
	end
end
