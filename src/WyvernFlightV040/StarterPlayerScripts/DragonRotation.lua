-- DragonRotation.lua
-- Orientacion visual independiente en cliente: resorte cuaternionico en vuelo y 4 sondas de pendiente en tierra.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")
local CFrameSpring = require(wyvV040.Shared.CFrameSpring)
local Spring = require(wyvV040.Shared.Spring)
local GroundSensor = require(wyvV040.Shared.GroundSensor)

local DragonRotation = {}
DragonRotation.__index = DragonRotation

function DragonRotation.new(config, wyvern, hrp, rigRoot, rayParams)
	local self = setmetatable({}, DragonRotation)
	self.cfg = config
	self.wyvern = wyvern
	self.hrp = hrp
	self.rigRoot = rigRoot
	self.rayParams = rayParams

	self.rotSpring = CFrameSpring.new(hrp.CFrame.Rotation, 14.0, 0.92)
	self.slopeSpring = CFrameSpring.new(CFrame.identity, 10.0, 0.90)
	self.pivotBlendSpring = Spring.new(0.0)
	self.pivotBlendSpring.Speed = 10.0
	self.pivotBlendSpring.Damper = 1.0

	self.lastGroundProbeTime = 0.0
	self.cachedPitch = 0.0
	self.cachedRoll = 0.0
	self.currentSlopeAttitude = CFrame.identity
	return self
end

function DragonRotation:SetExcludeList(list)
	self.rayParams.FilterDescendantsInstances = list
end

function DragonRotation:StepRender(dt, isGrounded, isLocalVisible, headingDeltaDegPerSec)
	if not self.hrp or not self.hrp.Parent or not self.rigRoot or not self.rigRoot.Parent then
		return CFrame.identity
	end
	dt = math.clamp(dt, 0.001, 0.1)
	local cfg = self.cfg
	local hrpCF = self.hrp.CFrame

	self.pivotBlendSpring.Target = isGrounded and 0.0 or 1.0
	local airBlend = math.clamp(self.pivotBlendSpring:Step(dt), 0.0, 1.0)

	if isGrounded then
		local f = Vector3.new(hrpCF.LookVector.X, 0, hrpCF.LookVector.Z)
		local yaw = (f.Magnitude > 1e-3) and math.atan2(-f.X, -f.Z) or 0.0
		local yawOnlyCF = CFrame.new(hrpCF.Position) * CFrame.fromEulerAnglesYXZ(0, yaw, 0)

		self.rotSpring.Speed = 12.0
		self.rotSpring.Target = CFrame.fromEulerAnglesYXZ(0, yaw, 0)
		local smoothYawRot = self.rotSpring:Step(dt)

		local probeInterval = isLocalVisible and 0.016 or 0.066
		if os.clock() - self.lastGroundProbeTime >= probeInterval then
			self.lastGroundProbeTime = os.clock()
			local gPitch, gRoll = GroundSensor.MeasureFourPointAttitude(
				yawOnlyCF,
				cfg.GroundSlopeProbeOffsets,
				math.rad(cfg.GroundSlopeMaxPitchDeg),
				math.rad(cfg.GroundSlopeMaxRollDeg),
				self.rayParams
			)
			local turnBank = math.clamp(-(headingDeltaDegPerSec or 0) / 75.0, -1, 1) * math.rad(6.0)
			self.cachedPitch = gPitch
			self.cachedRoll = math.clamp(gRoll + turnBank, -math.rad(cfg.GroundSlopeMaxRollDeg), math.rad(cfg.GroundSlopeMaxRollDeg))
		end

		self.slopeSpring.Speed = 10.0
		self.slopeSpring.Target = CFrame.fromEulerAnglesYXZ(self.cachedPitch, 0, self.cachedRoll)
		local slopeCF = self.slopeSpring:Step(dt)
		self.currentSlopeAttitude = slopeCF

		local combinedRot = (smoothYawRot * slopeCF).Rotation
		local restCenterHeight = cfg.GroundHipHeight + cfg.ColliderSize.Y * 0.5
		local groundPivotWorld = hrpCF.Position - Vector3.new(0, restCenterHeight * (1 - airBlend), 0)
		local localOffsetFromPivot = Vector3.new(0, restCenterHeight * (1 - airBlend), 0) + cfg.VisualRootOffsetFromHRP

		local finalCF = (CFrame.new(groundPivotWorld) * combinedRot) * CFrame.new(localOffsetFromPivot)
		self.rigRoot.CFrame = finalCF
		return combinedRot
	else
		self.slopeSpring.Speed = 14.0
		self.slopeSpring.Target = CFrame.identity
		local remSlope = self.slopeSpring:Step(dt)
		self.currentSlopeAttitude = remSlope

		self.rotSpring.Speed = 18.0
		self.rotSpring.Target = hrpCF.Rotation
		local smoothAirRot = (self.rotSpring:Step(dt) * remSlope).Rotation

		local restCenterHeight = cfg.GroundHipHeight + cfg.ColliderSize.Y * 0.5
		local pivotWorld = hrpCF.Position - Vector3.new(0, restCenterHeight * (1 - airBlend), 0)
		local localOffset = Vector3.new(0, restCenterHeight * (1 - airBlend), 0) + cfg.VisualRootOffsetFromHRP

		local finalCF = (CFrame.new(pivotWorld) * smoothAirRot) * CFrame.new(localOffset)
		self.rigRoot.CFrame = finalCF
		return smoothAirRot
	end
end

return DragonRotation
