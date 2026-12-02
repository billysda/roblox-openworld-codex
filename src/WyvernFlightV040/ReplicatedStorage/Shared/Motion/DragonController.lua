-- DragonController.lua
-- Coordinador unificado fisico (usado exclusivamente por Servidor en Config A o por Cliente dueno en Config B).

local DragonAttributes = require(script.Parent.Parent.DragonAttributes)
local GroundSensor = require(script.Parent.Parent.GroundSensor)
local FlightVelocity = require(script.Parent.FlightVelocity)
local FlightPhysics = require(script.Parent.FlightPhysics)
local GroundLocomotion = require(script.Parent.GroundLocomotion)

local DragonController = {}
DragonController.__index = DragonController

function DragonController.new(config, wyvern, hrp, dtRoot, hum, lv, vf, ao, authorityLabel)
	local self = setmetatable({}, DragonController)
	self.cfg = config
	self.wyvern = wyvern
	self.hrp = hrp
	self.dtRoot = dtRoot
	self.hum = hum
	self.lv = lv
	self.vf = vf
	self.ao = ao
	self.authorityLabel = authorityLabel

	self.velCtrl = FlightVelocity.new(config)
	self.flight = FlightPhysics.new(config, wyvern, hrp, hum, lv, vf, ao)
	self.ground = GroundLocomotion.new(config, hrp, hum, ao)

	self.rayParams = GroundSensor.BuildExcludeParams({ wyvern })
	self.motionState = "GROUNDED_IDLE"
	self.groundSpeed = 0.0
	self.destroyed = false
	self.intentInputs = {}

	return self
end

function DragonController:SetRiderExcluded(riderChar)
	local excluded = { self.wyvern }
	if riderChar and riderChar.Parent then
		table.insert(excluded, riderChar)
	end
	self.rayParams.FilterDescendantsInstances = excluded
end

function DragonController:NotifyMounted(serverTimeNow)
	self.flight:NotifyMounted(serverTimeNow)
end

function DragonController:ParkOnGround(yawOverride)
	self.velCtrl:Reset(0.0)
	self.flight:DisableAirActuators()
	self.ground:Enter(yawOverride, 0.0)
	self.motionState = "GROUNDED_IDLE"
	self.groundSpeed = 0.0
	self:_publishGroundAttributes(self.ground.yaw, 0.0, "init_parked")
end

function DragonController:EnterAirMode(yaw, dirVec, initialSpeed, isTakeoff)
	self.ground:Exit()
	self.velCtrl:Reset(initialSpeed or 0.0)
	self.flight:EnterAir(yaw, dirVec, initialSpeed or 0.0, isTakeoff)
	self.motionState = isTakeoff and "TAKEOFF" or "FLIGHT"
	self.groundSpeed = 0.0
	self.dtRoot:SetAttribute(DragonAttributes.GroundSpeed, 0)
	self.dtRoot:SetAttribute(DragonAttributes.MotionState, self.motionState)
	self.dtRoot:SetAttribute(DragonAttributes.PhysicsAuthority, self.authorityLabel)
end

function DragonController:_publishGroundAttributes(yaw, speed, reason)
	local dtRoot = self.dtRoot
	if not dtRoot or not dtRoot.Parent then return end

	dtRoot:SetAttribute(DragonAttributes.PhysicsAuthority, self.authorityLabel)
	dtRoot:SetAttribute(DragonAttributes.MotionState, self.motionState)
	dtRoot:SetAttribute(DragonAttributes.GroundSpeed, speed)
	dtRoot:SetAttribute(DragonAttributes.RunNominalSpeed, self.cfg.GroundRunSpeed)
	dtRoot:SetAttribute(DragonAttributes.RunSprintSpeed, self.cfg.GroundSprintSpeed)
	dtRoot:SetAttribute(DragonAttributes.CanLand, false)
	dtRoot:SetAttribute(DragonAttributes.IsHovering, false)
	dtRoot:SetAttribute(DragonAttributes.HoverStable, false)
	dtRoot:SetAttribute(DragonAttributes.EffectiveClearance, 0)
	dtRoot:SetAttribute(DragonAttributes.LastTransitionReason, reason or "ground_step")

	local yawDeg = math.deg(yaw)
	dtRoot:SetAttribute(DragonAttributes.FlightSpeed, speed)
	dtRoot:SetAttribute(DragonAttributes.FlightVerticalSpeed, 0)
	dtRoot:SetAttribute(DragonAttributes.FlightBaseSpeed, speed)
	dtRoot:SetAttribute(DragonAttributes.FlightDiveSpeed, 0)
	dtRoot:SetAttribute(DragonAttributes.FlightBoostSpeed, 0)
	dtRoot:SetAttribute(DragonAttributes.FlightPitch, 0)
	dtRoot:SetAttribute(DragonAttributes.FlightRoll, 0)
	dtRoot:SetAttribute(DragonAttributes.FlightCurrentRoll, 0)
	dtRoot:SetAttribute(DragonAttributes.FlightYaw, yawDeg)
	dtRoot:SetAttribute(DragonAttributes.FlightHeading, yawDeg)
	dtRoot:SetAttribute(DragonAttributes.FlightHeadingDeltaPerSecond, self.ground.turnRateDegPerSec)
	dtRoot:SetAttribute(DragonAttributes.FlightIsBoosting, false)
	dtRoot:SetAttribute(DragonAttributes.FlightBoostStage, "NORMAL")
	dtRoot:SetAttribute(DragonAttributes.FlightBoostCooldown, 0)
	dtRoot:SetAttribute(DragonAttributes.FlightState, self.motionState == "GROUNDED_RUN" and "RUN" or "IDLE")
end

function DragonController:_publishAirAttributes(stepRes)
	local dtRoot = self.dtRoot
	if not dtRoot or not dtRoot.Parent then return end

	local sd = stepRes.speedData
	local f = self.flight
	local yawDeg = math.deg(f.yaw)
	local rollDeg = math.deg(f.roll)

	dtRoot:SetAttribute(DragonAttributes.PhysicsAuthority, self.authorityLabel)
	dtRoot:SetAttribute(DragonAttributes.MotionState, stepRes.motionState)
	dtRoot:SetAttribute(DragonAttributes.GroundSpeed, 0)
	dtRoot:SetAttribute(DragonAttributes.CanLand, stepRes.canLandHint)
	dtRoot:SetAttribute(DragonAttributes.IsHovering, stepRes.isHovering)
	dtRoot:SetAttribute(DragonAttributes.HoverStable, stepRes.isHovering)
	dtRoot:SetAttribute(DragonAttributes.EffectiveClearance,
		stepRes.clearance < math.huge and math.floor(stepRes.clearance * 100) / 100 or -999)
	dtRoot:SetAttribute(DragonAttributes.ContactType, f.lastContactType)
	dtRoot:SetAttribute(DragonAttributes.LastTransitionReason, f.lastTransitionReason)

	dtRoot:SetAttribute(DragonAttributes.FlightSpeed, math.floor(sd.totalSpeed * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightVerticalSpeed, math.floor(self.lv.VectorVelocity.Y * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightBaseSpeed, math.floor(sd.baseSpeed * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightDiveSpeed, math.floor(sd.diveSpeed * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightBoostSpeed, math.floor(sd.boostSpeed * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightPitch, math.floor(math.deg(f.pitch) * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightRoll, math.floor(rollDeg * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightCurrentRoll, math.floor(rollDeg * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightYaw, math.floor(yawDeg * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightHeading, math.floor(yawDeg * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightHeadingDeltaPerSecond, math.floor(stepRes.yawRateDeg * 10) / 10)
	dtRoot:SetAttribute(DragonAttributes.FlightIsBoosting, sd.isBoosting)
	dtRoot:SetAttribute(DragonAttributes.FlightBoostStage, sd.boostStage)
	dtRoot:SetAttribute(DragonAttributes.FlightBoostCooldown, math.floor(sd.boostCooldown * 10) / 10)
	if self.velCtrl.boostTriggeredTick > 0 then
		dtRoot:SetAttribute(DragonAttributes.FlightBoostImpulseTick, self.velCtrl.boostTriggeredTick)
	end
	dtRoot:SetAttribute(DragonAttributes.FlightAimTurnIntent, math.floor(stepRes.aimTurnIntent * 100) / 100)
	dtRoot:SetAttribute(DragonAttributes.FlightAimPitchIntent, math.floor(stepRes.aimPitchIntent * 100) / 100)
	dtRoot:SetAttribute(DragonAttributes.FlightState, stepRes.flightState)
end

-- World-space intent used by autonomous drivers. Mounted callers keep their
-- existing input adapter and both paths feed the same locomotion controllers.
function DragonController:StepIntent(dt, intent)
	local inputs = self.intentInputs
	local grounded = self.ground.active
	local yaw = grounded and self.ground.yaw or self.flight.yaw
	local direction = intent.direction
	local turn = 0
	local speed = intent.speed or 0
	if direction and Vector3.new(direction.X, 0, direction.Z).Magnitude > 0.001 then
		local targetYaw = math.atan2(-direction.X, -direction.Z)
		local delta = targetYaw - yaw - (grounded and 0 or self.flight.yawRate * 0.22)
		local error = math.atan2(math.sin(delta), math.cos(delta))
		turn = math.clamp(-error / math.rad(grounded and 35 or 24), -1, 1)
		if math.abs(error) > math.rad(55) then
			speed = grounded and 0 or speed * 0.25
		end
	end

	inputs.turn = turn
	inputs.desiredSpeed = speed
	inputs.forward = speed > 0.1 and 0.4 or -1
	inputs.vertical = intent.mode == "Takeoff" and 1 or (intent.climb or 0)
	inputs.allowLanding = intent.mode == "Land"
	inputs.boost = false
	inputs.aimTurn = 0
	inputs.aimPitch = 0
	self:Step(dt, inputs, intent.mode == "Takeoff")
end

function DragonController:Step(dt, inputs, canTakeoff)
	if self.destroyed or not self.hrp or not self.hrp.Parent then return end
	dt = math.clamp(dt, 0.001, 0.1)

	if self.ground.active then
		if canTakeoff and (inputs.vertical or 0) > 0.5 then
			local yaw = self.ground.yaw
			local dir = CFrame.fromEulerAnglesYXZ(0, yaw, 0).LookVector
			local horizSpeed = Vector3.new(self.hrp.AssemblyLinearVelocity.X, 0, self.hrp.AssemblyLinearVelocity.Z).Magnitude
			local seedSpeed = (inputs.forward or 0) > 0.15 and math.max(22.0, horizSpeed) or math.max(12.0, horizSpeed)
			if inputs.desiredSpeed then
				seedSpeed = math.min(seedSpeed, inputs.desiredSpeed)
			end
			self:EnterAirMode(yaw, dir, seedSpeed, true)
			return
		end

		self.motionState, self.groundSpeed = self.ground:Step(dt, inputs)
		self:_publishGroundAttributes(self.ground.yaw, self.groundSpeed, self.flight.lastTransitionReason)
		return
	end

	local stepRes = self.flight:Step(dt, inputs, self.velCtrl, self.rayParams)
	if stepRes.landed then
		self.ground:Enter(stepRes.yaw, stepRes.wantsRun and stepRes.carrySpeed or 0.0)
		self.motionState = stepRes.wantsRun and "GROUNDED_RUN" or "GROUNDED_IDLE"
		self.groundSpeed = stepRes.wantsRun and stepRes.carrySpeed or 0.0
		self.dtRoot:SetAttribute(DragonAttributes.ContactType, "LANDING")
		self:_publishGroundAttributes(stepRes.yaw, self.groundSpeed, stepRes.transitionReason)
		return
	end

	self.motionState = stepRes.motionState
	self:_publishAirAttributes(stepRes)
end

function DragonController:Destroy()
	self.destroyed = true
	self.ground:Exit()
	self.flight:DisableAirActuators()
end

return DragonController
