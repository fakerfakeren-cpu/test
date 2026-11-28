-- Ragdoll (ModuleScript) -> put in ReplicatedStorage, name it "Ragdoll"
--
-- Server: Ragdoll.setup(character) once when a character spawns. It adds a
-- loose ball-socket joint next to every body joint (switched off).
-- Ragdoll.set(character, true/false) swaps the stiff animated joints for the
-- loose ones and back. Call it on both the server (so everyone sees it) and the
-- owning client (so it happens instantly for that player).
-- Works for R6 and R15.

local Ragdoll = {}

local PREFIX = "Ragdoll_"

local function isRootJoint(motor, hrp)
	return motor.Part0 == hrp or motor.Part1 == hrp
end

function Ragdoll.setup(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		-- loose neck must not count as "head came off"
		humanoid.RequiresNeck = false
		humanoid.BreakJointsOnDeath = false
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	for _, motor in ipairs(character:GetDescendants()) do
		if motor:IsA("Motor6D") and motor.Part0 and motor.Part1 and not isRootJoint(motor, hrp)
			and not motor.Parent:FindFirstChild(PREFIX .. motor.Name) then
			local a0 = Instance.new("Attachment")
			a0.Name = PREFIX .. motor.Name .. "_A0"
			a0.CFrame = motor.C0
			a0.Parent = motor.Part0

			local a1 = Instance.new("Attachment")
			a1.Name = PREFIX .. motor.Name .. "_A1"
			a1.CFrame = motor.C1
			a1.Parent = motor.Part1

			local socket = Instance.new("BallSocketConstraint")
			socket.Name = PREFIX .. motor.Name
			socket.Attachment0 = a0
			socket.Attachment1 = a1
			socket.LimitsEnabled = true
			socket.UpperAngle = 50
			socket.TwistLimitsEnabled = true
			socket.TwistLowerAngle = -35
			socket.TwistUpperAngle = 35
			socket.Enabled = false
			socket.Parent = motor.Parent

			-- joined limbs overlap at the joint; without this they shove each other and jitter
			local noCollide = Instance.new("NoCollisionConstraint")
			noCollide.Name = PREFIX .. motor.Name .. "_NoCollide"
			noCollide.Part0 = motor.Part0
			noCollide.Part1 = motor.Part1
			noCollide.Parent = motor.Parent
		end
	end
end

function Ragdoll.set(character, on)
	for _, motor in ipairs(character:GetDescendants()) do
		if motor:IsA("Motor6D") and motor.Parent then
			local socket = motor.Parent:FindFirstChild(PREFIX .. motor.Name)
			if socket then
				motor.Enabled = not on
				socket.Enabled = on
			end
		end
	end
	-- limbs normally pass through things; while ragdolled they need to collide
	for _, part in ipairs(character:GetDescendants()) do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and not part:FindFirstAncestorOfClass("Accessory") then
			if on then
				if part:GetAttribute("RagdollCollide") == nil then
					part:SetAttribute("RagdollCollide", part.CanCollide)
				end
				part.CanCollide = true
			else
				local original = part:GetAttribute("RagdollCollide")
				if original ~= nil then
					part.CanCollide = original
					part:SetAttribute("RagdollCollide", nil)
				end
			end
		end
	end
end

return Ragdoll
