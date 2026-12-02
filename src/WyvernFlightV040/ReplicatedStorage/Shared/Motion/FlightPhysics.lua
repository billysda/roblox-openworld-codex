-- FlightPhysics.lua
-- Controlador fisico de vuelo desacoplado (VectorForce anti-gravedad + LinearVelocity + AlignOrientation + Aterrizaje Dual HTTYD).

local Workspace = game:GetService("Workspace")
local GroundSensor = require(script.Parent.Parent.GroundSensor)
local Spring = require(script.Parent.Parent.Spring)

local FlightPhysics = {}
FlightPhysics.__index = FlightPhysics

function FlightPhysics.new(config, model, hrp, hum, lv, vf, ao)
	local self = setmetatable({}, FlightPhysics)
	self.cfg = config
	self.model = model
	self.hrp = hrp
	self.hum = hum
	self.lv = lv
	self.vf = vf
	self.ao = ao

	self.dirSpring = Spring.new(Vector3.new(0, 0, -1))
	self.dirSpring.Speed = config.FlightDirectionResponse * 2.2
	self.dirSpring.Damper = 0.85

	self.active = false
	self.isTakeoff = false
	self.takeoffElapsed = 0.0
	self.airborneElapsed = 0.0
	self.landingConfirmTime = 0.0
	self.impactRecoveryTimer = 0.0
	self.mountTimestamp = 0.0

	self.yaw = 0.0
	self.pitch = 0.0
	self.roll = 0.0
	self.turnInput = 0.0
	self.yawRate = 0.0
	self.verticalVel = 0.0
	self.flightDir = Vector3.new(0, 0, -1)
	self.lastContactType = "NONE"
	self.lastTransitionReason = "init"
	return self
end

function FlightPhysics:NotifyMounted(serverTimeNow)
	self.mountTimestamp = serverTimeNow or Workspace:GetServerTimeNow()
end

function FlightPhysics:EnterAir(yaw, dirVec, initialSpeed, isTakeoffFromGround)
	local lookHoriz = Vector3.new(dirVec.X, 0, dirVec.Z)
	if lookHoriz.Magnitude < 1e-3 then
		lookHoriz = CFrame.fromEulerAnglesYXZ(0, yaw, 0).LookVector
	else
		lookHoriz = lookHoriz.Unit
	end

	self.yaw = yaw
	self.pitch = 0.0
	self.roll = 0.0
	self.turnInput = 0.0
	self.yawRate = 0.0
	self.flightDir = lookHoriz
	self.dirSpring:Reset(lookHoriz)

	self.isTakeoff = isTakeoffFromGround == true
	self.takeoffElapsed = 0.0
	self.airborneElapsed = 0.0
	self.landingConfirmTime = 0.0
	self.impactRecoveryTimer = 0.0
	self.lastContactType = "NONE"
	self.lastTransitionReason = self.isTakeoff and "takeoff_space" or "enter_air"
	self.verticalVel = self.isTakeoff and self.cfg.TakeoffVerticalSpeed or 0.0

	if self.hum then
		self.hum:Move(Vector3.zero, false)
		self.hum.Jump = false
		self.hum.PlatformStand = false
		self.hum.HipHeight = self.cfg.AirHipHeight
		self.hum.EvaluateStateMachine = false
	end

	local mass = math.max(1, self.hrp.AssemblyMass)
	self.vf.Force = Vector3.yAxis * (mass * Workspace.Gravity)
	self.vf.Enabled = true

	local initVel = lookHoriz * (initialSpeed or 0) + Vector3.new(0, self.verticalVel, 0)
	local ori = CFrame.fromEulerAnglesYXZ(self.pitch, self.yaw, self.roll)
	self.lv.ForceLimitMode = Enum.ForceLimitMode.Magnitude
	self.lv.MaxForce = mass * 1200
	self.lv.VectorVelocity = initVel
	self.lv.Enabled = true

	self.ao.MaxTorque = 1e6
	self.ao.Responsiveness = 14
	self.ao.CFrame = ori
	self.ao.Enabled = true

	self.active = true
end

function FlightPhysics:DisableAirActuators()
	self.active = false
	self.isTakeoff = false
	self.vf.Enabled = false
	self.vf.Force = Vector3.zero
	self.lv.Enabled = false
	self.lv.VectorVelocity = Vector3.zero
end

function FlightPhysics:_beginImpactRecovery(hitNormal, actualVel, velCtrl)
	if self.impactRecoveryTimer > 0.18 then
		return
	end
	self.impactRecoveryTimer = self.cfg.ImpactRecoveryDuration
	self.landingConfirmTime = 0.0
	self.lastContactType = "IMPACT"
	self.lastTransitionReason = "impact_recovery"

	local absVy = math.abs(actualVel and actualVel.Y or self.verticalVel)
	if velCtrl.baseSpeed > 18.0 then
		velCtrl.baseSpeed = math.clamp(velCtrl.baseSpeed * 0.65, 16.0, 90.0)
	end
	velCtrl.diveSpeed *= 0.25
	self.pitch = math.max(self.pitch, math.rad(8.0))
	self.roll *= 0.35
	self.verticalVel = math.clamp(absVy * 0.30 + 12.0, 12.0, 26.0)

	if hitNormal and hitNormal.Y < 0.65 then
		local flatN = Vector3.new(hitNormal.X, 0, hitNormal.Z)
		local horizDir = Vector3.new(self.flightDir.X, 0, self.flightDir.Z)
		if flatN.Magnitude > 0.01 and horizDir.Magnitude > 0.01 then
			local nUnit = flatN.Unit
			local refl = horizDir.Unit - 1.35 * horizDir.Unit:Dot(nUnit) * nUnit
			if refl.Magnitude > 0.05 then
				local rUnit = refl.Unit
				self.yaw = math.atan2(-rUnit.X, -rUnit.Z)
			end
		end
	end
	self.flightDir = CFrame.fromEulerAnglesYXZ(self.pitch, self.yaw, 0).LookVector
	self.dirSpring:Reset(self.flightDir)
end

function FlightPhysics:Step(dt, inputs, velCtrl, rayParams)
	local cfg = self.cfg
	dt = math.clamp(dt, 0.001, 0.1)

	local mass = math.max(1, self.hrp.AssemblyMass)
	self.vf.Force = Vector3.yAxis * (mass * Workspace.Gravity)
	self.lv.MaxForce = mass * 1200

	if self.isTakeoff then
		self.takeoffElapsed += dt
		local speedData = velCtrl:Step(dt, inputs, self.flightDir, 0)
		local headingCF = CFrame.fromEulerAnglesYXZ(0, self.yaw, 0)
		local fwd = headingCF.LookVector
		self.lv.VectorVelocity = Vector3.new(fwd.X * speedData.totalSpeed, cfg.TakeoffVerticalSpeed, fwd.Z * speedData.totalSpeed)
		self.ao.CFrame = headingCF
		if self.takeoffElapsed >= cfg.TakeoffDuration then
			self.isTakeoff = false
			self.airborneElapsed = 0.0
			self.lastTransitionReason = "flight_after_takeoff"
		end
		return {
			landed = false,
			motionState = "TAKEOFF",
			flightState = "CLIMB",
			speedData = speedData,
			canLandHint = false,
			clearance = math.huge,
			yawRateDeg = 0,
			isHovering = false,
			aimTurnIntent = 0,
			aimPitchIntent = 0,
		}
	end

	self.airborneElapsed += dt
	if self.impactRecoveryTimer > 0 then
		self.impactRecoveryTimer = math.max(0.0, self.impactRecoveryTimer - dt)
	end

	local speedData = velCtrl:Step(dt, inputs, self.flightDir, self.roll)
	local verticalCmd = inputs.vertical or 0
	local hasForwardThrottle = (inputs.forward > 0.05) or speedData.isBoosting
	local finalTurnIntent = math.clamp((inputs.turn or 0) + (inputs.aimTurn or 0), -1, 1)

	local turnAlpha = 1.0 - math.exp(-cfg.TurnResponse * dt)
	self.turnInput += (finalTurnIntent - self.turnInput) * turnAlpha

	local hoverRollScale = math.clamp(speedData.totalSpeed / 30.0, 0.25, 1.0)
	local maxBankRad = math.rad(cfg.MaxTurnRoll)
	local targetRoll = -self.turnInput * maxBankRad * hoverRollScale
	local rollRate = (math.abs(finalTurnIntent) > 0.01) and cfg.RollAcceleration or cfg.RollReturn
	self.roll += (targetRoll - self.roll) * (1.0 - math.exp(-rollRate * dt))

	local bankFrac = math.clamp(math.abs(self.roll) / math.max(0.01, maxBankRad * hoverRollScale), 0, 1)
	local turnAuth = math.pow(bankFrac, 1.25)
	local speedRatio = speedData.totalSpeed / cfg.CruiseSpeed
	local speedFactor = math.clamp(speedRatio, cfg.SpeedTurnMin, cfg.SpeedTurnMax)
	local effYawDeg = (cfg.BaseYawRate * (0.30 + 0.70 * turnAuth) + cfg.TurnYawBonus * turnAuth) * speedFactor
	local targetYawRate = -self.turnInput * math.rad(effYawDeg)
	self.yawRate += (targetYawRate - self.yawRate) * (1.0 - math.exp(-cfg.YawSmoothing * dt))
	self.yaw = (self.yaw + self.yawRate * dt) % (2 * math.pi)

	local aimPitchCmd = (hasForwardThrottle and math.abs(verticalCmd) < 0.05) and (inputs.aimPitch or 0) or 0.0
	local finalPitchIntent = math.clamp(verticalCmd + aimPitchCmd, -1, 1)
	local targetPitch = 0.0
	if not hasForwardThrottle and verticalCmd < -0.05 then
		targetPitch = math.rad(-cfg.HoverDescentMaxPitchDeg) * math.abs(verticalCmd)
	elseif finalPitchIntent > 0 then
		targetPitch = math.rad(cfg.MaxPitchUp) * finalPitchIntent
	elseif finalPitchIntent < 0 then
		targetPitch = math.rad(-cfg.MaxPitchDown) * math.abs(finalPitchIntent)
	end
	self.pitch += (targetPitch - self.pitch) * (1.0 - math.exp(-cfg.PitchSmooth * dt))
	if math.abs(targetPitch) < 0.001 and math.abs(self.pitch) <= 0.002 then
		self.pitch = 0.0
	end

	local targetVertVel = finalPitchIntent * cfg.VerticalSpeed
	if self.impactRecoveryTimer <= 0 then
		local vertRate = (math.abs(targetVertVel) < 0.01 and speedData.totalSpeed <= cfg.HoverSpeedEpsilon)
			and (cfg.VerticalSmooth * 1.45)
			or cfg.VerticalSmooth
		self.verticalVel += (targetVertVel - self.verticalVel) * (1.0 - math.exp(-vertRate * dt))
		if math.abs(targetVertVel) < 0.01 and math.abs(self.verticalVel) <= 0.08 then
			self.verticalVel = 0.0
		end
	end

	local desiredDir = CFrame.fromEulerAnglesYXZ(self.pitch, self.yaw, 0).LookVector
	if speedData.totalSpeed <= cfg.HoverSpeedEpsilon then
		self.dirSpring:Reset(desiredDir)
		self.flightDir = desiredDir
	else
		self.dirSpring.Target = desiredDir
		local steppedDir = self.dirSpring:Step(dt)
		self.flightDir = steppedDir.Magnitude > 1e-4 and steppedDir.Unit or desiredDir
	end

	local pitchLiftVy = (speedData.totalSpeed > cfg.HoverSpeedEpsilon)
		and (math.sin(self.pitch) * speedData.totalSpeed * 0.42)
		or 0.0
	local velOut = Vector3.new(
		self.flightDir.X * speedData.totalSpeed,
		self.verticalVel + pitchLiftVy,
		self.flightDir.Z * speedData.totalSpeed
	)
	local oriOut = CFrame.fromEulerAnglesYXZ(self.pitch, self.yaw, self.roll)

	local restCenterHeight = cfg.GroundHipHeight + cfg.ColliderSize.Y * 0.5
	local maxSlopeNormalY = math.cos(math.rad(cfg.LandingMaxSlopeDeg))
	local surface = GroundSensor.SenseSurface(self.hrp.CFrame, restCenterHeight, cfg.LandingRayLength, maxSlopeNormalY, rayParams)
	local actualVel = self.hrp.AssemblyLinearVelocity
	local actualHoriz = Vector3.new(actualVel.X, 0, actualVel.Z).Magnitude
	local actualVy = actualVel.Y
	local obsProbe = GroundSensor.ProbeForwardObstacle(self.hrp.CFrame, math.max(actualHoriz, speedData.totalSpeed), rayParams)

	local pitchDeg = math.deg(self.pitch)
	local rollDeg = math.deg(math.abs(self.roll))
	local isClimbingIntent = (verticalCmd > 0.15)
		or speedData.isBoosting
		or (hasForwardThrottle and (inputs.aimPitch or 0) > 0.22)
	local mountElapsed = Workspace:GetServerTimeNow() - self.mountTimestamp
	local graceReady = (self.airborneElapsed >= cfg.LandingAirborneGraceSec) and (mountElapsed >= cfg.LandingMountGraceSec)

	if self.impactRecoveryTimer > 0 then
		if surface.groundY and surface.clearance < 2.2 and velOut.Y < 8.0 then
			velOut = Vector3.new(velOut.X, math.max(velOut.Y, 12.0), velOut.Z)
		end
		self.lv.VectorVelocity = velOut
		self.ao.CFrame = oriOut
		return {
			landed = false,
			motionState = "FLIGHT",
			flightState = "RECOVERY",
			speedData = speedData,
			canLandHint = false,
			clearance = surface.clearance,
			yawRateDeg = math.deg(self.yawRate),
			isHovering = false,
			aimTurnIntent = inputs.aimTurn or 0,
			aimPitchIntent = inputs.aimPitch or 0,
		}
	end

	local wallImpact = obsProbe.blocked and obsProbe.distance <= 2.2 and math.max(actualHoriz, speedData.totalSpeed) > 18.0
	local cliffImpact = surface.hasHit and not surface.walkable and surface.clearance <= 0.35 and actualVy < -12.0
	local extremeDiveCrash = surface.hasHit and surface.clearance <= 0.6 and (actualVy < cfg.ImpactMinDiveVy or (pitchDeg < cfg.DiveLandMinPitchDeg and actualVy < -20.0))

	if wallImpact or cliffImpact or extremeDiveCrash then
		self:_beginImpactRecovery(wallImpact and obsProbe.normal or surface.normal, actualVel, velCtrl)
		self.lv.VectorVelocity = Vector3.new(self.flightDir.X * velCtrl.baseSpeed, self.verticalVel, self.flightDir.Z * velCtrl.baseSpeed)
		self.ao.CFrame = CFrame.fromEulerAnglesYXZ(self.pitch, self.yaw, self.roll)
		return {
			landed = false,
			motionState = "FLIGHT",
			flightState = "RECOVERY",
			speedData = speedData,
			canLandHint = false,
			clearance = surface.clearance,
			yawRateDeg = math.deg(self.yawRate),
			isHovering = false,
			aimTurnIntent = inputs.aimTurn or 0,
			aimPitchIntent = inputs.aimPitch or 0,
		}
	end

	if isClimbingIntent then
		self.landingConfirmTime = 0.0
		if surface.hasHit and surface.clearance < -0.2 and velOut.Y < 6.0 then
			velOut = Vector3.new(velOut.X, 6.0, velOut.Z)
		end
		self.lv.VectorVelocity = velOut
		self.ao.CFrame = oriOut
		return {
			landed = false,
			motionState = "FLIGHT",
			flightState = speedData.isBoosting and "BOOST" or "CLIMB",
			speedData = speedData,
			canLandHint = false,
			clearance = surface.clearance,
			yawRateDeg = math.deg(self.yawRate),
			isHovering = false,
			aimTurnIntent = inputs.aimTurn or 0,
			aimPitchIntent = inputs.aimPitch or 0,
		}
	end

	local diveLandOk = (pitchDeg >= cfg.DiveLandMinPitchDeg and pitchDeg <= cfg.DiveLandMaxPitchDeg)
		and (rollDeg <= cfg.LandingMaxRollDeg)
		and surface.walkable
		and (surface.clearance <= cfg.DiveLandMaxClearance and surface.clearance >= -2.5)
		and (speedData.totalSpeed <= cfg.DiveLandMaxSpeed)

	local slowStopOk = (actualHoriz <= cfg.HoverLandMaxHorizSpeed and speedData.totalSpeed <= cfg.HoverLandMaxHorizSpeed + 1.5)
		and (pitchDeg > cfg.DiveLandMaxPitchDeg and pitchDeg <= 22.0)
	local ctrlDescendOk = (verticalCmd < -0.10)
		and (actualHoriz <= cfg.CtrlLandMaxHorizSpeed and speedData.totalSpeed <= cfg.CtrlLandMaxHorizSpeed + 4.0)
		and (pitchDeg > cfg.DiveLandMaxPitchDeg and pitchDeg <= 16.0)
	local hoverLandOk = (slowStopOk or ctrlDescendOk)
		and (rollDeg <= cfg.LandingMaxRollDeg)
		and surface.walkable
		and (surface.clearance <= cfg.HoverLandMaxClearance and surface.clearance >= -2.5)

	local wantsLand = graceReady and inputs.allowLanding ~= false and (diveLandOk or hoverLandOk)
	if wantsLand then
		local confirmTarget = diveLandOk and cfg.DiveLandConfirmSec or cfg.HoverLandConfirmSec
		self.landingConfirmTime += dt

		self.pitch += (0 - self.pitch) * math.clamp(9.0 * dt, 0, 1)
		self.roll += (0 - self.roll) * math.clamp(9.0 * dt, 0, 1)
		oriOut = CFrame.fromEulerAnglesYXZ(self.pitch, self.yaw, self.roll)
		local floorGuardVy = (surface.clearance <= 0.25) and -1.0 or -math.clamp(4.0 + surface.clearance * 6.0, 2.0, 14.0)
		velOut = Vector3.new(velOut.X, math.max(velOut.Y, floorGuardVy), velOut.Z)

		if self.landingConfirmTime >= confirmTarget then
			self.lastContactType = "LANDING"
			self.lastTransitionReason = diveLandOk and "dive_to_land" or (slowStopOk and "hover_touchdown" or "ctrl_touchdown")
			self.landingConfirmTime = 0.0
			velCtrl:Reset(0.0)
			self:DisableAirActuators()
			return {
				landed = true,
				wantsRun = (inputs.forward > 0.15),
				carrySpeed = math.clamp(math.max(actualHoriz, speedData.totalSpeed * 0.85), 14.0, cfg.GroundSprintSpeed),
				yaw = self.yaw,
				transitionReason = self.lastTransitionReason,
				speedData = speedData,
			}
		end
		self.lastContactType = "LANDING"
	else
		self.landingConfirmTime = math.max(0.0, self.landingConfirmTime - dt * 3.0)
		if surface.hasHit and surface.clearance <= cfg.SkimCushionClearance and surface.clearance >= -2.5 and pitchDeg > cfg.DiveLandMaxPitchDeg and actualHoriz > cfg.HoverLandMaxHorizSpeed then
			self.lastContactType = "SKIM"
			self.lastTransitionReason = "skim_cushion"
			if surface.clearance < 0.35 then
				local liftVy = math.clamp((0.45 - surface.clearance) * 16.0, 2.0, 14.0)
				velOut = Vector3.new(velOut.X, math.max(velOut.Y, liftVy), velOut.Z)
			end
		else
			self.lastContactType = "NONE"
		end
	end

	self.lv.VectorVelocity = velOut
	self.ao.CFrame = oriOut

	local isHovering = (speedData.totalSpeed <= cfg.HoverSpeedEpsilon)
		and (math.abs(verticalCmd) <= 0.05)
		and (math.abs(velOut.Y) <= 1.5)

	local fState = "CRUISE"
	if speedData.isBoosting then
		fState = "BOOST"
	elseif isHovering then
		fState = "HOVER"
	elseif speedData.isDecelerating then
		fState = "BRAKING"
	elseif finalPitchIntent > 0.2 then
		fState = "CLIMB"
	elseif finalPitchIntent < -0.2 then
		fState = "DIVE"
	elseif math.abs(finalTurnIntent) > 0.05 then
		fState = "TURN"
	end

	return {
		landed = false,
		motionState = "FLIGHT",
		flightState = fState,
		speedData = speedData,
		canLandHint = surface.walkable and surface.clearance >= -0.5 and surface.clearance <= 14.0,
		clearance = surface.clearance,
		yawRateDeg = math.deg(self.yawRate),
		isHovering = isHovering,
		aimTurnIntent = inputs.aimTurn or 0,
		aimPitchIntent = inputs.aimPitch or 0,
	}
end

return FlightPhysics
