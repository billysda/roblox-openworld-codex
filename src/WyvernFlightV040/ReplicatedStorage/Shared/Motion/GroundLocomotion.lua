-- GroundLocomotion.lua
-- Locomocion terrestre mediante Humanoid:Move con AutoRotate=false y yaw erguido separado.
-- Nunca inclina fisicamente el colisionador: la adaptacion a pendientes es 100% visual en cliente.

local GroundLocomotion = {}
GroundLocomotion.__index = GroundLocomotion

local function horizontal(v)
	return Vector3.new(v.X, 0, v.Z)
end

function GroundLocomotion.headingFromCFrame(cf)
	local f = horizontal(cf.LookVector)
	if f.Magnitude < 1e-3 then
		return 0.0
	end
	return math.atan2(-f.X, -f.Z)
end

function GroundLocomotion.ApplyHumanoidStatePolicy(hum, cfg)
	if not hum or not hum.Parent then return end
	local allowed = (cfg and cfg.HumanoidAllowedStates) or {
		Running = true,
		Freefall = true,
		Landed = true,
		Dead = true,
		Physics = true,
	}
	for _, st in ipairs(Enum.HumanoidStateType:GetEnumItems()) do
		if st ~= Enum.HumanoidStateType.None then
			pcall(function()
				hum:SetStateEnabled(st, allowed[st.Name] == true)
			end)
		end
	end
end

function GroundLocomotion.new(config, hrp, hum, ao)
	local self = setmetatable({}, GroundLocomotion)
	self.cfg = config
	self.hrp = hrp
	self.hum = hum
	self.ao = ao
	self.active = false
	self.yaw = 0.0
	self.wasRunning = false
	self.turnRateDegPerSec = 0.0
	return self
end

function GroundLocomotion:Enter(yawOverride, preserveCarrySpeed)
	self.yaw = yawOverride or GroundLocomotion.headingFromCFrame(self.hrp.CFrame)
	self.wasRunning = (preserveCarrySpeed or 0) > 2.0

	self.hum.AutoRotate = false
	self.hum.PlatformStand = false
	self.hum.HipHeight = self.cfg.GroundHipHeight
	GroundLocomotion.ApplyHumanoidStatePolicy(self.hum, self.cfg)
	self.hum.EvaluateStateMachine = true
	self.hum:ChangeState(Enum.HumanoidStateType.Running)

	local uprightCF = CFrame.fromEulerAnglesYXZ(0, self.yaw, 0)
	if not preserveCarrySpeed or preserveCarrySpeed <= 0.1 then
		local v = self.hrp.AssemblyLinearVelocity
		self.hrp.AssemblyLinearVelocity = Vector3.new(v.X * 0.25, math.min(0, v.Y), v.Z * 0.25)
		self.hum:Move(Vector3.zero, false)
	else
		local dir = uprightCF.LookVector
		self.hrp.AssemblyLinearVelocity = Vector3.new(dir.X * preserveCarrySpeed, 0, dir.Z * preserveCarrySpeed)
		self.hum:Move(dir, false)
	end
	self.hrp.AssemblyAngularVelocity = Vector3.zero

	self.ao.MaxTorque = 1e6
	self.ao.Responsiveness = 10
	self.ao.CFrame = uprightCF
	self.ao.Enabled = true

	self.active = true
end

function GroundLocomotion:Exit()
	self.active = false
	if self.hum and self.hum.Parent then
		self.hum:Move(Vector3.zero, false)
		self.hum.Jump = false
	end
end

function GroundLocomotion:Step(dt, inputs)
	local cfg = self.cfg
	dt = math.clamp(dt, 0.001, 0.1)

	local turnInput = math.clamp(inputs.turn or 0, -1, 1)
	local deltaYaw = -turnInput * math.rad(cfg.GroundTurnRateDeg) * dt
	self.yaw = (self.yaw + deltaYaw) % (2 * math.pi)
	self.turnRateDegPerSec = math.deg(deltaYaw) / dt

	local uprightCF = CFrame.fromEulerAnglesYXZ(0, self.yaw, 0)
	self.ao.CFrame = uprightCF

	local fwd = inputs.forward or 0
	local walking = fwd > 0.15
	if walking then
		if inputs.desiredSpeed then
			self.hum.WalkSpeed = math.min(inputs.desiredSpeed, cfg.GroundSprintSpeed)
		elseif inputs.boost then
			self.hum.WalkSpeed = cfg.GroundSprintSpeed
		elseif fwd < 0.55 then
			self.hum.WalkSpeed = cfg.GroundWalkSpeed
		else
			self.hum.WalkSpeed = cfg.GroundRunSpeed
		end
		self.hum:Move(uprightCF.LookVector, false)
	else
		self.hum.WalkSpeed = cfg.GroundRunSpeed
		self.hum:Move(Vector3.zero, false)
	end

	local hSpeed = horizontal(self.hrp.AssemblyLinearVelocity).Magnitude
	local state = self.hum:GetState()
	if self.hum.FloorMaterial == Enum.Material.Air and state == Enum.HumanoidStateType.Freefall then
		return "GROUND_RECOVERY", hSpeed
	end

	self.wasRunning = hSpeed > (self.wasRunning and 1.2 or 2.2)
	return self.wasRunning and "GROUNDED_RUN" or "GROUNDED_IDLE", hSpeed
end

return GroundLocomotion
