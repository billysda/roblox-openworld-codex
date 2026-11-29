-- ServerSanityValidator.lua
-- Validador de servidor ligero para Config B (ClientDelegated):
-- Nunca confia ciegamente en velocidad/posicion del cliente ni permite saltos invalidos.

local Workspace = game:GetService("Workspace")

local ServerSanityValidator = {}
ServerSanityValidator.__index = ServerSanityValidator

local ALLOWED_MOTION = {
	GROUNDED_IDLE = true,
	GROUNDED_RUN = true,
	GROUND_RECOVERY = true,
	TAKEOFF = true,
	FLIGHT = true,
}

local function isFiniteNum(v)
	return type(v) == "number" and v == v and v > -1e9 and v < 1e9
end

function ServerSanityValidator.new(config, attrs, hrp, dtRoot)
	local self = setmetatable({}, ServerSanityValidator)
	self.cfg = config
	self.attrs = attrs
	self.hrp = hrp
	self.dtRoot = dtRoot

	self.lastValidPos = hrp.Position
	self.lastValidCF = hrp.CFrame
	self.lastCheckTime = os.clock()
	self.windowStartPos = hrp.Position
	self.windowStartTime = self.lastCheckTime
	self.graceUntil = 0.0
	self.strikes = 0
	self.lastMotionState = "GROUNDED_IDLE"
	self.lastBoostStart = -100.0
	return self
end

function ServerSanityValidator:GrantTeleportGrace(seconds)
	self.graceUntil = os.clock() + (seconds or 0.5)
	if self.hrp and self.hrp.Parent then
		self.lastValidPos = self.hrp.Position
		self.lastValidCF = self.hrp.CFrame
		self.windowStartPos = self.hrp.Position
	end
	self.lastCheckTime = os.clock()
	self.windowStartTime = self.lastCheckTime
end

function ServerSanityValidator:ResetBaseline()
	self.strikes = 0
	self.lastMotionState = tostring(self.dtRoot:GetAttribute(self.attrs.RepMotionState or "Rep_MotionState") or "GROUNDED_IDLE")
	if self.hrp and self.hrp.Parent then
		self.lastValidPos = self.hrp.Position
		self.lastValidCF = self.hrp.CFrame
		self.windowStartPos = self.hrp.Position
	end
	self.lastCheckTime = os.clock()
	self.windowStartTime = self.lastCheckTime
	self.dtRoot:SetAttribute(self.attrs.SanityStrikes, 0)
end

function ServerSanityValidator:_applyCorrection(reason)
	self.strikes += 1
	self.dtRoot:SetAttribute(self.attrs.SanityStrikes, self.strikes)
	self.dtRoot:SetAttribute(self.attrs.LastCorrectionReason, reason)
	if self.hrp and self.hrp.Parent then
		self.hrp.AssemblyLinearVelocity = Vector3.zero
		self.hrp.AssemblyAngularVelocity = Vector3.zero
		self.hrp.CFrame = self.lastValidCF
	end
	self.windowStartPos = self.lastValidCF.Position
	self.windowStartTime = os.clock()
end

function ServerSanityValidator:AcceptClientStateSync(player, packet)
	if type(packet) ~= "table" then return end
	local ms = tostring(packet.motionState or "")
	if not ALLOWED_MOTION[ms] then
		self:_applyCorrection("invalid_motion_state")
		return
	end

	local fSpeed = tonumber(packet.flightSpeed) or 0
	local gSpeed = tonumber(packet.groundSpeed) or 0
	local roll = tonumber(packet.rollDeg) or 0
	local pitch = tonumber(packet.pitchDeg) or 0
	local headingRate = tonumber(packet.headingDeltaPerSec) or 0
	local boosting = (packet.isBoosting == true)
	local boostImpulseTick = tonumber(packet.boostImpulseTick) or 0

	if not (isFiniteNum(fSpeed) and isFiniteNum(gSpeed) and isFiniteNum(roll) and isFiniteNum(pitch) and isFiniteNum(headingRate)) then
		self:_applyCorrection("non_finite_packet")
		return
	end

	local inGrace = os.clock() < self.graceUntil
	local isGround = (ms == "GROUNDED_IDLE" or ms == "GROUNDED_RUN" or ms == "GROUND_RECOVERY")
	if isGround and gSpeed > self.cfg.MaxValidGroundSpeed then
		gSpeed = self.cfg.GroundSprintSpeed
		if not inGrace then
			self:_applyCorrection("ground_speed_exceeded")
		end
	elseif not isGround and fSpeed > self.cfg.MaxValidAirSpeed then
		fSpeed = self.cfg.MaxValidAirSpeed
		if not inGrace then
			self:_applyCorrection("air_speed_exceeded")
		end
	end

	if boosting and boostImpulseTick > self.lastBoostStart + 0.25 then
		local cooldownWait = (self.cfg.BoostDuration + self.cfg.BoostCooldown) * 0.75
		if self.lastBoostStart > 0 and (os.clock() - self.lastBoostStart) < cooldownWait then
			boosting = false
		else
			self.lastBoostStart = os.clock()
		end
	end

	self.lastMotionState = ms
	local dtRoot = self.dtRoot
	dtRoot:SetAttribute("Rep_MotionState", ms)
	dtRoot:SetAttribute("Rep_FlightState", tostring(packet.flightState or "CRUISE"))
	dtRoot:SetAttribute("Rep_FlightSpeed", math.clamp(fSpeed, 0, self.cfg.MaxValidAirSpeed))
	dtRoot:SetAttribute("Rep_GroundSpeed", math.clamp(gSpeed, 0, self.cfg.MaxValidGroundSpeed))
	dtRoot:SetAttribute("Rep_FlightRoll", math.clamp(roll, -75, 75))
	dtRoot:SetAttribute("Rep_FlightPitch", math.clamp(pitch, -80, 80))
	dtRoot:SetAttribute("Rep_HeadingDelta", math.clamp(headingRate, -240, 240))
	dtRoot:SetAttribute("Rep_IsBoosting", boosting)
	if boostImpulseTick > 0 then
		dtRoot:SetAttribute("Rep_BoostImpulseTick", boostImpulseTick)
	end
	dtRoot:SetAttribute(self.attrs.SyncOwnerUserId, player.UserId)
end

function ServerSanityValidator:StepHeartbeat(dt)
	if not self.hrp or not self.hrp.Parent then return end
	local now = os.clock()
	local elapsed = math.max(now - self.lastCheckTime, dt or 0.016, 0.016)
	self.lastCheckTime = now

	local pos = self.hrp.Position
	local vel = self.hrp.AssemblyLinearVelocity
	if now < self.graceUntil then
		self.lastValidPos = pos
		self.lastValidCF = self.hrp.CFrame
		self.windowStartPos = pos
		self.windowStartTime = now
		return true
	end

	local isGround = (self.lastMotionState == "GROUNDED_IDLE" or self.lastMotionState == "GROUNDED_RUN")
	local speedMag = isGround and Vector3.new(vel.X, 0, vel.Z).Magnitude or vel.Magnitude
	local maxAllowedSpeed = isGround
		and (self.cfg.MaxValidGroundSpeed * 1.45)
		or (self.cfg.MaxValidAirSpeed * 1.15)

	if speedMag > maxAllowedSpeed and vel.Y > -95.0 then
		self:_applyCorrection("physics_vel_cap")
		return false
	end

	local deltaDist = (pos - self.lastValidPos).Magnitude
	local maxDelta = (maxAllowedSpeed * self.cfg.MaxTeleportSpeedFactor) * elapsed + self.cfg.MaxTeleportGraceStuds
	if deltaDist > maxDelta then
		self:_applyCorrection("teleport_delta_exceeded")
		return false
	end

	local winElapsed = now - (self.windowStartTime or now)
	if winElapsed >= 0.35 then
		local winDist = (pos - (self.windowStartPos or pos)).Magnitude
		local winMax = (maxAllowedSpeed * self.cfg.MaxTeleportSpeedFactor) * winElapsed + self.cfg.MaxTeleportGraceStuds * 1.5
		if winDist > winMax then
			self:_applyCorrection("teleport_window_exceeded")
			return false
		end
		self.windowStartPos = pos
		self.windowStartTime = now
	end

	if pos.Y < -250 then
		self.hrp.AssemblyLinearVelocity = Vector3.zero
		self.hrp.CFrame = CFrame.new(self.cfg.SpawnPosition)
		self:GrantTeleportGrace(0.75)
		return false
	end

	self.lastValidPos = pos
	self.lastValidCF = self.hrp.CFrame
	return true
end

return ServerSanityValidator
