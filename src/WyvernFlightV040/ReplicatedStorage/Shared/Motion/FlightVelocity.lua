-- FlightVelocity.lua
-- Acumuladores separados de velocidad (base, picada, boost), arrastre por alabeo e inercia FPS-independiente.

local FlightVelocity = {}
FlightVelocity.__index = FlightVelocity

function FlightVelocity.new(config)
	local self = setmetatable({}, FlightVelocity)
	self.cfg = config
	self:Reset(0)
	return self
end

function FlightVelocity:Reset(initialBaseSpeed)
	self.baseSpeed = initialBaseSpeed or 0.0
	self.diveSpeed = 0.0
	self.boostSpeed = 0.0
	self.isBoosting = false
	self.boostTimer = 0.0
	self.boostElapsed = 0.0
	self.boostCooldown = 0.0
	self.boostStage = "NORMAL"
	self.boostTriggeredTick = 0
end

function FlightVelocity:TryStartBoost()
	if not self.isBoosting and self.boostCooldown <= 0 then
		self.isBoosting = true
		self.boostTimer = self.cfg.BoostDuration
		self.boostElapsed = 0.0
		self.boostStage = "START"
		self.boostTriggeredTick = os.clock()
		return true
	end
	return false
end

function FlightVelocity:CancelBoost()
	self.isBoosting = false
	self.boostTimer = 0.0
	self.boostElapsed = 0.0
	self.boostSpeed = 0.0
	self.boostStage = "NORMAL"
end

local function expDecayToZero(val, rate, epsilon, dt)
	if val <= epsilon then
		return 0.0
	end
	local nextVal = val * math.exp(-rate * dt)
	if nextVal <= epsilon then
		return 0.0
	end
	return nextVal
end

function FlightVelocity:Step(dt, inputs, flightDir, rollRad)
	local cfg = self.cfg
	dt = math.clamp(dt, 0.001, 0.1)

	if inputs.boost then
		self:TryStartBoost()
	end

	if self.isBoosting then
		self.boostTimer -= dt
		self.boostElapsed += dt
		if self.boostElapsed < cfg.BoostStartDuration then
			self.boostStage = "START"
		elseif self.boostElapsed < cfg.BoostStartDuration + 0.60 then
			self.boostStage = "ACCELERATING"
		elseif self.boostElapsed < cfg.BoostDuration - cfg.BoostReleaseDuration then
			self.boostStage = "SUSTAIN"
		else
			self.boostStage = "RELEASE"
		end
		if self.boostTimer <= 0 then
			self.isBoosting = false
			self.boostCooldown = cfg.BoostCooldown
			self.boostStage = "RECOVERY"
		end
	elseif self.boostCooldown > 0 then
		self.boostCooldown = math.max(0.0, self.boostCooldown - dt)
		self.boostStage = (self.boostCooldown > 0) and "RECOVERY" or "NORMAL"
	else
		self.boostStage = "NORMAL"
	end

	local hasForward = (inputs.forward > 0.05) or self.isBoosting
	local activeBrake = (inputs.forward < -0.05) and not self.isBoosting
	local isVerticalMove = math.abs(inputs.vertical or 0) > 0.15

	if inputs.desiredSpeed and inputs.desiredSpeed > 0.1 then
		local target = math.clamp(inputs.desiredSpeed, 0, cfg.MaxSpeed)
		local accel = self.baseSpeed < 22 and cfg.RecoveryAcceleration or cfg.BaseAcceleration
		self.baseSpeed += math.clamp(target - self.baseSpeed, -cfg.BaseAcceleration * dt, accel * dt)
	elseif hasForward then
		local accel = (self.baseSpeed < 22.0) and cfg.RecoveryAcceleration or cfg.BaseAcceleration
		if self.baseSpeed < cfg.MaxSpeed then
			self.baseSpeed = math.min(cfg.MaxSpeed, self.baseSpeed + accel * dt)
		elseif self.baseSpeed > cfg.MaxSpeed then
			self.baseSpeed = math.max(cfg.MaxSpeed, self.baseSpeed - 20.0 * dt)
		end
	elseif activeBrake then
		self.baseSpeed = expDecayToZero(self.baseSpeed, cfg.BrakeDecelerationRate, cfg.HoverSpeedEpsilon, dt)
	elseif not isVerticalMove or self.baseSpeed > cfg.HoverSpeedEpsilon then
		self.baseSpeed = expDecayToZero(self.baseSpeed, cfg.PassiveStopDeceleration, cfg.HoverSpeedEpsilon, dt)
	end

	local horiz = Vector3.new(flightDir.X, 0, flightDir.Z)
	local pitchDeg = 0.0
	if flightDir.Magnitude > 1e-4 then
		local dirUnit = flightDir.Unit
		local cosPitch = math.clamp(horiz.Magnitude / math.max(dirUnit.Magnitude, 1e-4), 0, 1)
		local signY = dirUnit.Y >= 0 and 1 or -1
		pitchDeg = math.deg(math.acos(cosPitch)) * signY
	end

	if pitchDeg <= cfg.DiveStartPitchDeg and (hasForward or math.abs(inputs.vertical or 0) > 0.1) then
		local tDive = math.clamp(
			(cfg.DiveStartPitchDeg - pitchDeg) / math.max(cfg.DiveStartPitchDeg - cfg.DiveFullPitchDeg, 1),
			0, 1
		)
		self.diveSpeed = math.min(cfg.DiveMaxCarrySpeed, self.diveSpeed + tDive * cfg.DiveMaxAcceleration * dt)
	else
		local decayRate
		if activeBrake then
			decayRate = cfg.BrakeDecelerationRate
		elseif hasForward then
			decayRate = cfg.DiveCarryDecayRate
		else
			decayRate = cfg.PassiveStopDeceleration * 1.4
		end
		self.diveSpeed = expDecayToZero(self.diveSpeed, decayRate, 0.15, dt)
	end

	if self.isBoosting then
		self.boostSpeed = math.min(cfg.BoostMaxSpeedBonus, self.boostSpeed + cfg.BoostAcceleration * dt)
	else
		local boostDecay = activeBrake and cfg.BrakeDecelerationRate or cfg.BoostDecayRate
		self.boostSpeed = expDecayToZero(self.boostSpeed, boostDecay, 0.15, dt)
	end

	local absRollDeg = math.deg(math.abs(rollRad))
	if absRollDeg > cfg.BankDragStartDeg then
		local dragAlpha = math.clamp(
			(absRollDeg - cfg.BankDragStartDeg) / math.max(cfg.BankDragFullDeg - cfg.BankDragStartDeg, 1),
			0, 1
		)
		local dragMult = math.exp(-dt * dragAlpha * cfg.BankDragRate)
		self.baseSpeed *= dragMult
		self.diveSpeed *= dragMult
		self.boostSpeed *= dragMult
	end

	local totalSpeed = self.baseSpeed + self.diveSpeed + self.boostSpeed
	if totalSpeed <= cfg.HoverSpeedEpsilon then
		totalSpeed = 0.0
		self.baseSpeed = 0.0
		self.diveSpeed = 0.0
		self.boostSpeed = 0.0
	end

	return {
		totalSpeed = totalSpeed,
		baseSpeed = self.baseSpeed,
		diveSpeed = self.diveSpeed,
		boostSpeed = self.boostSpeed,
		isBoosting = self.isBoosting,
		boostStage = self.boostStage,
		boostCooldown = self.boostCooldown,
		isDecelerating = activeBrake or (not hasForward and totalSpeed > cfg.HoverSpeedEpsilon),
	}
end

return FlightVelocity
